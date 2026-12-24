///|
/// Reusable operation & login audit log writers (`sys_op_log`, `sys_login_log`) and
/// `op_log_around_hook` HTTP middleware for `ciallo-admin`.

///|
#derive(Debug, Eq)
pub(all) struct OpLogInput {
  application_name : String
  operator_id : Int64?
  operator_name : String?
  operator_nickname : String?
  module_name : String
  title : String
  op_type : String
  target_id : String?
  request_method : String?
  request_path : String?
  client_ip : String?
  client_app : String?
  user_agent : String?
  trace_id : String?
  operation_id : String?
  page_path : String?
  ui_action_code : String?
  duration_ms : Int64
  status : String
  request_params : String?
  error_code : String?
  error_summary : String?
  capture_failed : Bool
}

///|
pub fn OpLogInput::OpLogInput(
  application_name~ : String = "admin-server",
  operator_id? : Int64,
  operator_name? : String,
  operator_nickname? : String,
  module_name~ : String,
  title~ : String,
  op_type~ : String,
  target_id? : String,
  request_method? : String,
  request_path? : String,
  client_ip? : String,
  client_app? : String,
  user_agent? : String,
  trace_id? : String,
  operation_id? : String,
  page_path? : String,
  ui_action_code? : String,
  duration_ms~ : Int64 = 0L,
  status~ : String = "SUCCESS",
  request_params? : String,
  error_code? : String,
  error_summary? : String,
  capture_failed~ : Bool = false,
) -> OpLogInput {
  {
    application_name,
    operator_id,
    operator_name,
    operator_nickname,
    module_name,
    title,
    op_type,
    target_id,
    request_method,
    request_path,
    client_ip,
    client_app,
    user_agent,
    trace_id,
    operation_id,
    page_path,
    ui_action_code,
    duration_ms,
    status,
    request_params,
    error_code,
    error_summary,
    capture_failed,
  }
}

///|
#derive(Debug, Eq)
pub(all) struct LoginLogInput {
  application_name : String
  operator_id : Int64?
  operator_name : String?
  operator_nickname : String?
  attempted_username : String?
  login_method : String
  status : String
  failure_reason : String?
  error_code : String?
  duration_ms : Int64
  client_ip : String?
  client_app : String?
  user_agent : String?
  trace_id : String?
}

///|
pub fn LoginLogInput::LoginLogInput(
  application_name~ : String = "admin-server",
  operator_id? : Int64,
  operator_name? : String,
  operator_nickname? : String,
  attempted_username? : String,
  login_method~ : String = "PASSWORD",
  status~ : String = "SUCCESS",
  failure_reason? : String,
  error_code? : String,
  duration_ms~ : Int64 = 0L,
  client_ip? : String,
  client_app? : String,
  user_agent? : String,
  trace_id? : String,
) -> LoginLogInput {
  {
    application_name,
    operator_id,
    operator_name,
    operator_nickname,
    attempted_username,
    login_method,
    status,
    failure_reason,
    error_code,
    duration_ms,
    client_ip,
    client_app,
    user_agent,
    trace_id,
  }
}

///|
fn opt_text(v : String?, max_len : Int32) -> @orm_schema.SqlValue {
  match v {
    Some(s) => {
      let trimmed = s.trim().to_owned()
      if trimmed.is_empty() {
        @orm_schema.SqlValue::Null
      } else {
        @orm_schema.SqlValue::Text(
          @common.truncate_codepoints(trimmed, max_len),
        )
      }
    }
    None => @orm_schema.SqlValue::Null
  }
}

///|
fn opt_i64(v : Int64?) -> @orm_schema.SqlValue {
  match v {
    Some(n) => @orm_schema.SqlValue::Int64(n)
    None => @orm_schema.SqlValue::Null
  }
}

///|
/// Writes an operation audit entry into append-only `sys_op_log`, automatically masking
/// any sensitive fields inside `request_params`.
pub async fn record_op_log(
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  input : OpLogInput,
) -> Int64 raise @codec.DataError {
  let now_ms = clock.now_ms()
  let id = id_factory.next_id_or_fallback(now_ms)
  let masked_params : String? = match input.request_params {
    Some(raw) if !raw.trim().is_empty() =>
      Some(sanitize_json_text(raw, max_len=8192))
    _ => None
  }
  let append_db = @common.db_append_only(db)
  ignore(
    @orm_query.raw_exec(
      append_db,
      "INSERT INTO sys_op_log (id, operate_at, application_name, operator_id, operator_name, operator_nickname, module, title, op_type, target_id, request_method, request_path, client_ip, client_app, user_agent, trace_id, operation_id, page_path, ui_action_code, duration_ms, status, request_params, error_code, error_summary, capture_failed) VALUES (:id, :operate_at, :app_name, :op_id, :op_name, :op_nick, :mod_name, :title, :op_type, :target_id, :req_meth, :req_path, :ip, :client_app, :ua, :trace_id, :op_uid, :page_path, :ui_act, :dur, :status, :params, :err_code, :err_sum, :cap_fail)",
      params=[
        ("id", @orm_schema.SqlValue::Int64(id)),
        ("operate_at", @orm_schema.SqlValue::Int64(now_ms)),
        (
          "app_name",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.application_name, 64),
          ),
        ),
        ("op_id", opt_i64(input.operator_id)),
        ("op_name", opt_text(input.operator_name, 64)),
        ("op_nick", opt_text(input.operator_nickname, 64)),
        (
          "mod_name",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.module_name, 64),
          ),
        ),
        (
          "title",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.title, 128),
          ),
        ),
        (
          "op_type",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.op_type, 32),
          ),
        ),
        ("target_id", opt_text(input.target_id, 128)),
        ("req_meth", opt_text(input.request_method, 16)),
        ("req_path", opt_text(input.request_path, 512)),
        ("ip", opt_text(input.client_ip, 64)),
        ("client_app", opt_text(input.client_app, 32)),
        ("ua", opt_text(input.user_agent, 512)),
        ("trace_id", opt_text(input.trace_id, 128)),
        ("op_uid", opt_text(input.operation_id, 64)),
        ("page_path", opt_text(input.page_path, 512)),
        ("ui_act", opt_text(input.ui_action_code, 64)),
        (
          "dur",
          @orm_schema.SqlValue::Int64(
            if input.duration_ms >= 0L {
              input.duration_ms
            } else {
              0L
            },
          ),
        ),
        (
          "status",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.status, 16),
          ),
        ),
        ("params", opt_text(masked_params, 16384)),
        ("err_code", opt_text(input.error_code, 64)),
        ("err_sum", opt_text(input.error_summary, 256)),
        (
          "cap_fail",
          @orm_schema.SqlValue::Int32(if input.capture_failed { 1 } else { 0 }),
        ),
      ],
    ),
  )
  id
}

///|
/// Writes a login audit entry into append-only `sys_login_log`.
pub async fn record_login_log(
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  input : LoginLogInput,
) -> Int64 raise @codec.DataError {
  let now_ms = clock.now_ms()
  let id = id_factory.next_id_or_fallback(now_ms)
  let append_db = @common.db_append_only(db)
  ignore(
    @orm_query.raw_exec(
      append_db,
      "INSERT INTO sys_login_log (id, login_at, application_name, operator_id, operator_name, operator_nickname, attempted_username, login_method, status, failure_reason, error_code, duration_ms, client_ip, client_app, user_agent, trace_id) VALUES (:id, :login_at, :app_name, :op_id, :op_name, :op_nick, :attempted, :meth, :status, :fail_reason, :err_code, :dur, :ip, :client_app, :ua, :trace_id)",
      params=[
        ("id", @orm_schema.SqlValue::Int64(id)),
        ("login_at", @orm_schema.SqlValue::Int64(now_ms)),
        (
          "app_name",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.application_name, 64),
          ),
        ),
        ("op_id", opt_i64(input.operator_id)),
        ("op_name", opt_text(input.operator_name, 64)),
        ("op_nick", opt_text(input.operator_nickname, 64)),
        ("attempted", opt_text(input.attempted_username, 64)),
        (
          "meth",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.login_method, 32),
          ),
        ),
        (
          "status",
          @orm_schema.SqlValue::Text(
            @common.truncate_codepoints(input.status, 16),
          ),
        ),
        ("fail_reason", opt_text(input.failure_reason, 64)),
        ("err_code", opt_text(input.error_code, 64)),
        (
          "dur",
          @orm_schema.SqlValue::Int64(
            if input.duration_ms >= 0L {
              input.duration_ms
            } else {
              0L
            },
          ),
        ),
        ("ip", opt_text(input.client_ip, 64)),
        ("client_app", opt_text(input.client_app, 32)),
        ("ua", opt_text(input.user_agent, 512)),
        ("trace_id", opt_text(input.trace_id, 128)),
      ],
    ),
  )
  id
}

///|
/// Options controlling `op_log_around_hook` automatic operation auditing.
#derive(Debug, Eq)
pub(all) struct OpLogHookOptions {
  application_name : String
  capture_methods : Array[String]
  skip_path_prefixes : Array[String]
  max_body_bytes : Int32
}

///|
pub fn OpLogHookOptions::OpLogHookOptions(
  application_name~ : String = "admin-server",
  capture_methods~ : Array[String] = ["POST", "PUT", "PATCH", "DELETE"],
  skip_path_prefixes~ : Array[String] = [
    "/api/v1/system/logs/actions", "/system/logs/actions", "/api/v1/auth/login",
    "/auth/login", "/api/v1/auth/open-safe", "/auth/open-safe",
  ],
  max_body_bytes~ : Int32 = 8192,
) -> OpLogHookOptions {
  {
    application_name,
    capture_methods,
    skip_path_prefixes,
    max_body_bytes: if max_body_bytes > 0 {
      max_body_bytes
    } else {
      8192
    },
  }
}

///|
fn extract_actor_info(ctx : @ciallo.Context) -> (Int64?, String?, String?) {
  match ctx.get(@security.token_session_key) {
    Some(sess) => {
      let op_id : Int64? = Some(@string.parse_int64(sess.subject)) catch {
        _ => None
      }
      let op_name : String? = match sess.metadata.get("userName") {
        Some(String(s)) if !s.is_empty() => Some(s)
        _ => if sess.subject.is_empty() { None } else { Some(sess.subject) }
      }
      let op_nick : String? = match sess.metadata.get("nickName") {
        Some(String(s)) if !s.is_empty() => Some(s)
        _ => None
      }
      (op_id, op_name, op_nick)
    }
    None =>
      match ctx.get_state(@security.principal_key) {
        Some(p) if !p.subject.is_empty() => {
          let op_id : Int64? = Some(@string.parse_int64(p.subject)) catch {
            _ => None
          }
          (op_id, Some(p.subject), None)
        }
        _ => (None, None, None)
      }
  }
}

///|
fn infer_module_from_path(path : String) -> String {
  let clean = if path.has_prefix("/api/v1/") {
    path[8:].to_owned()
  } else if path.has_prefix("/") {
    path[1:].to_owned()
  } else {
    path
  }
  let segs : Array[String] = []
  for s in clean.split("/") {
    let t = s.trim().to_owned()
    if !t.is_empty() {
      segs.push(t)
    }
  }
  if segs.length() >= 2 && segs[0] == "system" {
    segs[1]
  } else if !segs.is_empty() {
    segs[0]
  } else {
    "system"
  }
}

///|
fn infer_op_type(meth : String) -> String {
  match meth {
    "POST" => "CREATE"
    "PUT" | "PATCH" => "UPDATE"
    "DELETE" => "DELETE"
    _ => "OTHER"
  }
}

///|
fn capture_request_params(
  ctx : @ciallo.Context,
  max_body_bytes : Int32,
) -> (String?, Bool) {
  let req = ctx.request()
  let out : Map[String, Json] = Map([])
  match sanitize_query_string(req.url.raw_query) {
    Some(qj) => out["query"] = qj
    None => ()
  }
  let mut capture_failed = false
  match req.body {
    @http.Body::Empty => ()
    @http.Body::Stream(_) => out["body"] = Json::string("[stream]")
    @http.Body::Text(s) =>
      if s.length() > max_body_bytes {
        out["body"] = Json::string(
          sanitize_json_text(
            @common.truncate_codepoints(s, max_body_bytes),
            max_len=max_body_bytes,
          ),
        )
        capture_failed = true
      } else {
        let parsed : Json? = Some(@json.parse(s)) catch { _ => None }
        match parsed {
          Some(j) => out["body"] = sanitize_json_value(j)
          None => out["body"] = Json::string(sanitize_json_text(s))
        }
      }
    @http.Body::Bytes(b) =>
      if b.length() > max_body_bytes {
        out["body"] = Json::string("[binary_or_oversized_body]")
        capture_failed = true
      } else {
        match (Some(@utf8.decode(b)) catch { _ => None }) {
          Some(text) => {
            let parsed : Json? = Some(@json.parse(text)) catch { _ => None }
            match parsed {
              Some(j) => out["body"] = sanitize_json_value(j)
              None => out["body"] = Json::string(sanitize_json_text(text))
            }
          }
          None => out["body"] = Json::string("[binary]")
        }
      }
  }
  if out.is_empty() {
    (None, capture_failed)
  } else {
    (Some(Json::object(out).stringify()), capture_failed)
  }
}

///|
fn should_capture_request(
  meth : String,
  path : String,
  options : OpLogHookOptions,
) -> Bool {
  let mut method_matched = false
  for m in options.capture_methods {
    if m == meth {
      method_matched = true
      break
    }
  }
  if !method_matched {
    return false
  }
  for prefix in options.skip_path_prefixes {
    if !prefix.is_empty() && path.has_prefix(prefix) {
      return false
    }
  }
  true
}

///|
fn extract_problem_error(resp : @http.Response) -> (String, String?) {
  let fallback = "HTTP_\{resp.status}"
  let raw_opt : String? = match resp.body {
    @http.Body::Text(s) => Some(s)
    @http.Body::Bytes(b) => Some(@utf8.decode(b)) catch { _ => None }
    _ => None
  }
  match raw_opt {
    Some(raw) if !raw.trim().is_empty() =>
      match (@json.parse(raw) catch { _ => Json::null() }) {
        Object(m) => {
          let code = match m.get("code") {
            Some(String(c)) if !c.trim().is_empty() => c.trim().to_owned()
            _ => fallback
          }
          let detail : String? = match m.get("detail") {
            Some(String(d)) if !d.trim().is_empty() => Some(d.trim().to_owned())
            _ =>
              match m.get("title") {
                Some(String(t)) if !t.trim().is_empty() =>
                  Some(t.trim().to_owned())
                _ => None
              }
          }
          (code, detail)
        }
        _ => (fallback, None)
      }
    _ => (fallback, None)
  }
}

///|
/// Builds an `@ciallo_core.AroundHook` that captures mutating HTTP operations into `sys_op_log`
/// with masked request parameters, actor metadata, `trace_id`, duration, and HTTP/error status.
pub fn op_log_around_hook(
  db~ : @orm_query.Db,
  id_factory~ : @common.IdFactory,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  options~ : OpLogHookOptions = OpLogHookOptions::OpLogHookOptions(),
) -> @ciallo_core.AroundHook {
  async fn(
    ctx : @ciallo.Context,
    next : async (@ciallo.Context) -> @http.Response,
  ) -> @http.Response {
    let req = ctx.request()
    let meth = req.meth.as_str()
    let path = req.url.path
    if !should_capture_request(meth, path, options) {
      return next(ctx)
    }
    let started_ms = clock.now_ms()
    let (captured_params, capture_failed) = capture_request_params(
      ctx,
      options.max_body_bytes,
    )
    let client_ip = ctx.client_ip()
    let client_app = ctx.header("x-client-app")
    let user_agent = ctx.header("user-agent")
    let page_path = ctx.header("x-page-path")
    let ui_action_code = ctx.header("x-action-code")
    let operation_id = ctx.header("x-operation-id")
    let target_id = ctx.param("id")
    let module_name = infer_module_from_path(path)
    let op_type = infer_op_type(meth)
    let title = "\{meth} \{path}"

    let outcome : Result[@http.Response, Error] = Ok(next(ctx)) catch {
      err => Err(err)
    }
    let duration_ms = clock.now_ms() - started_ms
    let (operator_id, operator_name, operator_nickname) = extract_actor_info(
      ctx,
    )
    let trace_id = ctx.trace_id()

    match outcome {
      Ok(resp) => {
        let is_err = resp.status >= 400
        let status_str = if is_err { "FAILURE" } else { "SUCCESS" }
        let (error_code, error_summary) : (String?, String?) = if is_err {
          let (c, d) = extract_problem_error(resp)
          (Some(c), d)
        } else {
          (None, None)
        }
        ignore(
          record_op_log(
            db,
            id_factory,
            clock,
            OpLogInput::OpLogInput(
              application_name=options.application_name,
              operator_id?,
              operator_name?,
              operator_nickname?,
              module_name~,
              title~,
              op_type~,
              target_id?,
              request_method=meth,
              request_path=path,
              client_ip?,
              client_app?,
              user_agent?,
              trace_id~,
              operation_id?,
              page_path?,
              ui_action_code?,
              duration_ms~,
              status=status_str,
              request_params?=captured_params,
              error_code?,
              error_summary?,
              capture_failed~,
            ),
          ),
        ) catch {
          err =>
            println(
              "[WARN] op_log: failed to persist audit log (\{meth} \{path}, traceId=\{trace_id}): \{Repr(err)}",
            )
        }
        resp
      }
      Err(err) => {
        let (error_code, err_summary) = match err {
          @ciallo_core.HttpError::Custom(code~, message~, ..) => (code, message)
          @ciallo_core.HttpError::BadRequest(msg, ..) => ("BAD_REQUEST", msg)
          @ciallo_core.HttpError::Unauthorized(msg, ..) => ("UNAUTHORIZED", msg)
          @ciallo_core.HttpError::Forbidden(msg, ..) => ("FORBIDDEN", msg)
          @ciallo_core.HttpError::NotFound(msg, ..) => ("NOT_FOUND", msg)
          @ciallo_core.HttpError::UnprocessableEntity(_, ..) =>
            ("VALIDATION_ERROR", "validation failed")
          @ciallo_core.HttpError::TooManyRequests(msg, ..) =>
            ("TOO_MANY_REQUESTS", msg)
          @ciallo_core.HttpError::InternalError(msg, ..) =>
            ("INTERNAL_ERROR", msg)
          _ => ("INTERNAL_ERROR", err.to_string())
        }
        ignore(
          record_op_log(
            db,
            id_factory,
            clock,
            OpLogInput::OpLogInput(
              application_name=options.application_name,
              operator_id?,
              operator_name?,
              operator_nickname?,
              module_name~,
              title~,
              op_type~,
              target_id?,
              request_method=meth,
              request_path=path,
              client_ip?,
              client_app?,
              user_agent?,
              trace_id~,
              operation_id?,
              page_path?,
              ui_action_code?,
              duration_ms~,
              status="FAILURE",
              request_params?=captured_params,
              error_code~,
              error_summary=err_summary,
              capture_failed~,
            ),
          ),
        ) catch {
          log_err =>
            println(
              "[WARN] op_log: failed to persist failure audit log (\{meth} \{path}, traceId=\{trace_id}): \{Repr(log_err)}",
            )
        }
        raise err
      }
    }
  }
}
