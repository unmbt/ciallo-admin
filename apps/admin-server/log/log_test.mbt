///|
test "sanitize_json_text redacts secrets and masks PII with Unicode-safe @security.mask_*" {
  let raw = "{\"userName\":\"alice\",\"password\":\"SuperSecret123!\",\"api_token\":\"tok-999\",\"phone\":\"13800138000\",\"email\":\"alice@ciallo.dev\",\"realName\":\"张三丰\",\"nested\":{\"accessKey\":\"AKIA123\",\"idCard\":\"110101199001011234\"}}"
  let masked = @log_center.sanitize_json_text(raw)
  assert_false(masked.contains("SuperSecret123!"))
  assert_false(masked.contains("tok-999"))
  assert_false(masked.contains("AKIA123"))
  assert_false(masked.contains("13800138000"))
  assert_false(masked.contains("110101199001011234"))
  assert_true(masked.contains("\"password\":\"***\""))
  assert_true(masked.contains("\"api_token\":\"***\""))
  assert_true(masked.contains("\"accessKey\":\"***\""))
  assert_true(masked.contains("138****8000"))
  assert_true(masked.contains("@ciallo.dev"))
  assert_true(masked.contains("\"userName\":\"alice\""))
  // Non-JSON payload containing password is redacted
  assert_eq(
    @log_center.sanitize_json_text("user=a&password=secret"),
    "[redacted non-json payload]",
  )
}

///|
async test "Log Center SQLite E2E: op_log_around_hook, login logs, action batch+beacon dedup, and RBAC permissions" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  ignore(@common.migrate_and_seed(handle, now_ms=1_750_000_000_000L))

  let clock : &@ciallo.Clock = @ciallo.FixedClock::FixedClock(
    start_micros=1_750_000_100_000_000L,
    step_micros=5_000L,
  )
  let id_factory = @common.IdFactory::IdFactory(worker_id=3, now_ms=() => {
    clock.now_ms()
  })

  // Wire real TokenSessionBundle with in-memory KV
  let kv = @ciallo.MemoryKv::MemoryKv(clock~)
  let sess_mgr = @security.TokenSessionManager::TokenSessionManager(
    kv=kv as &@ciallo.KvStore,
    clock~,
  )
  let (admin_tok, _) = sess_mgr.issue(
    subject="1",
    roles=["ROLE_SUPER_ADMIN"],
    permissions=[
      "system:operateLog:query", "system:loginLog:query", "system:behaviorLog:query",
    ],
    metadata=Map([
      ("userName", Json::string("admin")),
      ("nickName", Json::string("Super Admin")),
    ]),
  )
  let (basic_tok, _) = sess_mgr.issue(
    subject="2",
    roles=["ROLE_VIEWER"],
    permissions=["dashboard:view"],
    metadata=Map([
      ("userName", Json::string("viewer")),
      ("nickName", Json::string("Viewer")),
    ]),
  )

  let api = @ciallo.App::App(clock~)
  @log_center.mount_log_routes(
    api,
    @log_center.LogContext::LogContext(
      db=handle.db,
      id_factory~,
      clock~,
      require_auth=true,
    ),
  )
  // Sample mutating routes to verify op_log_around_hook capture & error capture
  ignore(
    api.post("/system/users", ctx => {
      ignore(ctx.text())
      @http.Response::json(
        Json::object(Map([("ok", Json::boolean(true))])),
        status=201,
      )
    }),
  )
  ignore(
    api.post("/system/users/fail", _ctx => {
      raise @common.err_bad_request("invalid user payload")
    }),
  )

  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(
      @security.TokenSessionBundle::TokenSessionBundle(manager=sess_mgr),
    )
    .on_around(
      scope=@ciallo.Scope::Global,
      @log_center.op_log_around_hook(db=handle.db, id_factory~, clock~),
    )
    .mount("/api/v1", api)

  let client = @testing.TestClient::TestClient(app)

  let admin_hdrs = @http.Headers::Headers()
  admin_hdrs.set("authorization", "Bearer \{admin_tok}")
  admin_hdrs.set("x-forwarded-for", "203.0.113.10, 10.0.0.1")
  admin_hdrs.set("user-agent", "CialloTest/1.0")
  admin_hdrs.set("x-page-path", "/system/user")
  admin_hdrs.set("x-action-code", "user:create")

  let viewer_hdrs = @http.Headers::Headers()
  viewer_hdrs.set("authorization", "Bearer \{basic_tok}")

  // 1. Trigger mutating route -> op_log_around_hook records masked params & actor
  let post_hdrs = @http.Headers::Headers()
  post_hdrs.set("authorization", "Bearer \{admin_tok}")
  post_hdrs.set("content-type", "application/json")
  post_hdrs.set("x-forwarded-for", "203.0.113.10")
  post_hdrs.set("x-page-path", "/system/user")
  let create_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/system/users?token=url-secret",
      headers=post_hdrs,
      body=@http.Body::Text(
        "{\"userName\":\"bob\",\"password\":\"MyPass99!\",\"phone\":\"13912345678\"}",
      ),
    ),
  )
  assert_eq(create_resp.status, 201)

  // Trigger failing mutating route -> op_log_around_hook records FAILURE with error_code
  let fail_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/system/users/fail",
      headers=post_hdrs,
      body=@http.Body::Text("{\"bad\":true}"),
    ),
  )
  assert_eq(fail_resp.status, 400)

  // 2. Permission checks on operation logs: 401 unauth, 403 viewer, 200 admin
  assert_eq(client.get("/api/v1/system/logs/operations").status, 401)
  assert_eq(
    client.request(
      @http.Request::Request(
        meth=@http.Method::Get,
        url="/api/v1/system/logs/operations",
        headers=viewer_hdrs,
      ),
    ).status,
    403,
  )

  let op_page_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/operations?moduleName=users&status=SUCCESS",
      headers=admin_hdrs,
    ),
  )
  assert_eq(op_page_resp.status, 200)
  let op_page_json = @json.parse(op_page_resp.body.read_all_text())
  let op_page : @common.PageResult[@log_center.OpLogSummary] = @json.from_json(
    op_page_json,
  )
  assert_eq(op_page.total_count, 1L)
  assert_eq(op_page.records.length(), 1)
  assert_eq(op_page.records[0].operator_name, Some("admin"))
  assert_eq(op_page.records[0].module_name, "users")
  // Spoofed X-Forwarded-For without trusted proxy adapter must be ignored (CA-02)
  assert_eq(op_page.records[0].client_ip, None)

  // Fetch op log detail and verify raw password/phone/url-secret are masked
  let op_id = op_page.records[0].id
  let op_detail_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/operations/\{op_id}",
      headers=admin_hdrs,
    ),
  )
  assert_eq(op_detail_resp.status, 200)
  let detail_txt = op_detail_resp.body.read_all_text()
  assert_false(detail_txt.contains("MyPass99!"))
  assert_false(detail_txt.contains("url-secret"))
  assert_false(detail_txt.contains("13912345678"))
  assert_true(detail_txt.contains("139****5678"))
  assert_true(detail_txt.contains("/system/user"))

  // Verify failed op log was recorded too
  let op_fail_page_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/operations?status=FAILURE",
      headers=admin_hdrs,
    ),
  )
  assert_eq(op_fail_page_resp.status, 200)
  let op_fail_page : @common.PageResult[@log_center.OpLogSummary] = @json.from_json(
    @json.parse(op_fail_page_resp.body.read_all_text()),
  )
  assert_eq(op_fail_page.total_count, 1L)
  assert_eq(op_fail_page.records[0].error_code, Some("BAD_REQUEST"))

  // 3. Login logs recording, filtering, detail, and 404
  let login_id1 = @log_center.record_login_log(
    handle.db,
    id_factory,
    clock,
    @log_center.LoginLogInput::LoginLogInput(
      operator_id=1L,
      operator_name="admin",
      operator_nickname="Super Admin",
      attempted_username="admin",
      status="SUCCESS",
      duration_ms=12L,
      client_ip="198.51.100.5",
      trace_id="trace-login-1",
    ),
  )
  ignore(
    @log_center.record_login_log(
      handle.db,
      id_factory,
      clock,
      @log_center.LoginLogInput::LoginLogInput(
        attempted_username="intruder",
        status="FAILURE",
        failure_reason="BAD_PASSWORD",
        error_code="INVALID_CREDENTIALS",
        duration_ms=8L,
        client_ip="198.51.100.99",
        trace_id="trace-login-2",
      ),
    ),
  )
  assert_eq(
    client.request(
      @http.Request::Request(
        meth=@http.Method::Get,
        url="/api/v1/system/logs/logins",
        headers=viewer_hdrs,
      ),
    ).status,
    403,
  )
  let login_page_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/logins?attemptedUsername=intru&status=FAILURE",
      headers=admin_hdrs,
    ),
  )
  assert_eq(login_page_resp.status, 200)
  let login_page : @common.PageResult[@log_center.LoginLogItem] = @json.from_json(
    @json.parse(login_page_resp.body.read_all_text()),
  )
  assert_eq(login_page.total_count, 1L)
  assert_eq(login_page.records[0].failure_reason, Some("BAD_PASSWORD"))

  let login_get = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/logins/\{login_id1}",
      headers=admin_hdrs,
    ),
  )
  assert_eq(login_get.status, 200)
  assert_true(
    login_get.body.read_all_text().contains("\"traceId\":\"trace-login-1\""),
  )

  assert_eq(
    client.request(
      @http.Request::Request(
        meth=@http.Method::Get,
        url="/api/v1/system/logs/logins/999999999",
        headers=admin_hdrs,
      ),
    ).status,
    404,
  )

  // 4. Action/behavior logs batch ingest + validation + deduplication + beacon (text/plain)
  let viewer_json_hdrs = @http.Headers::Headers()
  viewer_json_hdrs.set("authorization", "Bearer \{basic_tok}")
  viewer_json_hdrs.set("content-type", "application/json")

  // Empty batch -> 422
  let empty_batch = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/system/logs/actions/events",
      headers=viewer_json_hdrs,
      body=@http.Body::Text("{\"events\":[]}"),
    ),
  )
  assert_eq(empty_batch.status, 422)

  // Valid 2-event batch from viewer (authenticated without behaviorLog:query perm -> 202!)
  let batch_body = "{\"clientApp\":\"admin-pc\",\"events\":[{\"eventId\":\"ev-001\",\"occurredAt\":\"1750000100000\",\"eventType\":\"CLICK\",\"actionCode\":\"user:export\",\"actionName\":\"Export Users\",\"pagePath\":\"/system/user\",\"result\":\"SUCCESS\",\"detailJson\":\"{\\\"phone\\\":\\\"13800138000\\\",\\\"password\\\":\\\"hide\\\"}\"},{\"eventId\":\"ev-002\",\"occurredAt\":\"1750000100500\",\"eventType\":\"NAV\",\"actionCode\":\"menu:open\",\"actionName\":\"Open Menu\",\"result\":\"SUCCESS\"}]}"
  let ing1 = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/system/logs/actions/events",
      headers=viewer_json_hdrs,
      body=@http.Body::Text(batch_body),
    ),
  )
  assert_eq(ing1.status, 202)
  let ack1 : @log_center.ActionEventAckResp = @json.from_json(
    @json.parse(ing1.body.read_all_text()),
  )
  assert_eq(ack1, { accepted: 2, deduplicated: 0, })

  // Duplicate submission via text/plain beacon endpoint deduplicates cleanly!
  let beacon_hdrs = @http.Headers::Headers()
  beacon_hdrs.set("authorization", "Bearer \{basic_tok}")
  beacon_hdrs.set("content-type", "text/plain;charset=UTF-8")
  let ing2 = client.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="/api/v1/system/logs/actions/beacon",
      headers=beacon_hdrs,
      body=@http.Body::Text(batch_body),
    ),
  )
  assert_eq(ing2.status, 202)
  let ack2 : @log_center.ActionEventAckResp = @json.from_json(
    @json.parse(ing2.body.read_all_text()),
  )
  assert_eq(ack2, { accepted: 0, deduplicated: 2, })

  // Query action logs: viewer forbidden (403), admin allowed (200) & detailJson is masked
  assert_eq(
    client.request(
      @http.Request::Request(
        meth=@http.Method::Get,
        url="/api/v1/system/logs/actions",
        headers=viewer_hdrs,
      ),
    ).status,
    403,
  )
  let act_page_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/actions?eventType=CLICK&actionCode=export",
      headers=admin_hdrs,
    ),
  )
  assert_eq(act_page_resp.status, 200)
  let act_page : @common.PageResult[@log_center.ActionLogSummary] = @json.from_json(
    @json.parse(act_page_resp.body.read_all_text()),
  )
  assert_eq(act_page.total_count, 1L)
  assert_eq(act_page.records[0].event_id, "ev-001")
  assert_eq(act_page.records[0].operator_id, 2L)

  let act_detail_resp = client.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="/api/v1/system/logs/actions/\{act_page.records[0].id}",
      headers=admin_hdrs,
    ),
  )
  assert_eq(act_detail_resp.status, 200)
  let act_detail_txt = act_detail_resp.body.read_all_text()
  assert_false(act_detail_txt.contains("13800138000"))
  assert_false(act_detail_txt.contains("\"hide\""))
  assert_true(act_detail_txt.contains("138****8000"))
}

///|
test "CA-04: sanitize_json_text truncates on Unicode scalar values without splitting emoji" {
  let truncated = @log_center.sanitize_json_text("a🚀b🎉c", max_len=2)
  assert_eq(truncated, "a🚀...[truncated]")
  assert_eq(@log_center.sanitize_json_text("a🚀", max_len=2), "a🚀")
}
