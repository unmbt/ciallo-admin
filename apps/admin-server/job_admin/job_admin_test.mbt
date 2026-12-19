///|
async test "job_admin: CRUD, 5/6-field Cron next-5 preview (UTC+8), manual trigger (inline & forwarded), and job logs" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  ignore(
    @common.migrate_and_seed(
      handle,
      admin_init_password="admin123",
      now_ms=1_750_000_000_000L,
    ),
  )
  let clock = @runtime.FixedClock::FixedClock(
    start_micros=1_750_000_000_000_000L,
  )
  let ids = @common.IdFactory::IdFactory(worker_id=1, now_ms=() => {
    @runtime.Clock::now_ms(clock)
  })
  let kv = @runtime.MemoryKv::MemoryKv(clock~)
  let sessions = @security.TokenSessionManager::TokenSessionManager(kv~, clock~)
  let (admin_tok, _) = sessions.issue(subject="1", roles=["ROLE_SUPER_ADMIN"], permissions=[
    "*",
  ])
  let (readonly_tok, _) = sessions.issue(subject="2", roles=["ROLE_VIEWER"], permissions=[
    "system:job:query",
  ])

  let job_ctx = @job_admin.JobAdminContext::JobAdminContext(
    db=handle.db,
    ids~,
    clock~,
    require_auth=true,
  )
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(
      @security.TokenSessionBundle::TokenSessionBundle(manager=sessions),
    )
  let api = @ciallo.App::App(clock~)
  @job_admin.mount_job_admin_routes(api, job_ctx)
  ignore(app.mount("/api/v1", api))

  let admin = @testing.TestClient::TestClient(app).with_bearer(admin_tok)
  let viewer = @testing.TestClient::TestClient(app).with_bearer(readonly_tok)
  let anon = @testing.TestClient::TestClient(app)

  // 1. Auth & RBAC enforcement
  assert_eq(anon.get("/api/v1/system/jobs").status, 401)
  assert_eq(viewer.get("/api/v1/system/jobs").status, 200)
  assert_eq(
    viewer.post_json(
      "/api/v1/system/jobs",
      @json.parse(
        "{\"jobCode\":\"blocked\",\"jobName\":\"Blocked\",\"handlerKey\":\"demo.heartbeat\",\"cronExpr\":\"*/5 * * * *\"}",
      ),
    ).status,
    403,
  )

  // 2. Seeded jobs exist in page list
  let seed_page_resp = admin.get("/api/v1/system/jobs?pageNum=1&pageSize=10")
  assert_eq(seed_page_resp.status, 200)
  let seed_page : @common.PageResult[@common.SysJobItem] = @json.from_json(
    @json.parse(seed_page_resp.body.read_all_text()),
  )
  assert_true(seed_page.total_count >= 3L)

  // 3. Cron next-5 preview (5-field, 6-field with seconds, UTC+8, and invalid cron)
  let preview5 = admin.post_json(
    "/api/v1/system/jobs/cron-preview",
    @json.parse(
      "{\"cronExpr\":\"*/15 * * * *\",\"tzOffsetMins\":480,\"count\":5}",
    ),
  )
  assert_eq(preview5.status, 200)
  let p5 : @common.CronPreviewResp = @json.from_json(
    @json.parse(preview5.body.read_all_text()),
  )
  assert_true(p5.valid)
  assert_eq(p5.next_runs_ms.length(), 5)
  for i in 1..<p5.next_runs_ms.length() {
    assert_eq(p5.next_runs_ms[i] - p5.next_runs_ms[i - 1], 900_000L)
  }

  let preview6 = admin.post_json(
    "/api/v1/system/jobs/cron-preview",
    @json.parse(
      "{\"cronExpr\":\"0/30 * * * * *\",\"tzOffsetMins\":480,\"count\":5}",
    ),
  )
  assert_eq(preview6.status, 200)
  let p6 : @common.CronPreviewResp = @json.from_json(
    @json.parse(preview6.body.read_all_text()),
  )
  assert_true(p6.valid)
  assert_eq(p6.next_runs_ms.length(), 5)
  assert_eq(p6.next_runs_ms[1] - p6.next_runs_ms[0], 30_000L)

  let bad_preview = admin.post_json(
    "/api/v1/system/jobs/cron-preview",
    @json.parse("{\"cronExpr\":\"invalid cron expr\"}"),
  )
  assert_eq(bad_preview.status, 200)
  let pb : @common.CronPreviewResp = @json.from_json(
    @json.parse(bad_preview.body.read_all_text()),
  )
  assert_false(pb.valid)
  assert_true(pb.error_message is Some(_))
  assert_eq(pb.next_runs_ms.length(), 0)

  // 4. Create job (invalid cron rejected with 400; valid 6-field cron created with 201)
  let bad_create = admin.post_json(
    "/api/v1/system/jobs",
    @json.parse(
      "{\"jobCode\":\"bad-cron\",\"jobName\":\"Bad\",\"handlerKey\":\"demo.heartbeat\",\"cronExpr\":\"99 99 * * *\"}",
    ),
  )
  assert_eq(bad_create.status, 400)

  let create_resp = admin.post_json(
    "/api/v1/system/jobs",
    @json.parse(
      "{\"jobCode\":\"sync-metrics\",\"jobName\":\"Sync Metrics\",\"handlerKey\":\"demo.heartbeat\",\"cronExpr\":\"0 */10 * * * *\",\"tzOffsetMins\":480,\"payloadJson\":\"{\\\"batch\\\":50}\"}",
    ),
  )
  assert_eq(create_resp.status, 201)
  let created : @common.SysJobItem = @json.from_json(
    @json.parse(create_resp.body.read_all_text()),
  )
  assert_eq(created.job_code, "sync-metrics")
  assert_eq(created.version, 1L)
  assert_eq(created.status, 1)

  // Duplicate job_code -> 409
  let dup_resp = admin.post_json(
    "/api/v1/system/jobs",
    @json.parse(
      "{\"jobCode\":\"sync-metrics\",\"jobName\":\"Dup\",\"handlerKey\":\"demo.heartbeat\",\"cronExpr\":\"*/5 * * * *\"}",
    ),
  )
  assert_eq(dup_resp.status, 409)

  // 5. Update job & toggle status with optimistic version check
  let stale_upd = admin.put_json(
    "/api/v1/system/jobs/\{created.id}",
    @json.parse(
      "{\"version\":\"99\",\"jobName\":\"Stale\",\"handlerKey\":\"demo.heartbeat\",\"cronExpr\":\"*/5 * * * *\"}",
    ),
  )
  assert_eq(stale_upd.status, 409)

  let upd_resp = admin.put_json(
    "/api/v1/system/jobs/\{created.id}",
    @json.parse(
      "{\"version\":\"1\",\"jobName\":\"Sync Metrics v2\",\"handlerKey\":\"demo.heartbeat\",\"cronExpr\":\"*/5 * * * *\"}",
    ),
  )
  assert_eq(upd_resp.status, 200)
  let updated : @common.SysJobItem = @json.from_json(
    @json.parse(upd_resp.body.read_all_text()),
  )
  assert_eq(updated.job_name, "Sync Metrics v2")
  assert_eq(updated.version, 2L)

  let pause_resp = admin.put_json(
    "/api/v1/system/jobs/\{created.id}/status",
    @json.parse("{\"version\":\"2\",\"status\":0}"),
  )
  assert_eq(pause_resp.status, 200)
  let paused : @common.SysJobItem = @json.from_json(
    @json.parse(pause_resp.body.read_all_text()),
  )
  assert_eq(paused.status, 0)
  assert_eq(paused.version, 3L)

  // 6. Manual trigger (empty body POST!) records MANUAL execution log & queryable via /logs & /logs/:id
  let trig_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/jobs/\{created.id}/trigger",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
      ]),
    ),
  )
  assert_eq(trig_resp.status, 200)
  let trig : @common.TriggerJobResp = @json.from_json(
    @json.parse(trig_resp.body.read_all_text()),
  )
  assert_true(trig.accepted)
  assert_eq(trig.job_code, "sync-metrics")

  let logs_resp = admin.get(
    "/api/v1/system/jobs/logs?jobId=\{created.id}&status=SUCCESS",
  )
  assert_eq(logs_resp.status, 200)
  let logs_page : @common.PageResult[@common.SysJobLogItem] = @json.from_json(
    @json.parse(logs_resp.body.read_all_text()),
  )
  assert_eq(logs_page.total_count, 1L)
  assert_eq(logs_page.records[0].trigger_type, "MANUAL")
  assert_eq(logs_page.records[0].job_code, "sync-metrics")

  let log_detail_resp = admin.get(
    "/api/v1/system/jobs/logs/\{logs_page.records[0].id}",
  )
  assert_eq(log_detail_resp.status, 200)
  let log_detail : @common.SysJobLogItem = @json.from_json(
    @json.parse(log_detail_resp.body.read_all_text()),
  )
  assert_eq(log_detail.id, logs_page.records[0].id)

  // 7. Forwarded trigger to remote job-server internal endpoint
  let forwarded_url : Ref[String] = { val: "", }
  let forwarded_auth : Ref[String] = { val: "", }
  let mock_job_srv = @runtime.MockHttpClient::MockHttpClient(req => {
    forwarded_url.val = req.url.to_string()
    forwarded_auth.val = req.headers.get("x-job-token").unwrap_or("")
    @http.Response::text("{\"accepted\":true}", status=202)
  })
  let fwd_ctx = @job_admin.JobAdminContext::JobAdminContext(
    db=handle.db,
    ids~,
    clock~,
    http_client=mock_job_srv,
    job_server_url="http://127.0.0.1:8081",
    internal_token="job-secret-token",
    require_auth=true,
  )
  let fwd_app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(
      @security.TokenSessionBundle::TokenSessionBundle(manager=sessions),
    )
  let fwd_api = @ciallo.App::App(clock~)
  @job_admin.mount_job_admin_routes(fwd_api, fwd_ctx)
  ignore(fwd_app.mount("/api/v1", fwd_api))

  let fwd_trig = fwd_app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/jobs/\{created.id}/trigger",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
      ]),
    ),
  )
  assert_eq(fwd_trig.status, 200)
  assert_eq(
    forwarded_url.val,
    "http://127.0.0.1:8081/api/v1/internal/jobs/sync-metrics/trigger",
  )
  assert_eq(forwarded_auth.val, "job-secret-token")

  // CA-06: Blank jobCode/jobName/handlerKey rejected with 400, and PUT preserves omitted payloadJson/remark
  let blank_job = admin.post_json(
    "/api/v1/system/jobs",
    Json::object(
      Map([
        ("jobCode", Json::string("   ")),
        ("jobName", Json::string("Blank")),
        ("handlerKey", Json::string("http.ping")),
        ("cronExpr", Json::string("*/5 * * * *")),
      ]),
    ),
  )
  assert_eq(blank_job.status, 400)
  let keep_job_resp = admin.post_json(
    "/api/v1/system/jobs",
    Json::object(
      Map([
        ("jobCode", Json::string("keep-fields")),
        ("jobName", Json::string("Keep Fields")),
        ("handlerKey", Json::string("http.ping")),
        ("cronExpr", Json::string("*/5 * * * *")),
        ("payloadJson", Json::string("{\"url\":\"https://example.com\"}")),
        ("remark", Json::string("keep-job-remark")),
      ]),
    ),
  )
  assert_eq(keep_job_resp.status, 201)
  let keep_job : @common.SysJobItem = @json.from_json(
    @json.parse(keep_job_resp.body.read_all_text()),
  )
  let keep_upd_resp = admin.put_json(
    "/api/v1/system/jobs/\{keep_job.id}",
    Json::object(
      Map([
        ("version", Json::string("1")),
        ("jobName", Json::string("Keep Fields Updated")),
        ("handlerKey", Json::string("http.ping")),
        ("cronExpr", Json::string("*/10 * * * *")),
      ]),
    ),
  )
  assert_eq(keep_upd_resp.status, 200)
  let keep_upd : @common.SysJobItem = @json.from_json(
    @json.parse(keep_upd_resp.body.read_all_text()),
  )
  assert_eq(keep_upd.payload_json, Some("{\"url\":\"https://example.com\"}"))
  assert_eq(keep_upd.remark, Some("keep-job-remark"))
  let blank_upd = admin.put_json(
    "/api/v1/system/jobs/\{keep_job.id}",
    Json::object(
      Map([
        ("version", Json::string("2")),
        ("jobName", Json::string("   ")),
        ("handlerKey", Json::string("http.ping")),
        ("cronExpr", Json::string("*/10 * * * *")),
      ]),
    ),
  )
  assert_eq(blank_upd.status, 400)

  // 8. Soft-delete with version check
  let del_resp = admin.delete("/api/v1/system/jobs/\{created.id}?version=3")
  assert_eq(del_resp.status, 204)
  assert_eq(admin.get("/api/v1/system/jobs/\{created.id}").status, 404)
}
