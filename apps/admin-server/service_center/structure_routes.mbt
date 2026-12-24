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
        let out : Array[ProxyStructureOption] = []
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
        match @orm_ast.like_contains(q.keyword) {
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
        let records : Array[ProxyStructureItem] = []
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
      (ctx, req : CreateProxyStructureReq) => {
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("service-center:structure:create", req_auth),
          sc_ctx.repeat_guard,
        ),
      ),
    ),
  )

  // PUT /service-center/structures/:id
  ignore(
    api.put_typed(
      "/service-center/structures/:id",
      (ctx, req : UpdateProxyStructureReq) => {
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("service-center:structure:update", req_auth),
          sc_ctx.repeat_guard,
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:structure:changeStatus", req_auth,
        ),
      ),
    ),
  )

  // DELETE /service-center/structures/:id
  ignore(
    api.delete_no_content(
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
        let svc_refs : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_service",
            soft_delete_col="deleted",
            where_clause=@orm_ast.col("structure_id").eq(id),
            limit=1,
          ),
        )
        let ep_refs : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_endpoint",
            soft_delete_col="deleted",
            where_clause=@orm_ast.col("structure_id").eq(id),
            limit=1,
          ),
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
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_structure_delete",
        summary="Soft-delete a proxy response structure",
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:structure:delete", req_auth,
        ),
      ),
    ),
  )
}
