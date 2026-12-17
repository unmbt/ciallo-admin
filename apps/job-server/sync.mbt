///|
/// Parses either a 5-field (`min hour dom month dow`) or 6-field (`sec min hour dom month dow`)
/// Cron expression transparently.
pub fn parse_cron_auto(
  expr : StringView,
) -> @queue.CronExpr raise @queue.QueueError {
  let parts : Array[String] = []
  for p in expr.trim().split(" ") {
    let t = p.trim().to_owned()
    if !t.is_empty() {
      parts.push(t)
    }
  }
  if parts.length() == 6 {
    @queue.CronExpr::parse_with_seconds(expr)
  } else {
    @queue.CronExpr::parse(expr)
  }
}

///|
#derive(Debug, Eq)
pub(all) struct JobSyncReport {
  synced : Int32
  added : Int32
  updated : Int32
  removed : Int32
  invalid : Array[String]
}

///|
/// Periodically reconciles `sys_job` rows from MySQL/SQLite into the resident `@queue.CronRunner`.
/// Implements `@runtime.Lifecycle` so `App::start_lifecycles(group~)` runs startup sync and the
/// background polling loop with instant cancellation-safe wakeup on shutdown.
pub struct DbJobSyncer {
  priv db : @common.DatabaseHandle
  priv stores : @common.RuntimeStoreHandle
  priv runner : @queue.CronRunner
  priv registry : HandlerRegistry
  priv log_writer : JobLogWriter
  priv clock : &@ciallo.Clock
  priv node_id : String
  priv http_client : &@ciallo.HttpClient?
  priv sync_interval_ms : Int32
  priv jobs_by_code : Map[String, @common.SysJobItem]
  priv fingerprints : Map[String, String]
  priv wake_cond : @async.Cond
  priv mut stopped : Bool
}

///|
pub fn DbJobSyncer::DbJobSyncer(
  db~ : @common.DatabaseHandle,
  stores~ : @common.RuntimeStoreHandle,
  runner~ : @queue.CronRunner,
  registry~ : HandlerRegistry,
  log_writer~ : JobLogWriter,
  clock~ : &@ciallo.Clock,
  node_id~ : String,
  http_client? : &@ciallo.HttpClient,
  sync_interval_ms~ : Int32 = 15000,
  jobs_by_code? : Map[String, @common.SysJobItem],
) -> DbJobSyncer {
  {
    db,
    stores,
    runner,
    registry,
    log_writer,
    clock,
    node_id,
    http_client,
    sync_interval_ms: if sync_interval_ms > 0 {
      sync_interval_ms
    } else {
      15000
    },
    jobs_by_code: jobs_by_code.unwrap_or(Map([])),
    fingerprints: Map([]),
    wake_cond: @async.Cond::Cond(),
    stopped: false,
  }
}

///|
pub fn DbJobSyncer::get_job(
  self : DbJobSyncer,
  job_code : StringView,
) -> @common.SysJobItem? {
  self.jobs_by_code.get(job_code.to_owned())
}

///|
pub fn DbJobSyncer::list_jobs(self : DbJobSyncer) -> Array[@common.SysJobItem] {
  let out : Array[@common.SysJobItem] = []
  self.jobs_by_code.each((_, job) => out.push(job))
  out.sort_by((a, b) => a.id.compare(b.id))
  out
}

///|
fn job_fingerprint(j : @common.SysJobItem) -> String {
  let p = j.payload_json.unwrap_or("")
  "\{j.id}|\{j.version}|\{j.status}|\{j.cron_expr}|\{j.tz_offset_mins}|\{j.handler_key}|\{j.disallow_concurrent}|\{j.timeout_ms}|\{j.job_name}|\{p}"
}

///|
fn decode_bool_flag(row : @orm_schema.SqlRow, col : String) -> Bool {
  let n : Int32 = row.decode_by_name(col) catch { _ => 1 }
  n != 0
}

///|
/// Queries all non-deleted `sys_job` rows and reconciles additions, updates, pauses, and removals
/// into the `CronRunner`.
pub async fn DbJobSyncer::sync_once(
  self : DbJobSyncer,
) -> JobSyncReport raise @codec.DataError {
  let rows = self.db.driver.query_rows(
    "SELECT id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, created_at, updated_at FROM sys_job WHERE deleted = 0 ORDER BY id ASC",
    [],
  )
  let seen : Map[String, Bool] = Map([])
  let mut added = 0
  let mut updated = 0
  let invalid : Array[String] = []

  for row in rows {
    let item : @common.SysJobItem = {
      id: row.decode_by_name("id"),
      job_code: row.decode_by_name("job_code"),
      job_name: row.decode_by_name("job_name"),
      job_group: row.decode_by_name("job_group"),
      handler_key: row.decode_by_name("handler_key"),
      cron_expr: row.decode_by_name("cron_expr"),
      tz_offset_mins: row.decode_by_name("tz_offset_mins"),
      payload_json: row.decode_by_name("payload_json"),
      disallow_concurrent: decode_bool_flag(row, "disallow_concurrent"),
      timeout_ms: row.decode_by_name("timeout_ms"),
      status: row.decode_by_name("status"),
      remark: row.decode_by_name("remark"),
      version: row.decode_by_name("version"),
      created_at: row.decode_by_name("created_at"),
      updated_at: row.decode_by_name("updated_at"),
    }
    let expr = parse_cron_auto(item.cron_expr) catch {
      _ => {
        invalid.push(item.job_code)
        continue
      }
    }
    seen[item.job_code] = true
    let fp = job_fingerprint(item)
    let prev_fp = self.fingerprints.get(item.job_code)
    self.jobs_by_code[item.job_code] = item
    if prev_fp == Some(fp) {
      continue
    }
    match prev_fp {
      None => added = added + 1
      Some(_) => updated = updated + 1
    }
    self.fingerprints[item.job_code] = fp

    let job_code = item.job_code
    let timeout_ms = item.timeout_ms
    let spec = @queue.CronJobSpec::CronJobSpec(
      id=job_code,
      name=item.job_name,
      expr~,
      tz_offset_mins=item.tz_offset_mins,
      paused=item.status != 1,
      disallow_concurrent=item.disallow_concurrent,
      async fn(cron_ctx : @queue.CronJobContext) -> Unit {
        let current_job = match self.jobs_by_code.get(job_code) {
          Some(j) => j
          None => item
        }
        let handler = match self.registry.get(current_job.handler_key) {
          Some(h) => h
          None => fail("unknown job handler_key: \{current_job.handler_key}")
        }
        let exec_ctx : JobExecutionContext = {
          job: current_job,
          cron_ctx,
          db: self.db,
          stores: self.stores,
          clock: self.clock,
          node_id: self.node_id,
          http_client: self.http_client,
        }
        let msg : String = if timeout_ms > 0 {
          match @async.with_timeout_opt(timeout_ms, () => handler(exec_ctx)) {
            Some(m) => m
            None => fail("job handler timed out after \{timeout_ms}ms")
          }
        } else {
          handler(exec_ctx)
        }
        self.log_writer.record_message(cron_ctx.trace_id, msg)
      },
    )
    self.runner.upsert_job(spec)
  }

  let stale_codes : Array[String] = []
  self.jobs_by_code.each((code, _) => {
    if !seen.contains(code) {
      stale_codes.push(code)
    }
  })
  for code in stale_codes {
    self.jobs_by_code.remove(code)
    self.fingerprints.remove(code)
    ignore(self.runner.remove_job(code))
  }

  {
    synced: self.jobs_by_code.length(),
    added,
    updated,
    removed: stale_codes.length(),
    invalid,
  }
}

///|
pub impl @runtime.Lifecycle for DbJobSyncer with fn lifecycle_name(_self) -> String {
  "ciallo-job-db-syncer"
}

///|
pub impl @runtime.Lifecycle for DbJobSyncer with fn on_start(self) -> Unit {
  self.stopped = false
  ignore(self.sync_once()) catch {
    _ => ()
  }
}

///|
pub impl @runtime.Lifecycle for DbJobSyncer with fn on_stop(self) -> Unit {
  self.stopped = true
  self.wake_cond.broadcast()
}

///|
pub impl @runtime.Lifecycle for DbJobSyncer with fn run_background(self) -> Unit {
  while !self.stopped {
    ignore(
      @async.with_timeout_opt(self.sync_interval_ms, () => {
        while !self.stopped {
          self.wake_cond.wait()
        }
      }),
    ) catch {
      _ => ()
    }
    if self.stopped {
      break
    }
    ignore(self.sync_once()) catch {
      _ => ()
    }
  }
}
