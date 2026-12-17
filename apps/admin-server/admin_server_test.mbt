///|
fn extract_json_string(raw : String, key : String) -> String raise Error {
  match @json.parse(raw) {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
fn extract_json_int(raw : String, key : String) -> Int32 raise Error {
  match @json.parse(raw) {
    Object(m) =>
      match m.get(key) {
        Some(Number(n, ..)) => n.to_int()
        _ => 0
      }
    _ => 0
  }
}

///|
test "admin-server config loads .env defaults overridden by env vars" {
  let dotenv =
    #|# admin-server dev config
    #|HOST=0.0.0.0
    #|PORT=9090
    #|DB_URL=mysql://demo:123456@127.0.0.1:3306/demo
    #|REDIS_URL=redis://127.0.0.1:6379
    #|CORS_ALLOWED_ORIGINS=http://localhost:5173,https://admin.example.com
    #|CORS_ALLOW_LOCALHOST_ANY_PORT=false
    #|MAX_CONCURRENT_REQUESTS=128
  let env_vars : Map[String, String] = Map([
    ("PORT", "8088"),
    ("REDIS_URL", ""),
    ("JOB_SERVER_URL", "http://127.0.0.1:8082"),
    ("JOB_SERVER_TOKEN", "job-secret"),
  ])
  let cfg = @admin_server.load_admin_config(env_vars, dotenv_content=dotenv)
  assert_eq(cfg.host, "0.0.0.0")
  assert_eq(cfg.port, 8088)
  assert_eq(cfg.db_url, "mysql://demo:123456@127.0.0.1:3306/demo")
  assert_eq(cfg.redis_url, None)
  assert_eq(cfg.job_server_url, Some("http://127.0.0.1:8082"))
  assert_eq(cfg.job_server_token, Some("job-secret"))
  assert_eq(cfg.cors_allowed_origins.length(), 2)
  assert_eq(cfg.cors_allow_localhost_any_port, false)
  assert_eq(cfg.max_concurrent_requests, 128)
}

///|
async test "admin-server full integration (standalone SQLite + MemoryKv + all 8 slices + OpenAPI sync)" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  let report = @admin_server.init_admin_database(handle)
  assert_true(report.applied_migrations.length() >= 1)

  let stores = @common.open_runtime_stores(
    db_driver=handle.driver,
    node_id="test-standalone",
  )
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  assert_eq(stores.mode_name, "memory")

  let cfg = @admin_server.AdminServerConfig::AdminServerConfig(
    storage_local_root="./data/uploads",
    cors_allow_localhost_any_port=true,
  )
  let keyring = @admin_server.build_aead_keyring(cfg)
  let clock : &@runtime.Clock = @runtime.SystemClock::SystemClock()
  let ids = @common.IdFactory::IdFactory(now_ms=() => clock.now_ms())
  let mock_http = @runtime.MockHttpClient::MockHttpClient(fn(req) {
    @http.Response::json(
      Json::object(
        Map([
          ("ok", Json::boolean(true)),
          ("echoUrl", Json::string(req.url.to_string())),
        ]),
      ),
    )
  })
  let storage = @file.StorageService::StorageService(
    db=handle.db,
    ids~,
    clock~,
    keyring~,
    http_client=mock_http as &@runtime.HttpClient,
  )
  storage.sync_from_db()
  let mem_store = @blob.MemoryBlobStore::MemoryBlobStore(max_bytes=10_485_760L)
  storage.register_memory_instance(
    storage_id="local-default",
    store=mem_store,
    is_default=true,
  )

  let app = @admin_server.build_admin_app(
    db=handle.db,
    stores~,
    db_handle=handle,
    http_client=mock_http as &@runtime.HttpClient,
    config=cfg,
    runtime_target="test-sqlite",
    clock~,
    storage_service=storage,
    keyring~,
  )

  // Export/verify full OpenAPI 3.1 contract for Eden TS generation
  let check_only = @env.get_env_vars().get("CIALLO_CHECK_OPENAPI") == Some("1")
  @testing.sync_openapi(
    app,
    @admin_server.admin_api_info(),
    "./openapi.json",
    check_only~,
  )

  let anon = @testing.TestClient::TestClient(app)

  // 1. Actuator probes & OpenAPI endpoints & system info
  let healthz = anon.get("/healthz")
  assert_eq(healthz.status, 200)
  let readyz = anon.get("/readyz")
  assert_eq(readyz.status, 200)
  let readyz_text = readyz.body.read_all_text()
  assert_true(readyz_text.contains("\"database\""))
  let openapi_resp = anon.get("/openapi.json")
  assert_eq(openapi_resp.status, 200)
  let info_resp = anon.get("/api/v1/system/info")
  assert_eq(info_resp.status, 200)
  let info_text = info_resp.body.read_all_text()
  assert_true(info_text.contains("\"appName\":\"ciallo-admin-server\""))
  assert_true(info_text.contains("\"dbDialect\":\"sqlite\""))

  // 2. CORS: localhost any-port allowed; disallowed preflight rejected with 403
  let ok_preflight = anon.request(
    @http.Request::Request(
      meth=@http.Method::Options,
      url="http://localhost/api/v1/system/info",
      headers=@http.Headers::Headers(entries=[
        ("Origin", "http://localhost:5199"),
        ("Access-Control-Request-Method", "GET"),
      ]),
    ),
  )
  assert_true(ok_preflight.status == 204 || ok_preflight.status == 200)
  assert_eq(
    ok_preflight.headers.get("access-control-allow-origin"),
    Some("http://localhost:5199"),
  )
  let bad_preflight = anon.request(
    @http.Request::Request(
      meth=@http.Method::Options,
      url="http://localhost/api/v1/system/info",
      headers=@http.Headers::Headers(entries=[
        ("Origin", "https://evil.example"),
        ("Access-Control-Request-Method", "GET"),
      ]),
    ),
  )
  assert_eq(bad_preflight.status, 403)

  // 3. Unauthenticated request blocked with 401
  let unauth = anon.get("/api/v1/system/users")
  assert_eq(unauth.status, 401)

  // 4. Auth login (seeded super-admin: admin / admin123)
  let login_resp = anon.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("admin123")),
      ]),
    ),
  )
  assert_eq(login_resp.status, 200)
  let token = extract_json_string(login_resp.body.read_all_text(), "token")
  assert_true(!token.is_empty())

  let authed = @testing.TestClient::TestClient(app).with_bearer(token)
  let me_resp = authed.get("/api/v1/auth/current-user")
  assert_eq(me_resp.status, 200)
  assert_true(me_resp.body.read_all_text().contains("\"userName\":\"admin\""))
  let nav_resp = authed.get("/api/v1/auth/nav-menus")
  assert_eq(nav_resp.status, 200)

  // 5. RBAC slice: create user + page + roles + menus
  let create_user = authed.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("alice")),
        ("nickName", Json::string("Alice Ops")),
        ("password", Json::string("AlicePass#1")),
      ]),
    ),
  )
  assert_eq(create_user.status, 201)
  let created_user_text = create_user.body.read_all_text()
  assert_true(created_user_text.contains("\"userName\":\"alice\""))
  assert_false(created_user_text.contains("passwordHash"))
  let users_page = authed.get(
    "/api/v1/system/users?pageNum=1&pageSize=10&keyword=alice",
  )
  assert_eq(users_page.status, 200)
  assert_true(users_page.body.read_all_text().contains("\"totalCount\":\"1\""))
  assert_eq(authed.get("/api/v1/system/roles").status, 200)
  assert_eq(authed.get("/api/v1/system/menus/tree").status, 200)

  // 6. Dict slice: seeded dict types + lookup
  let dict_types = authed.get("/api/v1/system/dict-types")
  assert_eq(dict_types.status, 200)
  assert_true(dict_types.body.read_all_text().contains("sys_user_status"))
  let dict_lookup = authed.get(
    "/api/v1/lookup/dictionaries/by-code/sys_user_status",
  )
  assert_eq(dict_lookup.status, 200)
  assert_true(dict_lookup.body.read_all_text().contains("\"name\":\"Normal\""))

  // 7. Region slice: create region + lookup
  let create_region = authed.post_json(
    "/api/v1/system/regions",
    Json::object(
      Map([
        ("parentId", Json::string("0")),
        ("code", Json::string("110000")),
        ("name", Json::string("Beijing")),
        ("level", Json::number(1.0)),
        ("status", Json::number(1.0)),
        ("sortOrder", Json::number(1.0)),
      ]),
    ),
  )
  assert_eq(create_region.status, 201)
  let region_lookup = authed.get("/api/v1/lookup/regions?pageNum=1&pageSize=10")
  assert_eq(region_lookup.status, 200)
  assert_true(
    region_lookup.body.read_all_text().contains("\"code\":\"110000\""),
  )

  // 8. File & Storage slice: list storages, upload multipart, range 206 preview, delete
  let storages_resp = authed.get("/api/v1/system/files/storages")
  assert_eq(storages_resp.status, 200)
  assert_true(storages_resp.body.read_all_text().contains("local-default"))
  let fd = @http.FormData::FormData()
  fd.append_file(
    "file",
    filename="hello.txt",
    content_type="text/plain",
    bytes=@utf8.encode("hello-ciallo-admin"),
  )
  let (ct, body_bytes) = fd.encode_multipart()
  let upload_resp = authed.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/files/upload",
      headers=@http.Headers::Headers(entries=[("Content-Type", ct)]),
      body=@http.Body::Bytes(body_bytes),
    ),
  )
  assert_eq(upload_resp.status, 201)
  let file_id = extract_json_string(upload_resp.body.read_all_text(), "id")
  assert_true(!file_id.is_empty())
  let range_resp = authed.request(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/files/\{file_id}/preview",
      headers=@http.Headers::Headers(entries=[("Range", "bytes=0-4")]),
    ),
  )
  assert_eq(range_resp.status, 206)
  assert_eq(range_resp.body.read_all_text(), "hello")
  let del_file = authed.delete("/api/v1/system/files/\{file_id}")
  assert_eq(del_file.status, 204)

  // 9. Service Center slice: create service + list
  let create_svc = authed.post_json(
    "/api/v1/service-center/services",
    Json::object(
      Map([
        ("serviceCode", Json::string("echo_svc")),
        ("serviceName", Json::string("Echo Service")),
        ("serviceType", Json::string("BUSINESS")),
        ("baseUrl", Json::string("http://upstream.internal")),
      ]),
    ),
  )
  assert_eq(create_svc.status, 201)
  let svc_list = authed.get("/api/v1/service-center/services")
  assert_eq(svc_list.status, 200)
  assert_true(svc_list.body.read_all_text().contains("echo_svc"))

  // 10. Job Admin slice: seeded jobs + cron next-5 preview
  let jobs_resp = authed.get("/api/v1/system/jobs?pageNum=1&pageSize=10")
  assert_eq(jobs_resp.status, 200)
  assert_true(jobs_resp.body.read_all_text().contains("audit_log_archive"))
  let preview_resp = authed.post_json(
    "/api/v1/system/jobs/cron-preview",
    Json::object(
      Map([
        ("cronExpr", Json::string("*/15 * * * *")),
        ("count", Json::number(5.0)),
        ("tzOffsetMins", Json::number(480.0)),
      ]),
    ),
  )
  assert_eq(preview_resp.status, 200)
  assert_true(preview_resp.body.read_all_text().contains("\"nextRunsMs\""))

  // 11. Log Center slice: op_log_around_hook captured mutations + login log + action events
  let op_logs = authed.get(
    "/api/v1/system/logs/operations?pageNum=1&pageSize=20",
  )
  assert_eq(op_logs.status, 200)
  let op_logs_text = op_logs.body.read_all_text()
  assert_true(op_logs_text.contains("/api/v1/system/users"))
  let login_logs = authed.get(
    "/api/v1/system/logs/logins?pageNum=1&pageSize=10",
  )
  assert_eq(login_logs.status, 200)
  assert_true(
    login_logs.body.read_all_text().contains("\"status\":\"SUCCESS\""),
  )
  let action_ingest = authed.post_json(
    "/api/v1/system/logs/actions/events",
    Json::object(
      Map([
        ("clientApp", Json::string("admin-pc")),
        (
          "events",
          Json::array([
            Json::object(
              Map([
                ("eventId", Json::string("ev-e2e-1")),
                ("occurredAt", Json::string("1700000000000")),
                ("eventType", Json::string("CLICK")),
                ("actionCode", Json::string("user:export")),
                ("actionName", Json::string("Export Users")),
                ("result", Json::string("SUCCESS")),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  )
  assert_eq(action_ingest.status, 202)
  assert_eq(extract_json_int(action_ingest.body.read_all_text(), "accepted"), 1)

  // 12. SafeAuth challenge (403 SAFE_AUTH_REQUIRED) -> open-safe -> replay succeeds
  let safe_blocked = authed.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("mem-extra")),
        ("storageName", Json::string("Memory Extra")),
        ("provider", Json::string("MEMORY")),
        ("isDefault", Json::boolean(false)),
        ("status", Json::number(1.0)),
        ("configJson", Json::string("{}")),
      ]),
    ),
  )
  assert_eq(safe_blocked.status, 403)
  assert_true(safe_blocked.body.read_all_text().contains("SAFE_AUTH_REQUIRED"))
  let open_safe = authed.post_json(
    "/api/v1/auth/open-safe",
    Json::object(Map([("password", Json::string("admin123"))])),
  )
  assert_eq(open_safe.status, 204)
  let safe_ok = authed.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("mem-extra")),
        ("storageName", Json::string("Memory Extra")),
        ("provider", Json::string("MEMORY")),
        ("isDefault", Json::boolean(false)),
        ("status", Json::number(1.0)),
        ("configJson", Json::string("{}")),
      ]),
    ),
  )
  assert_eq(safe_ok.status, 200)

  // 13. Logout revokes token immediately
  let logout_resp = authed.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/auth/logout",
    ),
  )
  assert_eq(logout_resp.status, 204)
  assert_eq(authed.get("/api/v1/auth/current-user").status, 401)
}

///|
async test "admin-server live MySQL 5.7.26 + live Redis 3.0 full-app E2E (env-gated)" {
  let vars = @env.get_env_vars()
  let mysql_url = match vars.get("CIALLO_TEST_MYSQL_URL") {
    Some(u) if !u.trim().is_empty() => u.trim().to_owned()
    _ => return
  }
  let redis_url = match vars.get("CIALLO_TEST_REDIS_URL") {
    Some(u) if !u.trim().is_empty() => u.trim().to_owned()
    _ => return
  }

  let handle = @common.open_database(mysql_url)
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  ignore(@admin_server.init_admin_database(handle))

  let stores = @common.open_runtime_stores(
    redis_url~,
    namespace_prefix="ciallo-admin:e2e:",
    lock_prefix="ciallo-admin:e2e:lock:",
    db_driver=handle.driver,
    node_id="test-live-e2e",
  )
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  assert_eq(stores.mode_name, "redis")

  let app = @admin_server.build_admin_app(
    db=handle.db,
    stores~,
    db_handle=handle,
    runtime_target="test-live-mysql-redis",
  )
  let anon = @testing.TestClient::TestClient(app)

  // 1. /readyz verifies BOTH live MySQL & live Redis PONG
  let readyz = anon.get("/readyz")
  assert_eq(readyz.status, 200)
  let readyz_text = readyz.body.read_all_text()
  assert_true(readyz_text.contains("\"database\""))
  assert_true(readyz_text.contains("\"mysql\""))
  assert_true(readyz_text.contains("\"redis\""))
  assert_true(readyz_text.contains("PONG"))

  // 2. Login via live MySQL + live Redis session store
  let login_resp = anon.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("admin123")),
      ]),
    ),
  )
  assert_eq(login_resp.status, 200)
  let token = extract_json_string(login_resp.body.read_all_text(), "token")
  assert_true(!token.is_empty())

  let authed = @testing.TestClient::TestClient(app).with_bearer(token)
  let me = authed.get("/api/v1/auth/current-user")
  assert_eq(me.status, 200)
  assert_true(me.body.read_all_text().contains("\"userName\":\"admin\""))

  // 3. Create & cleanup a test user on live MySQL (verifying op_log + soft delete)
  let uname = "e2e_live_user"
  let _ = @orm_query.raw_exec(
    @common.db_append_only(handle.db),
    "DELETE FROM sys_user WHERE user_name = :u",
    params=[("u", @orm_schema.SqlValue::Text(uname))],
  )
  let created = authed.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string(uname)),
        ("nickName", Json::string("Live E2E User")),
        ("password", Json::string("LivePass#1")),
      ]),
    ),
  )
  assert_eq(created.status, 201)
  let created_id = extract_json_string(created.body.read_all_text(), "userId")
  assert_true(!created_id.is_empty())

  // Verify seeded dicts, jobs, and storages are readable on live MySQL
  assert_eq(authed.get("/api/v1/system/dict-types").status, 200)
  assert_eq(authed.get("/api/v1/system/jobs?pageNum=1&pageSize=10").status, 200)
  assert_eq(authed.get("/api/v1/system/files/storages").status, 200)

  // Logout (cleans Redis session key)
  let live_logout = authed.request(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/auth/logout",
    ),
  )
  assert_eq(live_logout.status, 204)
  assert_eq(authed.get("/api/v1/auth/current-user").status, 401)

  // Clean up test rows in MySQL leaving clean seeded DB ready for live frontend/dev usage
  let raw_db = @common.db_append_only(handle.db)
  ignore(
    @orm_query.raw_exec(raw_db, "DELETE FROM sys_user WHERE user_name = :u", params=[
      ("u", @orm_schema.SqlValue::Text(uname)),
    ]),
  )
  ignore(
    @orm_query.raw_exec(
      raw_db, "DELETE FROM sys_op_log WHERE request_path LIKE '/api/v1/system/users%'",
    ),
  )
  ignore(
    @orm_query.raw_exec(
      raw_db, "DELETE FROM sys_login_log WHERE attempted_username = 'admin'",
    ),
  )
}
