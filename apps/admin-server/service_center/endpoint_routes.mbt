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
        let out : Array[ProxyEndpointOption] = []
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
        let q : ProxyEndpointPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @orm_ast.like_contains(q.keyword) {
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
        let records : Array[ProxyEndpointItem] = []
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:interface:query", req_auth,
        ),
      ).with_query((None : ProxyEndpointPageQuery?)),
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
        ProxyDebugContextResp::{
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:interface:query", req_auth,
        ),
      ),
    ),
  )

  mount_endpoint_write_routes(api, sc_ctx)
}
