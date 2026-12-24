///|
/// Dynamic HTTP Proxy & Debug Gateway dispatch routes:
/// - `ANY /service-proxy/:service_code/by-key/:interface_code`
/// - `ANY /service-proxy/:service_code/by-path/*route_path`
/// - `ANY /service-center/debug/:service_code/by-key/:interface_code`
/// - `ANY /service-center/debug/:service_code/by-path/*route_path`
///
/// Features:
/// - RFC 9110 hop-by-hop filtering (`@http.filter_hop_by_hop_headers`)
/// - Streaming upload/download via `@runtime.HttpClient::send_with_options`
/// - `WeightedCache` query caching invalidated on `sc_config_revision` changes
/// - `AeadKeyRing` secret slot substitution & `sc_auth_credential` token injection
/// - `X-Proxy-Response-Mode`, `X-Proxy-Cache`, `X-Proxy-Upstream-Status`, `X-Trace-Id`

///|
priv struct TransportPolicy {
  total_timeout_ms : Int32?
  idle_read_timeout_ms : Int32?
  max_response_bytes : Int64?
  follow_redirects : Bool
}

///|
priv struct CachePolicy {
  enabled : Bool
  ttl_ms : Int64?
}

///|
fn parse_json_object_opt(raw : String) -> Map[String, @json.Json] {
  match (@json.parse(raw) catch { _ => @json.Json::null() }) {
    Object(m) => m
    _ => Map([])
  }
}

///|
fn parse_string_map_json(raw : String) -> Map[String, String] {
  let obj = parse_json_object_opt(raw)
  let out : Map[String, String] = Map([])
  obj.each((k, v) => {
    match v {
      String(s) => out[k] = s
      Number(n, ..) => out[k] = n.to_string()
      True => out[k] = "true"
      False => out[k] = "false"
      _ => ()
    }
  })
  out
}

///|
fn parse_string_array_json(raw : String) -> Array[String] {
  let out : Array[String] = []
  match (@json.parse(raw) catch { _ => @json.Json::null() }) {
    Array(arr) =>
      for item in arr {
        match item {
          String(s) => {
            let t = s.trim().to_lower().to_owned()
            if !t.is_empty() {
              out.push(t)
            }
          }
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
fn json_opt_i32(obj : Map[String, @json.Json], key : String) -> Int32? {
  match obj.get(key) {
    Some(Number(n, ..)) => Some(n.to_int())
    Some(String(s)) => Some(@string.parse_int(s.trim())) catch { _ => None }
    _ => None
  }
}

///|
fn json_opt_i64(obj : Map[String, @json.Json], key : String) -> Int64? {
  match obj.get(key) {
    Some(Number(n, ..)) => Some(n.to_int64())
    Some(String(s)) => Some(@string.parse_int64(s.trim())) catch { _ => None }
    _ => None
  }
}

///|
fn json_opt_bool(obj : Map[String, @json.Json], key : String) -> Bool? {
  match obj.get(key) {
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => None
  }
}

///|
fn resolve_transport_policy(
  svc_json : String,
  ep_override_json : String,
) -> TransportPolicy {
  let base = parse_json_object_opt(svc_json)
  let ov = parse_json_object_opt(ep_override_json)
  let pick_i32 = (k : String) => {
    match json_opt_i32(ov, k) {
      Some(v) => Some(v)
      None => json_opt_i32(base, k)
    }
  }
  let pick_i64 = (k : String) => {
    match json_opt_i64(ov, k) {
      Some(v) => Some(v)
      None => json_opt_i64(base, k)
    }
  }
  let follow_redirects = match json_opt_bool(ov, "followRedirects") {
    Some(v) => v
    None => json_opt_bool(base, "followRedirects").unwrap_or(false)
  }
  {
    total_timeout_ms: pick_i32("totalTimeoutMs"),
    idle_read_timeout_ms: pick_i32("idleReadTimeoutMs"),
    max_response_bytes: pick_i64("maxResponseBytes"),
    follow_redirects,
  }
}

///|
fn resolve_cache_policy(raw : String) -> CachePolicy {
  let obj = parse_json_object_opt(raw)
  let enabled = json_opt_bool(obj, "enabled").unwrap_or(false)
  let ttl_ms = json_opt_i64(obj, "ttlMs")
  { enabled, ttl_ms, }
}

///|
/// Single-pass secret placeholder substitution (`${secret:<slot>}`).
/// Substituted values are never re-scanned, preventing chained secret exfiltration.
fn substitute_secret_placeholders(
  template : String,
  secrets : Map[String, String],
) -> String {
  if !template.contains("${secret:") {
    return template
  }
  let buf = StringBuilder()
  let marker = "${secret:"
  let marker_len = marker.length()
  let mut rest : StringView = template[:]
  while true {
    match rest.find(marker[:]) {
      None => {
        buf.write_stringview(rest)
        break
      }
      Some(idx) => {
        buf.write_stringview(rest[:idx])
        let after_marker = rest[idx + marker_len:]
        match after_marker.find("}"[:]) {
          None => {
            buf.write_stringview(rest[idx:])
            break
          }
          Some(end_idx) => {
            let slot = after_marker[:end_idx].to_owned()
            match secrets.get(slot) {
              Some(val) => buf.write_string(val)
              None => {
                buf.write_string(marker)
                buf.write_string(slot)
                buf.write_char('}')
              }
            }
            rest = after_marker[end_idx + 1:]
          }
        }
      }
    }
  }
  buf.to_string()
}

///|
fn eval_json_pointer(root : @json.Json, pointer : String) -> @json.Json? {
  let p = pointer.trim().to_owned()
  if p.is_empty() || p == "/" {
    return Some(root)
  }
  let body = if p.has_prefix("/") { p[1:].to_owned() } else { p }
  let mut cur = root
  for raw_seg in body.split("/") {
    let seg = raw_seg
      .to_owned()
      .replace_all(old="~1", new="/")
      .replace_all(old="~0", new="~")
    match cur {
      Object(obj) =>
        match obj.get(seg) {
          Some(next) => cur = next
          None => return None
        }
      Array(arr) => {
        let idx = @string.parse_int(seg[:]) catch { _ => return None }
        if idx < 0 || idx >= arr.length() {
          return None
        }
        cur = arr[idx]
      }
      _ => return None
    }
  }
  Some(cur)
}

///|
fn apply_structure_extraction(
  raw_body : Bytes,
  structure : ProxyStructureDetail,
) -> (Bytes, String) {
  let text = @utf8.decode(raw_body[:]) catch {
    _ => return (raw_body, "application/octet-stream")
  }
  let parsed = @json.parse(text) catch {
    _ => return (raw_body, "application/json")
  }
  let data_val = eval_json_pointer(parsed, structure.data_pointer).unwrap_or(
    parsed,
  )
  let final_json : @json.Json = match structure.total_pointer {
    Some(tp) if !tp.trim().is_empty() =>
      match eval_json_pointer(parsed, tp) {
        Some(total_val) =>
          @json.Json::object(
            Map([("records", data_val), ("totalCount", total_val)]),
          )
        None => data_val
      }
    _ => data_val
  }
  (@utf8.encode(final_json.stringify()), "application/json; charset=utf-8")
}

///|
fn encode_caller_query_parts(raw_query : String, out : Array[String]) -> Unit {
  for seg in raw_query.split("&") {
    let s = seg.to_owned()
    if s.is_empty() {
      continue
    }
    match s.find("="[:]) {
      Some(eq_idx) => {
        let raw_k = s[:eq_idx]
        let raw_v = s[eq_idx + 1:]
        let dec_k = @url.decode_query_component(raw_k) catch {
          _ => raw_k.to_owned()
        }
        let dec_v = @url.decode_query_component(raw_v) catch {
          _ => raw_v.to_owned()
        }
        let enc_k = @url.encode_query_component(dec_k[:])
        let enc_v = @url.encode_query_component(dec_v[:])
        out.push("\{enc_k}=\{enc_v}")
      }
      None => {
        let dec_k = @url.decode_query_component(s[:]) catch { _ => s }
        out.push(@url.encode_query_component(dec_k[:]))
      }
    }
  }
}

///|
fn join_upstream_url(
  base_url : String,
  upstream_path : String,
  preset_params : Map[String, String],
  caller_query : String?,
  secrets : Map[String, String],
) -> String {
  let path = if upstream_path.has_prefix("/") {
    upstream_path
  } else {
    "/\{upstream_path}"
  }
  let base_full = "\{base_url}\{path}"
  let query_parts : Array[String] = []
  preset_params.each((k, v) => {
    let resolved = substitute_secret_placeholders(v, secrets)
    let enc_k = @url.encode_query_component(k[:])
    let enc_v = @url.encode_query_component(resolved[:])
    query_parts.push("\{enc_k}=\{enc_v}")
  })
  match caller_query {
    Some(q) if !q.trim().is_empty() =>
      encode_caller_query_parts(q.trim().to_owned(), query_parts)
    _ => ()
  }
  if query_parts.is_empty() {
    base_full
  } else if base_full.contains("?") {
    "\{base_full}&" + query_parts.join("&")
  } else {
    "\{base_full}?" + query_parts.join("&")
  }
}

///|
priv suberror NonCacheableProxyResponse {
  NonCacheable(CachedProxyResponse)
}

///|
fn build_proxy_cache_key(
  config_rev : Int64,
  session_subject : String,
  service_code : String,
  interface_code : String,
  mode : String,
  upstream_url : String,
  headers : @http.Headers,
  allowed_headers : Array[String],
) -> String {
  let allowed_set : Map[String, Bool] = Map([
    ("accept", true),
    ("accept-language", true),
    ("range", true),
  ])
  for h in allowed_headers {
    let k = h.trim().to_lower().to_owned()
    if !k.is_empty() && k != "user-agent" {
      allowed_set[k] = true
    }
  }
  let hdr_parts : Array[String] = []
  for pair in headers.entries() {
    let k = pair.0.to_lower()
    if allowed_set.contains(k) {
      hdr_parts.push("\{k}=\{pair.1}")
    }
  }
  hdr_parts.sort()
  let joined = hdr_parts.join("&")
  "rev:\{config_rev}|subj:\{session_subject}|\{service_code}|\{interface_code}|\{mode}|\{upstream_url}|\{joined}"
}

///|
async fn lookup_service_by_code(
  db : @orm_query.Db,
  service_code : String,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sc_service",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sc_service", name="service_code"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(service_code)),
      ),
      limit=1,
    ),
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0])
  }
}

///|
async fn lookup_endpoint_by_code(
  db : @orm_query.Db,
  service_id : Int64,
  interface_code : String,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sc_endpoint",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::And([
        @orm_ast.Expr::Binary(
          left=@orm_ast.Expr::Column(table="sc_endpoint", name="service_id"),
          op=@orm_ast.BinaryOp::Eq,
          right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(service_id)),
        ),
        @orm_ast.Expr::Binary(
          left=@orm_ast.Expr::Column(table="sc_endpoint", name="interface_code"),
          op=@orm_ast.BinaryOp::Eq,
          right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(interface_code)),
        ),
      ]),
      limit=1,
    ),
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0])
  }
}

///|
async fn lookup_endpoint_by_path(
  db : @orm_query.Db,
  service_id : Int64,
  http_method : String,
  route_path : String,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sc_endpoint",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::And([
        @orm_ast.Expr::Binary(
          left=@orm_ast.Expr::Column(table="sc_endpoint", name="service_id"),
          op=@orm_ast.BinaryOp::Eq,
          right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(service_id)),
        ),
        @orm_ast.Expr::Binary(
          left=@orm_ast.Expr::Column(table="sc_endpoint", name="http_method"),
          op=@orm_ast.BinaryOp::Eq,
          right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(http_method)),
        ),
        @orm_ast.Expr::Binary(
          left=@orm_ast.Expr::Column(table="sc_endpoint", name="route_path"),
          op=@orm_ast.BinaryOp::Eq,
          right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(route_path)),
        ),
      ]),
      limit=1,
    ),
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0])
  }
}

///|
async fn dispatch_proxy_request(
  sc_ctx : ServiceCenterContext,
  ctx : @ciallo.Context,
  service_code : String,
  by_path : Bool,
  lookup_key : String,
  is_debug : Bool,
) -> @http.Response raise Error {
  let config_rev = sync_cache_revision(sc_ctx)
  let svc_row = match lookup_service_by_code(sc_ctx.db, service_code) {
    Some(r) => r
    None =>
      raise @common.err_not_found("proxy service '\{service_code}' not found")
  }
  let svc_id : Int64 = svc_row.decode_by_name("id")
  let svc_status : Int32 = svc_row.decode_by_name("status")
  if svc_status != 1 {
    raise @ciallo.HttpError::custom(
      status=503,
      code="PROXY_SERVICE_DISABLED",
      message="proxy service '\{service_code}' is disabled",
    )
  }
  let req_meth = ctx.request().meth.as_str()
  let ep_row = if by_path {
    let norm_path = normalize_proxy_route_path(lookup_key)
    match lookup_endpoint_by_path(sc_ctx.db, svc_id, req_meth, norm_path) {
      Some(r) => r
      None =>
        raise @common.err_not_found(
          "proxy endpoint '\{req_meth} \{norm_path}' not found",
        )
    }
  } else {
    match lookup_endpoint_by_code(sc_ctx.db, svc_id, lookup_key) {
      Some(r) => r
      None =>
        raise @common.err_not_found("proxy endpoint '\{lookup_key}' not found")
    }
  }
  let ep = row_to_endpoint_detail(ep_row, sc_ctx.keyring)
  if ep.status != 1 {
    raise @ciallo.HttpError::custom(
      status=503,
      code="PROXY_ENDPOINT_DISABLED",
      message="proxy endpoint '\{ep.interface_code}' is disabled",
    )
  }
  // Enforce endpoint-level invoke permission
  if sc_ctx.require_auth {
    let sess = match ctx.get(@security.token_session_key) {
      Some(s) => s
      None => raise @common.err_unauthorized("authentication required")
    }
    let gateway_perm = if is_debug {
      "service-center:proxy:debug"
    } else {
      "service-center:proxy:invoke"
    }
    if !has_session_permission(sess, gateway_perm) {
      raise @common.err_forbidden(
        "missing required permission: \{gateway_perm}",
      )
    }
    if !ep.invoke_permission.is_empty() &&
      !has_session_permission(sess, ep.invoke_permission) {
      raise @common.err_forbidden(
        "missing required permission: \{ep.invoke_permission}",
      )
    }
  }

  // Resolve target service (defaults to owning service)
  let target_svc_row = match ep.target_service_id {
    Some(tid) if tid != svc_id =>
      match load_service_row(sc_ctx.db, tid) {
        Some(r) => r
        None => raise @common.err_not_found("target proxy service not found")
      }
    _ => svc_row
  }
  let target_svc = row_to_service_detail(target_svc_row, sc_ctx.keyring)
  if target_svc.status != 1 {
    raise @ciallo.HttpError::custom(
      status=503,
      code="PROXY_SERVICE_DISABLED",
      message="target proxy service is disabled",
    )
  }

  // Decrypt merged secret slots (endpoint slots override service slots)
  let svc_ct : String? = target_svc_row.decode_by_name("secrets_ciphertext")
  let ep_ct : String? = ep_row.decode_by_name("secrets_ciphertext")
  let secrets = decrypt_secret_map(
    sc_ctx.keyring,
    service_secret_aad(target_svc.id),
    svc_ct,
  )
  let ep_secrets = decrypt_secret_map(
    sc_ctx.keyring,
    endpoint_secret_aad(ep.id),
    ep_ct,
  )
  ep_secrets.each((k, v) => secrets[k] = v)

  // Build clean upstream headers using RFC 9110 hop-by-hop filter + minimal safe allowlist
  let stripped = @http.filter_hop_by_hop_headers(ctx.request().headers, extra_strip=[
    "host", "authorization", "cookie", "satoken", "x-proxy-response-mode",
  ])
  let allowed_list = parse_string_array_json(ep.allowed_headers_json)
  let allowed_hdr_set : Map[String, Bool] = Map([
    ("content-type", true),
    ("accept", true),
    ("accept-language", true),
    ("range", true),
  ])
  for h in allowed_list {
    let norm = h.trim().to_lower().to_owned()
    if !norm.is_empty() {
      allowed_hdr_set[norm] = true
    }
  }
  let upstream_headers = @http.Headers::Headers()
  for pair in stripped.entries() {
    if allowed_hdr_set.contains(pair.0.to_lower()) {
      upstream_headers.append(pair.0, pair.1)
    }
  }
  // Apply preset headers (with secret slot substitution; cannot be spoofed by caller)
  let preset_hdrs = parse_string_map_json(ep.preset_headers_json)
  preset_hdrs.each((k, v) => {
    let resolved = substitute_secret_placeholders(v, secrets)
    upstream_headers.set(k[:], resolved[:])
  })
  // Inject cached upstream auth credential token if auth_service_id is configured
  match target_svc.auth_service_id {
    Some(auth_sid) =>
      match load_service_row(sc_ctx.db, auth_sid) {
        Some(auth_row) => {
          let auth_rev : Int64 = auth_row.decode_by_name("revision")
          match
            load_auth_credential_token(
              sc_ctx,
              auth_service_id=auth_sid,
              expected_auth_revision=auth_rev,
            ) {
            Some(tok) => {
              let auth_cfg = parse_json_object_opt(
                target_svc.auth_config_json.unwrap_or("{}"),
              )
              let hdr_name = match auth_cfg.get("tokenHeader") {
                Some(String(s)) if !s.trim().is_empty() => s.trim().to_owned()
                _ => "authorization"
              }
              let prefix = match auth_cfg.get("tokenPrefix") {
                Some(String(s)) => s
                _ => "Bearer "
              }
              upstream_headers.set(hdr_name[:], "\{prefix}\{tok}"[:])
            }
            None => ()
          }
        }
        None => ()
      }
    None => ()
  }
  let trace_id = ctx.trace_id()
  upstream_headers.set("x-trace-id", trace_id[:])

  let preset_params = parse_string_map_json(ep.preset_params_json)
  let caller_q = ctx.request().url.raw_query
  let caller_query_opt : String? = if caller_q.is_empty() {
    None
  } else {
    Some(caller_q)
  }
  let clean_base_url = validate_base_url(
    target_svc.base_url,
    allowed_hosts=sc_ctx.allowed_upstream_hosts,
  )
  let upstream_url = join_upstream_url(
    clean_base_url,
    ep.upstream_path,
    preset_params,
    caller_query_opt,
    secrets,
  )
  ignore(
    @common.validate_upstream_url(
      upstream_url,
      allowed_hosts=sc_ctx.allowed_upstream_hosts,
    ),
  )
  let transport = resolve_transport_policy(
    target_svc.transport_json,
    ep.transport_override_json,
  )
  let response_mode = match ctx.header("x-proxy-response-mode") {
    Some(v) if v.trim().to_upper() == "RAW" => "RAW"
    Some(v) if v.trim().to_upper() == "STANDARD" => "STANDARD"
    _ => ep.response_mode
  }
  let cache_policy = resolve_cache_policy(ep.cache_policy_json)
  let upstream_method = @http.Method::parse(ep.http_method)
  let is_cacheable = cache_policy.enabled &&
    !is_debug &&
    upstream_method == @http.Method::Get

  // Optional structure extraction for STANDARD mode
  let structure_id_opt = match ep.structure_id {
    Some(id) => Some(id)
    None => target_svc.structure_id
  }
  let structure_opt : ProxyStructureDetail? = if response_mode == "STANDARD" {
    match structure_id_opt {
      Some(sid) =>
        match load_structure_row(sc_ctx.db, sid) {
          Some(r) => Some(row_to_structure_detail(r))
          None => None
        }
      None => None
    }
  } else {
    None
  }

  let redirect_guard = @common.ssrf_redirect_guard(
    allowed_hosts=sc_ctx.allowed_upstream_hosts,
  )

  // 1. Cacheable GET path via WeightedCache + SingleFlight (2xx responses only)
  if is_cacheable {
    let session_subject = match ctx.get(@security.token_session_key) {
      Some(s) => s.subject
      None => "anon"
    }
    let cache_key = build_proxy_cache_key(
      config_rev,
      session_subject,
      service_code,
      ep.interface_code,
      response_mode,
      upstream_url,
      upstream_headers,
      allowed_list,
    )
    match sc_ctx.cache.get(cache_key) {
      Some(hit) => {
        let out_hdrs = @http.Headers::Headers(entries=hit.headers)
        out_hdrs.set("content-type", hit.content_type[:])
        out_hdrs.set("x-proxy-response-mode", hit.response_mode[:])
        out_hdrs.set("x-proxy-cache", "HIT")
        out_hdrs.set(
          "x-proxy-upstream-status",
          hit.upstream_status.to_string()[:],
        )
        out_hdrs.set("x-trace-id", trace_id[:])
        return @http.Response::Response(
          status=hit.status,
          headers=out_hdrs,
          body=@http.Body::Bytes(hit.body),
        )
      }
      None => ()
    }
    let mut cache_status = "MISS"
    let loaded : CachedProxyResponse = sc_ctx.cache.get_or_load(
      cache_key,
      ttl_ms?=cache_policy.ttl_ms,
      () => {
        let up_req = @http.Request::Request(
          meth=upstream_method,
          url=upstream_url,
          headers=upstream_headers,
          body=@http.Body::Empty,
        )
        let up_resp = sc_ctx.http_client.send_with_options(
          up_req,
          @runtime.HttpSendOptions::HttpSendOptions(
            follow_redirects=transport.follow_redirects,
            on_redirect=redirect_guard,
            stream_response=false,
            total_timeout_ms?=transport.total_timeout_ms,
            idle_read_timeout_ms?=transport.idle_read_timeout_ms,
            max_response_bytes?=transport.max_response_bytes,
            decompress=true,
          ),
        ) catch {
          @runtime.RuntimeError::Timeout(_) =>
            raise @ciallo.HttpError::custom(
              status=504,
              code="PROXY_UPSTREAM_TIMEOUT",
              message="upstream proxy request timed out (traceId=\{trace_id})",
            )
          err => {
            println(
              "[WARN] service_center: upstream cached request failed (traceId=\{trace_id}): \{Repr(err)}",
            )
            raise @ciallo.HttpError::custom(
              status=502,
              code="PROXY_UPSTREAM_ERROR",
              message="upstream proxy request failed (traceId=\{trace_id})",
            )
          }
        }
        if up_resp.status >= 500 {
          raise @ciallo.HttpError::custom(
            status=502,
            code="PROXY_UPSTREAM_ERROR",
            message="upstream returned status \{up_resp.status}",
          )
        }
        let raw_bytes = up_resp.body.read_all_bytes()
        let clean_hdrs = @http.filter_hop_by_hop_headers(up_resp.headers, extra_strip=[
          "content-length",
        ])
        let default_ct = clean_hdrs
          .get("content-type")
          .unwrap_or("application/octet-stream")
        let (final_bytes, final_ct) = if up_resp.status >= 200 &&
          up_resp.status < 300 {
          match structure_opt {
            Some(st) => apply_structure_extraction(raw_bytes, st)
            None => (raw_bytes, default_ct)
          }
        } else {
          (raw_bytes, default_ct)
        }
        let entry : CachedProxyResponse = {
          status: up_resp.status,
          upstream_status: up_resp.status,
          response_mode,
          content_type: final_ct,
          headers: clean_hdrs.entries(),
          body: final_bytes,
        }
        if up_resp.status < 200 || up_resp.status >= 300 {
          raise NonCacheableProxyResponse::NonCacheable(entry)
        }
        entry
      },
    ) catch {
      NonCacheableProxyResponse::NonCacheable(entry) => {
        cache_status = "BYPASS"
        entry
      }
      err => raise err
    }
    let out_hdrs = @http.Headers::Headers(entries=loaded.headers)
    out_hdrs.set("content-type", loaded.content_type[:])
    out_hdrs.set("x-proxy-response-mode", loaded.response_mode[:])
    out_hdrs.set("x-proxy-cache", cache_status[:])
    out_hdrs.set(
      "x-proxy-upstream-status",
      loaded.upstream_status.to_string()[:],
    )
    out_hdrs.set("x-trace-id", trace_id[:])
    return @http.Response::Response(
      status=loaded.status,
      headers=out_hdrs,
      body=@http.Body::Bytes(loaded.body),
    )
  }

  // 2. Streaming / non-cached pass-through path
  let outbound_body : @http.Body = if upstream_method == @http.Method::Get ||
    upstream_method == @http.Method::Head {
    @http.Body::Empty
  } else {
    ctx.request().body
  }
  let up_req = @http.Request::Request(
    meth=upstream_method,
    url=upstream_url,
    headers=upstream_headers,
    body=outbound_body,
  )
  let want_stream = response_mode == "RAW" || structure_opt is None
  let up_resp = sc_ctx.http_client.send_with_options(
    up_req,
    @runtime.HttpSendOptions::HttpSendOptions(
      follow_redirects=transport.follow_redirects,
      on_redirect=redirect_guard,
      stream_response=want_stream,
      total_timeout_ms?=transport.total_timeout_ms,
      idle_read_timeout_ms?=transport.idle_read_timeout_ms,
      max_response_bytes?=transport.max_response_bytes,
      decompress=!want_stream,
    ),
  ) catch {
    @runtime.RuntimeError::Timeout(_) =>
      raise @ciallo.HttpError::custom(
        status=504,
        code="PROXY_UPSTREAM_TIMEOUT",
        message="upstream proxy request timed out (traceId=\{trace_id})",
      )
    err => {
      println(
        "[WARN] service_center: upstream proxy request failed (traceId=\{trace_id}): \{Repr(err)}",
      )
      raise @ciallo.HttpError::custom(
        status=502,
        code="PROXY_UPSTREAM_ERROR",
        message="upstream proxy request failed (traceId=\{trace_id})",
      )
    }
  }
  let out_hdrs = @http.filter_hop_by_hop_headers(up_resp.headers)
  out_hdrs.set("x-proxy-response-mode", response_mode[:])
  out_hdrs.set("x-proxy-cache", "BYPASS")
  out_hdrs.set("x-proxy-upstream-status", up_resp.status.to_string()[:])
  out_hdrs.set("x-trace-id", trace_id[:])

  match structure_opt {
    Some(st) if response_mode == "STANDARD" => {
      let raw_bytes = up_resp.body.read_all_bytes()
      let (final_bytes, final_ct) = apply_structure_extraction(raw_bytes, st)
      out_hdrs.remove("content-length")
      out_hdrs.set("content-type", final_ct[:])
      @http.Response::Response(
        status=up_resp.status,
        headers=out_hdrs,
        body=@http.Body::Bytes(final_bytes),
      )
    }
    _ =>
      @http.Response::Response(
        status=up_resp.status,
        headers=out_hdrs,
        body=up_resp.body,
      )
  }
}

///|
fn mount_proxy_dispatch_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  let methods : Array[@http.Method] = [
    @http.Method::Get,
    @http.Method::Post,
    @http.Method::Put,
    @http.Method::Patch,
    @http.Method::Delete,
    @http.Method::Head,
  ]
  for meth in methods {
    // 1. /service-proxy/:service_code/by-key/:interface_code
    ignore(
      api.route(
        meth,
        "/service-proxy/:service_code/by-key/:interface_code",
        options=@ciallo.RouteOptions::RouteOptions(hide_from_openapi=true),
        ctx => {
          let sc = ctx.require_param("service_code")
          let ic = ctx.require_param("interface_code")
          dispatch_proxy_request(sc_ctx, ctx, sc, false, ic, false)
        },
      ),
    )
    // 2. /service-proxy/:service_code/by-path/*route_path
    ignore(
      api.route(
        meth,
        "/service-proxy/:service_code/by-path/*route_path",
        options=@ciallo.RouteOptions::RouteOptions(hide_from_openapi=true),
        ctx => {
          let sc = ctx.require_param("service_code")
          let rp = ctx.require_param("route_path")
          dispatch_proxy_request(sc_ctx, ctx, sc, true, rp, false)
        },
      ),
    )
    // 3. /service-center/debug/:service_code/by-key/:interface_code
    ignore(
      api.route(
        meth,
        "/service-center/debug/:service_code/by-key/:interface_code",
        options=@ciallo.RouteOptions::RouteOptions(hide_from_openapi=true),
        ctx => {
          let sc = ctx.require_param("service_code")
          let ic = ctx.require_param("interface_code")
          dispatch_proxy_request(sc_ctx, ctx, sc, false, ic, true)
        },
      ),
    )
    // 4. /service-center/debug/:service_code/by-path/*route_path
    ignore(
      api.route(
        meth,
        "/service-center/debug/:service_code/by-path/*route_path",
        options=@ciallo.RouteOptions::RouteOptions(hide_from_openapi=true),
        ctx => {
          let sc = ctx.require_param("service_code")
          let rp = ctx.require_param("route_path")
          dispatch_proxy_request(sc_ctx, ctx, sc, true, rp, true)
        },
      ),
    )
  }
}
