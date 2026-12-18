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
test "domain DTO camelCase round-trip including self-referential NavMenuItem and RoleTreeItem" {
  let child : @common.NavMenuItem = {
    id: 510L,
    parent_id: 500L,
    key: "/system/user",
    label: "Users",
    icon: Some("i-tabler-id"),
    route_path: Some("/system/user"),
    sort_order: 1,
    menu_type: "MENU",
    visible: 1,
    keep_alive: 0,
    is_external: 0,
    external_url: None,
    children: [],
  }
  let root : @common.NavMenuItem = {
    id: 500L,
    parent_id: 0L,
    key: "/system-group",
    label: "System",
    icon: Some("i-tabler-settings"),
    route_path: Some("/system-group"),
    sort_order: 2,
    menu_type: "DIR",
    visible: 1,
    keep_alive: 0,
    is_external: 0,
    external_url: None,
    children: [child],
  }
  let j = root.to_json()
  let s = j.stringify()
  assert_true(s.contains("\"parentId\":\"0\""))
  assert_true(s.contains("\"routePath\":\"/system/user\""))
  assert_true(s.contains("\"keepAlive\":0"))
  let back : @common.NavMenuItem = @json.from_json(j)
  assert_eq(back, root)

  let role_tree : @common.RoleTreeItem = {
    id: 1L,
    parent_id: 0L,
    role_code: "ROLE_SUPER_ADMIN",
    role_name: "Super Admin",
    sort_order: 1,
    status: 1,
    data_scope: 1,
    user_count: 1L,
    remark: None,
    children: [],
  }
  let rj = role_tree.to_json()
  assert_true(rj.stringify().contains("\"roleCode\":\"ROLE_SUPER_ADMIN\""))
  assert_true(rj.stringify().contains("\"userCount\":\"1\""))
  let rback : @common.RoleTreeItem = @json.from_json(rj)
  assert_eq(rback, role_tree)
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

  assert_eq(@common.escape_like_literal("a%b_c\\d"), "a\\%b\\_c\\\\d")
  assert_eq(@common.like_contains(Some("  ")), None)
  assert_eq(@common.like_contains(Some(" dev_1 ")), Some("%dev\\_1%"))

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
      now_micros=1_700_000_555_000L,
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
test "parse_redis_url supports Redis 3.0 RESP2 URLs with or without auth/db" {
  let c1 = @common.parse_redis_url("redis://127.0.0.1:6379")
  assert_eq(c1.host, "127.0.0.1")
  assert_eq(c1.port, 6379)
  assert_eq(c1.password, None)
  assert_eq(c1.db, 0)
  assert_eq(c1.protocol_version, 2)
  assert_false(c1.tls)

  let c2 = @common.parse_redis_url("rediss://:s3cr3t@redis.internal:6380/2")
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
  assert_true(dlease.release())
}
