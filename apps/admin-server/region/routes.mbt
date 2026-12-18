///|
/// Administrative Region CRUD, Closure-backed Queries, Lookup, and Streaming Import routes.

///|
fn resolve_actor_id(ctx : @ciallo.Context) -> String {
  match ctx.get(@security.token_session_key) {
    Some(sess) if !sess.subject.is_empty() => sess.subject
    _ =>
      match ctx.get_state(@security.principal_key) {
        Some(p) if !p.subject.is_empty() => p.subject
        _ => "system"
      }
  }
}

///|
fn resolve_actor_numeric_id(ctx : @ciallo.Context) -> Int64 {
  let raw = resolve_actor_id(ctx)
  @string.parse_int64(raw) catch {
    _ => 1L
  }
}

///|
fn check_optional_permission(
  ctx : @ciallo.Context,
  perm : String,
  require_auth : Bool,
) -> Unit raise @ciallo.HttpError {
  if !require_auth {
    return
  }
  match ctx.get(@security.token_session_key) {
    Some(sess) =>
      if !sess.permissions.contains(perm) && !sess.permissions.contains("*") {
        raise @common.err_forbidden("missing permission: \{perm}")
      }
    None => raise @common.err_unauthorized("authentication required")
  }
}

///|
fn parse_version_query(ctx : @ciallo.Context) -> Int64 raise @ciallo.HttpError {
  let raw = match ctx.query("version") {
    Some(v) => v
    None =>
      raise @common.err_bad_request("missing required query parameter: version")
  }
  @common.parse_id_param(raw, field="version")
}

///|
async fn load_region_row_by_id(db : @orm_query.Db, id : Int64) -> RegionRow {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_region", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
      ),
      limit=1,
    ),
  )
  if rows.is_empty() {
    raise @common.err_not_found("region not found")
  }
  decode_region_row(rows[0])
}

///|
async fn load_region_row_tx(tx : @orm_query.DbTx, id : Int64) -> RegionRow {
  let rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_region", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
      ),
      limit=1,
    ),
  )
  if rows.is_empty() {
    raise @common.err_not_found("region not found")
  }
  decode_region_row(rows[0])
}

///|
fn filter_region_items(
  items : Array[@common.RegionItem],
  keyword : String?,
  status : Int32?,
  parent_id : Int64?,
  descendant_ids : Map[Int64, Bool]?,
  effective_only : Bool,
) -> Array[@common.RegionItem] {
  let kw_lower : String? = match keyword {
    Some(s) => {
      let t = s.trim().to_lower().to_owned()
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    None => None
  }
  let out : Array[@common.RegionItem] = []
  for it in items {
    if effective_only && !it.effective {
      continue
    }
    match status {
      Some(st) if it.status != st => continue
      _ => ()
    }
    match parent_id {
      Some(pid) if it.parent_id != pid => continue
      _ => ()
    }
    match descendant_ids {
      Some(ds) if !ds.contains(it.id) => continue
      _ => ()
    }
    match kw_lower {
      Some(kw) =>
        if !it.name.to_lower().contains(kw) && !it.code.to_lower().contains(kw) {
          continue
        }
      None => ()
    }
    out.push(it)
  }
  out
}

///|
fn[T] slice_page(
  all : Array[T],
  page : @common.NormalizedPage,
) -> @common.PageResult[T] {
  let total = all.length().to_int64()
  let records : Array[T] = []
  let start = page.offset
  let end = if start + page.page_size > all.length() {
    all.length()
  } else {
    start + page.page_size
  }
  if start < all.length() {
    for i in start..<end {
      records.push(all[i])
    }
  }
  {
    page_num: page.page_num,
    page_size: page.page_size,
    total_count: total,
    records,
  }
}

///|
async fn load_all_enriched_regions(
  db : @orm_query.Db,
) -> Array[@common.RegionItem] raise @codec.DataError {
  let sql_rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
      order_by=[
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_region", name="sort_order"),
          dir: @orm_ast.SortDir::Asc,
        },
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_region", name="id"),
          dir: @orm_ast.SortDir::Asc,
        },
      ],
    ),
  )
  let rows : Array[RegionRow] = []
  for r in sql_rows {
    rows.push(decode_region_row(r))
  }
  enrich_region_items(db, rows)
}

///|
async fn load_closure_descendants(
  db : @orm_query.Db,
  ancestor_id : Int64,
) -> Map[Int64, Bool] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT descendant_id FROM sys_region_closure WHERE ancestor_id = :anc",
    params=[("anc", @orm_schema.SqlValue::Int64(ancestor_id))],
  )
  let out : Map[Int64, Bool] = Map([])
  for r in rows {
    let did : Int64 = r.decode_by_name("descendant_id")
    out[did] = true
  }
  out
}

///|
/// Mounts all Administrative Region CRUD, Lookup, and Streaming CSV/XLSX Import routes onto `api`
/// (mounted under `/api/v1` in `admin-server/app.mbt`).

///|
pub(all) struct RegionContext {
  db : @orm_query.Db
  id_factory : @common.IdFactory
  clock : &@ciallo.Clock
  require_auth : Bool
}

///|
pub fn RegionContext::RegionContext(
  db~ : @orm_query.Db,
  id_factory~ : @common.IdFactory,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  require_auth~ : Bool = true,
) -> RegionContext {
  { db, id_factory, clock, require_auth, }
}

///|
pub fn mount_region_routes(
  api : @ciallo.App,
  region_ctx : RegionContext,
) -> Unit raise @ciallo.AppBuildError {
  let db = region_ctx.db
  let id_factory = region_ctx.id_factory
  let clock = region_ctx.clock
  let require_auth = region_ctx.require_auth
  let guards : Array[async (@ciallo.Context) -> @http.Response?] = if require_auth {
    [@security.require_authenticated()]
  } else {
    []
  }
  ignore(
    api.guard_group(bearer_auth=require_auth, before_handle=guards, api => {
      // === Tag: lookup (Regions) ===

      // 1. GET /lookup/regions
      ignore(
        api.get_typed(
          "/lookup/regions",
          ctx => {
            let q : @common.LookupPageQuery = ctx.query_as()
            let pg = @common.normalize_page(q.page_num, q.page_size)
            let all = load_all_enriched_regions(db)
            let filtered = filter_region_items(
              all,
              q.keyword,
              None,
              q.parent_id,
              None,
              true,
            ).map(it => @common.RegionLookupItem::{
              id: it.id,
              code: it.code,
              name: it.name,
              parent_id: it.parent_id,
              level: it.level,
            })
            slice_page(filtered, pg)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="lookup_region_page",
            summary="Page effective administrative regions for cascader/lookup",
            tags=["lookup"],
            bearer_auth=require_auth,
            before_handle=[],
          ).with_query((None : @common.LookupPageQuery?)),
        ),
      )

      // 2. POST /lookup/regions/resolve
      ignore(
        api.post_typed(
          "/lookup/regions/resolve",
          (_ctx, req : @common.BatchIdsReq) => {
            if req.ids.is_empty() || req.ids.length() > 100 {
              raise @common.err_bad_request(
                "ids must contain between 1 and 100 items",
              )
            }
            let wanted : Map[Int64, Bool] = Map([])
            for id in req.ids {
              if id <= 0L {
                raise @common.err_bad_request(
                  "all ids must be positive integers",
                )
              }
              wanted[id] = true
            }
            let all = load_all_enriched_regions(db)
            let out : Array[@common.RegionLookupItem] = []
            for it in all {
              if wanted.contains(it.id) && it.effective {
                out.push({
                  id: it.id,
                  code: it.code,
                  name: it.name,
                  parent_id: it.parent_id,
                  level: it.level,
                })
              }
            }
            out
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="lookup_region_resolve",
            summary="Batch resolve effective regions by IDs",
            tags=["lookup"],
            bearer_auth=require_auth,
            before_handle=[],
          ),
        ),
      )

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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            response_schema=@schema.schema_of(
              (None : @common.RegionImportJobView?),
            ),
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            let all : Array[@common.RegionImportDiffRow] = []
            for r in sql_rows {
              all.push(decode_import_diff_row(r))
            }
            slice_page(all, pg)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_import_diff_page",
            summary="Page preview diff rows for a region import job",
            tags=["system-region-import"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            let all : Array[@common.RegionImportErrorRow] = []
            for r in sql_rows {
              all.push(decode_import_error_row(r))
            }
            slice_page(all, pg)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_import_errors_page",
            summary="Page validation error rows for a region import job",
            tags=["system-region-import"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
          ).with_query((None : @common.PageQuery?)),
        ),
      )

      // 8. POST /system/regions/imports/:id/confirm
      ignore(
        api.post_typed(
          "/system/regions/imports/:id/confirm",
          (ctx, req : @common.ConfirmRegionImportReq) => {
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms~,
            )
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
            response_schema=@schema.schema_of(
              (None : @common.RegionImportJobView?),
            ),
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms~,
            )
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
            response_schema=@schema.schema_of(
              (None : @common.RegionImportJobView?),
            ),
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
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
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms~,
            )
            let cancelled = actor_db.transaction(tx => {
              let (cur, _) = load_import_job_tx(tx, job_id)
              if cur.state == "SUCCESS" {
                raise @common.err_conflict(
                  "cannot cancel an already succeeded job",
                )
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
            response_schema=@schema.schema_of(
              (None : @common.RegionImportJobView?),
            ),
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:import", require_auth,
            ),
          ),
        ),
      )

      // === Tag: system-region ===

      // 12. GET /system/regions/children
      ignore(
        api.get_typed(
          "/system/regions/children",
          ctx => {
            let q : @common.RegionChildrenQuery = ctx.query_as()
            let pid = q.parent_id.unwrap_or(0L)
            if pid < 0L {
              raise @common.err_bad_request("parentId must be non-negative")
            }
            if pid != 0L {
              ignore(load_region_row_by_id(db, pid))
            }
            let all = load_all_enriched_regions(db)
            filter_region_items(
              all,
              q.keyword,
              q.status,
              Some(pid),
              None,
              false,
            )
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_children",
            summary="List direct children of a region node (parentId=0 for provinces)",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:query", require_auth,
            ),
          ).with_query((None : @common.RegionChildrenQuery?)),
        ),
      )

      // 13. GET /system/regions
      ignore(
        api.get_typed(
          "/system/regions",
          ctx => {
            let q : @common.RegionPageQuery = ctx.query_as()
            let pg = @common.normalize_page(q.page_num, q.page_size)
            let desc_ids : Map[Int64, Bool]? = match q.ancestor_id {
              Some(anc) if anc > 0L => Some(load_closure_descendants(db, anc))
              _ => None
            }
            let all = load_all_enriched_regions(db)
            let filtered = filter_region_items(
              all,
              q.keyword,
              q.status,
              q.parent_id,
              desc_ids,
              false,
            )
            slice_page(filtered, pg)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_page",
            summary="Page administrative regions with closure ancestor/parent/keyword filters",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:query", require_auth,
            ),
          ).with_query((None : @common.RegionPageQuery?)),
        ),
      )

      // 14. GET /system/regions/:id/ancestors
      ignore(
        api.get_typed(
          "/system/regions/:id/ancestors",
          ctx => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            ignore(load_region_row_by_id(db, id))
            let closure_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
              db,
              "SELECT ancestor_id, depth FROM sys_region_closure WHERE descendant_id = :id ORDER BY depth DESC",
              params=[("id", @orm_schema.SqlValue::Int64(id))],
            )
            let all = load_all_enriched_regions(db)
            let by_id : Map[Int64, @common.RegionItem] = Map([])
            for it in all {
              by_id[it.id] = it
            }
            let out : Array[@common.RegionItem] = []
            for r in closure_rows {
              let aid : Int64 = r.decode_by_name("ancestor_id")
              match by_id.get(aid) {
                Some(item) => out.push(item)
                None => ()
              }
            }
            out
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_ancestors",
            summary="Get ordered ancestor chain (root to node) via sys_region_closure",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:query", require_auth,
            ),
          ),
        ),
      )

      // 15. GET /system/regions/:id
      ignore(
        api.get_typed(
          "/system/regions/:id",
          ctx => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            let row = load_region_row_by_id(db, id)
            let enriched = enrich_region_items(db, [row])
            enriched[0]
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_get",
            summary="Get administrative region detail by ID",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:query", require_auth,
            ),
          ),
        ),
      )

      // 16. POST /system/regions
      ignore(
        api.post_typed(
          "/system/regions",
          status=201,
          (ctx, req : @common.CreateRegionReq) => {
            let code = validate_region_code(req.code, req.level)
            let name = validate_region_name(req.name)
            let status = validate_region_status(req.status.unwrap_or(0))
            if status == 1 {
              check_optional_permission(
                ctx, "system:region:changeStatus", require_auth,
              )
            }
            let parent_id = req.parent_id.unwrap_or(0L)
            if parent_id < 0L {
              raise @common.err_bad_request("parentId must be non-negative")
            }
            let sort_order = req.sort_order.unwrap_or(0)
            let remark = validate_region_remark(req.remark)
            let new_id = next_snowflake_id(id_factory)
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms=clock.now_ms(),
            )
            let created_row = actor_db.transaction(tx => {
              ignore(lock_region_revision(tx))
              let parent_level : Int32? = if parent_id == 0L {
                None
              } else {
                let p = load_region_row_tx(tx, parent_id)
                if closure_depth(tx, parent_id) >= max_region_depth - 1 {
                  raise @common.err_bad_request(
                    "region exceeds maximum depth 5",
                  )
                }
                Some(p.level)
              }
              validate_region_parent(req.level, parent_level)
              let _ = tx.insert(
                @orm_ast.InsertAst::InsertAst(
                  table="sys_region",
                  columns=[
                    "id", "parent_id", "code", "name", "level", "status", "sort_order",
                    "remark", "version",
                  ],
                  values=[
                    [
                      @orm_schema.SqlValue::Int64(new_id),
                      @orm_schema.SqlValue::Int64(parent_id),
                      @orm_schema.SqlValue::Text(code),
                      @orm_schema.SqlValue::Text(name),
                      @orm_schema.SqlValue::Int32(req.level),
                      @orm_schema.SqlValue::Int32(status),
                      @orm_schema.SqlValue::Int32(sort_order),
                      sql_opt_text(remark),
                      @orm_schema.SqlValue::Int64(1L),
                    ],
                  ],
                ),
              ) catch {
                @codec.DataError::UniqueViolation(_) =>
                  raise @common.err_conflict(
                    "region code already exists: \{code}",
                  )
                err => raise err
              }
              closure_insert_node(tx, new_id, parent_id)
              bump_region_revision(tx)
              load_region_row_tx(tx, new_id)
            })
            enrich_region_items(db, [created_row])[0]
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_create",
            summary="Create a new administrative region and update sys_region_closure",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:create", require_auth,
            ),
          ),
        ),
      )

      // 17. PUT /system/regions/:id
      ignore(
        api.put_typed(
          "/system/regions/:id",
          (ctx, req : @common.UpdateRegionReq) => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            let name = validate_region_name(req.name)
            let remark = validate_region_remark(req.remark)
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms=clock.now_ms(),
            )
            let updated_row = actor_db.transaction(tx => {
              ignore(lock_region_revision(tx))
              let existing = load_region_row_tx(tx, id)
              if existing.version != req.version {
                raise @common.err_version_conflict()
              }
              let next_sort = req.sort_order.unwrap_or(existing.sort_order)
              let res = tx.update(
                @orm_ast.UpdateAst::UpdateAst(
                  table="sys_region",
                  version_col="version",
                  expected_version=req.version,
                  assignments=[
                    (
                      "name",
                      @orm_ast.Expr::Param(@orm_schema.SqlValue::Text(name)),
                    ),
                    (
                      "sort_order",
                      @orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int32(next_sort),
                      ),
                    ),
                    ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
                  ],
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_region",
                        name="deleted",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
                    ),
                  ]),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
              bump_region_revision(tx)
              load_region_row_tx(tx, id)
            })
            enrich_region_items(db, [updated_row])[0]
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_update",
            summary="Update an administrative region with optimistic version lock",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:update", require_auth,
            ),
          ),
        ),
      )

      // 18. PUT /system/regions/:id/status
      ignore(
        api.put_typed(
          "/system/regions/:id/status",
          (ctx, req : @common.VersionedStatusReq) => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            let status = validate_region_status(req.status)
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms=clock.now_ms(),
            )
            let updated_row = actor_db.transaction(tx => {
              ignore(lock_region_revision(tx))
              let existing = load_region_row_tx(tx, id)
              if existing.version != req.version {
                raise @common.err_version_conflict()
              }
              let res = tx.update(
                @orm_ast.UpdateAst::UpdateAst(
                  table="sys_region",
                  version_col="version",
                  expected_version=req.version,
                  assignments=[
                    (
                      "status",
                      @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(status)),
                    ),
                  ],
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_region",
                        name="deleted",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
                    ),
                  ]),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
              bump_region_revision(tx)
              load_region_row_tx(tx, id)
            })
            enrich_region_items(db, [updated_row])[0]
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_change_status",
            summary="Enable or disable an administrative region",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:changeStatus", require_auth,
            ),
          ),
        ),
      )

      // 19. PUT /system/regions/:id/parent
      ignore(
        api.put_typed(
          "/system/regions/:id/parent",
          (ctx, req : @common.MoveParentReq) => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            if req.parent_id < 0L {
              raise @common.err_bad_request("parentId must be non-negative")
            }
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms=clock.now_ms(),
            )
            let updated_row = actor_db.transaction(tx => {
              ignore(lock_region_revision(tx))
              let existing = load_region_row_tx(tx, id)
              if existing.version != req.version {
                raise @common.err_version_conflict()
              }
              if id == req.parent_id || closure_contains(tx, id, req.parent_id) {
                raise @common.err_bad_request(
                  "cannot move region under itself or its descendant",
                )
              }
              let parent_level : Int32? = if req.parent_id == 0L {
                None
              } else {
                let p = load_region_row_tx(tx, req.parent_id)
                if closure_depth(tx, req.parent_id) + 1 + closure_height(tx, id) >=
                  max_region_depth {
                  raise @common.err_bad_request(
                    "moving region subtree exceeds maximum depth 5",
                  )
                }
                Some(p.level)
              }
              validate_region_parent(existing.level, parent_level)
              closure_move_subtree(tx, id, req.parent_id)
              let res = tx.update(
                @orm_ast.UpdateAst::UpdateAst(
                  table="sys_region",
                  version_col="version",
                  expected_version=req.version,
                  assignments=[
                    (
                      "parent_id",
                      @orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(req.parent_id),
                      ),
                    ),
                  ],
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_region",
                        name="deleted",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
                    ),
                  ]),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
              bump_region_revision(tx)
              load_region_row_tx(tx, id)
            })
            enrich_region_items(db, [updated_row])[0]
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_move",
            summary="Move a region subtree under a new parent and recompute sys_region_closure",
            tags=["system-region"],
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:move", require_auth,
            ),
          ),
        ),
      )

      // 20. DELETE /system/regions/:id?version=...
      ignore(
        api.delete(
          "/system/regions/:id",
          ctx => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            let version = parse_version_query(ctx)
            let actor_db = @common.db_with_actor(
              db,
              resolve_actor_id(ctx),
              now_ms=clock.now_ms(),
            )
            actor_db.transaction(tx => {
              ignore(lock_region_revision(tx))
              let existing = load_region_row_tx(tx, id)
              if existing.version != version {
                raise @common.err_version_conflict()
              }
              let children : Array[@orm_schema.SqlRow] = tx.find_all(
                @orm_ast.SelectAst::SelectAst(
                  from_table="sys_region",
                  soft_delete_col="deleted",
                  where_clause=@orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_region",
                      name="parent_id",
                    ),
                    op=@orm_ast.BinaryOp::Eq,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                  ),
                  limit=1,
                ),
              )
              if !children.is_empty() {
                raise @common.err_reference_exists("region has child regions")
              }
              let res = tx.delete(
                @orm_ast.DeleteAst::DeleteAst(
                  table="sys_region",
                  soft_delete_col="deleted",
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_region",
                        name="version",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(version),
                      ),
                    ),
                  ]),
                ),
              )
              if res.rows_affected == 0L {
                raise @common.err_version_conflict()
              }
              closure_delete_node(tx, id)
              bump_region_revision(tx)
            })
            @http.Response::empty(status=204)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_region_delete",
            status=204,
            summary="Soft-delete a leaf region and remove its sys_region_closure edges",
            tags=["system-region"],
            response_kind=@openapi.ResponseKind::Empty,
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:region:delete", require_auth,
            ),
          ),
        ),
      )
    }),
  )
}
