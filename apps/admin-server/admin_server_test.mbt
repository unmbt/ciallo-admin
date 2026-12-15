///|
async test "admin-server CRUD, camelCase wire contract, sensitive redaction, soft delete, and OpenAPI sync" {
  let handle = @common.open_database(":memory:")
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  @admin_server.init_admin_schema(handle.db)
  let app = @admin_server.build_admin_app(
    db=handle.db,
    runtime_target="test-sqlite",
  )

  // Export/verify OpenAPI contract for Eden TS generation
  let check_only = @env.get_env_vars().get("CIALLO_CHECK_OPENAPI") == Some("1")
  @testing.sync_openapi(
    app,
    @admin_server.admin_api_info(),
    "./openapi.json",
    check_only~,
  )

  let client = @testing.TestClient::TestClient(app)

  // 1. System info
  let info_resp = client.get("/api/v1/system/info")
  assert_eq(info_resp.status, 200)
  let info_text = info_resp.body.read_all_text()
  assert_true(info_text.contains("\"appName\":\"ciallo-admin-server\""))
  assert_true(info_text.contains("\"dbDialect\":\"sqlite\""))

  // 2. Create user with camelCase body
  let create_resp = client.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("bob")),
        ("nickName", Json::string("Bob Dev")),
        ("deptId", Json::string("2")),
        ("password", Json::string("secret123")),
      ]),
    ),
  )
  assert_eq(create_resp.status, 201)
  let created_text = create_resp.body.read_all_text()
  assert_true(created_text.contains("\"userName\":\"bob\""))
  assert_false(created_text.contains("passwordHash"))
  let created_json = @json.parse(created_text)
  let created_id = match created_json {
    Object(m) =>
      match m.get("userId") {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
  assert_true(!created_id.is_empty())

  // 3. Paginated list with camelCase query params
  let list_resp = client.get(
    "/api/v1/system/users?pageNum=1&pageSize=10&keyword=bob",
  )
  assert_eq(list_resp.status, 200)
  let list_text = list_resp.body.read_all_text()
  assert_true(list_text.contains("\"pageNum\":1"))
  assert_true(list_text.contains("\"totalCount\":\"1\""))
  assert_true(list_text.contains("\"userName\":\"bob\""))
  assert_false(list_text.contains("passwordHash"))

  // 4. Soft delete user (deleted = id), and repeat delete returns 404 (not 204)
  let del_resp = client.delete("/api/v1/system/users/\{created_id}")
  assert_eq(del_resp.status, 204)
  let del_again = client.delete("/api/v1/system/users/\{created_id}")
  assert_eq(del_again.status, 404)

  // Verify Argon2id password hash & soft-delete audit trail stored in DB (never plaintext)
  let raw_rows = handle.driver.query_rows(
    "SELECT password_hash, updated_by, deleted FROM sys_user WHERE user_name = ?",
    [@orm_schema.SqlValue::Text("bob")],
  )
  assert_eq(raw_rows.length(), 1)
  let stored_hash : String = raw_rows[0].decode_by_name("password_hash")
  assert_true(stored_hash.has_prefix("$argon2id$"))
  assert_false(stored_hash.contains("secret123"))
  let updated_by : String = raw_rows[0].decode_by_name("updated_by")
  assert_eq(updated_by, "dev-admin")

  // Deleted user no longer appears in filtered query
  let after_del = client.get(
    "/api/v1/system/users?pageNum=1&pageSize=10&keyword=bob",
  )
  assert_eq(after_del.status, 200)
  assert_true(after_del.body.read_all_text().contains("\"totalCount\":\"0\""))

  // 5. Dictionary list (and verify idempotent re-seeding produces no duplicates)
  @admin_server.init_admin_schema(handle.db)
  let dict_resp = client.get("/api/v1/system/dicts")
  assert_eq(dict_resp.status, 200)
  let dict_text = dict_resp.body.read_all_text()
  assert_true(dict_text.contains("\"dictCode\":\"sys_user_status\""))
  assert_eq(
    match @json.parse(dict_text) {
      Array(items) => items.length()
      _ => 0
    },
    2,
  )

  // 6. JWT auth guard enforces 401 when auth_secret is configured
  let secret = @utf8.encode("super-secret-jwt-key-32-bytes-ok")
  let guarded_app = @admin_server.build_admin_app(
    db=handle.db,
    runtime_target="test-jwt",
    auth_secret=secret,
  )
  let guarded_client = @testing.TestClient::TestClient(guarded_app)
  let unauth = guarded_client.get("/api/v1/system/users")
  assert_eq(unauth.status, 401)
  let token = @security.sign_jwt_hs256(
    @security.JwtClaims::JwtClaims(sub="ops-lead", roles=["admin"]),
    secret=secret[:],
  )
  let authed_client = guarded_client.with_bearer(token)
  let authed = authed_client.get("/api/v1/system/users")
  assert_eq(authed.status, 200)
}
