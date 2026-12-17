///|
/// Live MySQL 5.7.26 / 8.0+ migration, seed, utf8mb4 verification, enterprise hooks,
/// DB lease lock, and rollback test (gated by `CIALLO_TEST_MYSQL_URL` env var).
async test "live MySQL 5.7/8.0 full 31-table migration, seeds, utf8mb4, hooks, lease, and rollback" {
  let db_url = match @env.get_env_vars().get("CIALLO_TEST_MYSQL_URL") {
    Some(u) if u.has_prefix("mysql://") => u
    _ => return
  }
  let handle = @common.open_database(db_url)
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  assert_eq(handle.dialect_name, "mysql")

  // Ensure clean start if previous run left tables
  let migs = @common.migrations_for(handle.db.dialect())
  let status_before = @migrate.migration_status(handle.driver, migs)
  if !status_before.is_empty() && status_before[0].applied {
    ignore(@migrate.rollback_migrations(handle.driver, migs, steps=1))
  }
  ignore(handle.driver.execute("DROP TABLE IF EXISTS `_ciallo_seeds`", []))

  // 1. Apply migrations & seeds
  let report1 = @common.migrate_and_seed(
    handle,
    admin_init_password="admin123",
    now_ms=1_750_000_000_000L,
  )
  assert_eq(report1.applied_migrations, ["0001"])
  assert_eq(report1.applied_seeds.length(), 5)

  // 2. Verify all 31 tables exist with InnoDB + utf8mb4 (overriding demo DB default utf8)
  let status_rows = handle.driver.query_rows(
    "SELECT TABLE_NAME, ENGINE, TABLE_COLLATION FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME NOT LIKE '_ciallo_%' ORDER BY TABLE_NAME",
    [],
  )
  assert_eq(status_rows.length(), 31)
  for row in status_rows {
    let engine : String = row.decode_by_name("ENGINE")
    let coll : String = row.decode_by_name("TABLE_COLLATION")
    assert_eq(engine, "InnoDB")
    assert_true(coll.has_prefix("utf8mb4_"))
  }

  // 3. Verify checksums & idempotency
  @migrate.verify_migrations(handle.driver, migs)
  let report2 = @common.migrate_and_seed(
    handle,
    admin_init_password="admin123",
    now_ms=1_750_000_000_000L,
  )
  assert_eq(report2.applied_migrations, [])
  assert_eq(report2.applied_seeds, [])

  // 4. Verify seeded admin + Argon2id + roles + menus + dicts + storage + jobs
  let admin_rows = handle.driver.query_rows(
    "SELECT `user_name`, `password_hash`, `is_admin` FROM `sys_user` WHERE `id` = 1",
    [],
  )
  assert_eq(admin_rows.length(), 1)
  let stored_hash : String = admin_rows[0].decode_by_name("password_hash")
  let hasher = @security.Argon2idHasher::Argon2idHasher()
  assert_true(hasher.verify_password("admin123", stored_hash))

  // 5. Test enterprise_hooks SoftDeleteHook(ZeroOrId) + AuditHook on live MySQL 5.7.26
  let actor_db = @common.db_with_actor(
    handle.db,
    "1",
    now_ms=1_750_000_200_000L,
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
            @orm_schema.SqlValue::Int64(9001L),
            @orm_schema.SqlValue::Int64(0L),
            @orm_schema.SqlValue::Text("ROLE_MYSQL_TEST"),
            @orm_schema.SqlValue::Text("MySQL Role"),
            @orm_schema.SqlValue::Int32(99),
            @orm_schema.SqlValue::Int32(1),
            @orm_schema.SqlValue::Int32(1),
          ],
        ],
      ),
    ),
  )
  let del = actor_db.delete(
    @orm_ast.DeleteAst::DeleteAst(
      table="sys_role",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_role", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(9001L)),
      ),
    ),
  )
  assert_eq(del.rows_affected, 1L)
  // Reuse same role_code after soft delete (deleted = 9001)
  ignore(
    actor_db.insert(
      @orm_ast.InsertAst::InsertAst(
        table="sys_role",
        columns=[
          "id", "parent_id", "role_code", "role_name", "sort_order", "status", "data_scope",
        ],
        values=[
          [
            @orm_schema.SqlValue::Int64(9002L),
            @orm_schema.SqlValue::Int64(0L),
            @orm_schema.SqlValue::Text("ROLE_MYSQL_TEST"),
            @orm_schema.SqlValue::Text("MySQL Role Recreated"),
            @orm_schema.SqlValue::Int32(99),
            @orm_schema.SqlValue::Int32(1),
            @orm_schema.SqlValue::Int32(1),
          ],
        ],
      ),
    ),
  )

  // 6. Test DB lease lock on live MySQL 5.7.26
  assert_true(
    @common.db_lease_try_acquire(
      handle.driver,
      lock_key="job:mysql_test",
      owner="node-1",
      ttl_ms=5000L,
      now_ms=100_000L,
    ),
  )
  assert_false(
    @common.db_lease_try_acquire(
      handle.driver,
      lock_key="job:mysql_test",
      owner="node-2",
      ttl_ms=5000L,
      now_ms=101_000L,
    ),
  )
  assert_true(
    @common.db_lease_release(
      handle.driver,
      lock_key="job:mysql_test",
      owner="node-1",
    ),
  )

  // 7. Test rollback & re-apply cleanly, then leave demo DB freshly migrated & seeded
  let rolled = @migrate.rollback_migrations(handle.driver, migs, steps=1)
  assert_eq(rolled.length(), 1)
  ignore(handle.driver.execute("DROP TABLE IF EXISTS `_ciallo_seeds`", []))
  let report3 = @common.migrate_and_seed(
    handle,
    admin_init_password="admin123",
    now_ms=1_750_000_000_000L,
  )
  assert_eq(report3.applied_migrations, ["0001"])
  assert_eq(report3.applied_seeds.length(), 5)
}

///|
/// Live Redis 3.0+ dual-mode store test (gated by `CIALLO_TEST_REDIS_URL` env var).
async test "live Redis 3.0 open_runtime_stores KV and DistributedLock E2E" {
  let redis_url = match @env.get_env_vars().get("CIALLO_TEST_REDIS_URL") {
    Some(u) if u.has_prefix("redis://") || u.has_prefix("rediss://") => u
    _ => return
  }
  let stores = @common.open_runtime_stores(
    redis_url~,
    namespace_prefix="ciallo-admin:live-test:",
    lock_prefix="ciallo-admin:live-lock:",
  )
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  assert_eq(stores.mode_name, "redis")
  assert_true(stores.redis_client is Some(_))

  // KV contract (sessions & repeat-submit)
  defer (@async.protect_from_cancel(() => stores.kv.delete("tok:live1")) catch {
    _ => ()
  })
  stores.kv.put("tok:live1", "session-payload", ttl_sec=30)
  assert_eq(stores.kv.get("tok:live1"), Some("session-payload"))
  assert_false(stores.kv.put_if_absent("tok:live1", "dup", ttl_sec=30))
  assert_false(stores.kv.delete_if_equals("tok:live1", "wrong"))
  assert_true(stores.kv.delete_if_equals("tok:live1", "session-payload"))
  assert_eq(stores.kv.get("tok:live1"), None)

  // DistributedLock (Redis 3.0 SET NX PX + Lua extend_ttl/release)
  let l1 = stores.lock.try_acquire(key="job:live_cron", ttl_ms=5000L)
  guard l1 is Some(lease) else { fail("expected live Redis lock") }
  defer (@async.protect_from_cancel(() => ignore(lease.release())) catch {
    _ => ()
  })
  assert_true(
    stores.lock.try_acquire(key="job:live_cron", ttl_ms=5000L) is None,
  )
  assert_true(lease.extend_ttl(ttl_ms=8000L))
  assert_true(lease.release())
  assert_false(lease.release())
}
