///|
/// Service Center CRUD routes for `sc_service`, `sc_endpoint`, and `sc_structure`
/// (OpenAPI tag `service-center` -> Eden `client.serviceCenter.*`).

///|
fn set_param(
  col : String,
  val : @orm_schema.SqlValue,
) -> (String, @orm_ast.Expr) {
  (col, @orm_ast.Expr::Param(val))
}

///|
fn where_id_rev_active(
  table : String,
  id : Int64,
  rev : Int64,
) -> @orm_ast.Expr {
  @orm_ast.Expr::And([
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="id"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
    ),
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="revision"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(rev)),
    ),
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="deleted"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
    ),
  ])
}

///|
fn where_id_rev(table : String, id : Int64, rev : Int64) -> @orm_ast.Expr {
  @orm_ast.Expr::And([
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="id"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
    ),
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="revision"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(rev)),
    ),
  ])
}

///|
fn opt_text_val(s : String?) -> @orm_schema.SqlValue {
  match s {
    Some(v) => {
      let t = v.trim().to_owned()
      if t.is_empty() {
        @orm_schema.SqlValue::Null
      } else {
        @orm_schema.SqlValue::Text(t)
      }
    }
    None => @orm_schema.SqlValue::Null
  }
}

///|
fn opt_i64_val(v : Int64?) -> @orm_schema.SqlValue {
  match v {
    Some(n) if n > 0L => @orm_schema.SqlValue::Int64(n)
    _ => @orm_schema.SqlValue::Null
  }
}

///|
fn opt_raw_text_val(s : String?) -> @orm_schema.SqlValue {
  match s {
    Some(v) => @orm_schema.SqlValue::Text(v)
    None => @orm_schema.SqlValue::Null
  }
}

///|
fn validate_json_text(
  raw : String,
  field : String,
) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  ignore(
    @json.parse(trimmed) catch {
      _ => raise @common.err_bad_request("\{field} must be valid JSON")
    },
  )
  trimmed
}

///|
fn parse_ipv4_octets(host : String) -> (Int32, Int32, Int32, Int32)? {
  let parts : Array[String] = []
  for part in host.split(".") {
    parts.push(part.to_owned())
  }
  if parts.length() != 4 {
    return None
  }
  let nums : Array[Int32] = []
  for p in parts {
    if p.is_empty() || p.length() > 3 {
      return None
    }
    for ch in p {
      if ch < '0' || ch > '9' {
        return None
      }
    }
    let n = @string.parse_int(p) catch { _ => return None }
    if n < 0 || n > 255 {
      return None
    }
    nums.push(n)
  }
  Some((nums[0], nums[1], nums[2], nums[3]))
}

///|
fn ipv4_in_cidr(host : String, cidr : String) -> Bool {
  match cidr.find("/") {
    None => false
    Some(idx) => {
      let net_str = cidr[:idx].to_owned()
      let prefix = @string.parse_int(cidr[idx + 1:]) catch { _ => return false }
      if prefix < 0 || prefix > 32 {
        return false
      }
      match (parse_ipv4_octets(host), parse_ipv4_octets(net_str)) {
        (Some((a1, b1, c1, d1)), Some((a2, b2, c2, d2))) => {
          if prefix == 0 {
            return true
          }
          let h_u = (a1.reinterpret_as_uint() << 24) |
            (b1.reinterpret_as_uint() << 16) |
            (c1.reinterpret_as_uint() << 8) |
            d1.reinterpret_as_uint()
          let n_u = (a2.reinterpret_as_uint() << 24) |
            (b2.reinterpret_as_uint() << 16) |
            (c2.reinterpret_as_uint() << 8) |
            d2.reinterpret_as_uint()
          let mask = 0xFFFFFFFFU << (32 - prefix)
          (h_u & mask) == (n_u & mask)
        }
        _ => false
      }
    }
  }
}

///|
fn is_host_allowlisted(host : String, allowed_hosts : Array[String]) -> Bool {
  let h = host.to_lower()
  for entry in allowed_hosts {
    let p = entry.trim().to_lower().to_owned()
    if p.is_empty() {
      continue
    }
    if p == h {
      return true
    }
    if p.has_prefix("*.") {
      let suffix = p[1:].to_owned()
      if h.has_suffix(suffix) && h.length() > suffix.length() {
        return true
      }
    }
    if p.contains("/") && ipv4_in_cidr(h, p) {
      return true
    }
  }
  false
}

///|
fn is_blocked_ipv4(a : Int32, b : Int32) -> Bool {
  a == 0 ||
  a == 10 ||
  a == 127 ||
  (a == 100 && b >= 64 && b <= 127) ||
  (a == 169 && b == 254) ||
  (a == 172 && b >= 16 && b <= 31) ||
  (a == 192 && b == 168) ||
  a >= 224
}

///|
fn is_blocked_ipv6(host : String) -> Bool {
  let raw = host.to_lower()
  let h = match raw.find("%") {
    Some(idx) => raw[:idx].to_owned()
    None => raw
  }
  if h == "::1" ||
    h == "::" ||
    h == "0:0:0:0:0:0:0:1" ||
    h == "0:0:0:0:0:0:0:0" ||
    h.has_prefix("fc") ||
    h.has_prefix("fd") ||
    h.has_prefix("fe8") ||
    h.has_prefix("fe9") ||
    h.has_prefix("fea") ||
    h.has_prefix("feb") ||
    h.has_prefix("ff") {
    return true
  }
  if h.has_prefix("::ffff:") {
    match parse_ipv4_octets(h[7:].to_owned()) {
      Some((a, b, _, _)) => return is_blocked_ipv4(a, b)
      None => return true
    }
  }
  false
}

///|
fn is_blocked_hostname(host : String) -> Bool {
  let mut h = host.to_lower()
  while h.has_suffix(".") && h.length() > 1 {
    h = h[:h.length() - 1].to_owned()
  }
  h == "localhost" ||
  h.has_suffix(".localhost") ||
  h == "localhost.localdomain" ||
  h == "metadata.google.internal" ||
  h == "metadata.goog"
}

///|
fn extract_upstream_host(trimmed : String) -> String raise @ciallo.HttpError {
  let lower = trimmed.to_lower()
  let rest = if lower.has_prefix("http://") {
    trimmed[7:].to_owned()
  } else {
    trimmed[8:].to_owned()
  }
  let mut end = rest.length()
  match rest.find("/") {
    Some(i) if i < end => end = i
    _ => ()
  }
  match rest.find("?") {
    Some(i) if i < end => end = i
    _ => ()
  }
  match rest.find("#") {
    Some(i) if i < end => end = i
    _ => ()
  }
  let authority = rest[:end].to_owned()
  if authority.is_empty() || authority.contains("@") {
    raise @common.err_bad_request("baseUrl contains invalid authority")
  }
  if authority.has_prefix("[") {
    match authority.find("]") {
      Some(close_idx) => {
        let host = authority[1:close_idx].to_owned()
        let tail = authority[close_idx + 1:].to_owned()
        if !tail.is_empty() && !tail.has_prefix(":") {
          raise @common.err_bad_request("baseUrl contains invalid IPv6 host")
        }
        if host.is_empty() {
          raise @common.err_bad_request("baseUrl host must not be empty")
        }
        host
      }
      None =>
        raise @common.err_bad_request("baseUrl has unterminated IPv6 host")
    }
  } else {
    let host = match authority.find(":") {
      Some(idx) => {
        if authority.rev_find(":") != Some(idx) {
          raise @common.err_bad_request("baseUrl IPv6 host must be bracketed")
        }
        authority[:idx].to_owned()
      }
      None => authority
    }
    if host.is_empty() {
      raise @common.err_bad_request("baseUrl host must not be empty")
    }
    host
  }
}

///|
fn validate_base_url(
  raw : String,
  allowed_hosts~ : Array[String] = [],
) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  let lower = trimmed.to_lower()
  if !lower.has_prefix("http://") && !lower.has_prefix("https://") {
    raise @common.err_bad_request("baseUrl must start with http:// or https://")
  }
  let host = extract_upstream_host(trimmed)
  if !is_host_allowlisted(host, allowed_hosts) {
    let blocked = match parse_ipv4_octets(host) {
      Some((a, b, _, _)) => is_blocked_ipv4(a, b)
      None =>
        if host.contains(":") {
          is_blocked_ipv6(host)
        } else {
          is_blocked_hostname(host)
        }
    }
    if blocked {
      raise @common.err_bad_request(
        "baseUrl target host is not allowed (SSRF protection)",
        code="SSRF_BLOCKED",
      )
    }
  }
  if trimmed.has_suffix("/") && trimmed.length() > 8 {
    trimmed[:trimmed.length() - 1].to_owned()
  } else {
    trimmed
  }
}

///|
fn normalize_service_type(raw : String) -> String raise @ciallo.HttpError {
  let upper = raw.trim().to_upper().to_owned()
  if upper != "BUSINESS" && upper != "AUTH" {
    raise @common.err_bad_request("serviceType must be BUSINESS or AUTH")
  }
  upper
}

///|
fn normalize_http_method(raw : String) -> String raise @ciallo.HttpError {
  let upper = raw.trim().to_upper().to_owned()
  if upper != "GET" &&
    upper != "POST" &&
    upper != "PUT" &&
    upper != "PATCH" &&
    upper != "DELETE" &&
    upper != "HEAD" {
    raise @common.err_bad_request("unsupported httpMethod: \{upper}")
  }
  upper
}

///|
fn normalize_proxy_route_path(raw : String) -> String raise @ciallo.HttpError {
  let t = raw.trim().to_owned()
  if t.is_empty() ||
    t.contains("..") ||
    t.contains("//") ||
    t.contains("\\") ||
    t.contains("?") ||
    t.contains("#") {
    raise @common.err_bad_request(
      "routePath must be a clean relative/leading-slash path without '..', '//', or '\\'",
    )
  }
  if t.has_prefix("/") {
    t
  } else {
    "/\{t}"
  }
}

///|
fn parse_revision_query(ctx : @ciallo.Context) -> Int64 raise @ciallo.HttpError {
  let raw = match ctx.query("revision") {
    Some(v) if !v.trim().is_empty() => v
    _ =>
      raise @common.err_bad_request(
        "missing required query parameter: revision",
      )
  }
  @common.parse_id_param(raw[:], field="revision")
}

///|
fn row_to_service_item(
  row : @orm_schema.SqlRow,
  keyring : @security.AeadKeyRing,
) -> @common.ProxyServiceItem raise @codec.DataError {
  let id : Int64 = row.decode_by_name("id")
  let ct : String? = row.decode_by_name("secrets_ciphertext")
  {
    id,
    revision: row.decode_by_name("revision"),
    status: row.decode_by_name("status"),
    service_code: row.decode_by_name("service_code"),
    service_name: row.decode_by_name("service_name"),
    service_type: row.decode_by_name("service_type"),
    base_url: row.decode_by_name("base_url"),
    description: row.decode_by_name("description"),
    auth_service_id: row.decode_by_name("auth_service_id"),
    transform_mode: row.decode_by_name("transform_mode"),
    structure_id: row.decode_by_name("structure_id"),
    secret_slots: extract_secret_slots(keyring, service_secret_aad(id), ct),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
fn row_to_service_detail(
  row : @orm_schema.SqlRow,
  keyring : @security.AeadKeyRing,
) -> @common.ProxyServiceDetail raise @codec.DataError {
  let id : Int64 = row.decode_by_name("id")
  let ct : String? = row.decode_by_name("secrets_ciphertext")
  {
    id,
    revision: row.decode_by_name("revision"),
    status: row.decode_by_name("status"),
    service_code: row.decode_by_name("service_code"),
    service_name: row.decode_by_name("service_name"),
    service_type: row.decode_by_name("service_type"),
    base_url: row.decode_by_name("base_url"),
    description: row.decode_by_name("description"),
    auth_service_id: row.decode_by_name("auth_service_id"),
    transform_mode: row.decode_by_name("transform_mode"),
    structure_id: row.decode_by_name("structure_id"),
    transformer_key: row.decode_by_name("transformer_key"),
    auth_config_json: row.decode_by_name("auth_config_json"),
    transport_json: row.decode_by_name("transport_json"),
    secret_slots: extract_secret_slots(keyring, service_secret_aad(id), ct),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
async fn load_service_row(
  db : @orm_query.Db,
  id : Int64,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sc_service",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sc_service", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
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
fn row_to_endpoint_item(
  row : @orm_schema.SqlRow,
) -> @common.ProxyEndpointItem raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    revision: row.decode_by_name("revision"),
    status: row.decode_by_name("status"),
    service_id: row.decode_by_name("service_id"),
    interface_code: row.decode_by_name("interface_code"),
    interface_name: row.decode_by_name("interface_name"),
    http_method: row.decode_by_name("http_method"),
    route_path: row.decode_by_name("route_path"),
    upstream_path: row.decode_by_name("upstream_path"),
    request_body_type: row.decode_by_name("request_body_type"),
    response_mode: row.decode_by_name("response_mode"),
    invoke_permission: row.decode_by_name("invoke_permission"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
fn row_to_endpoint_detail(
  row : @orm_schema.SqlRow,
  keyring : @security.AeadKeyRing,
) -> @common.ProxyEndpointDetail raise @codec.DataError {
  let id : Int64 = row.decode_by_name("id")
  let ct : String? = row.decode_by_name("secrets_ciphertext")
  {
    id,
    revision: row.decode_by_name("revision"),
    status: row.decode_by_name("status"),
    service_id: row.decode_by_name("service_id"),
    interface_code: row.decode_by_name("interface_code"),
    interface_name: row.decode_by_name("interface_name"),
    http_method: row.decode_by_name("http_method"),
    route_path: row.decode_by_name("route_path"),
    upstream_path: row.decode_by_name("upstream_path"),
    description: row.decode_by_name("description"),
    request_body_type: row.decode_by_name("request_body_type"),
    response_mode: row.decode_by_name("response_mode"),
    target_service_id: row.decode_by_name("target_service_id"),
    structure_id: row.decode_by_name("structure_id"),
    preset_params_json: row.decode_by_name("preset_params_json"),
    preset_headers_json: row.decode_by_name("preset_headers_json"),
    allowed_headers_json: row.decode_by_name("allowed_headers_json"),
    cache_policy_json: row.decode_by_name("cache_policy_json"),
    transport_override_json: row.decode_by_name("transport_override_json"),
    allowed_applications_json: row.decode_by_name("allowed_applications_json"),
    access_policies_json: row.decode_by_name("access_policies_json"),
    context_bindings_json: row.decode_by_name("context_bindings_json"),
    invoke_permission: row.decode_by_name("invoke_permission"),
    secret_slots: extract_secret_slots(keyring, endpoint_secret_aad(id), ct),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
async fn load_endpoint_row(
  db : @orm_query.Db,
  id : Int64,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sc_endpoint",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sc_endpoint", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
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
fn row_to_structure_item(
  row : @orm_schema.SqlRow,
) -> @common.ProxyStructureItem raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    revision: row.decode_by_name("revision"),
    status: row.decode_by_name("status"),
    title: row.decode_by_name("title"),
    description: row.decode_by_name("description"),
    result_kind: row.decode_by_name("result_kind"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
fn row_to_structure_detail(
  row : @orm_schema.SqlRow,
) -> @common.ProxyStructureDetail raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    revision: row.decode_by_name("revision"),
    status: row.decode_by_name("status"),
    title: row.decode_by_name("title"),
    description: row.decode_by_name("description"),
    request_mapping_json: row.decode_by_name("request_mapping_json"),
    result_kind: row.decode_by_name("result_kind"),
    status_pointer: row.decode_by_name("status_pointer"),
    success_values_json: row.decode_by_name("success_values_json"),
    message_pointer: row.decode_by_name("message_pointer"),
    data_pointer: row.decode_by_name("data_pointer"),
    total_pointer: row.decode_by_name("total_pointer"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
async fn load_structure_row(
  db : @orm_query.Db,
  id : Int64,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sc_structure",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sc_structure", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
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
fn mount_service_crud_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  let req_auth = sc_ctx.require_auth

  // GET /service-center/services/list
  ignore(
    api.get_typed(
      "/service-center/services/list",
      ctx => {
        let mut where_clause : @orm_ast.Expr? = None
        match ctx.query("status") {
          Some(raw_st) if !raw_st.trim().is_empty() => {
            let st = @string.parse_int(raw_st.trim()) catch {
              _ => raise @common.err_bad_request("invalid status filter")
            }
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sc_service", name="status"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
                ),
              ),
            )
          }
          _ => ()
        }
        match ctx.query("serviceType") {
          Some(raw_t) if !raw_t.trim().is_empty() => {
            let stype = normalize_service_type(raw_t)
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sc_service",
                    name="service_type",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(stype)),
                ),
              ),
            )
          }
          _ => ()
        }
        let rows : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_service",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sc_service", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
        )
        let out : Array[@common.ProxyServiceOption] = []
        for r in rows {
          out.push({
            id: r.decode_by_name("id"),
            service_code: r.decode_by_name("service_code"),
            service_name: r.decode_by_name("service_name"),
            service_type: r.decode_by_name("service_type"),
            status: r.decode_by_name("status"),
            revision: r.decode_by_name("revision"),
          })
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_list",
        summary="List proxy service options",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:query", req_auth,
        ),
      ),
    ),
  )

  // GET /service-center/services
  ignore(
    api.get_typed(
      "/service-center/services",
      ctx => {
        let q : @common.ProxyServicePageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @common.like_contains(q.keyword) {
          Some(pat) => {
            let cond = @orm_ast.Expr::Or([
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(
                  table="sc_service",
                  name="service_code",
                ),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(
                  table="sc_service",
                  name="service_name",
                ),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
            ])
            where_clause = Some(@common.and_expr(where_clause, cond))
          }
          None => ()
        }
        match q.status {
          Some(st) =>
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sc_service", name="status"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
                ),
              ),
            )
          None => ()
        }
        match q.service_type {
          Some(raw_t) if !raw_t.trim().is_empty() => {
            let stype = normalize_service_type(raw_t)
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sc_service",
                    name="service_type",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(stype)),
                ),
              ),
            )
          }
          _ => ()
        }
        let page : @schema.Page[@orm_schema.SqlRow] = sc_ctx.db.find_page(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_service",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sc_service", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
          page=pg.page_num,
          page_size=pg.page_size,
        )
        let records : Array[@common.ProxyServiceItem] = []
        for r in page.items {
          records.push(row_to_service_item(r, sc_ctx.keyring))
        }
        @common.PageResult::{
          page_num: pg.page_num,
          page_size: pg.page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_page",
        summary="Page proxy services",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:query", req_auth,
        ),
      ).with_query((None : @common.ProxyServicePageQuery?)),
    ),
  )

  // GET /service-center/services/:id
  ignore(
    api.get_typed(
      "/service-center/services/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        match load_service_row(sc_ctx.db, id) {
          Some(r) => row_to_service_detail(r, sc_ctx.keyring)
          None => raise @common.err_not_found("proxy service not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_get",
        summary="Get proxy service detail",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:query", req_auth,
        ),
      ),
    ),
  )

  // POST /service-center/services
  ignore(
    api.post_typed(
      "/service-center/services",
      status=201,
      (ctx, req : @common.CreateProxyServiceReq) => {
        let code = req.service_code.trim().to_owned()
        let name = req.service_name.trim().to_owned()
        let stype = normalize_service_type(req.service_type)
        let base_url = validate_base_url(
          req.base_url,
          allowed_hosts=sc_ctx.allowed_upstream_hosts,
        )
        let transform_mode = req.transform_mode
          .unwrap_or("NONE")
          .trim()
          .to_upper()
          .to_owned()
        let transport_json = validate_json_text(
          req.transport_json.unwrap_or("{}"),
          "transportJson",
        )
        let auth_config_json : String? = match req.auth_config_json {
          Some(raw) if !raw.trim().is_empty() =>
            Some(validate_json_text(raw, "authConfigJson"))
          _ => None
        }
        let dup : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          sc_ctx.db,
          "SELECT id FROM sc_service WHERE service_code = :code LIMIT 1",
          params=[("code", @orm_schema.SqlValue::Text(code))],
        )
        if !dup.is_empty() {
          raise @common.err_conflict(
            "service code '\{code}' already exists",
            code="DUPLICATE_SERVICE_CODE",
          )
        }
        let new_id = sc_ctx.ids.next_id()
        let (ct_opt, _) = apply_secret_mutation(
          sc_ctx.keyring,
          service_secret_aad(new_id),
          None,
          req.secrets,
        )
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          ignore(
            tx.insert(
              @orm_ast.InsertAst::InsertAst(
                table="sc_service",
                columns=[
                  "id", "revision", "status", "deleted", "service_code", "service_name",
                  "service_type", "base_url", "description", "auth_service_id", "transform_mode",
                  "structure_id", "transformer_key", "auth_config_json", "transport_json",
                  "secrets_ciphertext",
                ],
                values=[
                  [
                    @orm_schema.SqlValue::Int64(new_id),
                    @orm_schema.SqlValue::Int64(1L),
                    @orm_schema.SqlValue::Int32(req.status.unwrap_or(1)),
                    @orm_schema.SqlValue::Int64(0L),
                    @orm_schema.SqlValue::Text(code),
                    @orm_schema.SqlValue::Text(name),
                    @orm_schema.SqlValue::Text(stype),
                    @orm_schema.SqlValue::Text(base_url),
                    opt_text_val(req.description),
                    opt_i64_val(req.auth_service_id),
                    @orm_schema.SqlValue::Text(transform_mode),
                    opt_i64_val(req.structure_id),
                    opt_text_val(req.transformer_key),
                    opt_raw_text_val(auth_config_json),
                    @orm_schema.SqlValue::Text(transport_json),
                    opt_raw_text_val(ct_opt),
                  ],
                ],
              ),
            ),
          )
        })
        match load_service_row(sc_ctx.db, new_id) {
          Some(r) => row_to_service_detail(r, sc_ctx.keyring)
          None =>
            raise @ciallo.HttpError::internal("failed to load created service")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_create",
        summary="Create a proxy service",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:create", req_auth,
        ),
      ),
    ),
  )

  // PUT /service-center/services/:id
  ignore(
    api.put_typed(
      "/service-center/services/:id",
      (ctx, req : @common.UpdateProxyServiceReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let existing = match load_service_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy service not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != req.revision {
          raise @common.err_version_conflict()
        }
        let existing_ct : String? = existing.decode_by_name(
          "secrets_ciphertext",
        )
        let (next_ct, _) = apply_secret_mutation(
          sc_ctx.keyring,
          service_secret_aad(id),
          existing_ct,
          req.secrets,
        )
        let base_url = validate_base_url(
          req.base_url,
          allowed_hosts=sc_ctx.allowed_upstream_hosts,
        )
        let existing_transport : String = existing.decode_by_name(
          "transport_json",
        )
        let transport_json = match req.transport_json {
          Some(raw) => validate_json_text(raw, "transportJson")
          None => existing_transport
        }
        let auth_config_json : String? = match req.auth_config_json {
          Some(raw) if !raw.trim().is_empty() =>
            Some(validate_json_text(raw, "authConfigJson"))
          Some(_) => None
          None => existing.decode_by_name("auth_config_json")
        }
        let existing_mode : String = existing.decode_by_name("transform_mode")
        let transform_mode = match req.transform_mode {
          Some(m) => m.trim().to_upper().to_owned()
          None => existing_mode
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sc_service",
              assignments=[
                set_param("revision", @orm_schema.SqlValue::Int64(cur_rev + 1L)),
                set_param(
                  "service_name",
                  @orm_schema.SqlValue::Text(req.service_name.trim().to_owned()),
                ),
                set_param("base_url", @orm_schema.SqlValue::Text(base_url)),
                set_param("description", opt_text_val(req.description)),
                set_param("auth_service_id", opt_i64_val(req.auth_service_id)),
                set_param(
                  "transform_mode",
                  @orm_schema.SqlValue::Text(transform_mode),
                ),
                set_param("structure_id", opt_i64_val(req.structure_id)),
                set_param("transformer_key", opt_text_val(req.transformer_key)),
                set_param(
                  "auth_config_json",
                  opt_raw_text_val(auth_config_json),
                ),
                set_param(
                  "transport_json",
                  @orm_schema.SqlValue::Text(transport_json),
                ),
                set_param("secrets_ciphertext", opt_raw_text_val(next_ct)),
              ],
              where_clause=where_id_rev_active("sc_service", id, cur_rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        match load_service_row(sc_ctx.db, id) {
          Some(r) => row_to_service_detail(r, sc_ctx.keyring)
          None =>
            raise @ciallo.HttpError::internal("failed to load updated service")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_update",
        summary="Update a proxy service",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:update", req_auth,
        ),
      ),
    ),
  )

  // PUT /service-center/services/:id/status
  ignore(
    api.put_typed(
      "/service-center/services/:id/status",
      (ctx, req : @common.RevisionStatusReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let existing = match load_service_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy service not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != req.revision {
          raise @common.err_version_conflict()
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sc_service",
              assignments=[
                set_param("revision", @orm_schema.SqlValue::Int64(cur_rev + 1L)),
                set_param("status", @orm_schema.SqlValue::Int32(req.status)),
              ],
              where_clause=where_id_rev_active("sc_service", id, cur_rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        match load_service_row(sc_ctx.db, id) {
          Some(r) => row_to_service_detail(r, sc_ctx.keyring)
          None => raise @ciallo.HttpError::internal("failed to load service")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_change_status",
        summary="Enable or disable a proxy service",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:changeStatus", req_auth,
        ),
      ),
    ),
  )

  // DELETE /service-center/services/:id
  ignore(
    api.delete(
      "/service-center/services/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let rev = parse_revision_query(ctx)
        let existing = match load_service_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy service not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != rev {
          raise @common.err_version_conflict()
        }
        let ep_refs : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          sc_ctx.db,
          "SELECT id FROM sc_endpoint WHERE (service_id = :sid OR target_service_id = :sid) AND deleted = 0 LIMIT 1",
          params=[("sid", @orm_schema.SqlValue::Int64(id))],
        )
        if !ep_refs.is_empty() {
          raise @common.err_reference_exists(
            "cannot delete service while active endpoints reference it",
          )
        }
        let auth_refs : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          sc_ctx.db,
          "SELECT id FROM sc_service WHERE auth_service_id = :sid AND deleted = 0 LIMIT 1",
          params=[("sid", @orm_schema.SqlValue::Int64(id))],
        )
        if !auth_refs.is_empty() {
          raise @common.err_reference_exists(
            "cannot delete auth service while business services reference it",
          )
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.delete(
            @orm_ast.DeleteAst::DeleteAst(
              table="sc_service",
              soft_delete_col="deleted",
              where_clause=where_id_rev("sc_service", id, rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        ctx.no_content()
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_delete",
        summary="Soft-delete a proxy service",
        tags=["service-center"],
        status=204,
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:service:delete", req_auth,
        ),
      ),
    ),
  )
}

///|
fn mount_endpoint_crud_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  let req_auth = sc_ctx.require_auth

  // GET /service-center/endpoints/list
  ignore(
    api.get_typed(
      "/service-center/endpoints/list",
      ctx => {
        let mut where_clause : @orm_ast.Expr? = None
        match ctx.query("serviceId") {
          Some(raw_sid) if !raw_sid.trim().is_empty() => {
            let sid = @common.parse_id_param(raw_sid[:], field="serviceId")
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sc_endpoint",
                    name="service_id",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(sid)),
                ),
              ),
            )
          }
          _ => ()
        }
        match ctx.query("status") {
          Some(raw_st) if !raw_st.trim().is_empty() => {
            let st = @string.parse_int(raw_st.trim()) catch {
              _ => raise @common.err_bad_request("invalid status filter")
            }
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sc_endpoint", name="status"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
                ),
              ),
            )
          }
          _ => ()
        }
        let rows : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_endpoint",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sc_endpoint", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
        )
        let out : Array[@common.ProxyEndpointOption] = []
        for r in rows {
          out.push({
            id: r.decode_by_name("id"),
            interface_code: r.decode_by_name("interface_code"),
            interface_name: r.decode_by_name("interface_name"),
            status: r.decode_by_name("status"),
            revision: r.decode_by_name("revision"),
          })
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_list",
        summary="List proxy endpoint options",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:query", req_auth,
        ),
      ),
    ),
  )

  // GET /service-center/endpoints
  ignore(
    api.get_typed(
      "/service-center/endpoints",
      ctx => {
        let q : @common.ProxyEndpointPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @common.like_contains(q.keyword) {
          Some(pat) => {
            let cond = @orm_ast.Expr::Or([
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(
                  table="sc_endpoint",
                  name="interface_code",
                ),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(
                  table="sc_endpoint",
                  name="interface_name",
                ),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
            ])
            where_clause = Some(@common.and_expr(where_clause, cond))
          }
          None => ()
        }
        match q.status {
          Some(st) =>
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sc_endpoint", name="status"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
                ),
              ),
            )
          None => ()
        }
        match q.service_id {
          Some(sid) =>
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sc_endpoint",
                    name="service_id",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(sid)),
                ),
              ),
            )
          None => ()
        }
        let page : @schema.Page[@orm_schema.SqlRow] = sc_ctx.db.find_page(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_endpoint",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sc_endpoint", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
          page=pg.page_num,
          page_size=pg.page_size,
        )
        let records : Array[@common.ProxyEndpointItem] = []
        for r in page.items {
          records.push(row_to_endpoint_item(r))
        }
        @common.PageResult::{
          page_num: pg.page_num,
          page_size: pg.page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_page",
        summary="Page proxy endpoints",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:query", req_auth,
        ),
      ).with_query((None : @common.ProxyEndpointPageQuery?)),
    ),
  )

  // GET /service-center/endpoints/:id/debug-context
  ignore(
    api.get_typed(
      "/service-center/endpoints/:id/debug-context",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let ep = match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => row_to_endpoint_detail(r, sc_ctx.keyring)
          None => raise @common.err_not_found("proxy endpoint not found")
        }
        let svc_id = ep.target_service_id.unwrap_or(ep.service_id)
        let svc = match load_service_row(sc_ctx.db, svc_id) {
          Some(r) => row_to_service_detail(r, sc_ctx.keyring)
          None => raise @common.err_not_found("proxy service not found")
        }
        let warnings : Array[String] = []
        if svc.status != 1 {
          warnings.push("target service is currently disabled")
        }
        if ep.status != 1 {
          warnings.push("endpoint is currently disabled")
        }
        @common.ProxyDebugContextResp::{
          service_code: svc.service_code,
          service_name: svc.service_name,
          base_url: svc.base_url,
          interface_code: ep.interface_code,
          route_path: ep.route_path,
          upstream_path: ep.upstream_path,
          http_method: ep.http_method,
          request_body_type: ep.request_body_type,
          response_mode: ep.response_mode,
          preset_params_json: ep.preset_params_json,
          preset_headers_json: ep.preset_headers_json,
          allowed_headers_json: ep.allowed_headers_json,
          access_policies_json: ep.access_policies_json,
          context_bindings_json: ep.context_bindings_json,
          warnings,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_debug_context",
        summary="Inspect proxy endpoint debug context",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=if req_auth {
          [
            @security.require_all_permissions([
              "service-center:interface:query", "service-center:proxy:debug",
            ]),
          ]
        } else {
          []
        },
      ),
    ),
  )

  // GET /service-center/endpoints/:id
  ignore(
    api.get_typed(
      "/service-center/endpoints/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => row_to_endpoint_detail(r, sc_ctx.keyring)
          None => raise @common.err_not_found("proxy endpoint not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_get",
        summary="Get proxy endpoint detail",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:query", req_auth,
        ),
      ),
    ),
  )

  // POST /service-center/endpoints
  ignore(
    api.post_typed(
      "/service-center/endpoints",
      status=201,
      (ctx, req : @common.CreateProxyEndpointReq) => {
        if load_service_row(sc_ctx.db, req.service_id) is None {
          raise @common.err_not_found("parent proxy service not found")
        }
        let code = req.interface_code.trim().to_owned()
        let meth = normalize_http_method(req.http_method)
        let route_path = normalize_proxy_route_path(req.route_path)
        let upstream_path = req.upstream_path.trim().to_owned()
        let dup : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          sc_ctx.db,
          "SELECT id FROM sc_endpoint WHERE service_id = :sid AND interface_code = :code LIMIT 1",
          params=[
            ("sid", @orm_schema.SqlValue::Int64(req.service_id)),
            ("code", @orm_schema.SqlValue::Text(code)),
          ],
        )
        if !dup.is_empty() {
          raise @common.err_conflict(
            "interface code '\{code}' already exists under service",
            code="DUPLICATE_INTERFACE_CODE",
          )
        }
        let new_id = sc_ctx.ids.next_id()
        let (ct_opt, _) = apply_secret_mutation(
          sc_ctx.keyring,
          endpoint_secret_aad(new_id),
          None,
          req.secrets,
        )
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          ignore(
            tx.insert(
              @orm_ast.InsertAst::InsertAst(
                table="sc_endpoint",
                columns=[
                  "id", "revision", "status", "deleted", "service_id", "interface_code",
                  "interface_name", "http_method", "route_path", "upstream_path",
                  "description", "request_body_type", "response_mode", "target_service_id",
                  "structure_id", "preset_params_json", "preset_headers_json", "allowed_headers_json",
                  "cache_policy_json", "transport_override_json", "allowed_applications_json",
                  "access_policies_json", "context_bindings_json", "invoke_permission",
                  "secrets_ciphertext",
                ],
                values=[
                  [
                    @orm_schema.SqlValue::Int64(new_id),
                    @orm_schema.SqlValue::Int64(1L),
                    @orm_schema.SqlValue::Int32(req.status.unwrap_or(1)),
                    @orm_schema.SqlValue::Int64(0L),
                    @orm_schema.SqlValue::Int64(req.service_id),
                    @orm_schema.SqlValue::Text(code),
                    @orm_schema.SqlValue::Text(
                      req.interface_name.trim().to_owned(),
                    ),
                    @orm_schema.SqlValue::Text(meth),
                    @orm_schema.SqlValue::Text(route_path),
                    @orm_schema.SqlValue::Text(upstream_path),
                    opt_text_val(req.description),
                    @orm_schema.SqlValue::Text(
                      req.request_body_type
                      .unwrap_or("NONE")
                      .trim()
                      .to_upper()
                      .to_owned(),
                    ),
                    @orm_schema.SqlValue::Text(
                      req.response_mode
                      .unwrap_or("STANDARD")
                      .trim()
                      .to_upper()
                      .to_owned(),
                    ),
                    opt_i64_val(req.target_service_id),
                    opt_i64_val(req.structure_id),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.preset_params_json.unwrap_or("{}"),
                        "presetParamsJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.preset_headers_json.unwrap_or("{}"),
                        "presetHeadersJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.allowed_headers_json.unwrap_or("[]"),
                        "allowedHeadersJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.cache_policy_json.unwrap_or("{}"),
                        "cachePolicyJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.transport_override_json.unwrap_or("{}"),
                        "transportOverrideJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.allowed_applications_json.unwrap_or("[]"),
                        "allowedApplicationsJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.access_policies_json.unwrap_or("[]"),
                        "accessPoliciesJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      validate_json_text(
                        req.context_bindings_json.unwrap_or("[]"),
                        "contextBindingsJson",
                      ),
                    ),
                    @orm_schema.SqlValue::Text(
                      req.invoke_permission.trim().to_owned(),
                    ),
                    opt_raw_text_val(ct_opt),
                  ],
                ],
              ),
            ),
          )
        })
        match load_endpoint_row(sc_ctx.db, new_id) {
          Some(r) => row_to_endpoint_detail(r, sc_ctx.keyring)
          None =>
            raise @ciallo.HttpError::internal("failed to load created endpoint")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_create",
        summary="Create a proxy endpoint",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:create", req_auth,
        ),
      ),
    ),
  )

  // PUT /service-center/endpoints/:id
  ignore(
    api.put_typed(
      "/service-center/endpoints/:id",
      (ctx, req : @common.UpdateProxyEndpointReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let existing = match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy endpoint not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != req.revision {
          raise @common.err_version_conflict()
        }
        let existing_ct : String? = existing.decode_by_name(
          "secrets_ciphertext",
        )
        let (next_ct, _) = apply_secret_mutation(
          sc_ctx.keyring,
          endpoint_secret_aad(id),
          existing_ct,
          req.secrets,
        )
        let meth = normalize_http_method(req.http_method)
        let route_path = normalize_proxy_route_path(req.route_path)
        let old_body_type : String = existing.decode_by_name(
          "request_body_type",
        )
        let old_resp_mode : String = existing.decode_by_name("response_mode")
        let old_preset_params : String = existing.decode_by_name(
          "preset_params_json",
        )
        let old_preset_headers : String = existing.decode_by_name(
          "preset_headers_json",
        )
        let old_allowed_headers : String = existing.decode_by_name(
          "allowed_headers_json",
        )
        let old_cache_policy : String = existing.decode_by_name(
          "cache_policy_json",
        )
        let old_transport_ov : String = existing.decode_by_name(
          "transport_override_json",
        )
        let old_allowed_apps : String = existing.decode_by_name(
          "allowed_applications_json",
        )
        let old_access_pol : String = existing.decode_by_name(
          "access_policies_json",
        )
        let old_ctx_bind : String = existing.decode_by_name(
          "context_bindings_json",
        )
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sc_endpoint",
              assignments=[
                set_param("revision", @orm_schema.SqlValue::Int64(cur_rev + 1L)),
                set_param(
                  "interface_name",
                  @orm_schema.SqlValue::Text(
                    req.interface_name.trim().to_owned(),
                  ),
                ),
                set_param("http_method", @orm_schema.SqlValue::Text(meth)),
                set_param("route_path", @orm_schema.SqlValue::Text(route_path)),
                set_param(
                  "upstream_path",
                  @orm_schema.SqlValue::Text(
                    req.upstream_path.trim().to_owned(),
                  ),
                ),
                set_param("description", opt_text_val(req.description)),
                set_param(
                  "request_body_type",
                  @orm_schema.SqlValue::Text(
                    req.request_body_type
                    .unwrap_or(old_body_type)
                    .trim()
                    .to_upper()
                    .to_owned(),
                  ),
                ),
                set_param(
                  "response_mode",
                  @orm_schema.SqlValue::Text(
                    req.response_mode
                    .unwrap_or(old_resp_mode)
                    .trim()
                    .to_upper()
                    .to_owned(),
                  ),
                ),
                set_param(
                  "target_service_id",
                  opt_i64_val(req.target_service_id),
                ),
                set_param("structure_id", opt_i64_val(req.structure_id)),
                set_param(
                  "preset_params_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.preset_params_json.unwrap_or(old_preset_params),
                      "presetParamsJson",
                    ),
                  ),
                ),
                set_param(
                  "preset_headers_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.preset_headers_json.unwrap_or(old_preset_headers),
                      "presetHeadersJson",
                    ),
                  ),
                ),
                set_param(
                  "allowed_headers_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.allowed_headers_json.unwrap_or(old_allowed_headers),
                      "allowedHeadersJson",
                    ),
                  ),
                ),
                set_param(
                  "cache_policy_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.cache_policy_json.unwrap_or(old_cache_policy),
                      "cachePolicyJson",
                    ),
                  ),
                ),
                set_param(
                  "transport_override_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.transport_override_json.unwrap_or(old_transport_ov),
                      "transportOverrideJson",
                    ),
                  ),
                ),
                set_param(
                  "allowed_applications_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.allowed_applications_json.unwrap_or(old_allowed_apps),
                      "allowedApplicationsJson",
                    ),
                  ),
                ),
                set_param(
                  "access_policies_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.access_policies_json.unwrap_or(old_access_pol),
                      "accessPoliciesJson",
                    ),
                  ),
                ),
                set_param(
                  "context_bindings_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.context_bindings_json.unwrap_or(old_ctx_bind),
                      "contextBindingsJson",
                    ),
                  ),
                ),
                set_param(
                  "invoke_permission",
                  @orm_schema.SqlValue::Text(
                    req.invoke_permission.trim().to_owned(),
                  ),
                ),
                set_param("secrets_ciphertext", opt_raw_text_val(next_ct)),
              ],
              where_clause=where_id_rev_active("sc_endpoint", id, cur_rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => row_to_endpoint_detail(r, sc_ctx.keyring)
          None =>
            raise @ciallo.HttpError::internal("failed to load updated endpoint")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_update",
        summary="Update a proxy endpoint",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:update", req_auth,
        ),
      ),
    ),
  )

  // PUT /service-center/endpoints/:id/status
  ignore(
    api.put_typed(
      "/service-center/endpoints/:id/status",
      (ctx, req : @common.RevisionStatusReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let existing = match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy endpoint not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != req.revision {
          raise @common.err_version_conflict()
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sc_endpoint",
              assignments=[
                set_param("revision", @orm_schema.SqlValue::Int64(cur_rev + 1L)),
                set_param("status", @orm_schema.SqlValue::Int32(req.status)),
              ],
              where_clause=where_id_rev_active("sc_endpoint", id, cur_rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => row_to_endpoint_detail(r, sc_ctx.keyring)
          None => raise @ciallo.HttpError::internal("failed to load endpoint")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_change_status",
        summary="Enable or disable a proxy endpoint",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:changeStatus", req_auth,
        ),
      ),
    ),
  )

  // DELETE /service-center/endpoints/:id
  ignore(
    api.delete(
      "/service-center/endpoints/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let rev = parse_revision_query(ctx)
        let existing = match load_endpoint_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy endpoint not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != rev {
          raise @common.err_version_conflict()
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.delete(
            @orm_ast.DeleteAst::DeleteAst(
              table="sc_endpoint",
              soft_delete_col="deleted",
              where_clause=where_id_rev("sc_endpoint", id, rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        ctx.no_content()
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_delete",
        summary="Soft-delete a proxy endpoint",
        tags=["service-center"],
        status=204,
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:interface:delete", req_auth,
        ),
      ),
    ),
  )
}

///|
fn mount_structure_crud_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  let req_auth = sc_ctx.require_auth

  // GET /service-center/structures/list
  ignore(
    api.get_typed(
      "/service-center/structures/list",
      ctx => {
        let mut where_clause : @orm_ast.Expr? = None
        match ctx.query("status") {
          Some(raw_st) if !raw_st.trim().is_empty() => {
            let st = @string.parse_int(raw_st.trim()) catch {
              _ => raise @common.err_bad_request("invalid status filter")
            }
            where_clause = Some(
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sc_structure", name="status"),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
              ),
            )
          }
          _ => ()
        }
        let rows : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_structure",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sc_structure", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
        )
        let out : Array[@common.ProxyStructureOption] = []
        for r in rows {
          out.push({
            id: r.decode_by_name("id"),
            title: r.decode_by_name("title"),
            status: r.decode_by_name("status"),
            revision: r.decode_by_name("revision"),
          })
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_list",
        summary="List proxy response structure options",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:query", req_auth,
        ),
      ),
    ),
  )

  // GET /service-center/structures
  ignore(
    api.get_typed(
      "/service-center/structures",
      ctx => {
        let q : @common.PageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @common.like_contains(q.keyword) {
          Some(pat) =>
            where_clause = Some(
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sc_structure", name="title"),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
            )
          None => ()
        }
        let page : @schema.Page[@orm_schema.SqlRow] = sc_ctx.db.find_page(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_structure",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sc_structure", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
          page=pg.page_num,
          page_size=pg.page_size,
        )
        let records : Array[@common.ProxyStructureItem] = []
        for r in page.items {
          records.push(row_to_structure_item(r))
        }
        @common.PageResult::{
          page_num: pg.page_num,
          page_size: pg.page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_page",
        summary="Page proxy response structures",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:query", req_auth,
        ),
      ).with_query((None : @common.PageQuery?)),
    ),
  )

  // GET /service-center/structures/:id
  ignore(
    api.get_typed(
      "/service-center/structures/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        match load_structure_row(sc_ctx.db, id) {
          Some(r) => row_to_structure_detail(r)
          None => raise @common.err_not_found("proxy structure not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_get",
        summary="Get proxy response structure detail",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:query", req_auth,
        ),
      ),
    ),
  )

  // POST /service-center/structures
  ignore(
    api.post_typed(
      "/service-center/structures",
      status=201,
      (ctx, req : @common.CreateProxyStructureReq) => {
        let new_id = sc_ctx.ids.next_id()
        let actor = resolve_actor_id(ctx)
        let req_map = validate_json_text(
          req.request_mapping_json.unwrap_or("{}"),
          "requestMappingJson",
        )
        let success_vals : String? = match req.success_values_json {
          Some(raw) if !raw.trim().is_empty() =>
            Some(validate_json_text(raw, "successValuesJson"))
          _ => None
        }
        run_config_mutation(sc_ctx, actor, tx => {
          ignore(
            tx.insert(
              @orm_ast.InsertAst::InsertAst(
                table="sc_structure",
                columns=[
                  "id", "revision", "status", "deleted", "title", "description",
                  "request_mapping_json", "result_kind", "status_pointer", "success_values_json",
                  "message_pointer", "data_pointer", "total_pointer",
                ],
                values=[
                  [
                    @orm_schema.SqlValue::Int64(new_id),
                    @orm_schema.SqlValue::Int64(1L),
                    @orm_schema.SqlValue::Int32(req.status.unwrap_or(1)),
                    @orm_schema.SqlValue::Int64(0L),
                    @orm_schema.SqlValue::Text(req.title.trim().to_owned()),
                    opt_text_val(req.description),
                    @orm_schema.SqlValue::Text(req_map),
                    @orm_schema.SqlValue::Text(
                      req.result_kind
                      .unwrap_or("SINGLE")
                      .trim()
                      .to_upper()
                      .to_owned(),
                    ),
                    opt_text_val(req.status_pointer),
                    opt_raw_text_val(success_vals),
                    opt_text_val(req.message_pointer),
                    @orm_schema.SqlValue::Text(
                      req.data_pointer.unwrap_or("").trim().to_owned(),
                    ),
                    opt_text_val(req.total_pointer),
                  ],
                ],
              ),
            ),
          )
        })
        match load_structure_row(sc_ctx.db, new_id) {
          Some(r) => row_to_structure_detail(r)
          None =>
            raise @ciallo.HttpError::internal(
              "failed to load created structure",
            )
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_create",
        summary="Create a proxy response structure",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:create", req_auth,
        ),
      ),
    ),
  )

  // PUT /service-center/structures/:id
  ignore(
    api.put_typed(
      "/service-center/structures/:id",
      (ctx, req : @common.UpdateProxyStructureReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let existing = match load_structure_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy structure not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != req.revision {
          raise @common.err_version_conflict()
        }
        let old_req_map : String = existing.decode_by_name(
          "request_mapping_json",
        )
        let old_kind : String = existing.decode_by_name("result_kind")
        let old_data_ptr : String = existing.decode_by_name("data_pointer")
        let success_vals : String? = match req.success_values_json {
          Some(raw) if !raw.trim().is_empty() =>
            Some(validate_json_text(raw, "successValuesJson"))
          Some(_) => None
          None => existing.decode_by_name("success_values_json")
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sc_structure",
              assignments=[
                set_param("revision", @orm_schema.SqlValue::Int64(cur_rev + 1L)),
                set_param(
                  "title",
                  @orm_schema.SqlValue::Text(req.title.trim().to_owned()),
                ),
                set_param("description", opt_text_val(req.description)),
                set_param(
                  "request_mapping_json",
                  @orm_schema.SqlValue::Text(
                    validate_json_text(
                      req.request_mapping_json.unwrap_or(old_req_map),
                      "requestMappingJson",
                    ),
                  ),
                ),
                set_param(
                  "result_kind",
                  @orm_schema.SqlValue::Text(
                    req.result_kind
                    .unwrap_or(old_kind)
                    .trim()
                    .to_upper()
                    .to_owned(),
                  ),
                ),
                set_param("status_pointer", opt_text_val(req.status_pointer)),
                set_param("success_values_json", opt_raw_text_val(success_vals)),
                set_param("message_pointer", opt_text_val(req.message_pointer)),
                set_param(
                  "data_pointer",
                  @orm_schema.SqlValue::Text(
                    req.data_pointer.unwrap_or(old_data_ptr).trim().to_owned(),
                  ),
                ),
                set_param("total_pointer", opt_text_val(req.total_pointer)),
              ],
              where_clause=where_id_rev_active("sc_structure", id, cur_rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        match load_structure_row(sc_ctx.db, id) {
          Some(r) => row_to_structure_detail(r)
          None => raise @ciallo.HttpError::internal("failed to load structure")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_update",
        summary="Update a proxy response structure",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:update", req_auth,
        ),
      ),
    ),
  )

  // PUT /service-center/structures/:id/status
  ignore(
    api.put_typed(
      "/service-center/structures/:id/status",
      (ctx, req : @common.RevisionStatusReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let existing = match load_structure_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy structure not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != req.revision {
          raise @common.err_version_conflict()
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sc_structure",
              assignments=[
                set_param("revision", @orm_schema.SqlValue::Int64(cur_rev + 1L)),
                set_param("status", @orm_schema.SqlValue::Int32(req.status)),
              ],
              where_clause=where_id_rev_active("sc_structure", id, cur_rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        match load_structure_row(sc_ctx.db, id) {
          Some(r) => row_to_structure_detail(r)
          None => raise @ciallo.HttpError::internal("failed to load structure")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_change_status",
        summary="Enable or disable a proxy response structure",
        tags=["service-center"],
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:changeStatus", req_auth,
        ),
      ),
    ),
  )

  // DELETE /service-center/structures/:id
  ignore(
    api.delete(
      "/service-center/structures/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let rev = parse_revision_query(ctx)
        let existing = match load_structure_row(sc_ctx.db, id) {
          Some(r) => r
          None => raise @common.err_not_found("proxy structure not found")
        }
        let cur_rev : Int64 = existing.decode_by_name("revision")
        if cur_rev != rev {
          raise @common.err_version_conflict()
        }
        let svc_refs : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          sc_ctx.db,
          "SELECT id FROM sc_service WHERE structure_id = :sid AND deleted = 0 LIMIT 1",
          params=[("sid", @orm_schema.SqlValue::Int64(id))],
        )
        let ep_refs : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          sc_ctx.db,
          "SELECT id FROM sc_endpoint WHERE structure_id = :sid AND deleted = 0 LIMIT 1",
          params=[("sid", @orm_schema.SqlValue::Int64(id))],
        )
        if !svc_refs.is_empty() || !ep_refs.is_empty() {
          raise @common.err_reference_exists(
            "cannot delete structure while services or endpoints reference it",
          )
        }
        let actor = resolve_actor_id(ctx)
        run_config_mutation(sc_ctx, actor, tx => {
          let res = tx.delete(
            @orm_ast.DeleteAst::DeleteAst(
              table="sc_structure",
              soft_delete_col="deleted",
              where_clause=where_id_rev("sc_structure", id, rev),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
        })
        ctx.no_content()
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_delete",
        summary="Soft-delete a proxy response structure",
        tags=["service-center"],
        status=204,
        bearer_auth=req_auth,
        before_handle=@common.perm_guards(
          "service-center:structure:delete", req_auth,
        ),
      ),
    ),
  )
}
