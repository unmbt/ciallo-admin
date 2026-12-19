///|
fn json_str(body : String, key : String) -> String raise {
  match @json.parse(body) {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => fail("missing string '\{key}' in: \{body}")
      }
    _ => fail("expected JSON object: \{body}")
  }
}

///|
fn json_bool(body : String, key : String) -> Bool raise {
  match @json.parse(body) {
    Object(m) =>
      match m.get(key) {
        Some(True) => true
        Some(False) => false
        _ => fail("missing bool '\{key}' in: \{body}")
      }
    _ => fail("expected JSON object: \{body}")
  }
}

///|
async fn login_client(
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
  let token = json_str(resp.body.read_all_text(), "token")
  @testing.TestClient::TestClient(app).with_bearer(token)
}

///|
async fn open_safe_auth(
  client : @testing.TestClient,
  password : String,
) -> Unit {
  let resp = client.post_json(
    "/api/v1/auth/open-safe",
    Json::object(Map([("password", Json::string(password))])),
  )
  assert_eq(resp.status, 204)
}

///|
async fn upload_multipart(
  app : @ciallo.App,
  bearer : String,
  filename : String,
  content_type : String,
  bytes : Bytes,
  storage_id? : String,
) -> @http.Response {
  let form = @http.FormData::FormData()
  match storage_id {
    Some(sid) => form.append_text("storageId", sid)
    None => ()
  }
  form.append_file("file", filename~, content_type~, bytes~)
  let (ct_hdr, body_bytes) = form.encode_multipart()
  let headers = @http.Headers::Headers()
  headers.set("authorization", "Bearer \{bearer}")
  headers.set("content-type", ct_hdr)
  app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/files/upload",
      headers~,
      body=@http.Body::Bytes(body_bytes),
    ),
  )
}

///|
struct MockS3Obj {
  content_type : String
  data : Bytes
}

///|
struct MockS3Client {
  objects : Map[String, MockS3Obj]
  mut put_count : Int32
  mut get_count : Int32
  mut del_count : Int32
}

///|
fn MockS3Client::MockS3Client() -> MockS3Client {
  { objects: Map([]), put_count: 0, get_count: 0, del_count: 0, }
}

///|
async fn MockS3Client::handle(
  self : MockS3Client,
  req : @http.Request,
  opts : @runtime.HttpSendOptions,
) -> @http.Response raise @runtime.RuntimeError {
  let auth = req.header("authorization").unwrap_or("")
  if !auth.has_prefix("AWS4-HMAC-SHA256 ") {
    return @http.Response::empty(status=403)
  }
  let key = req.url.path
  match req.meth {
    @http.Method::Put => {
      self.put_count += 1
      let data = req.body.read_all_bytes() catch {
        err =>
          raise @runtime.RuntimeError::IoFailure(
            "mock s3 read err: \{(err : Error).to_string()}",
          )
      }
      let ct = req.header("content-type").unwrap_or("application/octet-stream")
      self.objects[key] = { content_type: ct, data, }
      let h = @http.Headers::Headers()
      h.set("etag", "\"s3-\{data.length()}\"")
      @http.Response::Response(status=200, headers=h, body=@http.Body::Empty)
    }
    @http.Method::Get => {
      self.get_count += 1
      match self.objects.get(key) {
        None => @http.Response::empty(status=404)
        Some(obj) => {
          let total = obj.data.length().to_int64()
          let h = @http.Headers::Headers()
          h.set("content-type", obj.content_type)
          let (status, slice) = match req.header("range") {
            Some(rh) =>
              match @http.parse_byte_range(rh, total) {
                @http.RangeResult::Single(r) => {
                  h.set("content-range", r.to_content_range_header(total))
                  h.set("content-length", r.length().to_string())
                  (
                    206,
                    obj.data[r.start.to_int():r.end.to_int() + 1].to_owned(),
                  )
                }
                _ => {
                  h.set("content-length", total.to_string())
                  (200, obj.data)
                }
              }
            None => {
              h.set("content-length", total.to_string())
              (200, obj.data)
            }
          }
          let body = if opts.stream_response {
            @http.Body::Stream(@http.ByteStream::from_chunks([slice]))
          } else {
            @http.Body::Bytes(slice)
          }
          @http.Response::Response(status~, headers=h, body~)
        }
      }
    }
    @http.Method::Head =>
      match self.objects.get(key) {
        None => @http.Response::empty(status=404)
        Some(obj) => {
          let h = @http.Headers::Headers()
          h.set("content-type", obj.content_type)
          h.set("content-length", obj.data.length().to_string())
          @http.Response::Response(
            status=200,
            headers=h,
            body=@http.Body::Empty,
          )
        }
      }
    @http.Method::Delete => {
      self.del_count += 1
      self.objects.remove(key)
      @http.Response::empty(status=204)
    }
    _ => @http.Response::empty(status=405)
  }
}

///|
impl @runtime.HttpClient for MockS3Client with fn send(self, req) -> @http.Response raise @runtime.RuntimeError {
  self.handle(req, @runtime.HttpSendOptions::HttpSendOptions())
}

///|
impl @runtime.HttpClient for MockS3Client with fn send_with_options(
  self,
  req,
  opts,
) -> @http.Response raise @runtime.RuntimeError {
  self.handle(req, opts)
}

///|
async test "File & Storage E2E: storage CRUD + AEAD secrets, default switch, multi-instance upload/download/delete, Range 206/416/304, XSS-safe preview, and RBAC permissions" {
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
  let ids = @common.IdFactory::IdFactory(worker_id=2, now_ms=() => {
    @runtime.Clock::now_ms(clock)
  })
  let auth_ctx = @auth.AuthContext::AuthContext(
    db=handle.db,
    sessions~,
    ids~,
    clock~,
  )
  let keyring = @security.AeadKeyRing::AeadKeyRing(
    primary_key_id="k1",
    primary_key=@config.Secret::Secret(Bytes::make(32, b'\x42')),
  )
  let mock_s3 = MockS3Client::MockS3Client()
  let storage_svc = @file.StorageService::StorageService(
    db=handle.db,
    ids~,
    clock~,
    keyring~,
    http_client=mock_s3 as &@runtime.HttpClient,
  )
  let file_ctx = @file.FileContext::FileContext(
    db=handle.db,
    ids~,
    clock~,
    storage=storage_svc,
  )

  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .on_error(@blob.blob_error_mapper)
    .use_bundle(@auth.build_token_session_bundle(db=handle.db, sessions~))
  let api = @ciallo.App::App(clock~)
  @auth.mount_auth_routes(api, auth_ctx)
  @file.mount_file_routes(api, file_ctx)
  let mounted = app.mount("/api/v1", api)

  // Unauthenticated access rejected with 401
  let anon = @testing.TestClient::TestClient(mounted)
  assert_eq(anon.get("/api/v1/system/files").status, 401)
  assert_eq(anon.get("/api/v1/system/files/storages").status, 401)

  // Create unprivileged user "bob" in DB directly to test permission guards
  let bob_pw = @auth.hash_password("bob123")
  ignore(
    @orm_query.raw_exec(
      handle.db,
      "INSERT INTO sys_user (id, user_name, nick_name, status, is_admin, gender, password_hash, deleted, created_at, updated_at) VALUES (9001, 'bob', 'Bob', 1, 0, 0, :pw, 0, 1750000000000, 1750000000000)",
      params=[("pw", @orm_schema.SqlValue::Text(bob_pw))],
    ),
  )
  let bob = login_client(mounted, "bob", "bob123")
  assert_eq(bob.get("/api/v1/system/files").status, 403)
  assert_eq(bob.get("/api/v1/system/files/storages").status, 403)
  assert_eq(
    bob.put_json(
      "/api/v1/system/files/storages/local-default/default",
      Json::object(Map([])),
    ).status,
    403,
  )

  // Login as admin (has all permissions)
  let admin_login = @testing.TestClient::TestClient(mounted).post_json(
    "/api/v1/auth/login",
    Json::object(
      Map([
        ("userName", Json::string("admin")),
        ("password", Json::string("admin123")),
      ]),
    ),
  )
  assert_eq(admin_login.status, 200)
  let admin_token = json_str(admin_login.body.read_all_text(), "token")
  let admin = @testing.TestClient::TestClient(mounted).with_bearer(admin_token)

  // 1. List seeded storage instances -> contains local-default
  let list0 = admin.get("/api/v1/system/files/storages")
  assert_eq(list0.status, 200)
  assert_true(list0.body.read_all_text().contains("local-default"))

  // 2. Upsert storage without SafeAuth -> 403 SAFE_AUTH_REQUIRED
  let no_safe = admin.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("mem-primary")),
        ("storageName", Json::string("Memory Primary")),
        ("provider", Json::string("MEMORY")),
        ("isDefault", Json::boolean(true)),
        ("configJson", Json::string("{\"maxBytes\":10485760}")),
      ]),
    ),
  )
  assert_eq(no_safe.status, 403)
  assert_true(no_safe.body.read_all_text().contains("SAFE_AUTH_REQUIRED"))

  // Open SafeAuth and create mem-primary as default
  open_safe_auth(admin, "admin123")
  let up_mem = admin.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("mem-primary")),
        ("storageName", Json::string("Memory Primary")),
        ("provider", Json::string("MEMORY")),
        ("isDefault", Json::boolean(true)),
        ("configJson", Json::string("{\"maxBytes\":10485760}")),
      ]),
    ),
  )
  assert_eq(up_mem.status, 200)
  let up_mem_body = up_mem.body.read_all_text()
  assert_eq(json_str(up_mem_body, "storageId"), "mem-primary")
  assert_eq(json_bool(up_mem_body, "isDefault"), true)

  // 3. Create S3 storage instance (secretAccessKey encrypted via AeadKeyRing at rest, never returned)
  open_safe_auth(admin, "admin123")
  let up_s3 = admin.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("s3-archive")),
        ("storageName", Json::string("S3 Archive")),
        ("provider", Json::string("S3")),
        ("isDefault", Json::boolean(false)),
        (
          "configJson",
          Json::string(
            "{\"endpoint\":\"http://127.0.0.1:9000\",\"region\":\"us-east-1\",\"bucket\":\"admin-files\",\"accessKeyId\":\"AKIAEXAMPLE\",\"pathStyle\":true}",
          ),
        ),
        ("secretAccessKey", Json::string("TOP_SECRET_S3_KEY_999")),
      ]),
    ),
  )
  assert_eq(up_s3.status, 200)
  let up_s3_body = up_s3.body.read_all_text()
  assert_eq(json_bool(up_s3_body, "hasSecrets"), true)
  assert_false(up_s3_body.contains("TOP_SECRET_S3_KEY_999"))

  // Verify DB stores AEAD v1:k1:... ciphertext, never plaintext
  let secret_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    handle.db,
    "SELECT secrets_ciphertext FROM sys_storage_instance WHERE storage_id = 's3-archive'",
  )
  let stored_ct : String = secret_rows[0].decode_by_name("secrets_ciphertext")
  assert_true(stored_ct.has_prefix("v1:k1:"))
  assert_false(stored_ct.contains("TOP_SECRET_S3_KEY_999"))

  // 4. Upload file A into current default ("mem-primary")
  let txt_bytes = b"hello ciallo-admin streaming storage!"
  let up_a = upload_multipart(
    mounted, admin_token, "notes.txt", "text/plain", txt_bytes,
  )
  assert_eq(up_a.status, 201)
  let up_a_body = up_a.body.read_all_text()
  let file_a_id = json_str(up_a_body, "id")
  let file_a_sha = json_str(up_a_body, "sha256")
  assert_eq(json_str(up_a_body, "storageId"), "mem-primary")
  assert_eq(file_a_sha, @crypto.sha256_hex(txt_bytes[:]))

  // 5. Switch default storage to "s3-archive" (CA-07: requires SafeAuth)
  let sw_denied = admin.put_json(
    "/api/v1/system/files/storages/s3-archive/default",
    Json::object(Map([])),
  )
  assert_eq(sw_denied.status, 403)
  open_safe_auth(admin, "admin123")
  let sw = admin.put_json(
    "/api/v1/system/files/storages/s3-archive/default",
    Json::object(Map([])),
  )
  assert_eq(sw.status, 204)

  // 6. Upload 80KiB video.mp4 -> automatically goes to new default "s3-archive" via S3BlobStore!
  let video_bytes = Bytes::makei(80_000, i => ((i * 29 + 3) & 0xFF).to_byte())
  let up_b = upload_multipart(
    mounted, admin_token, "demo.mp4", "video/mp4", video_bytes,
  )
  assert_eq(up_b.status, 201)
  let up_b_body = up_b.body.read_all_text()
  let file_b_id = json_str(up_b_body, "id")
  let file_b_sha = json_str(up_b_body, "sha256")
  assert_eq(json_str(up_b_body, "storageId"), "s3-archive")
  assert_eq(file_b_sha, @crypto.sha256_hex(video_bytes[:]))
  assert_eq(mock_s3.put_count, 1)

  // 7. Page query, detail, and batch query
  let pg_all = admin.get("/api/v1/system/files?pageNum=1&pageSize=10")
  assert_eq(pg_all.status, 200)
  let pg_body = pg_all.body.read_all_text()
  assert_true(pg_body.contains("notes.txt"))
  assert_true(pg_body.contains("demo.mp4"))

  let pg_s3 = admin.get("/api/v1/system/files?storageId=s3-archive")
  assert_eq(pg_s3.status, 200)
  let pg_s3_body = pg_s3.body.read_all_text()
  assert_true(pg_s3_body.contains("demo.mp4"))
  assert_false(pg_s3_body.contains("notes.txt"))

  // CA-02 IDOR check: normal user (bob) without `system:file:query` MUST be denied admin's files
  assert_eq(bob.get("/api/v1/system/files/\{file_a_id}").status, 403)
  assert_eq(bob.get("/api/v1/system/files/\{file_a_id}/preview").status, 403)
  assert_eq(bob.get("/api/v1/system/files/\{file_a_id}/download").status, 403)
  let bob_batch_denied = bob.post_json(
    "/api/v1/system/files/batch",
    Json::object(
      Map([
        ("ids", Json::array([Json::string(file_a_id), Json::string(file_b_id)])),
      ]),
    ),
  )
  assert_eq(bob_batch_denied.status, 403)

  // Bob CAN read/preview/download/batch a file owned by himself (`created_by == "9001"`), without `system:file:query`
  ignore(
    storage_svc
    .resolve_store("mem-primary")
    .put(
      key="2025/06/900101.txt",
      data=b"bob private notes",
      content_type="text/plain",
    ),
  )
  let bob_sha = @crypto.sha256_hex(b"bob private notes"[:])
  ignore(
    @orm_query.raw_exec(
      handle.db,
      "INSERT INTO sys_file (id, storage_id, object_id, original_filename, size, content_type, sha256, deleted, created_at, updated_at, created_by, updated_by) VALUES (900101, 'mem-primary', '2025/06/900101.txt', 'bob-own.txt', 17, 'text/plain', :sha, 0, 1750000000000, 1750000000000, '9001', '9001')",
      params=[("sha", @orm_schema.SqlValue::Text(bob_sha))],
    ),
  )
  let bob_file_id = "900101"
  assert_eq(bob.get("/api/v1/system/files/\{bob_file_id}").status, 200)
  assert_eq(bob.get("/api/v1/system/files/\{bob_file_id}/preview").status, 200)
  assert_eq(bob.get("/api/v1/system/files/\{bob_file_id}/download").status, 200)
  let bob_own_batch = bob.post_json(
    "/api/v1/system/files/batch",
    Json::object(Map([("ids", Json::array([Json::string(bob_file_id)]))])),
  )
  assert_eq(bob_own_batch.status, 200)
  assert_true(bob_own_batch.body.read_all_text().contains("bob-own.txt"))
  assert_eq(admin.delete("/api/v1/system/files/\{bob_file_id}").status, 204)

  let admin_batch_resp = admin.post_json(
    "/api/v1/system/files/batch",
    Json::object(
      Map([
        ("ids", Json::array([Json::string(file_a_id), Json::string(file_b_id)])),
      ]),
    ),
  )
  assert_eq(admin_batch_resp.status, 200)
  assert_true(admin_batch_resp.body.read_all_text().contains("demo.mp4"))

  // 8. Historical file A still downloads cleanly from "mem-primary" even though default is now "s3-archive"
  let dl_a = admin.get("/api/v1/system/files/\{file_a_id}/download")
  assert_eq(dl_a.status, 200)
  assert_eq(dl_a.body.read_all_bytes(), txt_bytes)
  assert_true(
    dl_a.headers
    .get("content-disposition")
    .unwrap_or("")
    .has_prefix("attachment"),
  )

  // 9. RFC 9110 Range 206 / 416 / 304 preview on S3 file B
  let h206 = @http.Headers::Headers()
  h206.set("authorization", "Bearer \{admin_token}")
  h206.set("range", "bytes=100-199")
  let r206 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/files/\{file_b_id}/preview",
      headers=h206,
    ),
  )
  assert_eq(r206.status, 206)
  assert_eq(r206.headers.get("content-range"), Some("bytes 100-199/80000"))
  assert_eq(r206.headers.get("accept-ranges"), Some("bytes"))
  assert_eq(r206.headers.get("x-content-type-options"), Some("nosniff"))
  assert_true(
    r206.headers.get("content-disposition").unwrap_or("").has_prefix("inline"),
  )
  assert_eq(r206.body.read_all_bytes(), video_bytes[100:200].to_owned())

  // 416 Range Not Satisfiable
  let h416 = @http.Headers::Headers()
  h416.set("authorization", "Bearer \{admin_token}")
  h416.set("range", "bytes=999999-")
  let r416 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/files/\{file_b_id}/preview",
      headers=h416,
    ),
  )
  assert_eq(r416.status, 416)
  assert_eq(r416.headers.get("content-range"), Some("bytes */80000"))

  // 304 Not Modified via If-None-Match (does not hit S3 GET)
  let gets_before_304 = mock_s3.get_count
  let h304 = @http.Headers::Headers()
  h304.set("authorization", "Bearer \{admin_token}")
  h304.set("if-none-match", "\"\{file_b_sha}\"")
  let r304 = mounted.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/files/\{file_b_id}/preview",
      headers=h304,
    ),
  )
  assert_eq(r304.status, 304)
  assert_eq(mock_s3.get_count, gets_before_304)

  // 10. Unsafe MIME (text/html) preview MUST force attachment (never inline XSS)
  let up_html = upload_multipart(
    mounted, admin_token, "xss.html", "text/html", b"<script>alert(1)</script>",
  )
  assert_eq(up_html.status, 201)
  let html_id = json_str(up_html.body.read_all_text(), "id")
  let prev_html = admin.get("/api/v1/system/files/\{html_id}/preview")
  assert_eq(prev_html.status, 200)
  assert_eq(prev_html.headers.get("x-content-type-options"), Some("nosniff"))
  assert_true(
    prev_html.headers
    .get("content-disposition")
    .unwrap_or("")
    .has_prefix("attachment"),
  )

  // 11. Cannot delete storage instance still referenced by active file -> 409 REFERENCE_EXISTS
  open_safe_auth(admin, "admin123")
  let del_busy = admin.delete("/api/v1/system/files/storages/mem-primary")
  assert_eq(del_busy.status, 409)
  assert_true(del_busy.body.read_all_text().contains("REFERENCE_EXISTS"))

  // Cannot delete active default storage -> 409 CONFLICT
  open_safe_auth(admin, "admin123")
  let del_def = admin.delete("/api/v1/system/files/storages/s3-archive")
  assert_eq(del_def.status, 409)

  // 12. Bob cannot delete file -> 403; admin deletes file A and file B (verifies S3 delete too)
  assert_eq(bob.delete("/api/v1/system/files/\{file_a_id}").status, 403)
  assert_eq(admin.delete("/api/v1/system/files/\{file_a_id}").status, 204)
  assert_eq(admin.get("/api/v1/system/files/\{file_a_id}").status, 404)
  assert_eq(admin.delete("/api/v1/system/files/\{file_b_id}").status, 204)
  assert_eq(mock_s3.del_count, 1)

  // Now mem-primary has 0 active files -> deleting it succeeds with SafeAuth!
  open_safe_auth(admin, "admin123")
  assert_eq(
    admin.delete("/api/v1/system/files/storages/mem-primary").status,
    204,
  )

  // CA-06: Storage upsert preserves existing status=0 when omitted
  open_safe_auth(admin, "admin123")
  let dis_st = admin.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("mem-disabled")),
        ("storageName", Json::string("Disabled Mem")),
        ("provider", Json::string("MEMORY")),
        ("configJson", Json::string("{}")),
        ("status", Json::number(0.0)),
      ]),
    ),
  )
  assert_eq(dis_st.status, 200)
  open_safe_auth(admin, "admin123")
  let dis_st_upd = admin.post_json(
    "/api/v1/system/files/storages",
    Json::object(
      Map([
        ("storageId", Json::string("mem-disabled")),
        ("storageName", Json::string("Disabled Mem Renamed")),
        ("provider", Json::string("MEMORY")),
        ("configJson", Json::string("{}")),
      ]),
    ),
  )
  assert_eq(dis_st_upd.status, 200)
  let dis_st_body = dis_st_upd.body.read_all_text()
  assert_true(dis_st_body.contains("\"status\":0"))

  // CA-07: StorageService preserves local_default_root override across sync_from_db()
  let custom_svc = @file.StorageService::StorageService(
    db=handle.db,
    ids~,
    clock~,
    keyring~,
    local_default_root="./custom-uploads-root",
  )
  assert_eq(custom_svc.effective_local_default_root(), "./custom-uploads-root")
  custom_svc.sync_from_db()
  custom_svc.sync_from_db()
  assert_eq(custom_svc.effective_local_default_root(), "./custom-uploads-root")
  ignore(custom_svc.resolve_store("local-default"))
  let default_svc = @file.StorageService::StorageService(
    db=handle.db,
    ids~,
    clock~,
    keyring~,
  )
  assert_eq(default_svc.effective_local_default_root(), "./data/uploads")
}
