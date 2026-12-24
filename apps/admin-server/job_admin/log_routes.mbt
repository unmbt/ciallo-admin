///|
fn mount_job_log_routes(
  api : @ciallo.App,
  job_ctx : JobAdminContext,
  req_auth : Bool,
) -> Unit raise @ciallo.AppBuildError {
  // 1. GET /system/jobs
  ignore(
    api.get_typed(
      "/system/jobs",
      ctx => {
        let q : JobPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @orm_ast.like_contains(q.keyword) {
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
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:job:query", req_auth),
      ).with_query((None : JobPageQuery?)),
    ),
  )

  // 2. GET /system/jobs/logs
  ignore(
    api.get_typed(
      "/system/jobs/logs",
      ctx => {
        let q : JobLogPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match q.job_id {
          Some(jid) =>
            where_clause = Some(
              @common.and_expr(
                where_clause,
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_job_log", name="job_id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(jid)),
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
                  left=@orm_ast.Expr::Column(table="sys_job_log", name="status"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(
                    @orm_schema.SqlValue::Text(st.trim().to_upper().to_owned()),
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:job:query", req_auth),
      ).with_query((None : JobLogPageQuery?)),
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
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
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
          Err(err) => {
            let msg = match err {
              @queue.QueueError::InvalidCron(m) => m
              _ => "invalid cron expression"
            }
            @common.CronPreviewResp::{
              valid: false,
              error_message: Some(msg),
              next_runs_ms: [],
            }
          }
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_job_preview_cron",
        summary="Validate Cron expression and preview next execution timestamps",
        security=if req_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:job:query", req_auth),
      ),
    ),
  )
}
