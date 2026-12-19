///|
fn json_str_field(body : String, key : String) -> String raise {
  match @json.parse(body) {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => fail("missing string field '\{key}' in: \{body}")
      }
    _ => fail("expected JSON object: \{body}")
  }
}

///|
async fn login_as(
  app : @ciallo.App,
  user_name : String,
  password : String,
) -> @testing.TestClient {
  let client = @testing.TestClient::TestClient(app)
  let resp = client.post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string(user_name)),
        ("password", Json::string(password)),
      ]),
    ),
  )
  assert_eq(resp.status, 200)
  let token = json_str_field(resp.body.read_all_text(), "token")
  @testing.TestClient::TestClient(app).with_bearer(token)
}

///|
async test "RBAC full E2E: users, SafeAuth replay, kick-on-disable, role tree cycle check, menu CRUD, live grant & authz candidates" {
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
  @rbac.mount_rbac_routes(api, auth_ctx)
  let mounted = app.mount("/api/v1", api)
  let admin = login_as(mounted, "admin", "admin123")

  // 1. Create normal user "alice"
  let create_u = admin.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("alice")),
        ("nickName", Json::string("Alice Ops")),
        ("password", Json::string("alice123")),
      ]),
    ),
  )
  assert_eq(create_u.status, 201)
  let alice_body = create_u.body.read_all_text()
  assert_false(alice_body.contains("passwordHash"))
  let alice_id = json_str_field(alice_body, "userId")

  // Alice logs in -> initially has no permissions -> 403 on /system/users
  let alice = login_as(mounted, "alice", "alice123")
  assert_eq(alice.get("/api/v1/system/users").status, 403)

  // 2. Role tree: create parent role & child role, test cycle rejection & child-exists delete block
  let r_parent = admin.post_json(
    "/api/v1/system/roles",
    Json::object(
      Map([
        ("roleCode", Json::string("ROLE_AUDIT_ROOT")),
        ("roleName", Json::string("Audit Root")),
      ]),
    ),
  )
  assert_eq(r_parent.status, 201)
  let parent_role_id = json_str_field(r_parent.body.read_all_text(), "id")

  let r_child = admin.post_json(
    "/api/v1/system/roles",
    Json::object(
      Map([
        ("parentId", Json::string(parent_role_id)),
        ("roleCode", Json::string("ROLE_AUDIT_SUB")),
        ("roleName", Json::string("Audit Sub")),
      ]),
    ),
  )
  assert_eq(r_child.status, 201)
  let child_role_id = json_str_field(r_child.body.read_all_text(), "id")

  // Moving parent under its own child -> 400 cycle error
  let cycle_resp = admin.put_json(
    "/api/v1/system/roles/\{parent_role_id}",
    Json::object(
      Map([
        ("parentId", Json::string(child_role_id)),
        ("roleName", Json::string("Audit Root")),
      ]),
    ),
  )
  assert_eq(cycle_resp.status, 400)

  // Deleting parent while child exists -> 409 REFERENCE_EXISTS
  let del_parent_blocked = admin.delete(
    "/api/v1/system/roles/\{parent_role_id}",
  )
  assert_eq(del_parent_blocked.status, 409)

  // Filter role tree by child keyword preserves ancestor parent
  let tree_resp = admin.get("/api/v1/system/roles/tree?keyword=AUDIT_SUB")
  assert_eq(tree_resp.status, 200)
  let tree_text = tree_resp.body.read_all_text()
  assert_true(tree_text.contains("ROLE_AUDIT_ROOT"))
  assert_true(tree_text.contains("ROLE_AUDIT_SUB"))

  // 3. Grant menu 510 (system:user:view) & 511 (system:user:query) to child role, assign to alice -> LIVE 200!
  let grant_menus = admin.put_json(
    "/api/v1/system/roles/\{child_role_id}/menus",
    Json::object(
      Map([("menuIds", Json::array([Json::string("510"), Json::string("511")]))]),
    ),
  )
  assert_eq(grant_menus.status, 204)
  let assign_u = admin.put_json(
    "/api/v1/system/users/\{alice_id}/roles",
    Json::object(Map([("roleIds", Json::array([Json::string(child_role_id)]))])),
  )
  assert_eq(assign_u.status, 204)

  // Without re-login, alice immediately gains system:user:query via live permission_loader!
  assert_eq(alice.get("/api/v1/system/users").status, 200)
  assert_eq(alice.get("/api/v1/system/roles").status, 403)

  // Verify authorization candidates endpoints
  assert_eq(admin.get("/api/v1/system/authorization/menus").status, 200)
  assert_eq(admin.get("/api/v1/system/authorization/roles").status, 200)
  let role_members = admin.get(
    "/api/v1/system/authorization/users?roleId=\{child_role_id}",
  )
  assert_eq(role_members.status, 200)
  assert_true(
    role_members.body.read_all_text().contains("\"userName\":\"alice\""),
  )

  // 4. SafeAuth + kick-on-disable: disabling alice requires SafeAuth and immediately revokes alice's token
  let disable_no_safe = admin.put_json(
    "/api/v1/system/users/\{alice_id}/status",
    Json::object(Map([("status", Json::number(0.0))])),
  )
  assert_eq(disable_no_safe.status, 403)
  assert_true(
    disable_no_safe.body.read_all_text().contains("SAFE_AUTH_REQUIRED"),
  )

  assert_eq(
    admin.post_json(
      "/api/v1/auth/open-safe",
      Json::object(Map([("password", Json::string("admin123"))])),
    ).status,
    204,
  )
  let disable_ok = admin.put_json(
    "/api/v1/system/users/\{alice_id}/status",
    Json::object(Map([("status", Json::number(0.0))])),
  )
  assert_eq(disable_ok.status, 204)

  // Alice's previously valid token is immediately kicked (401)
  assert_eq(alice.get("/api/v1/system/users").status, 401)

  // 5. Super-admin delete protection (400 even after SafeAuth)
  assert_eq(
    admin.post_json(
      "/api/v1/auth/open-safe",
      Json::object(Map([("password", Json::string("admin123"))])),
    ).status,
    204,
  )
  assert_eq(admin.delete("/api/v1/system/users/1").status, 400)

  // 6. Menu tree CRUD + child-exists 409 block
  let m_dir = admin.post_json(
    "/api/v1/system/menus",
    Json::object(
      Map([
        ("menuType", Json::string("DIR")),
        ("menuName", Json::string("Custom Module")),
        ("routePath", Json::string("/custom")),
      ]),
    ),
  )
  assert_eq(m_dir.status, 201)
  let dir_id = json_str_field(m_dir.body.read_all_text(), "id")

  let m_btn = admin.post_json(
    "/api/v1/system/menus",
    Json::object(
      Map([
        ("parentId", Json::string(dir_id)),
        ("menuType", Json::string("BUTTON")),
        ("menuName", Json::string("Custom Action")),
        ("permissionCode", Json::string("custom:item:run")),
      ]),
    ),
  )
  assert_eq(m_btn.status, 201)
  let btn_id = json_str_field(m_btn.body.read_all_text(), "id")

  assert_eq(admin.delete("/api/v1/system/menus/\{dir_id}").status, 409)
  assert_eq(admin.delete("/api/v1/system/menus/\{btn_id}").status, 204)
  assert_eq(admin.delete("/api/v1/system/menus/\{dir_id}").status, 204)
}

///|
test "RoleTreeItem self-referential camelCase round-trip" {
  let role_tree : @rbac.RoleTreeItem = {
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
  let rback : @rbac.RoleTreeItem = @json.from_json(rj)
  assert_eq(rback, role_tree)
}

///|
async test "CA-01: RBAC prevents non-super-admin privilege escalation via menu grants and ROLE_SUPER_ADMIN assignment" {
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
  @rbac.mount_rbac_routes(api, auth_ctx)
  let mounted = app.mount("/api/v1", api)
  let admin = login_as(mounted, "admin", "admin123")

  let sub_resp = admin.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("subadmin")),
        ("nickName", Json::string("Sub Admin")),
        ("password", Json::string("subadmin123")),
      ]),
    ),
  )
  assert_eq(sub_resp.status, 201)
  let sub_id = json_str_field(sub_resp.body.read_all_text(), "userId")

  let vic_resp = admin.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("victim")),
        ("nickName", Json::string("Victim User")),
        ("password", Json::string("victim123")),
      ]),
    ),
  )
  assert_eq(vic_resp.status, 201)
  let vic_id = json_str_field(vic_resp.body.read_all_text(), "userId")

  let lim_role_resp = admin.post_json(
    "/api/v1/system/roles",
    Json::object(
      Map([
        ("roleCode", Json::string("ROLE_SUB_ADMIN")),
        ("roleName", Json::string("Sub Admin Role")),
      ]),
    ),
  )
  assert_eq(lim_role_resp.status, 201)
  let lim_role_id = json_str_field(lim_role_resp.body.read_all_text(), "id")

  let tgt_role_resp = admin.post_json(
    "/api/v1/system/roles",
    Json::object(
      Map([
        ("roleCode", Json::string("ROLE_TARGET")),
        ("roleName", Json::string("Target Role")),
      ]),
    ),
  )
  assert_eq(tgt_role_resp.status, 201)
  let tgt_role_id = json_str_field(tgt_role_resp.body.read_all_text(), "id")

  let perm_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT id, permission_code FROM sys_menu WHERE deleted = 0 AND permission_code IN ('system:role:assignMenus', 'system:role:assignUsers', 'system:user:assignRole', 'system:user:update', 'system:user:delete', 'system:user:changeStatus', 'system:user:resetPwd', 'system:file:delete')",
  )
  let perm_ids : Map[String, String] = Map([])
  for r in perm_rows {
    let mid : Int64 = r.decode_by_name("id")
    let code : String = r.decode_by_name("permission_code")
    perm_ids[code] = mid.to_string()
  }
  let m_assign_menus = perm_ids["system:role:assignMenus"]
  let m_assign_users = perm_ids["system:role:assignUsers"]
  let m_assign_role = perm_ids["system:user:assignRole"]
  let m_user_update = perm_ids["system:user:update"]
  let m_user_delete = perm_ids["system:user:delete"]
  let m_user_status = perm_ids["system:user:changeStatus"]
  let m_user_reset_pwd = perm_ids["system:user:resetPwd"]
  let m_unowned = perm_ids["system:file:delete"]

  let sa_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT id FROM sys_role WHERE role_code = 'ROLE_SUPER_ADMIN' AND deleted = 0 LIMIT 1",
  )
  let sa_role_id = (sa_rows[0].decode_by_name("id") : Int64).to_string()

  assert_eq(
    admin.put_json(
      "/api/v1/system/roles/\{lim_role_id}/menus",
      Json::object(
        Map([
          (
            "menuIds",
            Json::array([
              Json::string(m_assign_menus),
              Json::string(m_assign_users),
              Json::string(m_assign_role),
              Json::string(m_user_update),
              Json::string(m_user_delete),
              Json::string(m_user_status),
              Json::string(m_user_reset_pwd),
            ]),
          ),
        ]),
      ),
    ).status,
    204,
  )
  assert_eq(
    admin.put_json(
      "/api/v1/system/users/\{sub_id}/roles",
      Json::object(Map([("roleIds", Json::array([Json::string(lim_role_id)]))])),
    ).status,
    204,
  )

  let sub = login_as(mounted, "subadmin", "subadmin123")

  // 1. Subadmin CANNOT grant unowned menu -> 403
  assert_eq(
    sub.put_json(
      "/api/v1/system/roles/\{tgt_role_id}/menus",
      Json::object(Map([("menuIds", Json::array([Json::string(m_unowned)]))])),
    ).status,
    403,
  )
  // 2. Subadmin CAN grant subset of own menus -> 204
  assert_eq(
    sub.put_json(
      "/api/v1/system/roles/\{tgt_role_id}/menus",
      Json::object(
        Map([("menuIds", Json::array([Json::string(m_assign_menus)]))]),
      ),
    ).status,
    204,
  )
  // 3. Subadmin CANNOT modify ROLE_SUPER_ADMIN -> 403
  assert_eq(
    sub.put_json(
      "/api/v1/system/roles/\{sa_role_id}/menus",
      Json::object(Map([("menuIds", Json::array([]))])),
    ).status,
    403,
  )
  // 4. Subadmin CANNOT bind self to ROLE_SUPER_ADMIN via PUT /users/:id/roles -> 403
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{sub_id}/roles",
      Json::object(Map([("roleIds", Json::array([Json::string(sa_role_id)]))])),
    ).status,
    403,
  )
  // 5. Subadmin CANNOT bind victim to ROLE_SUPER_ADMIN via PUT /users/:id roleIds -> 403
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{vic_id}",
      Json::object(
        Map([
          ("nickName", Json::string("Escalated")),
          ("roleIds", Json::array([Json::string(sa_role_id)])),
        ]),
      ),
    ).status,
    403,
  )
  // 6. Subadmin CANNOT add self to ROLE_SUPER_ADMIN via POST /roles/:id/users -> 403
  assert_eq(
    sub.post_json(
      "/api/v1/system/roles/\{sa_role_id}/users",
      Json::object(Map([("userIds", Json::array([Json::string(sub_id)]))])),
    ).status,
    403,
  )
  // 7. Subadmin CAN assign tgt_role (subset) to victim -> 204
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{vic_id}/roles",
      Json::object(Map([("roleIds", Json::array([Json::string(tgt_role_id)]))])),
    ).status,
    204,
  )

  // 8. Subadmin CANNOT hijack an is_admin=0 user holding ROLE_SUPER_ADMIN via reset-password/update/status/delete/role-users
  let sa2_resp = admin.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("super2")),
        ("nickName", Json::string("Second Super")),
        ("password", Json::string("super2pass")),
      ]),
    ),
  )
  assert_eq(sa2_resp.status, 201)
  let sa2_id = json_str_field(sa2_resp.body.read_all_text(), "userId")
  assert_eq(
    admin.put_json(
      "/api/v1/system/users/\{sa2_id}/roles",
      Json::object(Map([("roleIds", Json::array([Json::string(sa_role_id)]))])),
    ).status,
    204,
  )

  // Open SafeAuth for subadmin before testing reset-password/status/delete
  assert_eq(
    sub.post_json(
      "/api/v1/auth/open-safe",
      Json::object(Map([("password", Json::string("subadmin123"))])),
    ).status,
    204,
  )
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{sa2_id}/reset-password",
      Json::object(Map([("newPassword", Json::string("hijacked123"))])),
    ).status,
    403,
  )
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{sa2_id}",
      Json::object(Map([("nickName", Json::string("Tampered"))])),
    ).status,
    403,
  )
  assert_eq(
    sub.post_json(
      "/api/v1/auth/open-safe",
      Json::object(Map([("password", Json::string("subadmin123"))])),
    ).status,
    204,
  )
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{sa2_id}/status",
      Json::object(Map([("status", Json::number(0.0))])),
    ).status,
    403,
  )
  assert_eq(
    sub.post_json(
      "/api/v1/auth/open-safe",
      Json::object(Map([("password", Json::string("subadmin123"))])),
    ).status,
    204,
  )
  assert_eq(sub.delete("/api/v1/system/users/\{sa2_id}").status, 403)
  assert_eq(
    sub.post_json(
      "/api/v1/system/roles/\{tgt_role_id}/users",
      Json::object(Map([("userIds", Json::array([Json::string(sa2_id)]))])),
    ).status,
    403,
  )
  assert_eq(
    sub.delete("/api/v1/system/roles/\{tgt_role_id}/users/\{sa2_id}").status,
    403,
  )

  // 9. Disabled menu (status=0) in a role must STILL be enforced against non-super-admin
  let disabled_menu_resp = admin.post_json(
    "/api/v1/system/menus",
    Json::object(
      Map([
        ("menuType", Json::string("BUTTON")),
        ("menuName", Json::string("Disabled Secret Action")),
        ("permissionCode", Json::string("system:secret:nuke")),
        ("status", Json::number(0.0)),
      ]),
    ),
  )
  assert_eq(disabled_menu_resp.status, 201)
  let disabled_menu_id = json_str_field(
    disabled_menu_resp.body.read_all_text(),
    "id",
  )
  let dis_role_resp = admin.post_json(
    "/api/v1/system/roles",
    Json::object(
      Map([
        ("roleCode", Json::string("ROLE_WITH_DISABLED_MENU")),
        ("roleName", Json::string("Role With Disabled Menu")),
      ]),
    ),
  )
  assert_eq(dis_role_resp.status, 201)
  let dis_role_id = json_str_field(dis_role_resp.body.read_all_text(), "id")
  assert_eq(
    admin.put_json(
      "/api/v1/system/roles/\{dis_role_id}/menus",
      Json::object(
        Map([("menuIds", Json::array([Json::string(disabled_menu_id)]))]),
      ),
    ).status,
    204,
  )
  assert_eq(
    sub.put_json(
      "/api/v1/system/users/\{vic_id}/roles",
      Json::object(Map([("roleIds", Json::array([Json::string(dis_role_id)]))])),
    ).status,
    403,
  )

  // CA-06: Blank menuName in POST /system/menus rejected with 400
  assert_eq(
    admin.post_json(
      "/api/v1/system/menus",
      Json::object(
        Map([
          ("menuType", Json::string("MENU")),
          ("menuName", Json::string("   ")),
        ]),
      ),
    ).status,
    400,
  )

  // CA-06: Partial update preserves omitted optional fields; blank password/name rejected; duplicate returns 409
  assert_eq(
    admin.put_json(
      "/api/v1/system/users/\{vic_id}",
      Json::object(
        Map([
          ("nickName", Json::string("Victim Named")),
          ("email", Json::string("victim@example.com")),
          ("phone", Json::string("13800001111")),
          ("remark", Json::string("keep-remark")),
        ]),
      ),
    ).status,
    200,
  )
  // Omit email/phone/remark -> must preserve previous values instead of writing NULL
  assert_eq(
    admin.put_json(
      "/api/v1/system/users/\{vic_id}",
      Json::object(Map([("nickName", Json::string("Victim Updated"))])),
    ).status,
    200,
  )
  let vic_detail_body = admin.get("/api/v1/system/users/\{vic_id}").body.read_all_text()
  assert_true(vic_detail_body.contains("victim@example.com"))
  assert_true(vic_detail_body.contains("13800001111"))
  assert_true(vic_detail_body.contains("keep-remark"))

  // Blank password rejected with 400
  assert_eq(
    admin.post_json(
      "/api/v1/system/users",
      Json::object(
        Map([
          ("userName", Json::string("blankpw")),
          ("nickName", Json::string("Blank Pw")),
          ("password", Json::string("      ")),
        ]),
      ),
    ).status,
    400,
  )

  // Duplicate userName returns 409 with friendly code
  let dup_u = admin.post_json(
    "/api/v1/system/users",
    Json::object(
      Map([
        ("userName", Json::string("victim")),
        ("nickName", Json::string("Dup Victim")),
        ("password", Json::string("secret123")),
      ]),
    ),
  )
  assert_eq(dup_u.status, 409)
  assert_true(dup_u.body.read_all_text().contains("USER_NAME_EXISTS"))

  // CA-07: Failed PUT /system/users/:id transaction does NOT burn one-time SafeAuth token
  let safe_open = admin.post_json(
    "/api/v1/auth/open-safe",
    Json::object(Map([("password", Json::string("admin123"))])),
  )
  assert_eq(safe_open.status, 204)
  // Trigger failure via invalid roleId while status=0 -> transaction fails BEFORE SafeAuth is consumed
  let bad_disable = admin.put_json(
    "/api/v1/system/users/\{vic_id}",
    Json::object(
      Map([
        ("nickName", Json::string("Victim Updated")),
        ("status", Json::number(0.0)),
        ("roleIds", Json::array([Json::string("999999999")])),
      ]),
    ),
  )
  assert_eq(bad_disable.status, 400)
  // Same SafeAuth token MUST still be valid for the corrected disable request!
  let ok_disable = admin.put_json(
    "/api/v1/system/users/\{vic_id}",
    Json::object(
      Map([
        ("nickName", Json::string("Victim Updated")),
        ("status", Json::number(0.0)),
      ]),
    ),
  )
  assert_eq(ok_disable.status, 200)
}
