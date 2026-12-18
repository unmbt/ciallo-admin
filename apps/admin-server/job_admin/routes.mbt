///|
/// Scheduled Job Admin Console routes (`/system/jobs/*`, OpenAPI tag `system-job`
/// -> Eden `client.systemJob.*`):
/// - `sys_job` CRUD with optimistic locking & 5/6-field Cron validation
/// - `POST /system/jobs/cron-preview` next-N execution preview (`@queue.CronExpr`)
/// - `POST /system/jobs/:id/trigger` remote `job-server` forward or inline audit record
/// - `sys_job_log` paginated & detail queries

///|
pub struct JobAdminContext {
  db : @orm_query.Db
  ids : @common.IdFactory
  clock : &@runtime.Clock
  http_client : &@runtime.HttpClient?
  job_server_url : String?
  internal_token : String?
  require_auth : Bool
}

///|
pub fn JobAdminContext::JobAdminContext(
  db~ : @orm_query.Db,
  ids~ : @common.IdFactory,
  clock~ : &@runtime.Clock = @runtime.SystemClock::SystemClock(),
  http_client? : &@runtime.HttpClient,
  job_server_url? : String,
  internal_token? : String,
  require_auth~ : Bool = true,
) -> JobAdminContext {
  { db, ids, clock, http_client, job_server_url, internal_token, require_auth, }
}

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
fn set_param(
  col : String,
  val : @orm_schema.SqlValue,
) -> (String, @orm_ast.Expr) {
  (col, @orm_ast.Expr::Param(val))
}

///|
fn where_id_ver_active(
  table : String,
  id : Int64,
  ver : Int64,
) -> @orm_ast.Expr {
  @orm_ast.Expr::And([
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="id"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
    ),
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="version"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(ver)),
    ),
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="deleted"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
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
/// Parses either a standard 5-field (`min hour dom month dow`) or 6-field
/// (`sec min hour dom month dow`) Cron expression using `@queue.CronExpr`.
pub fn parse_cron_expr(
  raw : StringView,
) -> @queue.CronExpr raise @queue.QueueError {
  let trimmed = raw.trim().to_owned()
  let fields : Array[String] = []
  for part in trimmed.split(" ") {
    let tok = part.trim()
    if !tok.is_empty() {
      fields.push(tok.to_owned())
    }
  }
  if fields.length() == 6 {
    @queue.CronExpr::parse_with_seconds(trimmed[:])
  } else {
    @queue.CronExpr::parse(trimmed[:])
  }
}

///|
fn validate_cron_or_400(raw : String) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  ignore(
    parse_cron_expr(trimmed[:]) catch {
      err =>
        raise @common.err_bad_request(
          "invalid cron expression: \{Repr(err)}",
          code="INVALID_CRON",
        )
    },
  )
  trimmed
}

///|
fn validate_optional_payload_json(
  raw : String?,
) -> @orm_schema.SqlValue raise @ciallo.HttpError {
  match raw {
    None => @orm_schema.SqlValue::Null
    Some(s) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        @orm_schema.SqlValue::Null
      } else {
        ignore(
          @json.parse(t) catch {
            _ => raise @common.err_bad_request("payloadJson must be valid JSON")
          },
        )
        @orm_schema.SqlValue::Text(t)
      }
    }
  }
}

///|
fn parse_version_query(ctx : @ciallo.Context) -> Int64 raise @ciallo.HttpError {
  let raw = match ctx.query("version") {
    Some(v) if !v.trim().is_empty() => v
    _ =>
      raise @common.err_bad_request("missing required query parameter: version")
  }
  @common.parse_id_param(raw[:], field="version")
}

///|
fn row_to_job_item(
  row : @orm_schema.SqlRow,
) -> @common.SysJobItem raise @codec.DataError {
  let disallow_int : Int32 = row.decode_by_name("disallow_concurrent")
  {
    id: row.decode_by_name("id"),
    job_code: row.decode_by_name("job_code"),
    job_name: row.decode_by_name("job_name"),
    job_group: row.decode_by_name("job_group"),
    handler_key: row.decode_by_name("handler_key"),
    cron_expr: row.decode_by_name("cron_expr"),
    tz_offset_mins: row.decode_by_name("tz_offset_mins"),
    payload_json: row.decode_by_name("payload_json"),
    disallow_concurrent: disallow_int != 0,
    timeout_ms: row.decode_by_name("timeout_ms"),
    status: row.decode_by_name("status"),
    remark: row.decode_by_name("remark"),
    version: row.decode_by_name("version"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
fn row_to_job_log_item(
  row : @orm_schema.SqlRow,
) -> @common.SysJobLogItem raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    job_id: row.decode_by_name("job_id"),
    job_code: row.decode_by_name("job_code"),
    job_name: row.decode_by_name("job_name"),
    handler_key: row.decode_by_name("handler_key"),
    trigger_type: row.decode_by_name("trigger_type"),
    trace_id: row.decode_by_name("trace_id"),
    node_id: row.decode_by_name("node_id"),
    status: row.decode_by_name("status"),
    started_at: row.decode_by_name("started_at"),
    finished_at: row.decode_by_name("finished_at"),
    duration_ms: row.decode_by_name("duration_ms"),
    message: row.decode_by_name("message"),
    error_detail: row.decode_by_name("error_detail"),
  }
}

///|
async fn load_job_row(
  db : @orm_query.Db,
  id : Int64,
) -> @orm_schema.SqlRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_job",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_job", name="id"),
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
    api.guard_group(bearer_auth=req_auth, before_handle=guards, api => {
      // 1. GET /system/jobs
      ignore(
        api.get_typed(
          "/system/jobs",
          ctx => {
            let q : @common.JobPageQuery = ctx.query_as()
            let pg = @common.normalize_page(q.page_num, q.page_size)
            let mut where_clause : @orm_ast.Expr? = None
            match @common.like_contains(q.keyword) {
              Some(pat) => {
                let cond = @orm_ast.Expr::Or([
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(table="sys_job", name="job_code"),
                    op=@orm_ast.BinaryOp::ILike,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
                  ),
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(table="sys_job", name="job_name"),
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
                      left=@orm_ast.Expr::Column(table="sys_job", name="status"),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int32(st),
                      ),
                    ),
                  ),
                )
              None => ()
            }
            let page : @schema.Page[@orm_schema.SqlRow] = job_ctx.db.find_page(
              @orm_ast.SelectAst::SelectAst(
                from_table="sys_job",
                soft_delete_col="deleted",
                where_clause?,
                order_by=[
                  @orm_ast.OrderBy::{
                    expr: @orm_ast.Expr::Column(table="sys_job", name="id"),
                    dir: @orm_ast.SortDir::Desc,
                  },
                ],
              ),
              page=pg.page_num,
              page_size=pg.page_size,
            )
            let records : Array[@common.SysJobItem] = []
            for r in page.items {
              records.push(row_to_job_item(r))
            }
            @common.PageResult::{
              page_num: pg.page_num,
              page_size: pg.page_size,
              total_count: page.total,
              records,
            }
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_page",
            summary="Page scheduled jobs",
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:query", req_auth),
          ).with_query((None : @common.JobPageQuery?)),
        ),
      )

      // 2. GET /system/jobs/logs
      ignore(
        api.get_typed(
          "/system/jobs/logs",
          ctx => {
            let q : @common.JobLogPageQuery = ctx.query_as()
            let pg = @common.normalize_page(q.page_num, q.page_size)
            let mut where_clause : @orm_ast.Expr? = None
            match q.job_id {
              Some(jid) =>
                where_clause = Some(
                  @common.and_expr(
                    where_clause,
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_job_log",
                        name="job_id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(jid),
                      ),
                    ),
                  ),
                )
              None => ()
            }
            match q.job_code {
              Some(code) if !code.trim().is_empty() =>
                where_clause = Some(
                  @common.and_expr(
                    where_clause,
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_job_log",
                        name="job_code",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(code.trim().to_owned()),
                      ),
                    ),
                  ),
                )
              _ => ()
            }
            match q.status {
              Some(st) if !st.trim().is_empty() =>
                where_clause = Some(
                  @common.and_expr(
                    where_clause,
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_job_log",
                        name="status",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(
                          st.trim().to_upper().to_owned(),
                        ),
                      ),
                    ),
                  ),
                )
              _ => ()
            }
            match q.trace_id {
              Some(tid) if !tid.trim().is_empty() =>
                where_clause = Some(
                  @common.and_expr(
                    where_clause,
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_job_log",
                        name="trace_id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(tid.trim().to_owned()),
                      ),
                    ),
                  ),
                )
              _ => ()
            }
            let log_db = @common.db_append_only(job_ctx.db)
            let page : @schema.Page[@orm_schema.SqlRow] = log_db.find_page(
              @orm_ast.SelectAst::SelectAst(
                from_table="sys_job_log",
                where_clause?,
                order_by=[
                  @orm_ast.OrderBy::{
                    expr: @orm_ast.Expr::Column(
                      table="sys_job_log",
                      name="started_at",
                    ),
                    dir: @orm_ast.SortDir::Desc,
                  },
                  @orm_ast.OrderBy::{
                    expr: @orm_ast.Expr::Column(table="sys_job_log", name="id"),
                    dir: @orm_ast.SortDir::Desc,
                  },
                ],
              ),
              page=pg.page_num,
              page_size=pg.page_size,
            )
            let records : Array[@common.SysJobLogItem] = []
            for r in page.items {
              records.push(row_to_job_log_item(r))
            }
            @common.PageResult::{
              page_num: pg.page_num,
              page_size: pg.page_size,
              total_count: page.total,
              records,
            }
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_log_page",
            summary="Page scheduled job execution logs",
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:query", req_auth),
          ).with_query((None : @common.JobLogPageQuery?)),
        ),
      )

      // 3. GET /system/jobs/logs/:id
      ignore(
        api.get_typed(
          "/system/jobs/logs/:id",
          ctx => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            let log_db = @common.db_append_only(job_ctx.db)
            let rows : Array[@orm_schema.SqlRow] = log_db.find_all(
              @orm_ast.SelectAst::SelectAst(
                from_table="sys_job_log",
                where_clause=@orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_job_log", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                limit=1,
              ),
            )
            if rows.is_empty() {
              raise @common.err_not_found("job execution log not found")
            }
            row_to_job_log_item(rows[0])
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_log_get",
            summary="Get scheduled job execution log detail",
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:query", req_auth),
          ),
        ),
      )

      // 4. POST /system/jobs/cron-preview
      ignore(
        api.post_typed(
          "/system/jobs/cron-preview",
          (_ctx, req : @common.CronPreviewReq) => {
            let tz = req.tz_offset_mins.unwrap_or(480)
            let raw_count = req.count.unwrap_or(5)
            let count = if raw_count < 1 {
              1
            } else if raw_count > 20 {
              20
            } else {
              raw_count
            }
            let parsed : Result[@queue.CronExpr, @queue.QueueError] = Ok(
              parse_cron_expr(req.cron_expr[:]),
            ) catch {
              err => Err(err)
            }
            match parsed {
              Ok(expr) => {
                let runs = expr.next_n_runs_ms(
                  after_ms=job_ctx.clock.now_ms(),
                  count~,
                  tz_offset_mins=tz,
                )
                @common.CronPreviewResp::{
                  valid: true,
                  error_message: None,
                  next_runs_ms: runs,
                }
              }
              Err(err) =>
                @common.CronPreviewResp::{
                  valid: false,
                  error_message: Some("\{Repr(err)}"),
                  next_runs_ms: [],
                }
            }
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_preview_cron",
            summary="Validate Cron expression and preview next execution timestamps",
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:query", req_auth),
          ),
        ),
      )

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
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:query", req_auth),
          ),
        ),
      )

      // 6. POST /system/jobs
      ignore(
        api.post_typed(
          "/system/jobs",
          status=201,
          (ctx, req : @common.CreateJobReq) => {
            let code = req.job_code.trim().to_owned()
            let name = req.job_name.trim().to_owned()
            let group = req.job_group.unwrap_or("DEFAULT").trim().to_owned()
            let handler = req.handler_key.trim().to_owned()
            let cron_expr = validate_cron_or_400(req.cron_expr)
            let payload_val = validate_optional_payload_json(req.payload_json)
            let dup : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
              job_ctx.db,
              "SELECT id FROM sys_job WHERE job_code = :code LIMIT 1",
              params=[("code", @orm_schema.SqlValue::Text(code))],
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
                raise @ciallo.HttpError::internal("failed to load created job")
            }
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_create",
            summary="Create a scheduled job",
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:create", req_auth),
          ),
        ),
      )

      // 7. PUT /system/jobs/:id
      ignore(
        api.put_typed(
          "/system/jobs/:id",
          (ctx, req : @common.UpdateJobReq) => {
            let id = @common.parse_id_param(ctx.require_param("id"))
            let existing = match load_job_row(job_ctx.db, id) {
              Some(r) => r
              None => raise @common.err_not_found("scheduled job not found")
            }
            let cur_ver : Int64 = existing.decode_by_name("version")
            if cur_ver != req.version {
              raise @common.err_version_conflict()
            }
            let cron_expr = validate_cron_or_400(req.cron_expr)
            let payload_val = validate_optional_payload_json(req.payload_json)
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
                  set_param(
                    "job_name",
                    @orm_schema.SqlValue::Text(req.job_name.trim().to_owned()),
                  ),
                  set_param("job_group", @orm_schema.SqlValue::Text(next_group)),
                  set_param(
                    "handler_key",
                    @orm_schema.SqlValue::Text(
                      req.handler_key.trim().to_owned(),
                    ),
                  ),
                  set_param("cron_expr", @orm_schema.SqlValue::Text(cron_expr)),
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
                  set_param("remark", opt_text_val(req.remark)),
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
                raise @ciallo.HttpError::internal("failed to load updated job")
            }
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_update",
            summary="Update a scheduled job",
            tags=["system-job"],
            bearer_auth=req_auth,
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
            tags=["system-job"],
            bearer_auth=req_auth,
            before_handle=@common.perm_guards(
              "system:job:changeStatus", req_auth,
            ),
          ),
        ),
      )

      // 9. DELETE /system/jobs/:id
      ignore(
        api.delete(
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
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                  ),
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(table="sys_job", name="version"),
                    op=@orm_ast.BinaryOp::Eq,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(ver)),
                  ),
                ]),
              ),
            )
            if res.rows_affected == 0L {
              raise @common.err_version_conflict()
            }
            ctx.no_content()
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_delete",
            summary="Soft-delete a scheduled job",
            tags=["system-job"],
            status=204,
            bearer_auth=req_auth,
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
                let req = @http.Request::Request(
                  meth=@http.Method::Post,
                  url="\{clean_base}/api/v1/internal/jobs/\{job_code}/trigger",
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
                  err =>
                    raise @ciallo.HttpError::custom(
                      status=502,
                      code="JOB_SERVER_UNREACHABLE",
                      message="failed to forward job trigger: \{Repr(err)}",
                    )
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
                @common.TriggerJobResp::{ job_code, trace_id, accepted: true, }
              }
            }
            ctx.ok(resp_dto)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_job_trigger",
            summary="Manually trigger a scheduled job",
            tags=["system-job"],
            response_schema=@schema.Schema::schema_node(
              (None : @common.TriggerJobResp?),
            ),
            bearer_auth=req_auth,
            before_handle=@common.perm_guards("system:job:trigger", req_auth),
          ),
        ),
      )
    }),
  )
}
