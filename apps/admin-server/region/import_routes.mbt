///|
fn mount_region_import_routes(
  api : @ciallo.App,
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  require_auth : Bool,
) -> Unit raise @ciallo.AppBuildError {
  // === Tag: system-region-import (registered before /system/regions/:id) ===

  // 3. GET /system/regions/imports/template.csv
  ignore(
    api.get(
      "/system/regions/imports/template.csv",
      _ctx => {
        let csv_text = "\u{FEFF}\{region_import_csv_header}\r\n"
        let bytes = @utf8.encode(csv_text)
        let headers = @http.Headers::Headers()
        headers.set("content-type", "text/csv; charset=utf-8")
        headers.set(
          "content-disposition", "attachment; filename=\"regions.csv\"",
        )
        headers.set("x-content-type-options", "nosniff")
        @http.Response::Response(
          status=200,
          headers~,
          body=@http.Body::Bytes(bytes),
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_template_csv",
        summary="Download UTF-8 CSV template for administrative region imports",
        tags=["system-region-import"],
        response_kind=@openapi.ResponseKind::Raw(content_type="text/csv"),
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )

  // 4. POST /system/regions/imports (multipart/form-data upload: field `file`)
  ignore(
    api.post(
      "/system/regions/imports",
      ctx => {
        let uploaded = ctx.read_uploaded_file(
          field="file",
          fallback_any_file=true,
          default_file_name="regions.csv",
          max_bytes=52_428_800L,
        )
        let owner_id = resolve_actor_numeric_id(ctx)
        let job = create_and_stage_import_job(
          db,
          id_factory,
          clock,
          owner_id,
          uploaded.file_name,
          uploaded.data,
        )
        ctx.json_response(job.to_json(), status=201)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_upload",
        status=201,
        summary="Upload CSV or XLSX file and create a region import preview job",
        tags=["system-region-import"],
        response_schema=@schema.schema_of((None : RegionImportJobView?)),
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )

  // 5. GET /system/regions/imports/:id
  ignore(
    api.get_typed(
      "/system/regions/imports/:id",
      ctx => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        let (job, _owner) = load_import_job_by_id(db, job_id)
        job
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_get",
        summary="Get region import job status and summary counters",
        tags=["system-region-import"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )

  // 6. GET /system/regions/imports/:id/diff
  ignore(
    api.get_typed(
      "/system/regions/imports/:id/diff",
      ctx => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        ignore(load_import_job_by_id(db, job_id))
        let q : @common.PageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let sql_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          db,
          "SELECT node_id, code, name, level, parent_id, parent_code, status, action, moved, status_changed, before_name, before_status FROM sys_region_import_row WHERE job_id = :jid ORDER BY level ASC, node_id ASC",
          params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
        )
        let all : Array[RegionImportDiffRow] = []
        for r in sql_rows {
          all.push(decode_import_diff_row(r))
        }
        slice_page(all, pg)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_diff_page",
        summary="Page preview diff rows for a region import job",
        tags=["system-region-import"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ).with_query((None : @common.PageQuery?)),
    ),
  )

  // 7. GET /system/regions/imports/:id/errors
  ignore(
    api.get_typed(
      "/system/regions/imports/:id/errors",
      ctx => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        ignore(load_import_job_by_id(db, job_id))
        let q : @common.PageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let sql_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          db,
          "SELECT row_no, message FROM sys_region_import_error WHERE job_id = :jid ORDER BY row_no ASC",
          params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
        )
        let all : Array[RegionImportErrorRow] = []
        for r in sql_rows {
          all.push(decode_import_error_row(r))
        }
        slice_page(all, pg)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_errors_page",
        summary="Page validation error rows for a region import job",
        tags=["system-region-import"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ).with_query((None : @common.PageQuery?)),
    ),
  )

  // 8. POST /system/regions/imports/:id/confirm
  ignore(
    api.post_typed(
      "/system/regions/imports/:id/confirm",
      (ctx, req : ConfirmRegionImportReq) => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        confirm_import_job(
          db,
          clock,
          resolve_actor_id(ctx),
          resolve_actor_numeric_id(ctx),
          job_id,
          req.preview_version,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_confirm",
        summary="Confirm and atomically publish a preview-ready region import job",
        tags=["system-region-import"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )

  // 9. POST /system/regions/imports/:id/revalidate
  ignore(
    api.post(
      "/system/regions/imports/:id/revalidate",
      ctx => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        let now_ms = clock.now_ms()
        let actor_db = @common.db_with_actor(db, resolve_actor_id(ctx), now_ms~)
        let job = actor_db.transaction(tx => {
          let (cur, _) = load_import_job_tx(tx, job_id)
          if cur.state == "SUCCESS" || cur.state == "CANCELLED" {
            raise @common.err_conflict(
              "cannot revalidate terminal import job in state '\{cur.state}'",
            )
          }
          build_import_projection(tx, job_id, now_ms, [])
        })
        ctx.json_response(job.to_json())
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_revalidate",
        summary="Recompute diff preview against the latest region revision",
        tags=["system-region-import"],
        response_schema=@schema.schema_of((None : RegionImportJobView?)),
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )

  // 10. POST /system/regions/imports/:id/retry
  ignore(
    api.post(
      "/system/regions/imports/:id/retry",
      ctx => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        let now_ms = clock.now_ms()
        let actor_db = @common.db_with_actor(db, resolve_actor_id(ctx), now_ms~)
        let job = actor_db.transaction(tx => {
          let (cur, _) = load_import_job_tx(tx, job_id)
          if cur.state != "FAILED" {
            raise @common.err_conflict(
              "only FAILED import jobs can be retried (current state: '\{cur.state}')",
            )
          }
          build_import_projection(tx, job_id, now_ms, [])
        })
        ctx.json_response(job.to_json())
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_retry",
        summary="Retry a failed region import job",
        tags=["system-region-import"],
        response_schema=@schema.schema_of((None : RegionImportJobView?)),
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )

  // 11. POST /system/regions/imports/:id/cancel
  ignore(
    api.post(
      "/system/regions/imports/:id/cancel",
      ctx => {
        let job_id = @common.parse_id_param(ctx.require_param("id"))
        let now_ms = clock.now_ms()
        let actor_db = @common.db_with_actor(db, resolve_actor_id(ctx), now_ms~)
        let cancelled = actor_db.transaction(tx => {
          let (cur, _) = load_import_job_tx(tx, job_id)
          if cur.state == "SUCCESS" {
            raise @common.err_conflict("cannot cancel an already succeeded job")
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_region_import_input WHERE job_id = :jid",
              params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_region_import_row WHERE job_id = :jid",
              params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_region_import_closure WHERE job_id = :jid",
              params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_region_import_error WHERE job_id = :jid",
              params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "UPDATE sys_region_import_job SET state = 'CANCELLED', cancel_requested = 1, cleaned = 1, updated_at = :ua WHERE id = :jid",
              params=[
                ("ua", @orm_schema.SqlValue::Int64(now_ms)),
                ("jid", @orm_schema.SqlValue::Int64(job_id)),
              ],
            ),
          )
          let (done_job, _) = load_import_job_tx(tx, job_id)
          done_job
        })
        ctx.json_response(cancelled.to_json())
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_import_cancel",
        summary="Cancel a region import job and clean staging rows",
        tags=["system-region-import"],
        response_schema=@schema.schema_of((None : RegionImportJobView?)),
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:import", require_auth),
      ),
    ),
  )
}
