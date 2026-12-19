///|
async test "service_center: CRUD, AEAD secret slot rotation, auth_credential AAD, hop-by-hop strip, WeightedCache invalidation, and streaming proxy" {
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
  let k1 = @config.Secret::Secret(Bytes::make(32, b'\x11'))
  let k2 = @config.Secret::Secret(Bytes::make(32, b'\x22'))
  let ring_v1 = @security.AeadKeyRing::AeadKeyRing(
    primary_key_id="k1",
    primary_key=k1,
  )

  let upstream_calls : Ref[Int32] = { val: 0, }
  let seen_auth : Ref[String] = { val: "", }
  let seen_api_key : Ref[String] = { val: "", }
  let seen_hop_header : Ref[Bool] = { val: false, }
  let seen_upload_body : Ref[String] = { val: "", }

  let mock_http = @runtime.MockHttpClient::MockHttpClient(req => {
    upstream_calls.val = upstream_calls.val + 1
    seen_auth.val = req.headers.get("authorization").unwrap_or("")
    seen_api_key.val = req.headers.get("x-upstream-api-key").unwrap_or("")
    if req.headers.has("x-hop-secret") ||
      req.headers.has("connection") ||
      req.headers.has("proxy-authorization") {
      seen_hop_header.val = true
    }
    if req.url.path == "/v1/orders" {
      let resp_hdrs = @http.Headers::Headers(entries=[
        ("content-type", "application/json"),
        ("connection", "keep-alive, X-Upstream-Hop"),
        ("x-upstream-hop", "must-strip"),
        ("x-upstream-keep", "keep-me"),
      ])
      @http.Response::Response(
        status=200,
        headers=resp_hdrs,
        body=@http.Body::Text(
          "{\"code\":0,\"payload\":{\"items\":[{\"id\":1,\"call\":\{upstream_calls.val}}],\"total\":1}}",
        ),
      )
    } else if req.url.path == "/v1/stream" {
      seen_upload_body.val = req.body.read_all_text() catch { _ => "" }
      let stream = @http.ByteStream::from_chunks([b"part-1:", b"part-2"])
      @http.Response::Response(
        status=200,
        headers=@http.Headers::Headers(entries=[
          ("content-type", "application/octet-stream"),
          ("keep-alive", "timeout=5"),
        ]),
        body=@http.Body::Stream(stream),
      )
    } else {
      @http.Response::text("not-found", status=404)
    }
  })

  let kv = @runtime.MemoryKv::MemoryKv(clock~)
  let sessions = @security.TokenSessionManager::TokenSessionManager(kv~, clock~)
  let (admin_tok, _) = sessions.issue(subject="1", roles=["ROLE_SUPER_ADMIN"], permissions=[
    "*",
  ])
  let (limited_tok, _) = sessions.issue(subject="2", roles=["ROLE_VIEWER"], permissions=[
    "service-center:service:query",
  ])

  let sc_ctx = @service_center.ServiceCenterContext::ServiceCenterContext(
    db=handle.db,
    ids~,
    clock~,
    keyring=ring_v1,
    http_client=mock_http,
    require_auth=true,
  )
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(
      @security.TokenSessionBundle::TokenSessionBundle(manager=sessions),
    )
  let api = @ciallo.App::App(clock~)
  @service_center.mount_service_center_routes(api, sc_ctx)
  ignore(app.mount("/api/v1", api))

  let admin_client = @testing.TestClient::TestClient(app).with_bearer(admin_tok)
  let limited_client = @testing.TestClient::TestClient(app).with_bearer(
    limited_tok,
  )
  let anon_client = @testing.TestClient::TestClient(app)

  // 1. Permission check: unauthenticated -> 401, missing permission -> 403
  assert_eq(anon_client.get("/api/v1/service-center/services").status, 401)
  assert_eq(
    limited_client.post_json(
      "/api/v1/service-center/structures",
      @json.Json::object(Map([("title", @json.Json::string("Blocked"))])),
    ).status,
    403,
  )

  // 2. Create structure for STANDARD JSON pointer extraction
  let st_resp = admin_client.post_json(
    "/api/v1/service-center/structures",
    @json.parse(
      "{\"title\":\"Standard Envelope\",\"resultKind\":\"PAGE\",\"dataPointer\":\"/payload/items\",\"totalPointer\":\"/payload/total\"}",
    ),
  )
  assert_eq(st_resp.status, 201)
  let st_detail : @service_center.ProxyStructureDetail = @json.from_json(
    @json.parse(st_resp.body.read_all_text()),
  )
  assert_eq(st_detail.revision, 1L)

  // 3. Create AUTH service and save encrypted shared auth token in sc_auth_credential
  let auth_svc_resp = admin_client.post_json(
    "/api/v1/service-center/services",
    @json.parse(
      "{\"serviceCode\":\"partner-auth\",\"serviceName\":\"Partner Auth\",\"serviceType\":\"AUTH\",\"baseUrl\":\"https://auth.partner.local\"}",
    ),
  )
  assert_eq(auth_svc_resp.status, 201)
  let auth_svc : @service_center.ProxyServiceDetail = @json.from_json(
    @json.parse(auth_svc_resp.body.read_all_text()),
  )
  @service_center.save_auth_credential_token(
    sc_ctx,
    auth_service_id=auth_svc.id,
    auth_revision=auth_svc.revision,
    token="upstream-shared-bearer-xyz",
    expires_at_ms=@runtime.Clock::now_ms(clock) + 300_000L,
  )
  assert_eq(
    @service_center.load_auth_credential_token(
      sc_ctx,
      auth_service_id=auth_svc.id,
      expected_auth_revision=auth_svc.revision,
    ),
    Some("upstream-shared-bearer-xyz"),
  )
  // Mismatched revision returns None (AAD + revision isolation)
  assert_eq(
    @service_center.load_auth_credential_token(
      sc_ctx,
      auth_service_id=auth_svc.id,
      expected_auth_revision=999L,
    ),
    None,
  )

  // 4. Create BUSINESS service with AEAD encrypted secret slot
  let svc_resp = admin_client.post_json(
    "/api/v1/service-center/services",
    @json.parse(
      "{\"serviceCode\":\"erp-svc\",\"serviceName\":\"ERP Service\",\"serviceType\":\"BUSINESS\",\"baseUrl\":\"https://erp.partner.local\",\"authServiceId\":\"\{auth_svc.id}\",\"structureId\":\"\{st_detail.id}\",\"transportJson\":\"{\\\"totalTimeoutMs\\\":5000,\\\"idleReadTimeoutMs\\\":1000}\",\"secrets\":{\"setSlots\":[{\"name\":\"apiKey\",\"value\":\"super-secret-k1\"}],\"removeSlots\":[]}}",
    ),
  )
  assert_eq(svc_resp.status, 201)
  let svc_text = svc_resp.body.read_all_text()
  // Plaintext secret MUST NEVER appear in API response
  assert_false(svc_text.contains("super-secret-k1"))
  let svc_detail : @service_center.ProxyServiceDetail = @json.from_json(
    @json.parse(svc_text),
  )
  assert_eq(svc_detail.secret_slots, ["apiKey"])

  // Verify DB stores v1:k1:... AEAD envelope (never plaintext)
  let ct_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT secrets_ciphertext FROM sc_service WHERE id = :id",
    params=[("id", @orm_schema.SqlValue::Int64(svc_detail.id))],
  )
  let raw_ct : String = ct_rows[0].decode_by_name("secrets_ciphertext")
  assert_true(raw_ct.has_prefix("v1:k1:"))
  assert_false(raw_ct.contains("super-secret-k1"))

  // 5. Key rotation (k1 -> k2): rotated keyring decrypts k1 envelope & re-encrypts to v1:k2 on update
  let ring_v2 = ring_v1.rotate(new_key_id="k2", new_key=k2)
  let sc_ctx_v2 = @service_center.ServiceCenterContext::ServiceCenterContext(
    db=handle.db,
    ids~,
    clock~,
    keyring=ring_v2,
    http_client=mock_http,
    require_auth=true,
  )
  let app_v2 = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(
      @security.TokenSessionBundle::TokenSessionBundle(manager=sessions),
    )
  let api_v2 = @ciallo.App::App(clock~)
  @service_center.mount_service_center_routes(api_v2, sc_ctx_v2)
  ignore(app_v2.mount("/api/v1", api_v2))
  let admin_v2 = @testing.TestClient::TestClient(app_v2).with_bearer(admin_tok)

  // Stale revision update -> 409 VERSION_CONFLICT
  let stale_upd = admin_v2.put_json(
    "/api/v1/service-center/services/\{svc_detail.id}",
    @json.parse(
      "{\"revision\":\"99\",\"serviceName\":\"Bad\",\"baseUrl\":\"https://erp.partner.local\"}",
    ),
  )
  assert_eq(stale_upd.status, 409)

  // Valid update with rotated keyring re-encrypts k1 -> v1:k2
  let upd_resp = admin_v2.put_json(
    "/api/v1/service-center/services/\{svc_detail.id}",
    @json.parse(
      "{\"revision\":\"1\",\"serviceName\":\"ERP Service v2\",\"baseUrl\":\"https://erp.partner.local\",\"authServiceId\":\"\{auth_svc.id}\",\"structureId\":\"\{st_detail.id}\"}",
    ),
  )
  assert_eq(upd_resp.status, 200)
  let ct_rows2 : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT secrets_ciphertext FROM sc_service WHERE id = :id",
    params=[("id", @orm_schema.SqlValue::Int64(svc_detail.id))],
  )
  let rotated_ct : String = ct_rows2[0].decode_by_name("secrets_ciphertext")
  assert_true(rotated_ct.has_prefix("v1:k2:"))

  // 6. Create cached GET endpoint & streaming POST endpoint
  let ep_get_resp = admin_v2.post_json(
    "/api/v1/service-center/endpoints",
    @json.parse(
      "{\"serviceId\":\"\{svc_detail.id}\",\"interfaceCode\":\"list-orders\",\"interfaceName\":\"List Orders\",\"httpMethod\":\"GET\",\"routePath\":\"/orders\",\"upstreamPath\":\"/v1/orders\",\"responseMode\":\"STANDARD\",\"presetHeadersJson\":\"{\\\"X-Upstream-Api-Key\\\":\\\"${secret:apiKey}\\\"}\",\"cachePolicyJson\":\"{\\\"enabled\\\":true,\\\"ttlMs\\\":60000}\",\"invokePermission\":\"erp:orders:read\"}",
    ),
  )
  assert_eq(ep_get_resp.status, 201)
  let ep_get : @service_center.ProxyEndpointDetail = @json.from_json(
    @json.parse(ep_get_resp.body.read_all_text()),
  )

  let ep_stream_resp = admin_v2.post_json(
    "/api/v1/service-center/endpoints",
    @json.parse(
      "{\"serviceId\":\"\{svc_detail.id}\",\"interfaceCode\":\"stream-data\",\"interfaceName\":\"Stream Data\",\"httpMethod\":\"POST\",\"routePath\":\"/stream\",\"upstreamPath\":\"/v1/stream\",\"responseMode\":\"RAW\",\"invokePermission\":\"erp:stream:write\"}",
    ),
  )
  assert_eq(ep_stream_resp.status, 201)

  // Cannot delete service while endpoints reference it -> 409 REFERENCE_EXISTS
  let del_ref = admin_v2.delete(
    "/api/v1/service-center/services/\{svc_detail.id}?revision=2",
  )
  assert_eq(del_ref.status, 409)

  // 7. Proxy dispatch: Hop-by-Hop stripping, AEAD secret + auth_credential injection, STANDARD extract, WeightedCache MISS -> HIT
  let p1 = app_v2.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/erp-svc/by-key/list-orders",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
        ("connection", "keep-alive, X-Hop-Secret"),
        ("x-hop-secret", "strip-me"),
        ("proxy-authorization", "Basic leak"),
      ]),
    ),
  )
  assert_eq(p1.status, 200)
  assert_eq(p1.headers.get("x-proxy-response-mode"), Some("STANDARD"))
  assert_eq(p1.headers.get("x-proxy-cache"), Some("MISS"))
  assert_eq(p1.headers.get("x-proxy-upstream-status"), Some("200"))
  assert_true(p1.headers.get("x-trace-id") is Some(_))
  assert_false(p1.headers.has("x-upstream-hop"))
  assert_eq(p1.headers.get("x-upstream-keep"), Some("keep-me"))
  assert_false(seen_hop_header.val)
  assert_eq(seen_api_key.val, "super-secret-k1")
  assert_eq(seen_auth.val, "Bearer upstream-shared-bearer-xyz")
  let p1_body = p1.body.read_all_text()
  assert_true(p1_body.contains("\"records\""))
  assert_true(p1_body.contains("\"totalCount\":1"))
  assert_eq(upstream_calls.val, 1)

  // Second call hits WeightedCache (no upstream call)
  let p2 = app_v2.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/erp-svc/by-key/list-orders",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
      ]),
    ),
  )
  assert_eq(p2.status, 200)
  assert_eq(p2.headers.get("x-proxy-cache"), Some("HIT"))
  assert_eq(upstream_calls.val, 1)

  // Updating endpoint bumps sc_config_revision -> automatically invalidates WeightedCache!
  let ep_upd = admin_v2.put_json(
    "/api/v1/service-center/endpoints/\{ep_get.id}",
    @json.parse(
      "{\"revision\":\"1\",\"interfaceName\":\"List Orders v2\",\"httpMethod\":\"GET\",\"routePath\":\"/orders\",\"upstreamPath\":\"/v1/orders\",\"responseMode\":\"STANDARD\",\"invokePermission\":\"erp:orders:read\"}",
    ),
  )
  assert_eq(ep_upd.status, 200)
  let p3 = app_v2.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/erp-svc/by-path/orders",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
      ]),
    ),
  )
  assert_eq(p3.status, 200)
  assert_eq(p3.headers.get("x-proxy-cache"), Some("MISS"))
  assert_eq(upstream_calls.val, 2)

  // 8. RAW streaming pass-through upload & download
  let upload_stream = @http.ByteStream::from_chunks([b"hello-", b"stream"])
  let p_raw = app_v2.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/service-proxy/erp-svc/by-key/stream-data",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
        ("content-type", "application/octet-stream"),
      ]),
      body=@http.Body::Stream(upload_stream),
    ),
  )
  assert_eq(p_raw.status, 200)
  assert_eq(p_raw.headers.get("x-proxy-response-mode"), Some("RAW"))
  assert_eq(p_raw.headers.get("x-proxy-cache"), Some("BYPASS"))
  assert_eq(p_raw.headers.get("x-proxy-upstream-status"), Some("200"))
  assert_false(p_raw.headers.has("keep-alive"))
  assert_eq(seen_upload_body.val, "hello-stream")
  assert_eq(p_raw.body.read_all_bytes(), b"part-1:part-2")

  // 9. Debug context endpoint
  let dbg_ctx = admin_v2.get(
    "/api/v1/service-center/endpoints/\{ep_get.id}/debug-context",
  )
  assert_eq(dbg_ctx.status, 200)
  let dbg : @service_center.ProxyDebugContextResp = @json.from_json(
    @json.parse(dbg_ctx.body.read_all_text()),
  )
  assert_eq(dbg.service_code, "erp-svc")
  assert_eq(dbg.interface_code, "list-orders")
}

///|
async test "CA-03 & CA-05: proxy skips caching 4xx, enforces minimal header allowlist, and prevents cache key poisoning" {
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
  let ring = @security.AeadKeyRing::AeadKeyRing(
    primary_key_id="k1",
    primary_key=@config.Secret::Secret(Bytes::make(32, b'\x11')),
  )

  let ok_calls : Ref[Int32] = { val: 0, }
  let err_calls : Ref[Int32] = { val: 0, }
  let saw_spam_header : Ref[Bool] = { val: false, }
  let saw_ua_header : Ref[Bool] = { val: false, }

  let mock_http = @runtime.MockHttpClient::MockHttpClient(req => {
    if req.headers.has("x-spam-poison") {
      saw_spam_header.val = true
    }
    if req.headers.has("user-agent") {
      saw_ua_header.val = true
    }
    if req.url.path == "/v1/flaky-404" {
      err_calls.val = err_calls.val + 1
      @http.Response::text("missing-\{err_calls.val}", status=404)
    } else {
      ok_calls.val = ok_calls.val + 1
      @http.Response::Response(
        status=200,
        headers=@http.Headers::Headers(entries=[
          ("content-type", "application/json"),
        ]),
        body=@http.Body::Text("{\"call\":\{ok_calls.val}}"),
      )
    }
  })

  let kv = @runtime.MemoryKv::MemoryKv(clock~)
  let sessions = @security.TokenSessionManager::TokenSessionManager(kv~, clock~)
  let (admin_tok, _) = sessions.issue(subject="1", roles=["ROLE_SUPER_ADMIN"], permissions=[
    "*",
  ])
  let sc_ctx = @service_center.ServiceCenterContext::ServiceCenterContext(
    db=handle.db,
    ids~,
    clock~,
    keyring=ring,
    http_client=mock_http,
    require_auth=true,
  )
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(
      @security.TokenSessionBundle::TokenSessionBundle(manager=sessions),
    )
  let api = @ciallo.App::App(clock~)
  @service_center.mount_service_center_routes(api, sc_ctx)
  let mounted = app.mount("/api/v1", api)
  let admin = @testing.TestClient::TestClient(mounted).with_bearer(admin_tok)

  // CA-03: non-standard IPv4 & expanded IPv6 SSRF rejected at service creation
  for
    bad_url in [
      "http://2130706433", "http://0x7f000001", "http://0177.0.0.1", "http://127.1",
      "http://[0:0:0:0:0:ffff:7f00:1]", "http://[0000::1]",
    ] {
    let r = admin.post_json(
      "/api/v1/service-center/services",
      @json.Json::object(
        Map([
          ("serviceCode", @json.Json::string("bad-svc")),
          ("serviceName", @json.Json::string("Bad")),
          ("serviceType", @json.Json::string("BUSINESS")),
          ("baseUrl", @json.Json::string(bad_url)),
        ]),
      ),
    )
    assert_eq(r.status, 400)
  }

  let svc_resp = admin.post_json(
    "/api/v1/service-center/services",
    @json.parse(
      "{\"serviceCode\":\"cache-svc\",\"serviceName\":\"Cache Svc\",\"serviceType\":\"BUSINESS\",\"baseUrl\":\"https://api.example.com\"}",
    ),
  )
  assert_eq(svc_resp.status, 201)
  let svc : @service_center.ProxyServiceDetail = @json.from_json(
    @json.parse(svc_resp.body.read_all_text()),
  )

  assert_eq(
    admin.post_json(
      "/api/v1/service-center/endpoints",
      @json.parse(
        "{\"serviceId\":\"\{svc.id}\",\"interfaceCode\":\"ok-ep\",\"interfaceName\":\"OK\",\"httpMethod\":\"GET\",\"routePath\":\"/ok\",\"upstreamPath\":\"/v1/ok\",\"responseMode\":\"RAW\",\"invokePermission\":\"cache:read\",\"cachePolicyJson\":\"{\\\"enabled\\\":true,\\\"ttlMs\\\":60000}\"}",
      ),
    ).status,
    201,
  )
  assert_eq(
    admin.post_json(
      "/api/v1/service-center/endpoints",
      @json.parse(
        "{\"serviceId\":\"\{svc.id}\",\"interfaceCode\":\"err-ep\",\"interfaceName\":\"404\",\"httpMethod\":\"GET\",\"routePath\":\"/flaky\",\"upstreamPath\":\"/v1/flaky-404\",\"responseMode\":\"RAW\",\"invokePermission\":\"cache:read\",\"cachePolicyJson\":\"{\\\"enabled\\\":true,\\\"ttlMs\\\":60000}\"}",
      ),
    ).status,
    201,
  )

  // CA-05: 404 MUST NOT be cached; two requests hit upstream twice with BYPASS
  let r404_1 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/cache-svc/by-key/err-ep",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
      ]),
    ),
  )
  assert_eq(r404_1.status, 404)
  assert_eq(r404_1.headers.get("x-proxy-cache"), Some("BYPASS"))
  let r404_2 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/cache-svc/by-key/err-ep",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
      ]),
    ),
  )
  assert_eq(r404_2.status, 404)
  assert_eq(err_calls.val, 2)

  // CA-05: Varying User-Agent and X-Spam-Poison neither forward upstream nor poison cache key
  let ok1 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/cache-svc/by-key/ok-ep",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
        ("user-agent", "Bot-A"),
        ("x-spam-poison", "one"),
      ]),
    ),
  )
  assert_eq(ok1.status, 200)
  assert_eq(ok1.headers.get("x-proxy-cache"), Some("MISS"))
  let ok2 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/service-proxy/cache-svc/by-key/ok-ep",
      headers=@http.Headers::Headers(entries=[
        ("authorization", "Bearer \{admin_tok}"),
        ("user-agent", "Bot-B"),
        ("x-spam-poison", "two"),
      ]),
    ),
  )
  assert_eq(ok2.status, 200)
  assert_eq(ok2.headers.get("x-proxy-cache"), Some("HIT"))
  assert_eq(ok_calls.val, 1)
  assert_false(saw_spam_header.val)
  assert_false(saw_ua_header.val)

  // CA-03: Service creation rejects percent-encoded/fullwidth SSRF hosts & query/fragment in baseUrl
  for
    bad_base in [
      "http://127.0.0.%31:8080", "http://local%68ost:8080", "http://１２７．０．０．１:8080",
      "https://api.example.com/v1?x=1", "https://api.example.com/v1#frag",
    ] {
    let r = admin.post_json(
      "/api/v1/service-center/services",
      Json::object(
        Map([
          ("serviceCode", Json::string("bad-ssrf")),
          ("serviceName", Json::string("Bad SSRF")),
          ("serviceType", Json::string("REST")),
          ("baseUrl", Json::string(bad_base)),
        ]),
      ),
    )
    assert_eq(r.status, 400)
  }
}
