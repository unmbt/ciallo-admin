///|
/// Persists scheduled job execution start and terminal status records into `sys_job_log`.
pub struct JobLogWriter {
  priv driver : &@driver.SqlDriver
  priv id_factory : @common.IdFactory
  priv node_id : String
  priv active_log_ids : Map[String, Int64]
  priv active_messages : Map[String, String]
}

///|
pub fn JobLogWriter::JobLogWriter(
  driver : &@driver.SqlDriver,
  id_factory : @common.IdFactory,
  node_id~ : String,
) -> JobLogWriter {
  {
    driver,
    id_factory,
    node_id,
    active_log_ids: Map([]),
    active_messages: Map([]),
  }
}

///|
fn trigger_type_str(trigger : @queue.CronTriggerKind) -> String {
  match trigger {
    @queue.CronTriggerKind::Scheduled => "SCHEDULED"
    @queue.CronTriggerKind::Manual => "MANUAL"
    @queue.CronTriggerKind::.. => "SCHEDULED"
  }
}

///|
fn truncate_str(raw : String, max_len : Int32) -> String {
  if raw.length() <= max_len {
    raw
  } else {
    raw[:max_len].to_owned()
  }
}

///|
fn opt_text_param(val : String?) -> @orm_schema.SqlValue {
  match val {
    Some(s) => @orm_schema.SqlValue::Text(s)
    None => @orm_schema.SqlValue::Null
  }
}

///|
fn opt_i64_param(val : Int64?) -> @orm_schema.SqlValue {
  match val {
    Some(n) => @orm_schema.SqlValue::Int64(n)
    None => @orm_schema.SqlValue::Null
  }
}

///|
/// Records a handler's summary message for `trace_id` before `record_finish` updates `sys_job_log`.
pub fn JobLogWriter::record_message(
  self : JobLogWriter,
  trace_id : String,
  message : String,
) -> Unit {
  self.active_messages[trace_id] = truncate_str(message, 480)
}

///|
/// Inserts a `RUNNING` log entry when a job starts execution.
pub async fn JobLogWriter::record_start(
  self : JobLogWriter,
  job : @common.SysJobItem,
  ctx : @queue.CronJobContext,
) -> Int64 raise @codec.DataError {
  let log_id = self.id_factory.next_id() catch {
    _ => ctx.started_at_ms * 1000L + 1L
  }
  self.active_log_ids[ctx.trace_id] = log_id
  ignore(
    self.driver.execute(
      "INSERT INTO sys_job_log (id, job_id, job_code, job_name, handler_key, trigger_type, trace_id, node_id, status, started_at, finished_at, duration_ms, message, error_detail) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
      [
        @orm_schema.SqlValue::Int64(log_id),
        @orm_schema.SqlValue::Int64(job.id),
        @orm_schema.SqlValue::Text(job.job_code),
        @orm_schema.SqlValue::Text(job.job_name),
        @orm_schema.SqlValue::Text(job.handler_key),
        @orm_schema.SqlValue::Text(trigger_type_str(ctx.trigger)),
        @orm_schema.SqlValue::Text(ctx.trace_id),
        @orm_schema.SqlValue::Text(self.node_id),
        @orm_schema.SqlValue::Text("RUNNING"),
        @orm_schema.SqlValue::Int64(ctx.started_at_ms),
        @orm_schema.SqlValue::Null,
        @orm_schema.SqlValue::Int64(0L),
        @orm_schema.SqlValue::Null,
        @orm_schema.SqlValue::Null,
      ],
    ),
  )
  log_id
}

///|
/// Updates the `RUNNING` row (or inserts a terminal row for skipped executions) into `sys_job_log`.
pub async fn JobLogWriter::record_finish(
  self : JobLogWriter,
  job : @common.SysJobItem?,
  ev : @queue.CronJobFinishEvent,
) -> Unit raise @codec.DataError {
  let saved_msg = self.active_messages.get(ev.trace_id)
  self.active_messages.remove(ev.trace_id)
  let (status_str, msg_opt, err_opt) : (String, String?, String?) = match
    ev.status {
    @queue.CronJobStatus::Succeeded =>
      ("SUCCESS", Some(saved_msg.unwrap_or("OK")), None)
    @queue.CronJobStatus::Failed(detail) =>
      ("FAILURE", Some("Job execution failed"), Some(detail))
    @queue.CronJobStatus::SkippedLock =>
      ("SKIPPED", Some("Skipped: distributed lock held by another node"), None)
    @queue.CronJobStatus::SkippedConcurrent =>
      ("SKIPPED", Some("Skipped: previous execution still running"), None)
    @queue.CronJobStatus::SkippedStopping =>
      ("SKIPPED", Some("Skipped: job-server shutting down"), None)
    @queue.CronJobStatus::.. =>
      ("FAILURE", Some("Unknown terminal status"), None)
  }
  let elapsed = if ev.elapsed_ms >= 0L { ev.elapsed_ms } else { 0L }
  match self.active_log_ids.get(ev.trace_id) {
    Some(log_id) => {
      self.active_log_ids.remove(ev.trace_id)
      ignore(
        self.driver.execute(
          "UPDATE sys_job_log SET status = ?, finished_at = ?, duration_ms = ?, message = ?, error_detail = ? WHERE id = ?",
          [
            @orm_schema.SqlValue::Text(status_str),
            @orm_schema.SqlValue::Int64(ev.finished_at_ms),
            @orm_schema.SqlValue::Int64(elapsed),
            opt_text_param(msg_opt),
            opt_text_param(err_opt),
            @orm_schema.SqlValue::Int64(log_id),
          ],
        ),
      )
    }
    None =>
      match job {
        Some(j) => {
          let log_id = self.id_factory.next_id() catch {
            _ => ev.finished_at_ms * 1000L + 1L
          }
          ignore(
            self.driver.execute(
              "INSERT INTO sys_job_log (id, job_id, job_code, job_name, handler_key, trigger_type, trace_id, node_id, status, started_at, finished_at, duration_ms, message, error_detail) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
              [
                @orm_schema.SqlValue::Int64(log_id),
                @orm_schema.SqlValue::Int64(j.id),
                @orm_schema.SqlValue::Text(j.job_code),
                @orm_schema.SqlValue::Text(j.job_name),
                @orm_schema.SqlValue::Text(j.handler_key),
                @orm_schema.SqlValue::Text(trigger_type_str(ev.trigger)),
                @orm_schema.SqlValue::Text(ev.trace_id),
                @orm_schema.SqlValue::Text(self.node_id),
                @orm_schema.SqlValue::Text(status_str),
                @orm_schema.SqlValue::Int64(ev.started_at_ms),
                opt_i64_param(Some(ev.finished_at_ms)),
                @orm_schema.SqlValue::Int64(elapsed),
                opt_text_param(msg_opt),
                opt_text_param(err_opt),
              ],
            ),
          )
        }
        None => ()
      }
  }
}

///|
/// Queries recent execution logs from `sys_job_log` (optionally filtered by `job_code`).
pub async fn JobLogWriter::list_recent(
  self : JobLogWriter,
  job_code? : String,
  limit~ : Int32 = 20,
) -> Array[@common.SysJobLogItem] raise @codec.DataError {
  let lim = if limit <= 0 { 20 } else if limit > 200 { 200 } else { limit }
  let rows = match job_code {
    Some(code) if !code.trim().is_empty() =>
      self.driver.query_rows(
        "SELECT id, job_id, job_code, job_name, handler_key, trigger_type, trace_id, node_id, status, started_at, finished_at, duration_ms, message, error_detail FROM sys_job_log WHERE job_code = ? ORDER BY started_at DESC, id DESC LIMIT ?",
        [
          @orm_schema.SqlValue::Text(code.trim().to_owned()),
          @orm_schema.SqlValue::Int32(lim),
        ],
      )
    _ =>
      self.driver.query_rows(
        "SELECT id, job_id, job_code, job_name, handler_key, trigger_type, trace_id, node_id, status, started_at, finished_at, duration_ms, message, error_detail FROM sys_job_log ORDER BY started_at DESC, id DESC LIMIT ?",
        [@orm_schema.SqlValue::Int32(lim)],
      )
  }
  let out : Array[@common.SysJobLogItem] = Array(capacity=rows.length())
  for row in rows {
    out.push({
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
    })
  }
  out
}
