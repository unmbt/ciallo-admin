///|
/// Live MySQL 5.7.26/8.0 + Live Redis 3.0+ integration test for `apps/job-server`.
/// Gated by `CIALLO_TEST_MYSQL_URL` (and optional `CIALLO_TEST_REDIS_URL`).
async test "live MySQL + Redis 3.0 job-server E2E: sync, RedisLock contention, handler execution, and sys_job_log cleanup" {
  let vars = @env.get_env_vars()
  let db_url = match vars.get("CIALLO_TEST_MYSQL_URL") {
    Some(u) if u.has_prefix("mysql://") => u
    _ => return
  }
  let redis_url : String? = match vars.get("CIALLO_TEST_REDIS_URL") {
    Some(u) if u.has_prefix("redis://") || u.has_prefix("rediss://") => Some(u)
    _ => None
  }

  let db = @common.open_database(db_url)
  defer (@async.protect_from_cancel(() => db.close()) catch { _ => () })
  assert_eq(db.dialect_name, "mysql")
  ignore(@common.migrate_and_seed(db, now_ms=1_750_000_000_000L))

  let stores = @common.open_runtime_stores(
    redis_url?,
    namespace_prefix="ciallo-job-live:",
    lock_prefix="ciallo-job-live-lock:",
    db_driver=db.driver,
    node_id="live-job-node-1",
  )
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  match redis_url {
    Some(_) => assert_eq(stores.mode_name, "redis")
    None => assert_eq(stores.mode_name, "memory")
  }

  let test_job_id = 99001L
  let test_job_code = "live_job_e2e_hb"
  defer (@async.protect_from_cancel(() => {
    ignore(
      db.driver.execute("DELETE FROM sys_job_log WHERE job_code = ?", [
        @orm_schema.SqlValue::Text(test_job_code),
      ]),
    )
    ignore(
      db.driver.execute("DELETE FROM sys_job WHERE id = ?", [
        @orm_schema.SqlValue::Int64(test_job_id),
      ]),
    )
  }) catch {
    _ => ()
  })
  ignore(
    db.driver.execute("DELETE FROM sys_job_log WHERE job_code = ?", [
      @orm_schema.SqlValue::Text(test_job_code),
    ]),
  )
  ignore(
    db.driver.execute("DELETE FROM sys_job WHERE id = ?", [
      @orm_schema.SqlValue::Int64(test_job_id),
    ]),
  )
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (?, ?, 'Live E2E Heartbeat', 'TEST', 'demo.heartbeat', '0 * * * *', 480, '{}', 1, 10000, 1, 'live-e2e', 1, 0, 1000, 1000, 'test', 'test')",
      [
        @orm_schema.SqlValue::Int64(test_job_id),
        @orm_schema.SqlValue::Text(test_job_code),
      ],
    ),
  )

  let runtime = @job_server.build_job_runtime(
    db~,
    stores~,
    config=@job_server.JobServerConfig::JobServerConfig(
      node_id="live-job-node-1",
    ),
  )
  let rep = runtime.syncer.sync_once()
  assert_true(rep.synced >= 4)
  assert_true(runtime.runner.get_job(test_job_code) is Some(_))

  // Execute with live MySQL + live Redis 3.0 lock
  let st1 = runtime.runner.trigger_now(test_job_code)
  assert_eq(st1, @queue.CronJobStatus::Succeeded)

  // Simulate another replica holding the lock in Redis 3.0 / DB lease -> SkippedLock
  let peer_stores = @common.open_runtime_stores(
    redis_url?,
    namespace_prefix="ciallo-job-live:",
    lock_prefix="ciallo-job-live-lock:",
    db_driver=db.driver,
    node_id="live-job-node-2",
  )
  defer (@async.protect_from_cancel(() => peer_stores.close()) catch {
    _ => ()
  })
  guard peer_stores.lock.try_acquire(key="job:\{test_job_code}", ttl_ms=15_000L)
    is Some(peer_lease) else {
    fail("expected peer node to hold live lock")
  }
  defer (@async.protect_from_cancel(() => ignore(peer_lease.release())) catch {
    _ => ()
  })
  let st2 = runtime.runner.trigger_now(test_job_code)
  assert_eq(st2, @queue.CronJobStatus::SkippedLock)
  assert_true(peer_lease.release())

  let logs = runtime.log_writer.list_recent(job_code=test_job_code, limit=5)
  assert_eq(logs.length(), 2)
  assert_eq(logs[0].status, "SKIPPED")
  assert_eq(logs[1].status, "SUCCESS")
  assert_true(logs[1].message.unwrap_or("").contains("heartbeat ok"))
}
