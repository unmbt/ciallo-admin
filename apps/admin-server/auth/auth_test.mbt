///|
fn extract_token_from_login_body(body : String) -> String raise {
  match @json.parse(body) {
    Object(m) =>
      match m.get("token") {
        Some(String(t)) => t
        _ => fail("missing token in login response")
      }
    _ => fail("login response is not an object")
  }
}

///|
async test "auth login, current-user, nav-menus, open-safe one-time replay, logout, and login logs" {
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
  let stores = @common.open_runtime_stores(clock~)
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  let sessions = @security.TokenSessionManager::TokenSessionManager(
    kv=stores.kv,
    clock~,
  )
  let ids = @common.IdFactory::IdFactory(worker_id=1, now_ms=() => {
    @runtime.Clock::now_ms(clock)
  })
  let auth_ctx = @auth.AuthContext::AuthContext(
    db=handle.db,
    sessions~,
    ids~,
    clock~,
  )

  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(@auth.build_token_session_bundle(db=handle.db, sessions~))
  let api = @ciallo.App::App(clock~)
  @auth.mount_auth_routes(api, auth_ctx)
  // Add a SafeAuth-guarded probe endpoint to verify 403 SAFE_AUTH_REQUIRED -> openSafe -> 200 -> 403 replay
  ignore(
    api.post(
      "/auth/test-safe-action",
      _ctx => @http.Response::text("ok"),
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="test_safe_action",
        before_handle=[
          @security.require_authenticated(),
          @security.require_safe_once(scope=@auth.default_safe_scope),
        ],
      ),
    ),
  )
  let mounted = app.mount("/api/v1", api)
  let client = @testing.TestClient::TestClient(mounted)

  // 1. Unauthenticated current-user -> 401
  let unauth = client.get("/api/v1/auth/current-user")
  assert_eq(unauth.status, 401)

  // 2. Wrong password -> 401
  let bad_login = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("wrong-pass")),
      ]),
    ),
  )
  assert_eq(bad_login.status, 401)

  // 3. Valid login -> 200 + opaque Bearer token
  let ok_login = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("admin123")),
      ]),
    ),
  )
  assert_eq(ok_login.status, 200)
  let login_body = ok_login.body.read_all_text()
  assert_true(login_body.contains("\"tokenType\":\"Bearer\""))
  assert_true(login_body.contains("\"userName\":\"admin\""))
  let token = extract_token_from_login_body(login_body)
  let authed = client.with_bearer(token)

  // 4. Current user & nav menus
  let me_resp = authed.get("/api/v1/auth/current-user")
  assert_eq(me_resp.status, 200)
  let me_body = me_resp.body.read_all_text()
  assert_true(me_body.contains("\"isSuperAdmin\":true"))
  assert_true(me_body.contains("\"ROLE_SUPER_ADMIN\""))
  assert_true(me_body.contains("\"/system/user\""))

  let nav_resp = authed.get("/api/v1/auth/nav-menus")
  assert_eq(nav_resp.status, 200)
  let nav_body = nav_resp.body.read_all_text()
  assert_true(nav_body.contains("\"/home\""))
  assert_true(nav_body.contains("\"/system/role\""))

  // 5. SafeAuth flow: 403 SAFE_AUTH_REQUIRED -> open-safe -> 200 -> second attempt 403 (one-time)
  let blocked = authed.post_json(
    "/api/v1/auth/test-safe-action",
    Json::object(Map([])),
  )
  assert_eq(blocked.status, 403)
  let blocked_body = blocked.body.read_all_text()
  assert_true(blocked_body.contains("SAFE_AUTH_REQUIRED"))

  let bad_safe = authed.post_json(
    "/api/v1/auth/open-safe",
    Json::object(Map([("password", Json::string("nope"))])),
  )
  assert_eq(bad_safe.status, 400)

  let open_safe = authed.post_json(
    "/api/v1/auth/open-safe",
    Json::object(Map([("password", Json::string("admin123"))])),
  )
  assert_eq(open_safe.status, 204)

  let allowed = authed.post_json(
    "/api/v1/auth/test-safe-action",
    Json::object(Map([])),
  )
  assert_eq(allowed.status, 200)

  let reused = authed.post_json(
    "/api/v1/auth/test-safe-action",
    Json::object(Map([])),
  )
  assert_eq(reused.status, 403)

  // 6. Logout revokes session -> subsequent request returns 401
  let logout_resp = authed.post_json(
    "/api/v1/auth/logout",
    Json::object(Map([])),
  )
  assert_eq(logout_resp.status, 204)
  let after_logout = authed.get("/api/v1/auth/current-user")
  assert_eq(after_logout.status, 401)

  // 7. Verify login audit logs recorded
  let logs = handle.driver.query_rows(
    "SELECT login_method, status FROM sys_login_log ORDER BY id ASC",
    [],
  )
  assert_true(logs.length() >= 4)
}

///|
test "NavMenuItem self-referential camelCase round-trip" {
  let child : @auth.NavMenuItem = {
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
  let root : @auth.NavMenuItem = {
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
  let back : @auth.NavMenuItem = @json.from_json(j)
  assert_eq(back, root)
}

///|
async test "CA-12: login updates last_login_at via without_audit() without overwriting updated_at" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  let seed_ts = 1_750_000_000_000L
  ignore(
    @common.migrate_and_seed(
      handle,
      admin_init_password="admin123",
      now_ms=seed_ts,
    ),
  )
  // Run migrate_and_seed a second time: seeds already applied -> 0 seeds executed (lazy Argon2id)
  let rep2 = @common.migrate_and_seed(
    handle,
    admin_init_password="admin123",
    now_ms=seed_ts + 1000L,
  )
  assert_eq(rep2.applied_seeds.length(), 0)

  let login_ts = seed_ts + 60_000L
  let clock = @runtime.FixedClock::FixedClock(start_micros=login_ts * 1000L)
  let stores = @common.open_runtime_stores(clock~)
  defer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  let sessions = @security.TokenSessionManager::TokenSessionManager(
    kv=stores.kv,
    clock~,
  )
  let ids = @common.IdFactory::IdFactory(worker_id=1, now_ms=() => {
    @runtime.Clock::now_ms(clock)
  })
  let auth_ctx = @auth.AuthContext::AuthContext(
    db=handle.db,
    sessions~,
    ids~,
    clock~,
  )
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(@auth.build_token_session_bundle(db=handle.db, sessions~))
  let api = @ciallo.App::App(clock~)
  @auth.mount_auth_routes(api, auth_ctx)
  let mounted = app.mount("/api/v1", api)

  let before_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT updated_at FROM sys_user WHERE user_name = 'admin' LIMIT 1",
  )
  let updated_before : Int64 = before_rows[0].decode_by_name("updated_at")

  let resp = @testing.TestClient::TestClient(mounted).post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("admin123")),
      ]),
    ),
  )
  assert_eq(resp.status, 200)

  let after_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT last_login_at, updated_at FROM sys_user WHERE user_name = 'admin' LIMIT 1",
  )
  let last_login_at : Int64? = after_rows[0].decode_by_name("last_login_at")
  let updated_after : Int64 = after_rows[0].decode_by_name("updated_at")
  assert_eq(last_login_at, Some(login_ts))
  assert_eq(updated_after, updated_before)
}

///|
async test "login does not enumerate disabled accounts and enforces rate limit" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  ignore(@common.migrate_and_seed(handle, now_ms=10_000L))
  let clock = @runtime.FixedClock::FixedClock(start_micros=20_000_000L)
  let kv = @runtime.MemoryKv::MemoryKv(clock~)
  let sessions = @security.TokenSessionManager::TokenSessionManager(kv~, clock~)
  let ids = @common.IdFactory::IdFactory(worker_id=1, now_ms=() => {
    @runtime.Clock::now_ms(clock)
  })
  // Disable admin account
  ignore(
    @orm_query.raw_exec(
      handle.db,
      "UPDATE sys_user SET status = 0 WHERE user_name = 'admin'",
    ),
  )
  let auth_ctx = @auth.AuthContext::AuthContext(
    db=handle.db,
    sessions~,
    ids~,
    kv~,
    clock~,
    login_ip_limit=100,
    login_user_limit=3,
  )
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(@auth.build_token_session_bundle(db=handle.db, sessions~))
  let api = @ciallo.App::App(clock~)
  @auth.mount_auth_routes(api, auth_ctx)
  let client = @testing.TestClient::TestClient(app.mount("/api/v1", api))

  // 1. Disabled account with WRONG password returns 401 (no account enumeration)
  let bad_pw = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("wrong-pass")),
      ]),
    ),
  )
  assert_eq(bad_pw.status, 401)

  // 2. Disabled account with CORRECT password returns 403 ACCOUNT_DISABLED
  let ok_pw = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("admin123")),
      ]),
    ),
  )
  assert_eq(ok_pw.status, 403)

  // 3. Exceeding login_user_limit=3 triggers 429 TOO_MANY_REQUESTS
  let third = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("wrong-pass")),
      ]),
    ),
  )
  assert_eq(third.status, 401)
  let fourth = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("wrong-pass")),
      ]),
    ),
  )
  assert_eq(fourth.status, 429)
}
