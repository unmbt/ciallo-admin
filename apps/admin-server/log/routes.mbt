///|
/// Log Center REST routes (`/system/logs/*`, OpenAPI tag `system-log` -> Eden `client.systemLog.*`):
/// - Operation logs (`sys_op_log`): page + detail (masked `request_params`)
/// - Login logs (`sys_login_log`): page + detail
/// - Action / behavior logs (`sys_action_log`): batch ingest + beacon ingest + page + detail

///|
fn row_to_op_log_summary(
  row : @orm_schema.SqlRow,
) -> OpLogSummary raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    operate_at: row.decode_by_name("operate_at"),
    application_name: row.decode_by_name("application_name"),
    operator_id: row.decode_by_name("operator_id"),
    operator_name: row.decode_by_name("operator_name"),
    operator_nickname: row.decode_by_name("operator_nickname"),
    module_name: row.decode_by_name("module"),
    title: row.decode_by_name("title"),
    op_type: row.decode_by_name("op_type"),
    target_id: row.decode_by_name("target_id"),
    request_method: row.decode_by_name("request_method"),
    request_path: row.decode_by_name("request_path"),
    client_ip: row.decode_by_name("client_ip"),
    trace_id: row.decode_by_name("trace_id"),
    duration_ms: row.decode_by_name("duration_ms"),
    status: row.decode_by_name("status"),
    error_code: row.decode_by_name("error_code"),
    error_summary: row.decode_by_name("error_summary"),
  }
}

///|
fn row_to_op_log_detail(
  row : @orm_schema.SqlRow,
) -> OpLogDetail raise @codec.DataError {
  {
    operation: row_to_op_log_summary(row),
    request_params: row.decode_by_name("request_params"),
    user_agent: row.decode_by_name("user_agent"),
    operation_id: row.decode_by_name("operation_id"),
    page_path: row.decode_by_name("page_path"),
    ui_action_code: row.decode_by_name("ui_action_code"),
  }
}

///|
fn row_to_login_log_item(
  row : @orm_schema.SqlRow,
) -> LoginLogItem raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    login_at: row.decode_by_name("login_at"),
    application_name: row.decode_by_name("application_name"),
    operator_id: row.decode_by_name("operator_id"),
    operator_name: row.decode_by_name("operator_name"),
    operator_nickname: row.decode_by_name("operator_nickname"),
    attempted_username: row.decode_by_name("attempted_username"),
    login_method: row.decode_by_name("login_method"),
    status: row.decode_by_name("status"),
    failure_reason: row.decode_by_name("failure_reason"),
    error_code: row.decode_by_name("error_code"),
    duration_ms: row.decode_by_name("duration_ms"),
    client_ip: row.decode_by_name("client_ip"),
    client_app: row.decode_by_name("client_app"),
    user_agent: row.decode_by_name("user_agent"),
    trace_id: row.decode_by_name("trace_id"),
  }
}

///|
fn row_to_action_log_summary(
  row : @orm_schema.SqlRow,
) -> ActionLogSummary raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    operator_id: row.decode_by_name("operator_id"),
    operator_name: row.decode_by_name("operator_name"),
    event_id: row.decode_by_name("event_id"),
    occurred_at: row.decode_by_name("occurred_at"),
    received_at: row.decode_by_name("received_at"),
    event_type: row.decode_by_name("event_type"),
    action_code: row.decode_by_name("action_code"),
    action_name: row.decode_by_name("action_name"),
    target_id: row.decode_by_name("target_id"),
    page_path: row.decode_by_name("page_path"),
    result: row.decode_by_name("result"),
    client_app: row.decode_by_name("client_app"),
    trace_id: row.decode_by_name("trace_id"),
  }
}

///|
fn row_to_action_log_detail(
  row : @orm_schema.SqlRow,
) -> ActionLogDetail raise @codec.DataError {
  {
    action: row_to_action_log_summary(row),
    page_name: row.decode_by_name("page_name"),
    detail_json: row.decode_by_name("detail_json"),
    failure_reason: row.decode_by_name("failure_reason"),
    client_ip: row.decode_by_name("client_ip"),
    operation_id: row.decode_by_name("operation_id"),
  }
}

///|
fn build_where_sql(clauses : Array[String]) -> String {
  if clauses.is_empty() {
    ""
  } else {
    let joined = clauses.join(" AND ")
    " WHERE \{joined}"
  }
}

///|
fn decode_count_row(rows : Array[@orm_schema.SqlRow]) -> Int64 {
  if rows.is_empty() {
    0L
  } else {
    rows[0].decode_by_name("cnt") catch {
      _ => 0L
    }
  }
}

///|
async fn ingest_action_events(
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  application_name : String,
  ctx : @ciallo.Context,
  req : ActionEventBatchReq,
) -> ActionEventAckResp raise @ciallo.HttpError {
  if req.events.is_empty() || req.events.length() > 50 {
    raise @common.err_unprocessable(
      "events must contain between 1 and 50 items",
      code="ACTION_EVENT_BATCH_INVALID",
    )
  }
  for ev in req.events {
    if ev.event_id.trim().is_empty() ||
      ev.event_type.trim().is_empty() ||
      ev.action_code.trim().is_empty() ||
      ev.action_name.trim().is_empty() ||
      ev.result.trim().is_empty() {
      raise @common.err_unprocessable(
        "each action event requires non-empty eventId, eventType, actionCode, actionName, and result",
        code="ACTION_EVENT_INVALID",
      )
    }
  }
  let (op_id_opt, op_name, op_nick) = extract_actor_info(ctx)
  let operator_id = op_id_opt.unwrap_or(0L)
  let received_at = clock.now_ms()
  let client_ip = ctx.client_ip()
  let client_app : String? = match req.client_app {
    Some(a) if !a.trim().is_empty() => Some(a.trim().to_owned())
    _ => ctx.header("x-client-app")
  }
  let trace_id = ctx.trace_id()
  let append_db = @common.db_append_only(db)
  let cols : Array[String] = [
    "id", "application_name", "operator_id", "operator_name", "operator_nickname",
    "event_id", "occurred_at", "received_at", "event_type", "action_code", "action_name",
    "target_id", "page_path", "page_name", "result", "detail_json", "failure_reason",
    "client_ip", "client_app", "trace_id", "operation_id",
  ]
  let rows : Array[Array[@orm_schema.SqlValue]] = Array(
    capacity=req.events.length(),
  )
  for idx, ev in req.events {
    let row_id = id_factory.next_id() catch {
      _ => received_at * 1000L + idx.to_int64() + 1L
    }
    let masked_detail : String? = match ev.detail_json {
      Some(d) if !d.trim().is_empty() =>
        Some(sanitize_json_text(d, max_len=4096))
      _ => None
    }
    rows.push([
      @orm_schema.SqlValue::Int64(row_id),
      @orm_schema.SqlValue::Text(application_name),
      @orm_schema.SqlValue::Int64(operator_id),
      opt_text(op_name, 64),
      opt_text(op_nick, 64),
      @orm_schema.SqlValue::Text(ev.event_id.trim().to_owned()),
      @orm_schema.SqlValue::Int64(ev.occurred_at),
      @orm_schema.SqlValue::Int64(received_at),
      @orm_schema.SqlValue::Text(ev.event_type.trim().to_owned()),
      @orm_schema.SqlValue::Text(ev.action_code.trim().to_owned()),
      @orm_schema.SqlValue::Text(ev.action_name.trim().to_owned()),
      opt_text(ev.target_id, 128),
      opt_text(ev.page_path, 512),
      opt_text(ev.page_name, 128),
      @orm_schema.SqlValue::Text(ev.result.trim().to_owned()),
      opt_text(masked_detail, 4096),
      opt_text(ev.failure_reason, 64),
      opt_text(client_ip, 64),
      opt_text(client_app, 32),
      opt_text(Some(trace_id), 128),
      opt_text(ev.operation_id, 64),
    ])
  }
  let inserted = @common.insert_ignore_exec(
    append_db,
    table="sys_action_log",
    columns=cols,
    rows~,
  ) catch {
    err =>
      raise @ciallo.HttpError::internal(
        "failed to persist action event: \{err.summary()}",
      )
  }
  let accepted = inserted.to_int()
  let deduplicated = req.events.length() - accepted
  { accepted, deduplicated, }
}

///|
/// Mounts all Log Center endpoints onto `api` (intended to be mounted under `/api/v1`):
/// - `GET /system/logs/operations` & `GET /system/logs/operations/:id`
/// - `GET /system/logs/logins` & `GET /system/logs/logins/:id`
/// - `POST /system/logs/actions/events` & `POST /system/logs/actions/beacon`
/// - `GET /system/logs/actions` & `GET /system/logs/actions/:id`

///|
pub(all) struct LogContext {
  db : @orm_query.Db
  id_factory : @common.IdFactory
  clock : &@ciallo.Clock
  application_name : String
  require_auth : Bool
}

///|
pub fn LogContext::LogContext(
  db~ : @orm_query.Db,
  id_factory~ : @common.IdFactory,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  application_name~ : String = "admin-server",
  require_auth~ : Bool = true,
) -> LogContext {
  { db, id_factory, clock, application_name, require_auth, }
}

///|
pub fn mount_log_routes(
  api : @ciallo.App,
  log_ctx : LogContext,
) -> Unit raise @ciallo.AppBuildError {
  let db = log_ctx.db
  let id_factory = log_ctx.id_factory
  let clock = log_ctx.clock
  let application_name = log_ctx.application_name
  let require_auth = log_ctx.require_auth
  let guards : Array[async (@ciallo.Context) -> @http.Response?] = if require_auth {
    [@security.require_authenticated()]
  } else {
    []
  }
  ignore(
    api.guard_group(
      security=if require_auth { [@ciallo.bearer_security()] } else { [] },
      before_handle=guards,
      tags=["system-log"],
      api => {
        // 1. GET /system/logs/operations
        ignore(
          api.get_typed(
            "/system/logs/operations",
            ctx => {
              let q : OpLogPageQuery = ctx.query_as()
              let pg = @common.normalize_page(q.page_num, q.page_size)
              let clauses : Array[String] = []
              let params : Array[(String, @orm_schema.SqlValue)] = []
              match q.operator_id {
                Some(uid) => {
                  clauses.push("operator_id = :op_id")
                  params.push(("op_id", @orm_schema.SqlValue::Int64(uid)))
                }
                None => ()
              }
              match @orm_ast.like_contains(q.operator_name) {
                Some(pat) => {
                  clauses.push("operator_name LIKE :op_name ESCAPE '\\'")
                  params.push(("op_name", @orm_schema.SqlValue::Text(pat)))
                }
                None => ()
              }
              match q.module_name {
                Some(m) if !m.trim().is_empty() => {
                  clauses.push("module = :mod_name")
                  params.push(
                    (
                      "mod_name",
                      @orm_schema.SqlValue::Text(m.trim().to_owned()),
                    ),
                  )
                }
                _ => ()
              }
              match q.op_type {
                Some(t) if !t.trim().is_empty() => {
                  clauses.push("op_type = :op_type")
                  params.push(
                    ("op_type", @orm_schema.SqlValue::Text(t.trim().to_owned())),
                  )
                }
                _ => ()
              }
              match q.status {
                Some(s) if !s.trim().is_empty() => {
                  clauses.push("status = :status")
                  params.push(
                    ("status", @orm_schema.SqlValue::Text(s.trim().to_owned())),
                  )
                }
                _ => ()
              }
              match q.target_id {
                Some(t) if !t.trim().is_empty() => {
                  clauses.push("target_id = :target_id")
                  params.push(
                    (
                      "target_id",
                      @orm_schema.SqlValue::Text(t.trim().to_owned()),
                    ),
                  )
                }
                _ => ()
              }
              match q.trace_id {
                Some(t) if !t.trim().is_empty() => {
                  clauses.push("trace_id = :trace_id")
                  params.push(
                    (
                      "trace_id",
                      @orm_schema.SqlValue::Text(t.trim().to_owned()),
                    ),
                  )
                }
                _ => ()
              }
              match q.start_at {
                Some(ts) => {
                  clauses.push("operate_at >= :start_at")
                  params.push(("start_at", @orm_schema.SqlValue::Int64(ts)))
                }
                None => ()
              }
              match q.end_at {
                Some(ts) => {
                  clauses.push("operate_at <= :end_at")
                  params.push(("end_at", @orm_schema.SqlValue::Int64(ts)))
                }
                None => ()
              }
              let where_sql = build_where_sql(clauses)
              let append_db = @common.db_append_only(db)
              let cnt_rows = @orm_query.raw_query(
                append_db,
                "SELECT COUNT(*) AS cnt FROM sys_op_log\{where_sql}",
                params~,
              )
              let total = decode_count_row(cnt_rows)
              let page_params = params.copy()
              page_params.push(
                ("lim", @orm_schema.SqlValue::Int32(pg.page_size)),
              )
              page_params.push(("off", @orm_schema.SqlValue::Int64(pg.offset)))
              let rows = @orm_query.raw_query(
                append_db,
                "SELECT id, operate_at, application_name, operator_id, operator_name, operator_nickname, module, title, op_type, target_id, request_method, request_path, client_ip, trace_id, duration_ms, status, error_code, error_summary FROM sys_op_log\{where_sql} ORDER BY operate_at DESC, id DESC LIMIT :lim OFFSET :off",
                params=page_params,
              )
              let records : Array[OpLogSummary] = Array(capacity=rows.length())
              for row in rows {
                records.push(row_to_op_log_summary(row))
              }
              @common.PageResult::{
                page_num: pg.page_num,
                page_size: pg.page_size,
                total_count: total,
                records,
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_op_page",
              summary="Page operation audit logs",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:operateLog:query", require_auth,
              ),
            ).with_query((None : OpLogPageQuery?)),
          ),
        )

        // 2. GET /system/logs/operations/:id
        ignore(
          api.get_typed(
            "/system/logs/operations/:id",
            ctx => {
              let id = @common.parse_id_param(
                ctx.require_param("id"),
                field="id",
              )
              let append_db = @common.db_append_only(db)
              let rows = @orm_query.raw_query(
                append_db,
                "SELECT id, operate_at, application_name, operator_id, operator_name, operator_nickname, module, title, op_type, target_id, request_method, request_path, client_ip, trace_id, duration_ms, status, error_code, error_summary, request_params, user_agent, operation_id, page_path, ui_action_code FROM sys_op_log WHERE id = :id LIMIT 1",
                params=[("id", @orm_schema.SqlValue::Int64(id))],
              )
              if rows.is_empty() {
                raise @common.err_not_found("operation log not found")
              }
              row_to_op_log_detail(rows[0])
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_op_get",
              summary="Get operation audit log detail including masked request params",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:operateLog:query", require_auth,
              ),
            ),
          ),
        )

        // 3. GET /system/logs/logins
        ignore(
          api.get_typed(
            "/system/logs/logins",
            ctx => {
              let q : LoginLogPageQuery = ctx.query_as()
              let pg = @common.normalize_page(q.page_num, q.page_size)
              let clauses : Array[String] = []
              let params : Array[(String, @orm_schema.SqlValue)] = []
              match q.operator_id {
                Some(uid) => {
                  clauses.push("operator_id = :op_id")
                  params.push(("op_id", @orm_schema.SqlValue::Int64(uid)))
                }
                None => ()
              }
              match @orm_ast.like_contains(q.attempted_username) {
                Some(pat) => {
                  clauses.push("attempted_username LIKE :uname ESCAPE '\\'")
                  params.push(("uname", @orm_schema.SqlValue::Text(pat)))
                }
                None => ()
              }
              match q.status {
                Some(s) if !s.trim().is_empty() => {
                  clauses.push("status = :status")
                  params.push(
                    ("status", @orm_schema.SqlValue::Text(s.trim().to_owned())),
                  )
                }
                _ => ()
              }
              match q.trace_id {
                Some(t) if !t.trim().is_empty() => {
                  clauses.push("trace_id = :trace_id")
                  params.push(
                    (
                      "trace_id",
                      @orm_schema.SqlValue::Text(t.trim().to_owned()),
                    ),
                  )
                }
                _ => ()
              }
              match q.start_at {
                Some(ts) => {
                  clauses.push("login_at >= :start_at")
                  params.push(("start_at", @orm_schema.SqlValue::Int64(ts)))
                }
                None => ()
              }
              match q.end_at {
                Some(ts) => {
                  clauses.push("login_at <= :end_at")
                  params.push(("end_at", @orm_schema.SqlValue::Int64(ts)))
                }
                None => ()
              }
              let where_sql = build_where_sql(clauses)
              let append_db = @common.db_append_only(db)
              let cnt_rows = @orm_query.raw_query(
                append_db,
                "SELECT COUNT(*) AS cnt FROM sys_login_log\{where_sql}",
                params~,
              )
              let total = decode_count_row(cnt_rows)
              let page_params = params.copy()
              page_params.push(
                ("lim", @orm_schema.SqlValue::Int32(pg.page_size)),
              )
              page_params.push(("off", @orm_schema.SqlValue::Int64(pg.offset)))
              let rows = @orm_query.raw_query(
                append_db,
                "SELECT id, login_at, application_name, operator_id, operator_name, operator_nickname, attempted_username, login_method, status, failure_reason, error_code, duration_ms, client_ip, client_app, user_agent, trace_id FROM sys_login_log\{where_sql} ORDER BY login_at DESC, id DESC LIMIT :lim OFFSET :off",
                params=page_params,
              )
              let records : Array[LoginLogItem] = Array(capacity=rows.length())
              for row in rows {
                records.push(row_to_login_log_item(row))
              }
              @common.PageResult::{
                page_num: pg.page_num,
                page_size: pg.page_size,
                total_count: total,
                records,
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_login_page",
              summary="Page login audit logs",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:loginLog:query", require_auth,
              ),
            ).with_query((None : LoginLogPageQuery?)),
          ),
        )

        // 4. GET /system/logs/logins/:id
        ignore(
          api.get_typed(
            "/system/logs/logins/:id",
            ctx => {
              let id = @common.parse_id_param(
                ctx.require_param("id"),
                field="id",
              )
              let append_db = @common.db_append_only(db)
              let rows = @orm_query.raw_query(
                append_db,
                "SELECT id, login_at, application_name, operator_id, operator_name, operator_nickname, attempted_username, login_method, status, failure_reason, error_code, duration_ms, client_ip, client_app, user_agent, trace_id FROM sys_login_log WHERE id = :id LIMIT 1",
                params=[("id", @orm_schema.SqlValue::Int64(id))],
              )
              if rows.is_empty() {
                raise @common.err_not_found("login log not found")
              }
              row_to_login_log_item(rows[0])
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_login_get",
              summary="Get login audit log detail",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:loginLog:query", require_auth,
              ),
            ),
          ),
        )

        // 5. POST /system/logs/actions/events (typed JSON batch ingest)
        ignore(
          api.post_typed(
            "/system/logs/actions/events",
            status=202,
            (ctx, req : ActionEventBatchReq) => {
              ingest_action_events(
                db, id_factory, clock, application_name, ctx, req,
              )
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_action_events",
              summary="Ingest batch of 1..50 client behavior/action events with idempotent deduplication",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=[],
            ),
          ),
        )

        // 6. POST /system/logs/actions/beacon (accepts application/json or text/plain sendBeacon payloads)
        ignore(
          api.post(
            "/system/logs/actions/beacon",
            ctx => {
              let raw_text = ctx.text()
              let parsed_json = @json.parse(raw_text) catch {
                _ =>
                  raise @common.err_bad_request(
                    "invalid JSON payload for action beacon",
                    code="ACTION_BEACON_INVALID_JSON",
                  )
              }
              let req : ActionEventBatchReq = @json.from_json(parsed_json) catch {
                _ =>
                  raise @common.err_unprocessable(
                    "invalid ActionEventBatchReq payload",
                    code="ACTION_BEACON_SCHEMA_ERROR",
                  )
              }
              let ack = ingest_action_events(
                db, id_factory, clock, application_name, ctx, req,
              )
              @http.Response::json(ack.to_json(), status=202)
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_action_beacon",
              status=202,
              summary="Ingest client action events via fetch keepalive or navigator.sendBeacon",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=[],
            ),
          ),
        )

        // 7. GET /system/logs/actions
        ignore(
          api.get_typed(
            "/system/logs/actions",
            ctx => {
              let q : ActionLogPageQuery = ctx.query_as()
              let pg = @common.normalize_page(q.page_num, q.page_size)
              let clauses : Array[String] = []
              let params : Array[(String, @orm_schema.SqlValue)] = []
              match q.operator_id {
                Some(uid) => {
                  clauses.push("operator_id = :op_id")
                  params.push(("op_id", @orm_schema.SqlValue::Int64(uid)))
                }
                None => ()
              }
              match q.event_type {
                Some(et) if !et.trim().is_empty() => {
                  clauses.push("event_type = :ev_type")
                  params.push(
                    (
                      "ev_type",
                      @orm_schema.SqlValue::Text(et.trim().to_owned()),
                    ),
                  )
                }
                _ => ()
              }
              match @orm_ast.like_contains(q.action_code) {
                Some(pat) => {
                  clauses.push("action_code LIKE :act_code ESCAPE '\\'")
                  params.push(("act_code", @orm_schema.SqlValue::Text(pat)))
                }
                None => ()
              }
              match q.trace_id {
                Some(t) if !t.trim().is_empty() => {
                  clauses.push("trace_id = :trace_id")
                  params.push(
                    (
                      "trace_id",
                      @orm_schema.SqlValue::Text(t.trim().to_owned()),
                    ),
                  )
                }
                _ => ()
              }
              match q.start_at {
                Some(ts) => {
                  clauses.push("received_at >= :start_at")
                  params.push(("start_at", @orm_schema.SqlValue::Int64(ts)))
                }
                None => ()
              }
              match q.end_at {
                Some(ts) => {
                  clauses.push("received_at <= :end_at")
                  params.push(("end_at", @orm_schema.SqlValue::Int64(ts)))
                }
                None => ()
              }
              let where_sql = build_where_sql(clauses)
              let append_db = @common.db_append_only(db)
              let cnt_rows = @orm_query.raw_query(
                append_db,
                "SELECT COUNT(*) AS cnt FROM sys_action_log\{where_sql}",
                params~,
              )
              let total = decode_count_row(cnt_rows)
              let page_params = params.copy()
              page_params.push(
                ("lim", @orm_schema.SqlValue::Int32(pg.page_size)),
              )
              page_params.push(("off", @orm_schema.SqlValue::Int64(pg.offset)))
              let rows = @orm_query.raw_query(
                append_db,
                "SELECT id, operator_id, operator_name, event_id, occurred_at, received_at, event_type, action_code, action_name, target_id, page_path, result, client_app, trace_id FROM sys_action_log\{where_sql} ORDER BY received_at DESC, id DESC LIMIT :lim OFFSET :off",
                params=page_params,
              )
              let records : Array[ActionLogSummary] = Array(
                capacity=rows.length(),
              )
              for row in rows {
                records.push(row_to_action_log_summary(row))
              }
              @common.PageResult::{
                page_num: pg.page_num,
                page_size: pg.page_size,
                total_count: total,
                records,
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_action_page",
              summary="Page user action/behavior logs",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:behaviorLog:query", require_auth,
              ),
            ).with_query((None : ActionLogPageQuery?)),
          ),
        )

        // 8. GET /system/logs/actions/:id
        ignore(
          api.get_typed(
            "/system/logs/actions/:id",
            ctx => {
              let id = @common.parse_id_param(
                ctx.require_param("id"),
                field="id",
              )
              let append_db = @common.db_append_only(db)
              let rows = @orm_query.raw_query(
                append_db,
                "SELECT id, operator_id, operator_name, event_id, occurred_at, received_at, event_type, action_code, action_name, target_id, page_path, result, client_app, trace_id, page_name, detail_json, failure_reason, client_ip, operation_id FROM sys_action_log WHERE id = :id LIMIT 1",
                params=[("id", @orm_schema.SqlValue::Int64(id))],
              )
              if rows.is_empty() {
                raise @common.err_not_found("action log not found")
              }
              row_to_action_log_detail(rows[0])
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_log_action_get",
              summary="Get user action/behavior log detail",
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:behaviorLog:query", require_auth,
              ),
            ),
          ),
        )
      },
    ),
  )
}
