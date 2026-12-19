///|
/// Execution context passed to every registered scheduled job handler.
pub struct JobExecutionContext {
  job : @common.SysJobItem
  cron_ctx : @queue.CronJobContext
  db : @common.DatabaseHandle
  stores : @common.RuntimeStoreHandle
  clock : &@ciallo.Clock
  node_id : String
  http_client : &@ciallo.HttpClient?
}

///|
/// Async job handler returning a concise summary message persisted to `sys_job_log.message`.
pub type JobHandlerFn = async (JobExecutionContext) -> String

///|
/// Registry mapping `sys_job.handler_key` strings to executable MoonBit handlers.
pub struct HandlerRegistry {
  priv handlers : Map[String, JobHandlerFn]
}

///|
pub fn HandlerRegistry::HandlerRegistry() -> HandlerRegistry {
  { handlers: Map([]), }
}

///|
pub fn HandlerRegistry::register(
  self : HandlerRegistry,
  key : String,
  handler : JobHandlerFn,
) -> HandlerRegistry {
  self.handlers[key] = handler
  self
}

///|
pub fn HandlerRegistry::get(
  self : HandlerRegistry,
  key : StringView,
) -> JobHandlerFn? {
  self.handlers.get(key.to_owned())
}

///|
pub fn HandlerRegistry::keys(self : HandlerRegistry) -> Array[String] {
  let out : Array[String] = []
  self.handlers.each((k, _) => out.push(k))
  out.sort()
  out
}

///|
fn parse_payload_object(payload_json : String?) -> Map[String, Json] {
  match payload_json {
    Some(raw) if !raw.trim().is_empty() =>
      match (@json.parse(raw) catch { _ => Json::null() }) {
        Object(m) => m
        _ => Map([])
      }
    _ => Map([])
  }
}

///|
fn payload_int64(
  payload : Map[String, Json],
  key : String,
  fallback : Int64,
) -> Int64 {
  match payload.get(key) {
    Some(Number(n, ..)) => n.to_int64()
    Some(String(s)) => @string.parse_int64(s.trim()) catch { _ => fallback }
    _ => fallback
  }
}

///|
fn payload_string(payload : Map[String, Json], key : String) -> String? {
  match payload.get(key) {
    Some(String(s)) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    _ => None
  }
}

///|
async fn handle_audit_log_archive(ctx : JobExecutionContext) -> String {
  let payload = parse_payload_object(ctx.job.payload_json)
  let retention_days = payload_int64(payload, "retentionDays", 90L)
  let days = if retention_days < 1L { 1L } else { retention_days }
  let cutoff_ms = ctx.clock.now_ms() - days * 86_400_000L
  let op_res = ctx.db.driver.execute(
    "DELETE FROM sys_op_log WHERE operate_at < ?",
    [@orm_schema.SqlValue::Int64(cutoff_ms)],
  )
  let login_res = ctx.db.driver.execute(
    "DELETE FROM sys_login_log WHERE login_at < ?",
    [@orm_schema.SqlValue::Int64(cutoff_ms)],
  )
  let action_res = ctx.db.driver.execute(
    "DELETE FROM sys_action_log WHERE received_at < ?",
    [@orm_schema.SqlValue::Int64(cutoff_ms)],
  )
  "archived logs older than \{days}d: op=\{op_res.rows_affected}, login=\{login_res.rows_affected}, action=\{action_res.rows_affected}"
}

///|
async fn handle_session_cleanup(ctx : JobExecutionContext) -> String {
  let now_ms = ctx.clock.now_ms()
  let res = ctx.db.driver.execute(
    "DELETE FROM sys_job_lease WHERE lease_until_ms <= ?",
    [@orm_schema.SqlValue::Int64(now_ms)],
  )
  "cleaned expired leases: \{res.rows_affected} (store=\{ctx.stores.mode_name})"
}

///|
async fn handle_region_import_gc(ctx : JobExecutionContext) -> String {
  let payload = parse_payload_object(ctx.job.payload_json)
  let retention_hours = payload_int64(payload, "retentionHours", 24L)
  let hours = if retention_hours < 1L { 1L } else { retention_hours }
  let cutoff_ms = ctx.clock.now_ms() - hours * 3_600_000L
  let rows = ctx.db.driver.query_rows(
    "SELECT id FROM sys_region_import_job WHERE cleaned = 0 AND state IN ('SUCCEEDED', 'FAILED', 'CANCELLED') AND updated_at <= ? LIMIT 100",
    [@orm_schema.SqlValue::Int64(cutoff_ms)],
  )
  let mut cleaned_jobs = 0
  for row in rows {
    let job_id : Int64 = row.decode_by_name("id")
    ignore(
      ctx.db.driver.execute(
        "DELETE FROM sys_region_import_input WHERE job_id = ?",
        [@orm_schema.SqlValue::Int64(job_id)],
      ),
    )
    ignore(
      ctx.db.driver.execute(
        "DELETE FROM sys_region_import_row WHERE job_id = ?",
        [@orm_schema.SqlValue::Int64(job_id)],
      ),
    )
    ignore(
      ctx.db.driver.execute(
        "DELETE FROM sys_region_import_closure WHERE job_id = ?",
        [@orm_schema.SqlValue::Int64(job_id)],
      ),
    )
    ignore(
      ctx.db.driver.execute(
        "DELETE FROM sys_region_import_error WHERE job_id = ?",
        [@orm_schema.SqlValue::Int64(job_id)],
      ),
    )
    ignore(
      ctx.db.driver.execute(
        "UPDATE sys_region_import_job SET cleaned = 1, updated_at = ? WHERE id = ?",
        [
          @orm_schema.SqlValue::Int64(ctx.clock.now_ms()),
          @orm_schema.SqlValue::Int64(job_id),
        ],
      ),
    )
    cleaned_jobs = cleaned_jobs + 1
  }
  "gc cleaned \{cleaned_jobs} completed region import staging job(s)"
}

///|
async fn handle_heartbeat(ctx : JobExecutionContext) -> String {
  @async.pause()
  "heartbeat ok (node=\{ctx.node_id}, job=\{ctx.job.job_code}, store=\{ctx.stores.mode_name})"
}

///|
async fn handle_http_ping(ctx : JobExecutionContext) -> String {
  let payload = parse_payload_object(ctx.job.payload_json)
  let raw_url = match payload_string(payload, "url") {
    Some(u) => u
    None => return "http.ping skipped: payload.url not configured"
  }
  let url = @common.validate_upstream_url(raw_url) catch {
    @ciallo_core.HttpError::BadRequest(msg, ..) =>
      fail("http.ping rejected target URL: \{msg}")
    @ciallo_core.HttpError::Custom(message~, ..) =>
      fail("http.ping rejected target URL: \{message}")
    _ => fail("http.ping rejected target URL (SSRF protection)")
  }
  match ctx.http_client {
    None => "http.ping skipped: no http_client attached (\{url})"
    Some(client) => {
      let req = @http.Request::Request(meth=@http.Method::Get, url~)
      let resp = client.send_with_options(
        req,
        @runtime.HttpSendOptions::HttpSendOptions(follow_redirects=false),
      )
      if resp.status >= 400 {
        fail("http.ping failed for \{url}: status=\{resp.status}")
      }
      "http.ping ok (\{url}): status=\{resp.status}"
    }
  }
}

///|
/// Builds the default `HandlerRegistry` pre-populated with all built-in handlers matching
/// `server-common/migrate.mbt` seeded jobs and `architecture-blueprint.md`.
pub fn HandlerRegistry::with_defaults() -> HandlerRegistry {
  HandlerRegistry::HandlerRegistry()
  .register("audit_log_archive", handle_audit_log_archive)
  .register("log.cleanup", handle_audit_log_archive)
  .register("session_cleanup", handle_session_cleanup)
  .register("region_import_gc", handle_region_import_gc)
  .register("region.import_gc", handle_region_import_gc)
  .register("demo.heartbeat", handle_heartbeat)
  .register("noop_heartbeat", handle_heartbeat)
  .register("http.ping", handle_http_ping)
  .register("proxy_health_probe", handle_http_ping)
}
