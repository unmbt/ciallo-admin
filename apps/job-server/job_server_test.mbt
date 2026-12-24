///|
async test "job-server exposes camelCase job list and validates 5-field & 6-field CronExpr" {
  for j in @job_server.default_jobs() {
    assert_true(@job_server.validate_cron(j.cron_expr))
  }
  assert_true(@job_server.validate_cron("*/5 * * * * *"))
  assert_false(@job_server.validate_cron("invalid cron"))

  let preview = @job_server.preview_cron_runs(
    "0 2 * * *",
    after_ms=1_750_000_000_000L,
    count=3,
    tz_offset_mins=480,
  )
  assert_true(preview.valid)
  assert_eq(preview.next_runs_ms.length(), 3)

  let app = @job_server.build_job_app(runtime_target="test")
  let client = @testing.TestClient::TestClient(app)
  let resp = client.get("/api/v1/jobs")
  assert_eq(resp.status, 200)
  let body = resp.body.read_all_text()
  assert_true(body.contains("\"jobCode\":\"audit_log_archive\""))
  assert_true(body.contains("\"cronExpr\":\"0 2 * * *\""))
}

///|
test "load_job_config layers .env below process env vars" {
  let dotenv =
    #|JOB_PORT=9001
    #|JOB_HOST=0.0.0.0
    #|DB_URL=mysql://from_dotenv:pw@127.0.0.1:3306/demo
    #|REDIS_URL=redis://127.0.0.1:6379
    #|JOB_INTERNAL_TOKEN=secret-from-dotenv
    #|JOB_NODE_ID=dotenv-node
    #|JOB_MAX_CONCURRENT=8
  let env_vars : Map[String, String] = Map([
    ("JOB_PORT", "9090"),
    ("JOB_NODE_ID", "env-node-override"),
  ])
  let cfg = @job_server.load_job_config(env_vars, dotenv_content=dotenv)
  assert_eq(cfg.port, 9090)
  assert_eq(cfg.host, "0.0.0.0")
  assert_eq(cfg.db_url, "mysql://from_dotenv:pw@127.0.0.1:3306/demo")
  assert_eq(cfg.redis_url, Some("redis://127.0.0.1:6379"))
  assert_eq(cfg.internal_token.expose(), "secret-from-dotenv")
  assert_false("\{Repr(cfg)}".contains("secret-from-dotenv"))
  assert_eq(cfg.node_id, "env-node-override")
  assert_eq(cfg.max_concurrent_jobs, 8)
}

///|
test "validate_job_config rejects default weak JOB_INTERNAL_TOKEN in production" {
  let weak = @job_server.JobServerConfig::JobServerConfig(
    app_env="production",
    internal_token=@config.Secret::Secret(
      @job_server.default_dev_job_internal_token,
    ),
  )
  let failed = try {
    @job_server.validate_job_config(weak)
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
async test "job-server SQLite E2E: DB sync, built-in handlers, audit logs, internal auth, and DB lease contention" {
  let db = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => db.close()) catch { _ => () })
  ignore(@common.migrate_and_seed(db, now_ms=1_750_000_000_000L))

  let stores = @common.open_runtime_stores(
    db_driver=db.driver,
    node_id="job-node-a",
  )
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  assert_eq(stores.mode_name, "memory")

  // Insert extra jobs: demo.heartbeat, http.ping, and a failing job
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at) VALUES (10, 'heartbeat_1', 'Heartbeat', 'DEMO', 'demo.heartbeat', '0 * * * *', 480, '{}', 1, 5000, 1, 'test', 1, 0, 1000, 1000)",
      [],
    ),
  )
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at) VALUES (11, 'ping_ok', 'Ping OK', 'DEMO', 'http.ping', '0 * * * *', 480, '{\"url\":\"http://health.local/ok\"}', 1, 5000, 1, 'test', 1, 0, 1000, 1000)",
      [],
    ),
  )
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at) VALUES (12, 'ping_bad', 'Ping Bad', 'DEMO', 'http.ping', '0 * * * *', 480, '{\"url\":\"http://health.local/fail\"}', 1, 5000, 1, 'test', 1, 0, 1000, 1000)",
      [],
    ),
  )
  // Seed an expired lease so session_cleanup has a real row to clean
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job_lease (lock_key, lease_owner, lease_until_ms, updated_at) VALUES ('stale:lock', 'dead-node', 1, 1)",
      [],
    ),
  )

  let mock_http = @ciallo.MockHttpClient::MockHttpClient(req => {
    if req.url.path == "/ok" {
      @http.Response::text("UP")
    } else {
      @http.Response::Response(
        status=503,
        headers=@http.Headers::Headers(),
        body=@http.Body::Text("DOWN"),
      )
    }
  })

  let cfg = @job_server.JobServerConfig::JobServerConfig(
    internal_token=@config.Secret::Secret("top-secret-token"),
    node_id="job-node-a",
  )
  let runtime = @job_server.build_job_runtime(
    db~,
    stores~,
    config=cfg,
    http_client=mock_http as &@ciallo.HttpClient,
  )
  let sync1 = runtime.syncer.sync_once()
  assert_eq(sync1.synced, 6)
  assert_eq(sync1.added, 6)
  assert_eq(sync1.invalid, [])

  let app = @job_server.build_job_app_with_runtime(
    runtime,
    runtime_target="test",
    manage_resource_lifecycles=false,
  )
  let client = @testing.TestClient::TestClient(app)

  // 1. Health & unauthenticated query endpoints reject missing X-Job-Token with 401
  let ready_resp = client.get("/readyz")
  assert_eq(ready_resp.status, 200)
  assert_eq(client.get("/api/v1/jobs").status, 401)
  assert_eq(client.get("/api/v1/jobs/info").status, 401)
  assert_eq(client.get("/api/v1/jobs/logs?jobCode=heartbeat_1").status, 401)
  assert_eq(
    client.post_json(
      "/api/v1/jobs/cron/preview",
      Json::object(Map([("cronExpr", Json::string("*/10 * * * * *"))])),
    ).status,
    401,
  )

  let auth_headers = @http.Headers::Headers()
  auth_headers.set("x-job-token", "top-secret-token")
  let info_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/jobs/info",
      headers=auth_headers,
    ),
  )
  assert_eq(info_resp.status, 200)
  assert_true(
    info_resp.body.read_all_text().contains("\"dbDialect\":\"sqlite\""),
  )

  // 2. Internal trigger rejects missing/wrong X-Job-Token with 401
  let unauth = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/internal/jobs/heartbeat_1/trigger",
    ),
  )
  assert_eq(unauth.status, 401)

  // 3. Valid trigger executes heartbeat_1, session_cleanup, ping_ok, ping_bad and logs to sys_job_log

  let r_hb = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/internal/jobs/heartbeat_1/trigger",
      headers=auth_headers,
    ),
  )
  assert_eq(r_hb.status, 200)
  assert_true(r_hb.body.read_all_text().contains("\"accepted\":true"))

  let r_clean = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/internal/jobs/session_cleanup/trigger",
      headers=auth_headers,
    ),
  )
  assert_eq(r_clean.status, 200)

  let r_ok = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/internal/jobs/ping_ok/trigger",
      headers=auth_headers,
    ),
  )
  assert_eq(r_ok.status, 200)

  let r_bad = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/internal/jobs/ping_bad/trigger",
      headers=auth_headers,
    ),
  )
  assert_eq(r_bad.status, 200)

  // Verify persisted sys_job_log records
  let hb_logs = runtime.log_writer.list_recent(job_code="heartbeat_1", limit=5)
  assert_eq(hb_logs.length(), 1)
  assert_eq(hb_logs[0].status, "SUCCESS")
  assert_eq(hb_logs[0].trigger_type, "MANUAL")
  assert_eq(hb_logs[0].node_id, "job-node-a")
  assert_true(hb_logs[0].message.unwrap_or("").contains("heartbeat ok"))

  let clean_logs = runtime.log_writer.list_recent(
    job_code="session_cleanup",
    limit=5,
  )
  assert_eq(clean_logs.length(), 1)
  assert_eq(clean_logs[0].status, "SUCCESS")
  assert_true(
    clean_logs[0].message.unwrap_or("").contains("cleaned expired leases: 1"),
  )

  let ok_logs = runtime.log_writer.list_recent(job_code="ping_ok", limit=5)
  assert_eq(ok_logs.length(), 1)
  assert_eq(ok_logs[0].status, "SUCCESS")

  let bad_logs = runtime.log_writer.list_recent(job_code="ping_bad", limit=5)
  assert_eq(bad_logs.length(), 1)
  assert_eq(bad_logs[0].status, "FAILURE")
  assert_true(bad_logs[0].error_detail.unwrap_or("").contains("status=503"))

  // 4. Multi-node distributed lock contention via DB sys_job_lease skips duplicate execution
  let node_b_stores = @common.open_runtime_stores(
    db_driver=db.driver,
    node_id="job-node-b",
  )
  defer (@async.protect_from_cancel(() => node_b_stores.close()) catch {
    _ => ()
  })
  guard node_b_stores.lock.try_acquire(key="job:heartbeat_1", ttl_ms=30_000L)
    is Some(peer_lease) else {
    fail("expected node B to hold job lock")
  }
  let skipped_status = runtime.runner.trigger_now("heartbeat_1")
  assert_eq(skipped_status, @queue.CronJobStatus::SkippedLock)
  assert_true(peer_lease.release())
  let hb_logs2 = runtime.log_writer.list_recent(job_code="heartbeat_1", limit=5)
  assert_eq(hb_logs2.length(), 2)
  assert_eq(hb_logs2[0].status, "SKIPPED")

  // 5. Dynamic DB reconciliation: soft-delete removes job from CronRunner
  ignore(db.driver.execute("UPDATE sys_job SET deleted = id WHERE id = 12", []))
  let sync2 = runtime.syncer.sync_once()
  assert_eq(sync2.removed, 1)
  assert_true(runtime.runner.get_job("ping_bad") is None)

  // 6. Logs HTTP endpoint & Cron preview endpoint (with X-Job-Token)
  let logs_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/jobs/logs?jobCode=heartbeat_1&limit=10",
      headers=auth_headers,
    ),
  )
  assert_eq(logs_resp.status, 200)
  assert_true(
    logs_resp.body.read_all_text().contains("\"jobCode\":\"heartbeat_1\""),
  )

  let preview_headers = @http.Headers::Headers()
  preview_headers.set("x-job-token", "top-secret-token")
  preview_headers.set("content-type", "application/json")
  let preview_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/jobs/cron/preview",
      headers=preview_headers,
      body=@http.Body::Text(
        Json::object(
          Map([
            ("cronExpr", Json::string("*/10 * * * * *")),
            ("count", Json::number(4.0)),
          ]),
        ).stringify(),
      ),
    ),
  )
  assert_eq(preview_resp.status, 200)
  assert_true(preview_resp.body.read_all_text().contains("\"valid\":true"))

  // 7. CA-04: http.ping blocks loopback/metadata SSRF target URLs
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at) VALUES (13, 'ping_ssrf', 'Ping SSRF', 'DEMO', 'http.ping', '0 * * * *', 480, '{\"url\":\"http://169.254.169.254/latest/meta-data\"}', 1, 5000, 1, 'test', 1, 0, 1000, 1000)",
      [],
    ),
  )
  ignore(runtime.syncer.sync_once())
  let ssrf_status = runtime.runner.trigger_now("ping_ssrf")
  match ssrf_status {
    @queue.CronJobStatus::Failed(_) => ()
    _ => fail("expected http.ping SSRF job to fail")
  }
  let ssrf_logs = runtime.log_writer.list_recent(job_code="ping_ssrf", limit=1)
  assert_eq(ssrf_logs.length(), 1)
  assert_eq(ssrf_logs[0].status, "FAILURE")
  assert_true(
    ssrf_logs[0].error_detail.unwrap_or("").contains("SSRF protection"),
  )
}

///|
async test "job-server App::start_lifecycles drives DbJobSyncer + CronRunner and shuts down cleanly" {
  let db = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => db.close()) catch { _ => () })
  ignore(@common.migrate_and_seed(db, now_ms=1_750_000_000_000L))

  let stores = @common.open_runtime_stores(
    db_driver=db.driver,
    node_id="lifecycle-node",
  )
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })

  let fired : Ref[Int32] = { val: 0, }
  let reg = @job_server.HandlerRegistry::with_defaults().register("test.tick", async fn(
    _ctx,
  ) {
    @async.pause()
    fired.val = fired.val + 1
    "ticked"
  })
  ignore(
    db.driver.execute(
      "INSERT INTO sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at) VALUES (20, 'tick_once', 'Tick', 'TEST', 'test.tick', '0 0 1 1 *', 480, '{}', 1, 5000, 1, 'test', 1, 0, 1000, 1000)",
      [],
    ),
  )

  let runtime = @job_server.build_job_runtime(
    db~,
    stores~,
    config=@job_server.JobServerConfig::JobServerConfig(
      node_id="lifecycle-node",
      sync_interval_ms=200,
      shutdown_drain_ms=2000,
    ),
    registry=reg,
  )
  let app = @job_server.build_job_app_with_runtime(
    runtime,
    runtime_target="test",
    manage_resource_lifecycles=false,
  )

  @async.with_task_group(group => {
    app.start_lifecycles(group~)
    @async.pause()
    // Startup on_start synced sys_job into CronRunner immediately
    assert_true(runtime.runner.get_job("tick_once") is Some(_))
    let status = runtime.runner.trigger_now("tick_once")
    assert_eq(status, @queue.CronJobStatus::Succeeded)
    assert_eq(fired.val, 1)
    app.stop_lifecycles()
  })
  assert_true(runtime.runner.is_stopped())
}

///|
async test "CA-02/03/04: job-server fail-closed empty internal token, prod fail-fast, and malformed .env" {
  // Malformed .env raises ConfigError
  let mut env_failed = false
  ignore(
    @job_server.load_job_config(Map([]), dotenv_content="INVALID_LINE_NO_EQ"),
  ) catch {
    _ => env_failed = true
  }
  assert_true(env_failed)

  // Production with empty internal_token or allow_insecure_dev fails fast
  let mut prod_empty = false
  @job_server.validate_job_config(
    @job_server.JobServerConfig::JobServerConfig(app_env="production"),
  ) catch {
    _ => prod_empty = true
  }
  assert_true(prod_empty)

  let mut prod_insecure = false
  @job_server.validate_job_config(
    @job_server.JobServerConfig::JobServerConfig(
      app_env="production",
      allow_insecure_dev=true,
      internal_token=@config.Secret::Secret("strong-token"),
    ),
  ) catch {
    _ => prod_insecure = true
  }
  assert_true(prod_insecure)

  let mut bad_worker = false
  @job_server.validate_job_config(
    @job_server.JobServerConfig::JobServerConfig(worker_id=2000),
  ) catch {
    _ => bad_worker = true
  }
  assert_true(bad_worker)

  // Empty internal_token with allow_insecure_dev=false -> 503 on internal sync
  let db = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => db.close()) catch { _ => () })
  ignore(@common.migrate_and_seed(db, now_ms=1_750_000_000_000L))
  let stores = @common.open_runtime_stores(db_driver=db.driver, node_id="t")
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })

  let closed_rt = @job_server.build_job_runtime(
    db~,
    stores~,
    config=@job_server.JobServerConfig::JobServerConfig(worker_id=7),
  )
  let closed_app = @job_server.build_job_app_with_runtime(
    closed_rt,
    manage_resource_lifecycles=false,
  )
  let closed_client = @testing.TestClient::TestClient(closed_app)
  assert_eq(
    closed_client.post_json("/api/v1/internal/jobs/sync", Json::object(Map([]))).status,
    503,
  )

  // allow_insecure_dev=true allows local dev empty token
  let dev_rt = @job_server.build_job_runtime(
    db~,
    stores~,
    config=@job_server.JobServerConfig::JobServerConfig(allow_insecure_dev=true),
  )
  let dev_app = @job_server.build_job_app_with_runtime(
    dev_rt,
    manage_resource_lifecycles=false,
  )
  let dev_client = @testing.TestClient::TestClient(dev_app)
  let ok_sync = dev_client.post_json(
    "/api/v1/internal/jobs/sync",
    Json::object(Map([])),
  )
  assert_eq(ok_sync.status, 200)
  assert_true(ok_sync.body.read_all_text().contains("\"synced\""))
}
