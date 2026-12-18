///|
fn push_le16(buf : Buffer, v : Int32) -> Unit {
  buf.write_byte((v & 0xFF).to_byte())
  buf.write_byte(((v >> 8) & 0xFF).to_byte())
}

///|
fn push_le32(buf : Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
}

///|
/// Builds a minimal valid ZIP archive with DEFLATE-compressed (method 8) entries.
fn build_deflate_zip(entries : Array[(String, Bytes)]) -> Bytes {
  let out = Buffer()
  let cd = Buffer()
  for pair in entries {
    let name_bytes = @utf8.encode(pair.0)
    let raw = pair.1
    let compressed = @compress_codec.deflate_raw(raw[:])
    let crc = @compress_codec.crc32(raw[:])
    let local_offset = out.length().reinterpret_as_uint()
    // Local file header (0x04034b50)
    push_le32(out, 0x04034b50U)
    push_le16(out, 20) // version needed
    push_le16(out, 0) // flags
    push_le16(out, 8) // method = DEFLATE
    push_le16(out, 0) // mod time
    push_le16(out, 0) // mod date
    push_le32(out, crc)
    push_le32(out, compressed.length().reinterpret_as_uint())
    push_le32(out, raw.length().reinterpret_as_uint())
    push_le16(out, name_bytes.length())
    push_le16(out, 0) // extra len
    out.write_bytesview(name_bytes[:])
    out.write_bytesview(compressed[:])

    // Central directory header (0x02014b50)
    push_le32(cd, 0x02014b50U)
    push_le16(cd, 20) // version made by
    push_le16(cd, 20) // version needed
    push_le16(cd, 0) // flags
    push_le16(cd, 8) // method = DEFLATE
    push_le16(cd, 0)
    push_le16(cd, 0)
    push_le32(cd, crc)
    push_le32(cd, compressed.length().reinterpret_as_uint())
    push_le32(cd, raw.length().reinterpret_as_uint())
    push_le16(cd, name_bytes.length())
    push_le16(cd, 0) // extra len
    push_le16(cd, 0) // comment len
    push_le16(cd, 0) // disk start
    push_le16(cd, 0) // internal attrs
    push_le32(cd, 0U) // external attrs
    push_le32(cd, local_offset)
    cd.write_bytesview(name_bytes[:])
  }
  let cd_offset = out.length().reinterpret_as_uint()
  let cd_bytes = cd.to_bytes()
  out.write_bytesview(cd_bytes[:])
  // End of Central Directory (0x06054b50)
  push_le32(out, 0x06054b50U)
  push_le16(out, 0) // disk no
  push_le16(out, 0) // cd start disk
  push_le16(out, entries.length())
  push_le16(out, entries.length())
  push_le32(out, cd_bytes.length().reinterpret_as_uint())
  push_le32(out, cd_offset)
  push_le16(out, 0) // comment len
  out.to_bytes()
}

///|
fn build_multipart_upload(
  filename : String,
  content_type : String,
  payload : Bytes,
) -> (@http.Headers, @http.Body) {
  let boundary = "CialloRegionBoundary7788"
  let buf = Buffer()
  buf.write_bytesview(
    @utf8.encode(
      "--\{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\{filename}\"\r\nContent-Type: \{content_type}\r\n\r\n",
    )[:],
  )
  buf.write_bytesview(payload[:])
  buf.write_bytesview(@utf8.encode("\r\n--\{boundary}--\r\n")[:])
  let headers = @http.Headers::Headers(entries=[
    ("content-type", "multipart/form-data; boundary=\{boundary}"),
  ])
  (headers, @http.Body::Bytes(buf.to_bytes()))
}

///|
async fn setup_region_test_app(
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
  let id_factory = @common.IdFactory::IdFactory(worker_id=3, now_ms=() => {
    clock.now_ms()
  })
  let app = @ciallo.App::App(clock~)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(@security.TokenSessionBundle::TokenSessionBundle(manager=mgr))
  let api = @ciallo.App::App(clock~)
  @region.mount_region_routes(
    api,
    @region.RegionContext::RegionContext(db=handle.db, id_factory~, clock~),
  )
  (app.mount("/api/v1", api), handle, token)
}

///|
fn json_auth_headers(token : String) -> @http.Headers {
  @http.Headers::Headers(entries=[
    ("authorization", "Bearer \{token}"),
    ("content-type", "application/json"),
  ])
}

///|
async test "region CRUD, closure ancestors/descendants, subtree move, effective cascade, and lookup" {
  let all_perms = [
    "system:region:query", "system:region:create", "system:region:update", "system:region:delete",
    "system:region:changeStatus", "system:region:move", "system:region:import",
  ]
  let (app, handle, token) = setup_region_test_app(all_perms)
  defer @async.protect_from_cancel(() => handle.close())

  // 1. Create Province (level 1), two Cities (level 2), County (level 3), Town (level 4)
  let mk_region = async fn(body : String) -> @common.RegionItem {
    let resp = app.fetch(
      @http.Request::Request(
        meth=@http.Method::Post,
        url="http://localhost/api/v1/system/regions",
        headers=json_auth_headers(token),
        body=@http.Body::Text(body),
      ),
    )
    assert_eq(resp.status, 201)
    @json.from_json(@json.parse(resp.body.read_all_text()))
  }
  let prov = mk_region(
    "{\"code\":\"330000\",\"name\":\"Zhejiang\",\"level\":1,\"status\":1,\"sortOrder\":1}",
  )
  let city_a = mk_region(
    "{\"parentId\":\"\{prov.id}\",\"code\":\"330100\",\"name\":\"Hangzhou\",\"level\":2,\"status\":1,\"sortOrder\":1}",
  )
  let city_b = mk_region(
    "{\"parentId\":\"\{prov.id}\",\"code\":\"330200\",\"name\":\"Ningbo\",\"level\":2,\"status\":1,\"sortOrder\":2}",
  )
  let county = mk_region(
    "{\"parentId\":\"\{city_a.id}\",\"code\":\"330106\",\"name\":\"Xihu\",\"level\":3,\"status\":1,\"sortOrder\":1}",
  )
  let town = mk_region(
    "{\"parentId\":\"\{county.id}\",\"code\":\"330106001\",\"name\":\"Beishan\",\"level\":4,\"status\":1,\"sortOrder\":1}",
  )
  assert_true(town.effective)

  // Invalid code length for level 4 (6 digits instead of 9) -> 400
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Post,
        url="http://localhost/api/v1/system/regions",
        headers=json_auth_headers(token),
        body=@http.Body::Text(
          "{\"parentId\":\"\{county.id}\",\"code\":\"330199\",\"name\":\"BadTown\",\"level\":4,\"status\":0}",
        ),
      ),
    ).status,
    400,
  )

  // 2. Ancestors of town via sys_region_closure -> [prov, city_a, county, town]
  let anc_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/regions/\{town.id}/ancestors",
      headers=json_auth_headers(token),
    ),
  )
  assert_eq(anc_resp.status, 200)
  let anc : Array[@common.RegionItem] = @json.from_json(
    @json.parse(anc_resp.body.read_all_text()),
  )
  assert_eq(anc.length(), 4)
  assert_eq(anc[0].code, "330000")
  assert_eq(anc[1].code, "330100")
  assert_eq(anc[2].code, "330106")
  assert_eq(anc[3].code, "330106001")

  // 3. Move county (and its child town!) from city_a -> city_b, recomputing sys_region_closure
  let move_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Put,
      url="http://localhost/api/v1/system/regions/\{county.id}/parent",
      headers=json_auth_headers(token),
      body=@http.Body::Text("{\"version\":\"1\",\"parentId\":\"\{city_b.id}\"}"),
    ),
  )
  assert_eq(move_resp.status, 200)
  let anc_after : Array[@common.RegionItem] = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Get,
          url="http://localhost/api/v1/system/regions/\{town.id}/ancestors",
          headers=json_auth_headers(token),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(anc_after.length(), 4)
  assert_eq(anc_after[1].code, "330200")

  // Page by ancestorId=city_b returns city_b + county + town (3 nodes); city_a now has only itself (1 node)
  let page_b : @common.PageResult[@common.RegionItem] = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Get,
          url="http://localhost/api/v1/system/regions?ancestorId=\{city_b.id}",
          headers=json_auth_headers(token),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(page_b.total_count, 3L)

  // 4. Disable city_b -> cascades effective=false to county & town; lookup hides disabled subtree
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Put,
        url="http://localhost/api/v1/system/regions/\{city_b.id}/status",
        headers=json_auth_headers(token),
        body=@http.Body::Text("{\"version\":\"1\",\"status\":0}"),
      ),
    ).status,
    200,
  )
  let lookup_res : Array[@common.RegionLookupItem] = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Post,
          url="http://localhost/api/v1/lookup/regions/resolve",
          headers=json_auth_headers(token),
          body=@http.Body::Text(
            "{\"ids\":[\"\{prov.id}\",\"\{city_a.id}\",\"\{town.id}\"]}",
          ),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(lookup_res.length(), 2) // town excluded because city_b is disabled

  // 5. Delete county blocked by child town (409 REFERENCE_EXISTS); delete town succeeds (204)
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Delete,
        url="http://localhost/api/v1/system/regions/\{county.id}?version=2",
        headers=json_auth_headers(token),
      ),
    ).status,
    409,
  )
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Delete,
        url="http://localhost/api/v1/system/regions/\{town.id}?version=1",
        headers=json_auth_headers(token),
      ),
    ).status,
    204,
  )
}

///|
async test "region streaming CSV and DEFLATE XLSX import preview, revalidate, confirm, closure publish, and zip-bomb rejection" {
  let all_perms = [
    "system:region:query", "system:region:create", "system:region:update", "system:region:delete",
    "system:region:changeStatus", "system:region:move", "system:region:import",
  ]
  let (app, handle, token) = setup_region_test_app(all_perms)
  defer @async.protect_from_cancel(() => handle.close())

  // 1. Download template.csv
  let tmpl = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Get,
      url="http://localhost/api/v1/system/regions/imports/template.csv",
      headers=json_auth_headers(token),
    ),
  )
  assert_eq(tmpl.status, 200)
  assert_true(
    tmpl.body
    .read_all_text()
    .contains("code,name,level,parentCode,status,sortOrder,remark"),
  )

  // 2. Upload CSV import -> PREVIEW_READY -> diff -> confirm -> verify live closure
  let csv_payload =
    #|code,name,level,parentCode,status,sortOrder,remark
    #|110000,Beijing,1,,1,1,Capital
    #|110101,Dongcheng,3,110000,1,1,Direct county
    #|110101001,Donghuamen,4,110101,1,1,Town
  let (csv_hdrs, csv_body) = build_multipart_upload(
    "regions.csv",
    "text/csv",
    @utf8.encode(csv_payload),
  )
  csv_hdrs.set("authorization", "Bearer \{token}")
  let up_csv = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/regions/imports",
      headers=csv_hdrs,
      body=csv_body,
    ),
  )
  assert_eq(up_csv.status, 201)
  let csv_job : @common.RegionImportJobView = @json.from_json(
    @json.parse(up_csv.body.read_all_text()),
  )
  assert_eq(csv_job.state, "PREVIEW_READY")
  assert_eq(csv_job.format, "CSV")
  assert_eq(csv_job.created_count, 3L)
  assert_eq(csv_job.error_count, 0L)

  // Inspect diff page
  let diff_page : @common.PageResult[@common.RegionImportDiffRow] = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Get,
          url="http://localhost/api/v1/system/regions/imports/\{csv_job.id}/diff",
          headers=json_auth_headers(token),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(diff_page.total_count, 3L)
  assert_eq(diff_page.records[0].action, "CREATE")

  // Concurrent live change bumps revision -> confirm rejects with 409 VERSION_CONFLICT -> revalidate -> confirm succeeds
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Post,
        url="http://localhost/api/v1/system/regions",
        headers=json_auth_headers(token),
        body=@http.Body::Text(
          "{\"code\":\"310000\",\"name\":\"Shanghai\",\"level\":1,\"status\":1,\"sortOrder\":2}",
        ),
      ),
    ).status,
    201,
  )
  assert_eq(
    app.fetch(
      @http.Request::Request(
        meth=@http.Method::Post,
        url="http://localhost/api/v1/system/regions/imports/\{csv_job.id}/confirm",
        headers=json_auth_headers(token),
        body=@http.Body::Text(
          "{\"previewVersion\":\"\{csv_job.preview_version}\"}",
        ),
      ),
    ).status,
    409,
  )
  let reval_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/regions/imports/\{csv_job.id}/revalidate",
      headers=json_auth_headers(token),
      body=@http.Body::Text("{}"),
    ),
  )
  assert_eq(reval_resp.status, 200)
  let reval_job : @common.RegionImportJobView = @json.from_json(
    @json.parse(reval_resp.body.read_all_text()),
  )
  assert_eq(reval_job.state, "PREVIEW_READY")
  assert_true(reval_job.preview_version > csv_job.preview_version)

  let confirm_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/regions/imports/\{csv_job.id}/confirm",
      headers=json_auth_headers(token),
      body=@http.Body::Text(
        "{\"previewVersion\":\"\{reval_job.preview_version}\"}",
      ),
    ),
  )
  assert_eq(confirm_resp.status, 200)
  let done_job : @common.RegionImportJobView = @json.from_json(
    @json.parse(confirm_resp.body.read_all_text()),
  )
  assert_eq(done_job.state, "SUCCESS")

  // 3. Streaming DEFLATE XLSX upload (sharedStrings + inlineStr + XML entities + UTF-8 Chinese)
  //    Updates Beijing (110000) and creates Guangdong (440000) -> Guangzhou (440100)
  let shared_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="12" uniqueCount="12">
    #|  <si><t>code</t></si>
    #|  <si><t>name</t></si>
    #|  <si><t>level</t></si>
    #|  <si><t>parentCode</t></si>
    #|  <si><t>status</t></si>
    #|  <si><t>sortOrder</t></si>
    #|  <si><t>remark</t></si>
    #|  <si><t>北京市</t></si>
    #|  <si><t>广东省</t></si>
    #|  <si><t>广州市 &amp; 珠三角</t></si>
    #|  <si><t>440000</t></si>
    #|  <si><t>440100</t></si>
    #|</sst>
  let sheet_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
    #|  <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c><c r="D1" t="s"><v>3</v></c><c r="E1" t="s"><v>4</v></c><c r="F1" t="s"><v>5</v></c><c r="G1" t="s"><v>6</v></c></row>
    #|  <row r="2"><c r="A2" t="inlineStr"><is><t>110000</t></is></c><c r="B2" t="s"><v>7</v></c><c r="C2"><v>1</v></c><c r="E2"><v>1</v></c><c r="F2"><v>1</v></c><c r="G2" t="inlineStr"><is><t>Updated via XLSX</t></is></c></row>
    #|  <row r="3"><c r="A3" t="s"><v>10</v></c><c r="B3" t="s"><v>8</v></c><c r="C3"><v>1</v></c><c r="E3"><v>1</v></c><c r="F3"><v>3</v></c></row>
    #|  <row r="4"><c r="A4" t="s"><v>11</v></c><c r="B4" t="s"><v>9</v></c><c r="C4"><v>2</v></c><c r="D4" t="s"><v>10</v></c><c r="E4"><v>1</v></c><c r="F4"><v>1</v></c></row>
    #|</sheetData></worksheet>
  let xlsx_bytes = build_deflate_zip([
    ("xl/sharedStrings.xml", @utf8.encode(shared_xml)),
    ("xl/worksheets/sheet1.xml", @utf8.encode(sheet_xml)),
  ])
  let (xlsx_hdrs, xlsx_body) = build_multipart_upload(
    "regions.xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    xlsx_bytes,
  )
  xlsx_hdrs.set("authorization", "Bearer \{token}")
  let up_xlsx = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/regions/imports",
      headers=xlsx_hdrs,
      body=xlsx_body,
    ),
  )
  assert_eq(up_xlsx.status, 201)
  let xlsx_job : @common.RegionImportJobView = @json.from_json(
    @json.parse(up_xlsx.body.read_all_text()),
  )
  assert_eq(xlsx_job.state, "PREVIEW_READY")
  assert_eq(xlsx_job.format, "XLSX")
  assert_eq(xlsx_job.created_count, 2L)
  assert_eq(xlsx_job.updated_count, 1L)
  assert_eq(xlsx_job.error_count, 0L)

  // Confirm XLSX import and verify Guangzhou appears in lookup with decoded '&' and closure ancestor Guangdong
  let confirm_xlsx = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/regions/imports/\{xlsx_job.id}/confirm",
      headers=json_auth_headers(token),
      body=@http.Body::Text(
        "{\"previewVersion\":\"\{xlsx_job.preview_version}\"}",
      ),
    ),
  )
  assert_eq(confirm_xlsx.status, 200)
  let gz_lookup : @common.PageResult[@common.RegionLookupItem] = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Get,
          url="http://localhost/api/v1/lookup/regions?keyword=440100",
          headers=json_auth_headers(token),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(gz_lookup.total_count, 1L)
  assert_eq(gz_lookup.records[0].name, "广州市 & 珠三角")

  // 4. Zip-bomb XLSX (250 KiB repeated 'A' -> ratio > 100:1) is rejected immediately by InflateStreamDecoder
  let bomb_xlsx = build_deflate_zip([
    ("xl/worksheets/sheet1.xml", Bytes::make(250_000, b'A')),
  ])
  let (bomb_hdrs, bomb_body) = build_multipart_upload(
    "bomb.xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    bomb_xlsx,
  )
  bomb_hdrs.set("authorization", "Bearer \{token}")
  let bomb_resp = app.fetch(
    @http.Request::Request(
      meth=@http.Method::Post,
      url="http://localhost/api/v1/system/regions/imports",
      headers=bomb_hdrs,
      body=bomb_body,
    ),
  )
  assert_eq(bomb_resp.status, 400)
  assert_true(bomb_resp.body.read_all_text().contains("IMPORT_ZIP_BOMB"))

  // 5. Validation errors recorded into /errors and cancel cleans staging
  let bad_csv =
    #|code,name,level,parentCode,status,sortOrder,remark
    #|999999,BadParent,2,888888,1,1,missing parent
    #|123,ShortCode,1,,1,1,bad digits
  let (bad_hdrs, bad_body) = build_multipart_upload(
    "bad.csv",
    "text/csv",
    @utf8.encode(bad_csv),
  )
  bad_hdrs.set("authorization", "Bearer \{token}")
  let bad_job : @common.RegionImportJobView = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Post,
          url="http://localhost/api/v1/system/regions/imports",
          headers=bad_hdrs,
          body=bad_body,
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(bad_job.state, "FAILED")
  assert_eq(bad_job.error_count, 2L)
  let err_page : @common.PageResult[@common.RegionImportErrorRow] = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Get,
          url="http://localhost/api/v1/system/regions/imports/\{bad_job.id}/errors",
          headers=json_auth_headers(token),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(err_page.total_count, 2L)
  let cancel_job : @common.RegionImportJobView = @json.from_json(
    @json.parse(
      app.fetch(
        @http.Request::Request(
          meth=@http.Method::Post,
          url="http://localhost/api/v1/system/regions/imports/\{bad_job.id}/cancel",
          headers=json_auth_headers(token),
          body=@http.Body::Text("{}"),
        ),
      ).body.read_all_text(),
    ),
  )
  assert_eq(cancel_job.state, "CANCELLED")
}
