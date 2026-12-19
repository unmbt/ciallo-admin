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
  repeat_guard : (async (@ciallo.Context) -> @http.Response?)?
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
  repeat_guard? : async (@ciallo.Context) -> @http.Response?,
) -> JobAdminContext {
  {
    db,
    ids,
    clock,
    http_client,
    job_server_url,
    internal_token,
    require_auth,
    repeat_guard,
  }
}

///|
fn resolve_actor_id(ctx : @ciallo.Context) -> String {
  @common.current_actor_id(ctx)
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
  @orm_ast.col("id", table~)
  .eq(id)
  .and_(@orm_ast.col("version", table~).eq(ver))
  .and_(@orm_ast.col("deleted", table~).eq(0L))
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
  @queue.CronExpr::parse_auto(raw)
}

///|
fn validate_cron_or_400(raw : String) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  ignore(
    parse_cron_expr(trimmed[:]) catch {
      @queue.QueueError::InvalidCron(msg) =>
        raise @common.err_bad_request(
          "invalid cron expression: \{msg}",
          code="INVALID_CRON",
        )
      _ =>
        raise @common.err_bad_request(
          "invalid cron expression",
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
