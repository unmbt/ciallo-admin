///|
test "camelCase schema & JSON round-trip for snake_case DTOs and generic PageResult[T]" {
  let item : @common.UserItem = {
    user_id: 10001L,
    user_name: "admin",
    nick_name: "Administrator",
    dept_id: Some(10L),
    status: 1,
    created_at: 1_700_000_000_000L,
    password_hash: "argon2-secret",
  }
  let page : @common.PageResult[@common.UserItem] = {
    page_num: 1,
    page_size: 20,
    total_count: 1L,
    records: [item],
  }
  let j = page.to_json()
  let s = j.stringify()
  assert_true(s.contains("\"pageNum\":1"))
  assert_true(s.contains("\"pageSize\":20"))
  assert_true(s.contains("\"totalCount\":\"1\""))
  assert_true(s.contains("\"userId\":\"10001\""))
  assert_true(s.contains("\"userName\":\"admin\""))
  assert_true(s.contains("\"nickName\":\"Administrator\""))
  assert_true(s.contains("\"deptId\":\"10\""))
  // Round-trip back via generated FromJson
  let decoded : @common.PageResult[@common.UserItem] = @json.from_json(j)
  assert_eq(decoded, page)

  // Verify Schema omits sensitive passwordHash and marks contains_dynamic_or_sensitive = true
  let node = @schema.Schema::schema_node((None : @common.UserItem?))
  let compiled = @schema.CompiledSchema::compile(node)
  assert_true(
    @schema.Schema::contains_dynamic_or_sensitive((None : @common.UserItem?)),
  )
  let normalized = compiled.normalize(item.to_json())
  assert_false(normalized.stringify().contains("passwordHash"))
  assert_true(normalized.stringify().contains("\"userName\":\"admin\""))
}

///|
test "pagination, like escaping, Snowflake IdFactory, and RFC 9457 error helpers" {
  let p1 = @common.normalize_page(None, None)
  assert_eq(p1, { page_num: 1, page_size: 20, offset: 0, })
  let p2 = @common.normalize_page(
    Some(0),
    Some(500),
    default_size=10,
    max_size=100,
  )
  assert_eq(p2, { page_num: 1, page_size: 100, offset: 0, })
  let p3 = @common.normalize_page(Some(3), Some(15))
  assert_eq(p3, { page_num: 3, page_size: 15, offset: 30, })

  assert_eq(@orm_ast.escape_like_literal("a%b_c\\d"), "a\\%b\\_c\\\\d")
  assert_eq(@orm_ast.like_contains(Some("  ")), None)
  assert_eq(@orm_ast.like_contains(Some(" dev_1 ")), Some("%dev\\_1%"))

  assert_eq(@common.parse_id_param("12345"), 12345L)
  let mut bad_id_status : Int32 = 0
  ignore(@common.parse_id_param("0")) catch {
    @ciallo_core.HttpError::Custom(status~, ..) => bad_id_status = status
    _ => bad_id_status = -1
  }
  assert_eq(bad_id_status, 422)

  // SQLite seed escaping must NOT double backslashes (CA-04)
  let sqlite_seeds = @common.initial_seeds(
    @dialect.DialectKind::Sqlite,
    admin_password_hash="a\\b'c",
  )
  assert_true(sqlite_seeds[1].sql.contains("'a\\b''c'"))
  assert_false(sqlite_seeds[1].sql.contains("a\\\\b"))

  let ids = @common.IdFactory::IdFactory(worker_id=2, now_ms=() => {
    1_750_000_000_000L
  })
  let id1 = ids.next_id()
  let id2 = ids.next_id()
  assert_true(id2 > id1)
  assert_true(ids.next_uuid().length() == 36)

  let safe_err = @common.err_safe_auth_required()
  match safe_err {
    @ciallo_core.HttpError::Custom(status~, code~, ..) => {
      assert_eq(status, 403)
      assert_eq(code, "SAFE_AUTH_REQUIRED")
    }
    _ => fail("expected Custom 403 SAFE_AUTH_REQUIRED")
  }
  let ver_err = @common.err_version_conflict()
  match ver_err {
    @ciallo_core.HttpError::Custom(status~, code~, ..) => {
      assert_eq(status, 409)
      assert_eq(code, "VERSION_CONFLICT")
    }
    _ => fail("expected Custom 409 VERSION_CONFLICT")
  }
}

///|
async test "enterprise_hooks enforce AuditHook, BlockAttackHook, and SoftDeleteHook(ZeroOrId) on MySQL dialect" {
  let mock = @driver.MemoryMockDriver::MemoryMockDriver(
    dialect=@dialect.DialectKind::MySql,
  )
  let db = @orm_query.Db::Db(
    mock,
    hooks=@common.enterprise_hooks(),
    default_ctx=@orm_query.QueryContext::QueryContext(
      actor_id="super-admin",
      now_ms=1_700_000_555L,
    ),
  )
  mock.push_exec_result(@driver.ExecResult::ExecResult(rows_affected=1L))
  ignore(
    db.insert(
      @orm_ast.InsertAst::InsertAst(table="sys_user", columns=["user_name"], values=[
        [@orm_schema.SqlValue::Text("alice")],
      ]),
    ),
  )
  let ins = mock.recorded_queries()[0]
  assert_true(ins.sql.contains("`created_by`"))
  assert_true(ins.sql.contains("`updated_by`"))

  let mut rejected = false
  ignore(db.delete(@orm_ast.DeleteAst::DeleteAst(table="sys_user"))) catch {
    @codec.DataError::QueryRejected(_) => rejected = true
    _ => ()
  }
  assert_true(rejected)
}

///|
async test "SQLite full 31-table migration, idempotent seeds, enterprise CRUD, lease lock, and rollback" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })

  // 1. Apply migrations & seeds
  let report1 = @common.migrate_and_seed(
    handle,
    admin_init_password="admin123",
    now_ms=1_750_000_000_000L,
  )
  assert_eq(report1.applied_migrations, ["0001"])
  assert_eq(report1.applied_seeds.length(), 5)

  // Verify all 31 business tables exist
  let tbl_rows = handle.driver.query_rows(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE '_ciallo_%' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    [],
  )
  assert_eq(tbl_rows.length(), 31)

  // Verify checksums and idempotency on second run
  @migrate.verify_migrations(
    handle.driver,
    @common.migrations_for(handle.db.dialect()),
  )
  let report2 = @common.migrate_and_seed(
    handle,
    admin_init_password="admin123",
    now_ms=1_750_000_000_000L,
  )
  assert_eq(report2.applied_migrations, [])
  assert_eq(report2.applied_seeds, [])

  // Verify seeded admin password hash verifies with Argon2id
  let admin_rows = handle.driver.query_rows(
    "SELECT user_name, password_hash, is_admin FROM sys_user WHERE id = 1",
    [],
  )
  assert_eq(admin_rows.length(), 1)
  let stored_hash : String = admin_rows[0].decode_by_name("password_hash")
  assert_true(stored_hash.has_prefix("$argon2id$"))
  let hasher = @security.Argon2idHasher::Argon2idHasher()
  assert_true(hasher.verify_password("admin123", stored_hash))
  assert_false(hasher.verify_password("wrong", stored_hash))

  // Verify seeded menus, dicts, storage, jobs
  let menu_cnt_rows = handle.driver.query_rows(
    "SELECT COUNT(*) AS cnt FROM sys_menu WHERE deleted = 0",
    [],
  )
  let menu_cnt : Int64 = menu_cnt_rows[0].decode_by_name("cnt")
  assert_true(menu_cnt >= 60L)

  let dict_type_rows = handle.driver.query_rows(
    "SELECT COUNT(*) AS cnt FROM sys_dict_type WHERE deleted = 0",
    [],
  )
  let dict_type_cnt : Int64 = dict_type_rows[0].decode_by_name("cnt")
  assert_eq(dict_type_cnt, 3L)

  // 2. Test enterprise_hooks SoftDeleteHook(ZeroOrId) unique key reuse on sys_role
  let actor_db = @common.db_with_actor(
    handle.db,
    "1",
    now_ms=1_750_000_100_000L,
  )
  ignore(
    actor_db.insert(
      @orm_ast.InsertAst::InsertAst(
        table="sys_role",
        columns=[
          "id", "parent_id", "role_code", "role_name", "sort_order", "status", "data_scope",
        ],
        values=[
          [
            @orm_schema.SqlValue::Int64(1001L),
            @orm_schema.SqlValue::Int64(0L),
            @orm_schema.SqlValue::Text("ROLE_TEMP"),
            @orm_schema.SqlValue::Text("Temporary Role"),
            @orm_schema.SqlValue::Int32(10),
            @orm_schema.SqlValue::Int32(1),
            @orm_schema.SqlValue::Int32(1),
          ],
        ],
      ),
    ),
  )
  let del_res = actor_db.delete(
    @orm_ast.DeleteAst::DeleteAst(
      table="sys_role",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_role", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(1001L)),
      ),
    ),
  )
  assert_eq(del_res.rows_affected, 1L)
  // Re-create role with same role_code succeeds because deleted = 1001 != 0
  ignore(
    actor_db.insert(
      @orm_ast.InsertAst::InsertAst(
        table="sys_role",
        columns=[
          "id", "parent_id", "role_code", "role_name", "sort_order", "status", "data_scope",
        ],
        values=[
          [
            @orm_schema.SqlValue::Int64(1002L),
            @orm_schema.SqlValue::Int64(0L),
            @orm_schema.SqlValue::Text("ROLE_TEMP"),
            @orm_schema.SqlValue::Text("Recreated Role"),
            @orm_schema.SqlValue::Int32(10),
            @orm_schema.SqlValue::Int32(1),
            @orm_schema.SqlValue::Int32(1),
          ],
        ],
      ),
    ),
  )

  // 3. Test DB lease lock (acquire, conflict, extend, expiry takeover, release)
  assert_true(
    @common.db_lease_try_acquire(
      handle.driver,
      lock_key="job:audit_log_archive",
      owner="node-a",
      ttl_ms=5000L,
      now_ms=10_000L,
    ),
  )
  assert_false(
    @common.db_lease_try_acquire(
      handle.driver,
      lock_key="job:audit_log_archive",
      owner="node-b",
      ttl_ms=5000L,
      now_ms=12_000L,
    ),
  )
  assert_true(
    @common.db_lease_extend(
      handle.driver,
      lock_key="job:audit_log_archive",
      owner="node-a",
      ttl_ms=5000L,
      now_ms=12_000L,
    ),
  )
  // After expiry (17_000), node-b can take over
  assert_true(
    @common.db_lease_try_acquire(
      handle.driver,
      lock_key="job:audit_log_archive",
      owner="node-b",
      ttl_ms=5000L,
      now_ms=18_000L,
    ),
  )
  assert_false(
    @common.db_lease_release(
      handle.driver,
      lock_key="job:audit_log_archive",
      owner="node-a",
    ),
  )
  assert_true(
    @common.db_lease_release(
      handle.driver,
      lock_key="job:audit_log_archive",
      owner="node-b",
    ),
  )

  // 4. Test rollback drops all 31 tables cleanly
  let rolled = @migrate.rollback_migrations(
    handle.driver,
    @common.migrations_for(handle.db.dialect()),
    steps=1,
  )
  assert_eq(rolled.length(), 1)
  let remaining = handle.driver.query_rows(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE '_ciallo_%' AND name NOT LIKE 'sqlite_%'",
    [],
  )
  assert_eq(remaining.length(), 0)
}

///|
test "RedisConfig::from_url supports Redis 3.0 RESP2 URLs with or without auth/db" {
  let c1 = @redis_client.RedisConfig::from_url("redis://127.0.0.1:6379")
  assert_eq(c1.host, "127.0.0.1")
  assert_eq(c1.port, 6379)
  assert_eq(c1.password, None)
  assert_eq(c1.db, 0)
  assert_eq(c1.protocol_version, 2)
  assert_false(c1.tls)

  let c2 = @redis_client.RedisConfig::from_url(
    "rediss://:s3cr3t@redis.internal:6380/2",
  )
  assert_eq(c2.host, "redis.internal")
  assert_eq(c2.port, 6380)
  assert_eq(c2.username, None)
  assert_eq(c2.password, Some("s3cr3t"))
  assert_eq(c2.db, 2)
  assert_eq(c2.protocol_version, 2)
  assert_true(c2.tls)
}

///|
async test "open_runtime_stores standalone memory mode (MemoryKv + in-process & DB lease locks)" {
  let clock = @runtime.FixedClock::FixedClock(start_micros=100_000_000L)
  // 1. Pure in-memory mode (no REDIS_URL, no db_driver)
  let mem_stores = @common.open_runtime_stores(clock~)
  defer (@async.protect_from_cancel(() => mem_stores.close()) catch { _ => () })
  assert_eq(mem_stores.mode_name, "memory")
  assert_true(mem_stores.redis_client is None)
  mem_stores.kv.put("sess:abc", "user-1", ttl_sec=60)
  assert_eq(mem_stores.kv.get("sess:abc"), Some("user-1"))
  assert_false(mem_stores.kv.put_if_absent("sess:abc", "user-2", ttl_sec=60))
  assert_true(mem_stores.kv.delete_if_equals("sess:abc", "user-1"))
  assert_eq(mem_stores.kv.get("sess:abc"), None)

  let l1 = mem_stores.lock.try_acquire(key="job:cleanup", ttl_ms=5000L)
  guard l1 is Some(lease1) else { fail("expected memory lock acquisition") }
  assert_true(
    mem_stores.lock.try_acquire(key="job:cleanup", ttl_ms=5000L) is None,
  )
  assert_true(lease1.extend_ttl(ttl_ms=10_000L))
  assert_true(lease1.release())
  let l2 = mem_stores.lock.try_acquire(key="job:cleanup", ttl_ms=5000L)
  assert_true(l2 is Some(_))

  // 2. Standalone memory KV + SQLite DB lease lock
  let db_handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => db_handle.close()) catch { _ => () })
  ignore(@common.migrate_and_seed(db_handle, now_ms=100_000L))
  let db_stores = @common.open_runtime_stores(
    db_driver=db_handle.driver,
    node_id="worker-1",
    clock~,
  )
  assert_eq(db_stores.mode_name, "memory")
  let dl1 = db_stores.lock.try_acquire(key="job:archive", ttl_ms=5000L)
  guard dl1 is Some(dlease) else { fail("expected DB lease acquisition") }
  assert_true(
    db_stores.lock.try_acquire(key="job:archive", ttl_ms=5000L) is None,
  )
  assert_true(dlease.extend_ttl(ttl_ms=8000L))
  // CA-07: Failed release() must keep is_released() == false so caller can retry once DB recovers
  ignore(
    db_handle.driver.execute(
      "ALTER TABLE sys_job_lease RENAME TO sys_job_lease_bak",
      [],
    ),
  )
  let mut release_failed = false
  ignore(dlease.release()) catch {
    _ => release_failed = true
  }
  assert_true(release_failed)
  assert_false(dlease.is_released())
  ignore(
    db_handle.driver.execute(
      "ALTER TABLE sys_job_lease_bak RENAME TO sys_job_lease",
      [],
    ),
  )
  assert_true(dlease.release())
  assert_true(dlease.is_released())
  // Lock can now be re-acquired cleanly
  let dl2 = db_stores.lock.try_acquire(key="job:archive", ttl_ms=5000L)
  assert_true(dl2 is Some(_))
}

///|
test "CA-03: validate_upstream_url blocks non-standard IPv4, expanded IPv6, userinfo, and private redirects" {
  let blocked_urls = [
    "http://127.0.0.1/admin", "http://2130706433/admin", "http://0x7f000001/admin",
    "http://0177.0.0.1/admin", "http://127.1/admin", "http://10.0.0.1/internal",
    "http://169.254.169.254/latest/meta-data", "http://[::1]/admin", "http://[0000::1]/admin",
    "http://[::0:1]/admin", "http://[0:0:0:0:0:ffff:7f00:1]/admin", "http://[0:0:0:0:0:ffff:127.0.0.1]/admin",
    "http://[::ffff:169.254.169.254]/meta", "http://[fc00::1]/ula", "http://[fe80::1%25eth0]/ll",
    "http://[64:ff9b::127.0.0.1]/nat64", "http://[64:ff9b:1::1]/nat64-local", "http://[2001:0:4136:e378:8000:63bf:3fff:fdd2]/teredo",
    "http://127.0.0.%31/admin", "http://169.254.169.%32%35%34/latest/meta-data",
    "http://local%68ost/admin", "http://１２７．０．０．１/admin", "http://127。0。0。1/admin",
    "http://example..com/api", "http://localhost/local", "http://foo.localhost/local",
    "http://metadata.google.internal/computeMetadata/v1/", "http://user:pass@example.com/api",
    "ftp://example.com/file",
  ]
  for u in blocked_urls {
    let ok = try {
      ignore(@common.validate_upstream_url(u))
      true
    } catch {
      _ => false
    }
    assert_false(ok)
  }

  // Public HTTPS / allowlisted private hosts pass
  assert_eq(
    @common.validate_upstream_url("https://api.example.com/v1/"),
    "https://api.example.com/v1",
  )
  // disallow_query_fragment blocks '?' and '#' in service baseUrl
  let q_blocked = try {
    ignore(
      @common.validate_upstream_url(
        "https://api.example.com/v1?x=1",
        disallow_query_fragment=true,
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(q_blocked)
  let frag_blocked = try {
    ignore(
      @common.validate_upstream_url(
        "https://api.example.com/v1#frag",
        disallow_query_fragment=true,
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(frag_blocked)
  assert_eq(
    @common.validate_upstream_url("http://10.20.0.5:8080/", allowed_hosts=[
      "10.20.0.0/16",
    ]),
    "http://10.20.0.5:8080",
  )

  // Redirect guard blocks redirects to private hosts and allows public hosts
  let guard_fn = @common.ssrf_redirect_guard()
  match
    guard_fn(1, "https://api.example.com/start", "https://cdn.example.com/next") {
    @runtime.RedirectDecision::Follow => ()
    _ => fail("expected public redirect to follow")
  }
  match
    guard_fn(1, "https://api.example.com/start", "http://127.0.0.1:8080/secret") {
    @runtime.RedirectDecision::Reject(_) => ()
    _ => fail("expected loopback redirect to be rejected")
  }
  match
    guard_fn(
      1, "https://api.example.com/start", "http://[0:0:0:0:0:ffff:7f00:1]/secret",
    ) {
    @runtime.RedirectDecision::Reject(_) => ()
    _ => fail("expected expanded IPv6 mapped loopback redirect to be rejected")
  }
}

///|
test "CA-06/07/08: Int64 pagination offset, merge_opt_text, monotonic fallback IDs, and Emoji-safe truncation" {
  // CA-07: Large pageNum does not overflow Int32 offset
  let pg = @common.normalize_page(Some(100_000_000), Some(50))
  assert_eq(pg.offset, 4_999_999_950L)

  // CA-06: merge_opt_text preserves existing on None, clears on explicit empty string
  assert_eq(
    @common.merge_opt_text(None, Some("keep@example.com")),
    @orm_schema.SqlValue::Text("keep@example.com"),
  )
  assert_eq(
    @common.merge_opt_text(Some("   "), Some("keep@example.com")),
    @orm_schema.SqlValue::Null,
  )
  assert_eq(
    @common.merge_opt_text(Some(" new@example.com "), Some("keep@example.com")),
    @orm_schema.SqlValue::Text("new@example.com"),
  )

  // CA-08: Fallback IDs never collide within the same millisecond
  let fixed_now : Ref[Int64] = { val: 1_750_000_000_000L, }
  let ids = @common.IdFactory::IdFactory(worker_id=1, now_ms=() => fixed_now.val)
  // Force clock regression so next_id() raises and hits fallback path repeatedly in same ms
  ignore(ids.next_id())
  fixed_now.val = 1_000L
  let fb1 = ids.next_id_or_fallback(1_750_000_000_000L)
  let fb2 = ids.next_id_or_fallback(1_750_000_000_000L)
  let fb3 = ids.next_id_or_fallback(1_750_000_000_000L)
  assert_true(fb1 < fb2 && fb2 < fb3)

  // CA-08: Emoji truncation preserves valid Unicode scalar values
  let emojis = "A🚀B🎉C"
  assert_eq(@common.truncate_codepoints(emojis, 3), "A🚀B")
}
