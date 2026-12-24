///|
fn mount_endpoint_write_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  let req_auth = sc_ctx.require_auth

  // POST /service-center/endpoints
  ignore(
    api.post_typed(
      "/service-center/endpoints",
      status=201,
      (ctx, req : CreateProxyEndpointReq) => {
        if load_service_row(sc_ctx.db, req.service_id) is None {
          raise @common.err_not_found("parent proxy service not found")
        }
        let code = req.interface_code.trim().to_owned()
        let meth = normalize_http_method(req.http_method)
        let route_path = normalize_proxy_route_path(req.route_path)
        let upstream_path = req.upstream_path.trim().to_owned()
        let dup : Array[@orm_schema.SqlRow] = sc_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sc_endpoint",
            where_clause=@orm_ast.col("service_id")
              .eq(req.service_id)
              .and_(@orm_ast.col("interface_code").eq(code)),
            limit=1,
          ),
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("service-center:interface:create", req_auth),
          sc_ctx.repeat_guard,
        ),
      ),
    ),
  )

  // PUT /service-center/endpoints/:id
  ignore(
    api.put_typed(
      "/service-center/endpoints/:id",
      (ctx, req : UpdateProxyEndpointReq) => {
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("service-center:interface:update", req_auth),
          sc_ctx.repeat_guard,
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:interface:changeStatus", req_auth,
        ),
      ),
    ),
  )

  // DELETE /service-center/endpoints/:id
  ignore(
    api.delete_no_content(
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
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="service_center_endpoint_delete",
        summary="Soft-delete a proxy endpoint",
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "service-center:interface:delete", req_auth,
        ),
      ),
    ),
  )
}
