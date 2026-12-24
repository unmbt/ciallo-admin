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
        let out : Array[ProxyServiceOption] = []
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
        let q : ProxyServicePageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @orm_ast.like_contains(q.keyword) {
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
        let records : Array[ProxyServiceItem] = []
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:service:query", req_auth,
        ),
      ).with_query((None : ProxyServicePageQuery?)),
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
      (ctx, req : CreateProxyServiceReq) => {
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
        let dup : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_service",
            where_clause=@orm_ast.col("service_code").eq(code),
            limit=1,
          ),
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("service-center:service:create", req_auth),
          sc_ctx.repeat_guard,
        ),
      ),
    ),
  )

  // PUT /service-center/services/:id
  ignore(
    api.put_typed(
      "/service-center/services/:id",
      (ctx, req : UpdateProxyServiceReq) => {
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("service-center:service:update", req_auth),
          sc_ctx.repeat_guard,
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:service:changeStatus", req_auth,
        ),
      ),
    ),
  )

  // DELETE /service-center/services/:id
  ignore(
    api.delete_no_content(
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
        let ep_refs : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_endpoint",
            soft_delete_col="deleted",
            where_clause=@orm_ast.col("service_id")
              .eq(id)
              .or_(@orm_ast.col("target_service_id").eq(id)),
            limit=1,
          ),
        )
        if !ep_refs.is_empty() {
          raise @common.err_reference_exists(
            "cannot delete service while active endpoints reference it",
          )
        }
        let auth_refs : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_service",
            soft_delete_col="deleted",
            where_clause=@orm_ast.col("auth_service_id").eq(id),
            limit=1,
          ),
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
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_service_delete",
        summary="Soft-delete a proxy service",
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:service:delete", req_auth,
        ),
      ),
    ),
  )
}
