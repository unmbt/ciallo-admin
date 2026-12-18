///|
async fn setup_dict_test_app(
  perms : Array[String],
) -> (@ciallo.App, @common.DatabaseHandle, String) {
  let clock : &@ciallo.Clock = @ciallo.FixedClock::FixedClock(
    start_micros=1_750_000_000_000_000L,
    step_micros=1_000_000L,
  )
  let handle = @common.open_database(":memory:")
  ignore(@common.migrate_and_seed(handle, now_ms=clock.now_ms()))
  let kv = @ciallo.MemoryKv::MemoryKv(clock~)
  let mgr = @security.TokenSessionManager::TokenSessionManager(
    kv~,
    clock~,
    ttl_secs=3600,
  )
  let (token, _rec) = mgr.issue(
    subject="1",
    roles=["ROLE_SUPER_ADMIN"],
    permissions=perms,
    revision=1L,
  )
  let id_factory = @common.IdFactory::IdFactory(worker_id=2, now_ms=() => {
    clock.now_ms()
  })
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(@security.TokenSessionBundle::TokenSessionBundle(manager=mgr))
  let api = @ciallo.App::App(clock~)
  @dict.mount_dict_routes(
    api,
    @dict.DictContext::DictContext(db=handle.db, id_factory~, clock~),
  )
  (app.mount("/api/v1", api), handle, token)
}

///|
fn auth_headers(token : String) -> @http.Headers {
  @http.Headers::Headers(entries=[
    ("authorization", "Bearer \{token}"),
    ("content-type", "application/json"),
  ])
}

///|
async test "dict type & tree item CRUD, optimistic version lock, cycle/reference guards, and effective cascading" {
  let all_perms = [
    "system:dict-type:query", "system:dict-type:create", "system:dict-type:update",
    "system:dict-type:delete", "system:dict-type:changeStatus", "system:dict-item:query",
    "system:dict-item:create", "system:dict-item:update", "system:dict-item:delete",
    "system:dict-item:changeStatus", "system:dict-item:move",
  ]
  let (app, handle, token) = setup_dict_test_app(all_perms)
  defer @async.protect_from_cancel(() => handle.close())

  // 1. Seeded dictionary types list & pagination
  let list_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/dict-types/list",
      headers=auth_headers(token),
    ),
  )
  assert_eq(list_resp.status, 200)
  let seeded_types : Array[@common.DictTypeItem] = @json.from_json(
    @json.parse(list_resp.body.read_all_text()),
  )
  assert_true(seeded_types.length() >= 3)

  // 2. Create TREE dictionary type
  let create_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/dict-types",
      headers=auth_headers(token),
      body=@http.Body::Text(
        "{\"code\":\"biz_category\",\"name\":\"Business Category\",\"structure\":\"TREE\",\"status\":1,\"sortOrder\":10}",
      ),
    ),
  )
  assert_eq(create_resp.status, 201)
  let created_type : @common.DictTypeItem = @json.from_json(
    @json.parse(create_resp.body.read_all_text()),
  )
  assert_eq(created_type.code, "biz_category")
  assert_eq(created_type.structure, "TREE")
  assert_eq(created_type.version, 1L)

  // Duplicate code -> 409 Conflict
  let dup_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/dict-types",
      headers=auth_headers(token),
      body=@http.Body::Text(
        "{\"code\":\"biz_category\",\"name\":\"Dup\",\"structure\":\"FLAT\"}",
      ),
    ),
  )
  assert_eq(dup_resp.status, 409)

  // 3. Optimistic version lock on update
  let upd_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Put,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}",
      headers=auth_headers(token),
      body=@http.Body::Text(
        "{\"version\":\"1\",\"name\":\"Business Category V2\",\"sortOrder\":12}",
      ),
    ),
  )
  assert_eq(upd_resp.status, 200)
  let updated_type : @common.DictTypeItem = @json.from_json(
    @json.parse(upd_resp.body.read_all_text()),
  )
  assert_eq(updated_type.version, 2L)
  assert_eq(updated_type.name, "Business Category V2")

  // Stale version -> 409 VERSION_CONFLICT
  let stale_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Put,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}",
      headers=auth_headers(token),
      body=@http.Body::Text("{\"version\":\"1\",\"name\":\"Stale Update\"}"),
    ),
  )
  assert_eq(stale_resp.status, 409)
  assert_true(stale_resp.body.read_all_text().contains("VERSION_CONFLICT"))

  // 4. Tree DictItems: create root -> child -> grandchild
  let r_root = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items",
      headers=auth_headers(token),
      body=@http.Body::Text(
        "{\"value\":\"tech\",\"name\":\"Technology\",\"status\":1,\"sortOrder\":1}",
      ),
    ),
  )
  assert_eq(r_root.status, 201)
  let root_item : @common.DictItemResp = @json.from_json(
    @json.parse(r_root.body.read_all_text()),
  )
  assert_true(root_item.effective)

  let r_child = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items",
      headers=auth_headers(token),
      body=@http.Body::Text(
        "{\"parentId\":\"\{root_item.id}\",\"value\":\"cloud\",\"name\":\"Cloud\",\"status\":1,\"sortOrder\":2}",
      ),
    ),
  )
  assert_eq(r_child.status, 201)
  let child_item : @common.DictItemResp = @json.from_json(
    @json.parse(r_child.body.read_all_text()),
  )
  assert_true(child_item.effective)

  // Ancestors returns [root, child]
  let anc_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{child_item.id}/ancestors",
      headers=auth_headers(token),
    ),
  )
  assert_eq(anc_resp.status, 200)
  let ancestors : Array[@common.DictItemResp] = @json.from_json(
    @json.parse(anc_resp.body.read_all_text()),
  )
  assert_eq(ancestors.length(), 2)
  assert_eq(ancestors[0].id, root_item.id)
  assert_eq(ancestors[1].id, child_item.id)

  // Moving root under its own child -> 400 cycle rejected
  let cycle_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Put,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{root_item.id}/parent",
      headers=auth_headers(token),
      body=@http.Body::Text(
        "{\"version\":\"1\",\"parentId\":\"\{child_item.id}\"}",
      ),
    ),
  )
  assert_eq(cycle_resp.status, 400)

  // Disabling root cascades effective=false to child
  let dis_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Put,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{root_item.id}/status",
      headers=auth_headers(token),
      body=@http.Body::Text("{\"version\":\"1\",\"status\":0}"),
    ),
  )
  assert_eq(dis_resp.status, 200)
  let child_after_dis : @common.DictItemResp = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Get,
          url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{child_item.id}",
          headers=auth_headers(token),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_false(child_after_dis.effective)

  // Re-enable root
  let ena_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Put,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{root_item.id}/status",
      headers=auth_headers(token),
      body=@http.Body::Text("{\"version\":\"2\",\"status\":1}"),
    ),
  )
  assert_eq(ena_resp.status, 200)

  // Deleting dict type while items exist -> 409 REFERENCE_EXISTS
  let del_type_blocked = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Delete,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}?version=2",
      headers=auth_headers(token),
    ),
  )
  assert_eq(del_type_blocked.status, 409)
  assert_true(
    del_type_blocked.body.read_all_text().contains("REFERENCE_EXISTS"),
  )

  // Deleting root item while child exists -> 409 REFERENCE_EXISTS
  let del_root_blocked = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Delete,
      url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{root_item.id}?version=3",
      headers=auth_headers(token),
    ),
  )
  assert_eq(del_root_blocked.status, 409)

  // 5. Lookup endpoints: by-code, resolve, and batch by-codes
  let lookup_code = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/lookup/dictionaries/by-code/biz_category",
      headers=auth_headers(token),
    ),
  )
  assert_eq(lookup_code.status, 200)
  let lookup_page : @common.PageResult[@common.DictLookupItem] = @json.from_json(
    @json.parse(lookup_code.body.read_all_text()),
  )
  assert_eq(lookup_page.total_count, 2L)

  let resolve_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/lookup/dictionaries/\{created_type.id}/resolve",
      headers=auth_headers(token),
      body=@http.Body::Text("{\"ids\":[\"\{child_item.id}\"]}"),
    ),
  )
  assert_eq(resolve_resp.status, 200)
  let resolved : Array[@common.DictLookupItem] = @json.from_json(
    @json.parse(resolve_resp.body.read_all_text()),
  )
  assert_eq(resolved.length(), 1)
  assert_eq(resolved[0].value, "cloud")

  let batch_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/lookup/dictionaries/by-codes",
      headers=auth_headers(token),
      body=@http.Body::Text("[\"sys_gender\",\"biz_category\",\"nonexistent\"]"),
    ),
  )
  assert_eq(batch_resp.status, 200)
  let batch_json = @json.parse(batch_resp.body.read_all_text())
  match batch_json {
    Object(m) => {
      match m.get("sys_gender") {
        Some(Array(arr)) => assert_eq(arr.length(), 3)
        _ => fail("expected sys_gender array")
      }
      match m.get("biz_category") {
        Some(Array(arr)) => assert_eq(arr.length(), 2)
        _ => fail("expected biz_category array")
      }
      match m.get("nonexistent") {
        Some(Array(arr)) => assert_eq(arr.length(), 0)
        _ => fail("expected empty nonexistent array")
      }
    }
    _ => fail("expected JSON object")
  }

  // Delete child -> delete root -> delete type all succeed with 204
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Delete,
        url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{child_item.id}?version=1",
        headers=auth_headers(token),
      ),
    ).status,
    204,
  )
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Delete,
        url="http://localhost/api/v1/system/dict-types/\{created_type.id}/items/\{root_item.id}?version=3",
        headers=auth_headers(token),
      ),
    ).status,
    204,
  )
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Delete,
        url="http://localhost/api/v1/system/dict-types/\{created_type.id}?version=2",
        headers=auth_headers(token),
      ),
    ).status,
    204,
  )
}

///|
async test "dict routes enforce authentication (401) and permissions (403) while lookup allows any logged-in user" {
  let (app, handle, token) = setup_dict_test_app(["system:dict-type:query"])
  defer @async.protect_from_cancel(() => handle.close())

  // Unauthenticated -> 401
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Get,
        url="http://localhost/api/v1/system/dict-types/list",
      ),
    ).status,
    401,
  )
  // Missing create permission -> 403
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Post,
        url="http://localhost/api/v1/system/dict-types",
        headers=auth_headers(token),
        body=@http.Body::Text(
          "{\"code\":\"no_perm\",\"name\":\"No Perm\",\"structure\":\"FLAT\"}",
        ),
      ),
    ).status,
    403,
  )
  // Authenticated user without admin permissions CAN use lookup endpoints
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Get,
        url="http://localhost/api/v1/lookup/dictionaries/by-code/sys_user_status",
        headers=auth_headers(token),
      ),
    ).status,
    200,
  )
}
