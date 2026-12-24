///|
/// Mounts all scheduled job console & execution log routes (`/system/jobs/*`) onto `api`.
pub fn mount_job_admin_routes(
  api : @ciallo.App,
  job_ctx : JobAdminContext,
) -> Unit raise @ciallo.AppBuildError {
  let req_auth = job_ctx.require_auth
  let guards : Array[async (@ciallo.Context) -> @http.Response?] = if req_auth {
    [@security.require_authenticated()]
  } else {
    []
  }
  ignore(
    api.guard_group(
      security=if req_auth { [@ciallo.bearer_security()] } else { [] },
      before_handle=guards,
      tags=["system-job"],
      api => {
        mount_job_log_routes(api, job_ctx, req_auth)

        // 5. GET /system/jobs/:id
        ignore(
          api.get_typed(
            "/system/jobs/:id",
            ctx => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              match load_job_row(job_ctx.db, id) {
                Some(r) => row_to_job_item(r)
                None => raise @common.err_not_found("scheduled job not found")
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_job_get",
              summary="Get scheduled job detail",
              security=if req_auth { [@ciallo.bearer_security()] } else { [] },
              before_handle=@common.perm_guards("system:job:query", req_auth),
            ),
          ),
        )

        // 6. POST /system/jobs
        ignore(
          api.post_typed(
            "/system/jobs",
            status=201,
            (ctx, req : CreateJobReq) => {
              let code = req.job_code.trim().to_owned()
              let name = req.job_name.trim().to_owned()
              let group = req.job_group.unwrap_or("DEFAULT").trim().to_owned()
              let handler = req.handler_key.trim().to_owned()
              if code.is_empty() {
                raise @common.err_bad_request("jobCode cannot be blank")
              }
              if name.is_empty() {
                raise @common.err_bad_request("jobName cannot be blank")
              }
              if handler.is_empty() {
                raise @common.err_bad_request("handlerKey cannot be blank")
              }
              let cron_expr = validate_cron_or_400(req.cron_expr)
              let payload_val = validate_optional_payload_json(req.payload_json)
              let dup : Array[@orm_schema.SqlRow] = job_ctx.db.find_all(
                @orm_ast.SelectAst::SelectAst(
                  from_table="sys_job",
                  where_clause=@orm_ast.col("job_code").eq(code),
                  limit=1,
                ),
              )
              if !dup.is_empty() {
                raise @common.err_conflict(
                  "job code '\{code}' already exists",
                  code="DUPLICATE_JOB_CODE",
                )
              }
              let new_id = job_ctx.ids.next_id()
              let actor = resolve_actor_id(ctx)
              let conn = @common.db_with_actor(
                job_ctx.db,
                actor,
                now_ms=job_ctx.clock.now_ms(),
              )
              let disallow = if req.disallow_concurrent.unwrap_or(true) {
                1
              } else {
                0
              }
              let timeout_ms = match req.timeout_ms {
                Some(t) if t > 0 => t
                _ => 60_000
              }
              ignore(
                conn.insert(
                  @orm_ast.InsertAst::InsertAst(
                    table="sys_job",
                    columns=[
                      "id", "job_code", "job_name", "job_group", "handler_key", "cron_expr",
                      "tz_offset_mins", "payload_json", "disallow_concurrent", "timeout_ms",
                      "status", "remark", "version", "deleted",
                    ],
                    values=[
                      [
                        @orm_schema.SqlValue::Int64(new_id),
                        @orm_schema.SqlValue::Text(code),
                        @orm_schema.SqlValue::Text(name),
                        @orm_schema.SqlValue::Text(
                          if group.is_empty() {
                            "DEFAULT"
                          } else {
                            group
                          },
                        ),
                        @orm_schema.SqlValue::Text(handler),
                        @orm_schema.SqlValue::Text(cron_expr),
                        @orm_schema.SqlValue::Int32(
                          req.tz_offset_mins.unwrap_or(480),
                        ),
                        payload_val,
                        @orm_schema.SqlValue::Int32(disallow),
                        @orm_schema.SqlValue::Int32(timeout_ms),
                        @orm_schema.SqlValue::Int32(req.status.unwrap_or(1)),
                        opt_text_val(req.remark),
                        @orm_schema.SqlValue::Int64(1L),
                        @orm_schema.SqlValue::Int64(0L),
                      ],
                    ],
                  ),
                ),
              )
              match load_job_row(job_ctx.db, new_id) {
                Some(r) => row_to_job_item(r)
                None =>
                  raise @ciallo.HttpError::internal(
                    "failed to load created job",
                  )
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_job_create",
              summary="Create a scheduled job",
              security=if req_auth { [@ciallo.bearer_security()] } else { [] },
              before_handle=@common.with_optional_guard(
                @common.perm_guards("system:job:create", req_auth),
                job_ctx.repeat_guard,
              ),
            ),
          ),
        )

        // 7. PUT /system/jobs/:id
        ignore(
          api.put_typed(
            "/system/jobs/:id",
            (ctx, req : UpdateJobReq) => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              let existing = match load_job_row(job_ctx.db, id) {
                Some(r) => r
                None => raise @common.err_not_found("scheduled job not found")
              }
              let cur_ver : Int64 = existing.decode_by_name("version")
              if cur_ver != req.version {
                raise @common.err_version_conflict()
              }
              let next_name = req.job_name.trim().to_owned()
              let next_handler = req.handler_key.trim().to_owned()
              if next_name.is_empty() {
                raise @common.err_bad_request("jobName cannot be blank")
              }
              if next_handler.is_empty() {
                raise @common.err_bad_request("handlerKey cannot be blank")
              }
              let cron_expr = validate_cron_or_400(req.cron_expr)
              let old_payload : String? = existing.decode_by_name(
                "payload_json",
              )
              let old_remark : String? = existing.decode_by_name("remark")
              let payload_val = match req.payload_json {
                Some(_) => validate_optional_payload_json(req.payload_json)
                None =>
                  match old_payload {
                    Some(s) => @orm_schema.SqlValue::Text(s)
                    None => @orm_schema.SqlValue::Null
                  }
              }
              let old_group : String = existing.decode_by_name("job_group")
              let old_tz : Int32 = existing.decode_by_name("tz_offset_mins")
              let old_disallow : Int32 = existing.decode_by_name(
                "disallow_concurrent",
              )
              let old_timeout : Int32 = existing.decode_by_name("timeout_ms")
              let next_group = match req.job_group {
                Some(g) if !g.trim().is_empty() => g.trim().to_owned()
                _ => old_group
              }
              let next_disallow = match req.disallow_concurrent {
                Some(true) => 1
                Some(false) => 0
                None => old_disallow
              }
              let next_timeout = match req.timeout_ms {
                Some(t) if t > 0 => t
                _ => old_timeout
              }
              let actor = resolve_actor_id(ctx)
              let conn = @common.db_with_actor(
                job_ctx.db,
                actor,
                now_ms=job_ctx.clock.now_ms(),
              )
              let res = conn.update(
                @orm_ast.UpdateAst::UpdateAst(
                  table="sys_job",
                  assignments=[
                    set_param(
                      "version",
                      @orm_schema.SqlValue::Int64(cur_ver + 1L),
                    ),
                    set_param("job_name", @orm_schema.SqlValue::Text(next_name)),
                    set_param(
                      "job_group",
                      @orm_schema.SqlValue::Text(next_group),
                    ),
                    set_param(
                      "handler_key",
                      @orm_schema.SqlValue::Text(next_handler),
                    ),
                    set_param(
                      "cron_expr",
                      @orm_schema.SqlValue::Text(cron_expr),
                    ),
                    set_param(
                      "tz_offset_mins",
                      @orm_schema.SqlValue::Int32(
                        req.tz_offset_mins.unwrap_or(old_tz),
                      ),
                    ),
                    set_param("payload_json", payload_val),
                    set_param(
                      "disallow_concurrent",
                      @orm_schema.SqlValue::Int32(next_disallow),
                    ),
                    set_param(
                      "timeout_ms",
                      @orm_schema.SqlValue::Int32(next_timeout),
                    ),
                    set_param(
                      "remark",
                      @common.merge_opt_text(req.remark, old_remark),
                    ),
                  ],
                  where_clause=where_id_ver_active("sys_job", id, cur_ver),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
              match load_job_row(job_ctx.db, id) {
                Some(r) => row_to_job_item(r)
                None =>
                  raise @ciallo.HttpError::internal(
                    "failed to load updated job",
                  )
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_job_update",
              summary="Update a scheduled job",
              security=if req_auth { [@ciallo.bearer_security()] } else { [] },
              before_handle=@common.perm_guards("system:job:update", req_auth),
            ),
          ),
        )

        // 8. PUT /system/jobs/:id/status
        ignore(
          api.put_typed(
            "/system/jobs/:id/status",
            (ctx, req : @common.VersionedStatusReq) => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              let existing = match load_job_row(job_ctx.db, id) {
                Some(r) => r
                None => raise @common.err_not_found("scheduled job not found")
              }
              let cur_ver : Int64 = existing.decode_by_name("version")
              if cur_ver != req.version {
                raise @common.err_version_conflict()
              }
              let actor = resolve_actor_id(ctx)
              let conn = @common.db_with_actor(
                job_ctx.db,
                actor,
                now_ms=job_ctx.clock.now_ms(),
              )
              let res = conn.update(
                @orm_ast.UpdateAst::UpdateAst(
                  table="sys_job",
                  assignments=[
                    set_param(
                      "version",
                      @orm_schema.SqlValue::Int64(cur_ver + 1L),
                    ),
                    set_param("status", @orm_schema.SqlValue::Int32(req.status)),
                  ],
                  where_clause=where_id_ver_active("sys_job", id, cur_ver),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
              match load_job_row(job_ctx.db, id) {
                Some(r) => row_to_job_item(r)
                None => raise @ciallo.HttpError::internal("failed to load job")
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_job_change_status",
              summary="Pause or resume a scheduled job",
              security=if req_auth { [@ciallo.bearer_security()] } else { [] },
              before_handle=@common.perm_guards(
                "system:job:changeStatus", req_auth,
              ),
            ),
          ),
        )

        // 9. DELETE /system/jobs/:id
        ignore(
          api.delete_no_content(
            "/system/jobs/:id",
            ctx => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              let ver = parse_version_query(ctx)
              let existing = match load_job_row(job_ctx.db, id) {
                Some(r) => r
                None => raise @common.err_not_found("scheduled job not found")
              }
              let cur_ver : Int64 = existing.decode_by_name("version")
              if cur_ver != ver {
                raise @common.err_version_conflict()
              }
              let actor = resolve_actor_id(ctx)
              let conn = @common.db_with_actor(
                job_ctx.db,
                actor,
                now_ms=job_ctx.clock.now_ms(),
              )
              let res = conn.delete(
                @orm_ast.DeleteAst::DeleteAst(
                  table="sys_job",
                  soft_delete_col="deleted",
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(table="sys_job", name="id"),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_job",
                        name="version",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(ver),
                      ),
                    ),
                  ]),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_job_delete",
              summary="Soft-delete a scheduled job",
              security=if req_auth { [@ciallo.bearer_security()] } else { [] },
              before_handle=@common.perm_guards("system:job:delete", req_auth),
            ),
          ),
        )

        // 10. POST /system/jobs/:id/trigger
        ignore(
          api.post(
            "/system/jobs/:id/trigger",
            ctx => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              let job_row = match load_job_row(job_ctx.db, id) {
                Some(r) => r
                None => raise @common.err_not_found("scheduled job not found")
              }
              let job_code : String = job_row.decode_by_name("job_code")
              let job_name : String = job_row.decode_by_name("job_name")
              let handler_key : String = job_row.decode_by_name("handler_key")
              let trace_id = ctx.trace_id()
              let resp_dto : @common.TriggerJobResp = match
                (job_ctx.job_server_url, job_ctx.http_client) {
                (Some(base_url), Some(client)) if !base_url.trim().is_empty() => {
                  let trimmed = base_url.trim().to_owned()
                  let clean_base = if trimmed.has_suffix("/") {
                    trimmed[:trimmed.length() - 1].to_owned()
                  } else {
                    trimmed
                  }
                  let headers = @http.Headers::Headers()
                  headers.set("x-trace-id", trace_id[:])
                  match job_ctx.internal_token {
                    Some(tok) if !tok.trim().is_empty() =>
                      headers.set("x-job-token", tok.trim())
                    _ => ()
                  }
                  let encoded_code = @url.percent_encode(job_code[:])
                  let req = @http.Request::Request(
                    meth=@http.Method::Post,
                    url="\{clean_base}/api/v1/internal/jobs/\{encoded_code}/trigger",
                    headers~,
                    body=@http.Body::Empty,
                  )
                  let resp = client.send_with_options(
                    req,
                    @runtime.HttpSendOptions::HttpSendOptions(
                      follow_redirects=false,
                      total_timeout_ms=5000,
                    ),
                  ) catch {
                    err => {
                      println(
                        "[WARN] job_admin: failed to forward job trigger (traceId=\{trace_id}): \{Repr(err)}",
                      )
                      raise @ciallo.HttpError::custom(
                        status=502,
                        code="JOB_SERVER_UNREACHABLE",
                        message="failed to forward job trigger (traceId=\{trace_id})",
                      )
                    }
                  }
                  @common.TriggerJobResp::{
                    job_code,
                    trace_id,
                    accepted: resp.status >= 200 && resp.status < 300,
                  }
                }
                _ => {
                  // Standalone fallback: record immediate manual execution audit entry in sys_job_log
                  let now_ms = job_ctx.clock.now_ms()
                  let log_id = job_ctx.ids.next_id()
                  ignore(
                    @orm_query.raw_exec(
                      job_ctx.db,
                      "INSERT INTO sys_job_log (id, job_id, job_code, job_name, handler_key, trigger_type, trace_id, node_id, status, started_at, finished_at, duration_ms, message) VALUES (:id, :jid, :jcode, :jname, :hkey, :ttype, :tid, :nid, :st, :sat, :fat, :dur, :msg)",
                      params=[
                        ("id", @orm_schema.SqlValue::Int64(log_id)),
                        ("jid", @orm_schema.SqlValue::Int64(id)),
                        ("jcode", @orm_schema.SqlValue::Text(job_code)),
                        ("jname", @orm_schema.SqlValue::Text(job_name)),
                        ("hkey", @orm_schema.SqlValue::Text(handler_key)),
                        ("ttype", @orm_schema.SqlValue::Text("MANUAL")),
                        ("tid", @orm_schema.SqlValue::Text(trace_id)),
                        ("nid", @orm_schema.SqlValue::Text("admin-server")),
                        ("st", @orm_schema.SqlValue::Text("SUCCESS")),
                        ("sat", @orm_schema.SqlValue::Int64(now_ms)),
                        ("fat", @orm_schema.SqlValue::Int64(now_ms)),
                        ("dur", @orm_schema.SqlValue::Int64(0L)),
                        (
                          "msg",
                          @orm_schema.SqlValue::Text(
                            "manual trigger accepted by admin-server",
                          ),
                        ),
                      ],
                    ),
                  )
                  @common.TriggerJobResp::{
                    job_code,
                    trace_id,
                    accepted: true,
                  }
                }
              }
              ctx.ok(resp_dto)
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_job_trigger",
              summary="Manually trigger a scheduled job",
              response_schema=@schema.Schema::schema_node(
                (None : @common.TriggerJobResp?),
              ),
              security=if req_auth { [@ciallo.bearer_security()] } else { [] },
              before_handle=@common.with_optional_guard(
                @common.perm_guards("system:job:trigger", req_auth),
                job_ctx.repeat_guard,
              ),
            ),
          ),
        )
      },
    ),
  )
}
