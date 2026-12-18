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
  @orm_ast.col("id", table~)
  .eq(id)
  .and_(@orm_ast.col("revision", table~).eq(rev))
  .and_(@orm_ast.col("deleted", table~).eq(0L))
}

///|
fn where_id_rev(table : String, id : Int64, rev : Int64) -> @orm_ast.Expr {
  @orm_ast.col("id", table~)
  .eq(id)
  .and_(@orm_ast.col("revision", table~).eq(rev))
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
) -> ProxyServiceItem raise @codec.DataError {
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
) -> ProxyServiceDetail raise @codec.DataError {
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
) -> ProxyEndpointItem raise @codec.DataError {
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
) -> ProxyEndpointDetail raise @codec.DataError {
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
) -> ProxyStructureItem raise @codec.DataError {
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
) -> ProxyStructureDetail raise @codec.DataError {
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
