///|
/// Independent `job-server` runtime host powered by `unmbt/ciallo-queue` `CronRunner`,
/// DB job synchronization (`sys_job`), dual-mode distributed locking (Redis 3.0+ / DB `sys_job_lease`),
/// and full execution audit logging (`sys_job_log`).

///|
pub fn default_jobs() -> Array[@common.JobStatusItem] {
  [
    {
      job_code: "audit_log_archive",
      job_name: "Archive Audit Logs",
      cron_expr: "0 2 * * *",
      enabled: true,
    },
    {
      job_code: "session_cleanup",
      job_name: "Cleanup Expired Sessions",
      cron_expr: "*/15 * * * *",
      enabled: true,
    },
    {
      job_code: "region_import_gc",
      job_name: "Cleanup Region Import Staging",
      cron_expr: "0 3 * * *",
      enabled: true,
    },
  ]
}

///|
/// Validates either a 5-field or 6-field Cron expression.
pub fn validate_cron(expr : String) -> Bool {
  let parsed : @queue.CronExpr? = Some(parse_cron_auto(expr)) catch {
    _ => None
  }
  parsed is Some(_)
}

///|
/// Previews the next `count` execution timestamps (epoch ms) for a 5- or 6-field Cron expression.
pub fn preview_cron_runs(
  expr : String,
  after_ms~ : Int64,
  count~ : Int32 = 5,
  tz_offset_mins~ : Int32 = 480,
) -> @common.CronPreviewResp {
  let clamped = if count <= 0 { 5 } else if count > 20 { 20 } else { count }
  try parse_cron_auto(expr) catch {
    @queue.QueueError::InvalidCron(msg) =>
      { valid: false, error_message: Some(msg), next_runs_ms: [], }
    err =>
      { valid: false, error_message: Some("\{Repr(err)}"), next_runs_ms: [], }
  } noraise {
    parsed => {
      let runs = parsed.next_n_runs_ms(
        after_ms~,
        count=clamped,
        tz_offset_mins~,
      )
      { valid: true, error_message: None, next_runs_ms: runs, }
    }
  }
}

///|
/// Assembled job-server runtime holding the resident `CronRunner`, `DbJobSyncer`,
/// `JobLogWriter`, `HandlerRegistry`, and underlying DB/store handles.
pub struct JobRuntime {
  config : JobServerConfig
  db : @common.DatabaseHandle
  stores : @common.RuntimeStoreHandle
  runner : @queue.CronRunner
  syncer : DbJobSyncer
  log_writer : JobLogWriter
  registry : HandlerRegistry
  clock : &@ciallo.Clock
}

///|
/// Constructs a fully wired `JobRuntime` backed by `db` and dual-mode `stores`.
pub fn build_job_runtime(
  db~ : @common.DatabaseHandle,
  stores~ : @common.RuntimeStoreHandle,
  config~ : JobServerConfig = JobServerConfig::JobServerConfig(),
  registry? : HandlerRegistry,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  http_client? : &@ciallo.HttpClient,
) -> JobRuntime {
  let reg = registry.unwrap_or(HandlerRegistry::with_defaults())
  let id_factory = @common.IdFactory::IdFactory(worker_id=2, now_ms=() => {
    clock.now_ms()
  }) catch {
    _ => abort("job-server: failed to initialize Snowflake IdFactory")
  }
  let log_writer = JobLogWriter::JobLogWriter(
    db.driver,
    id_factory,
    node_id=config.node_id,
  )
  let jobs_by_code : Map[String, @common.SysJobItem] = Map([])
  let default_lock_ttl = config.default_lock_ttl_ms

  let runner = @queue.CronRunner::CronRunner(
    name="ciallo-job-cron-runner",
    clock~,
    max_concurrent_jobs=config.max_concurrent_jobs,
    shutdown_drain_ms=config.shutdown_drain_ms,
    on_acquire_lock=async fn(
      ctx : @queue.CronJobContext,
    ) -> @queue.CronLockGuard? {
      let ttl_ms = match jobs_by_code.get(ctx.job_id) {
        Some(job) if job.timeout_ms > 0 => {
          let candidate = job.timeout_ms.to_int64() + 30_000L
          if candidate > default_lock_ttl {
            candidate
          } else {
            default_lock_ttl
          }
        }
        _ => default_lock_ttl
      }
      let lease_opt = stores.lock.try_acquire(key="job:\{ctx.job_id}", ttl_ms~) catch {
        _ => None
      }
      match lease_opt {
        Some(lease) =>
          Some(
            @queue.CronLockGuard::CronLockGuard(async fn() -> Unit {
              ignore(lease.release()) catch {
                _ => ()
              }
            }),
          )
        None => None
      }
    },
    on_job_start=async fn(ctx : @queue.CronJobContext) -> Unit {
      match jobs_by_code.get(ctx.job_id) {
        Some(job) => ignore(log_writer.record_start(job, ctx)) catch { _ => () }
        None => ()
      }
    },
    on_job_finish=async fn(ev : @queue.CronJobFinishEvent) -> Unit {
      let job_opt = jobs_by_code.get(ev.job_id)
      log_writer.record_finish(job_opt, ev) catch {
        _ => ()
      }
    },
  )

  let syncer = DbJobSyncer::DbJobSyncer(
    db~,
    stores~,
    runner~,
    registry=reg,
    log_writer~,
    clock~,
    node_id=config.node_id,
    http_client?,
    sync_interval_ms=config.sync_interval_ms,
    jobs_by_code~,
  )

  { config, db, stores, runner, syncer, log_writer, registry: reg, clock, }
}

///|
priv struct JobDbHealthCheck {
  db : @common.DatabaseHandle
  stores : @common.RuntimeStoreHandle
}

///|
impl @runtime.HealthCheck for JobDbHealthCheck with fn check_name(_self) -> String {
  "job-server-db"
}

///|
impl @runtime.HealthCheck for JobDbHealthCheck with fn check(self) -> @runtime.HealthStatus {
  let start = @async.now()
  let res : Result[Unit, @codec.DataError] = Ok(
    ignore(self.db.driver.query_rows("SELECT 1", [])),
  ) catch {
    err => Err(err)
  }
  let elapsed = (@async.now() - start) * 1000L
  match res {
    Ok(_) =>
      {
        name: "job-server-db",
        ok: true,
        detail: Some(
          "dialect=\{self.db.dialect_name},store=\{self.stores.mode_name}",
        ),
        elapsed_micros: elapsed,
      }
    Err(err) =>
      {
        name: "job-server-db",
        ok: false,
        detail: Some(err.summary()),
        elapsed_micros: elapsed,
      }
  }
}

///|
fn verify_internal_token(
  ctx : @ciallo_core.Context,
  expected : String,
) -> Unit raise @ciallo_core.HttpError {
  if expected.is_empty() {
    return
  }
  let provided = ctx.header("x-job-token").unwrap_or("").trim().to_owned()
  if provided != expected {
    raise @common.err_unauthorized(
      "invalid or missing X-Job-Token",
      code="JOB_TOKEN_INVALID",
    )
  }
}

///|
/// Mounts the full `JobRuntime` HTTP API, health probes, and `@runtime.Lifecycle` services onto a
/// `@ciallo.App`.
pub fn build_job_app_with_runtime(
  runtime : JobRuntime,
  runtime_target~ : String = "native",
  manage_resource_lifecycles~ : Bool = true,
) -> @ciallo.App raise @ciallo.AppBuildError {
  let clock = runtime.clock
  let app = @ciallo.App::App(clock~)
    .use_bundle(@actuator.ActuatorBundle::ActuatorBundle())
    .register_health_check(
      JobDbHealthCheck::{ db: runtime.db, stores: runtime.stores, }
      as &@runtime.HealthCheck,
    )
    .register_lifecycle(runtime.syncer as &@runtime.Lifecycle)
    .register_lifecycle(runtime.runner as &@runtime.Lifecycle)

  if manage_resource_lifecycles {
    ignore(
      app
      .register_lifecycle(runtime.stores.lifecycle())
      .register_lifecycle(runtime.db.lifecycle()),
    )
  }

  ignore(
    app.get_typed(
      "/api/v1/jobs",
      _ctx => {
        let synced = runtime.syncer.list_jobs()
        if synced.is_empty() {
          default_jobs()
        } else {
          synced.map(j => @common.JobStatusItem::{
            job_code: j.job_code,
            job_name: j.job_name,
            cron_expr: j.cron_expr,
            enabled: j.status == 1,
          })
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_list",
        summary="List configured scheduled jobs",
        tags=["job"],
      ),
    ),
  )

  ignore(
    app.get_typed(
      "/api/v1/jobs/info",
      _ctx => @common.SystemInfoResp::{
        app_name: "ciallo-job-server",
        runtime_target: "\{runtime_target}/\{runtime.stores.mode_name}",
        db_dialect: runtime.db.dialect_name,
        server_time_ms: clock.now_ms(),
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_server_info",
        summary="Job server runtime metadata",
        tags=["job"],
      ),
    ),
  )

  ignore(
    app.get_typed(
      "/api/v1/jobs/logs",
      ctx => {
        let job_code = ctx.query("jobCode")
        let limit : Int32 = match ctx.query("limit") {
          Some(s) => @string.parse_int(s.trim()) catch { _ => 20 }
          None => 20
        }
        runtime.log_writer.list_recent(job_code?, limit~) catch {
          err =>
            raise @ciallo_core.HttpError::internal(
              "failed to query job logs: \{err.summary()}",
            )
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_logs_recent",
        summary="List recent scheduled job execution logs",
        tags=["job"],
      ),
    ),
  )

  ignore(
    app.post_typed(
      "/api/v1/jobs/cron/preview",
      (_ctx, req : @common.CronPreviewReq) => {
        preview_cron_runs(
          req.cron_expr,
          after_ms=clock.now_ms(),
          count=req.count.unwrap_or(5),
          tz_offset_mins=req.tz_offset_mins.unwrap_or(480),
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_cron_preview",
        summary="Validate Cron expression and preview next execution times",
        tags=["job"],
      ),
    ),
  )

  ignore(
    app.post(
      "/api/v1/internal/jobs/:code/trigger",
      ctx => {
        verify_internal_token(ctx, runtime.config.internal_token)
        let code = ctx.param("code").unwrap_or("").trim().to_owned()
        if code.is_empty() {
          raise @common.err_bad_request("missing job code")
        }
        if runtime.runner.get_job(code) is None {
          ignore(runtime.syncer.sync_once()) catch {
            _ => ()
          }
        }
        if runtime.runner.get_job(code) is None {
          raise @common.err_not_found("job not found: \{code}")
        }
        let status = runtime.runner.trigger_now(code) catch {
          @queue.QueueError::JobNotFound(_) =>
            raise @common.err_not_found("job not found: \{code}")
          err =>
            raise @ciallo_core.HttpError::internal(
              "failed to trigger job \{code}: \{Repr(err)}",
            )
        }
        let latest_logs = runtime.log_writer.list_recent(job_code=code, limit=1) catch {
          _ => []
        }
        let trace_id = if !latest_logs.is_empty() {
          latest_logs[0].trace_id.unwrap_or("")
        } else {
          ""
        }
        let accepted = match status {
          @queue.CronJobStatus::Succeeded | @queue.CronJobStatus::Failed(_) =>
            true
          _ => false
        }
        let resp = @common.TriggerJobResp::{
          job_code: code,
          trace_id,
          accepted,
        }
        @http.Response::json(resp.to_json())
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_internal_trigger",
        summary="Immediately trigger a scheduled job by code",
        tags=["job"],
      ),
    ),
  )

  ignore(
    app.post(
      "/api/v1/internal/jobs/sync",
      ctx => {
        verify_internal_token(ctx, runtime.config.internal_token)
        let report = runtime.syncer.sync_once() catch {
          err =>
            raise @ciallo_core.HttpError::internal(
              "job sync failed: \{err.summary()}",
            )
        }
        @http.Response::json(
          Json::object(
            Map([
              ("ok", Json::boolean(report.invalid.is_empty())),
              ("synced", Json::number(report.synced.to_double())),
              ("added", Json::number(report.added.to_double())),
              ("updated", Json::number(report.updated.to_double())),
              ("removed", Json::number(report.removed.to_double())),
            ]),
          ),
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_internal_sync",
        summary="Force immediate DB-to-CronRunner job reconciliation",
        tags=["job"],
      ),
    ),
  )

  app
}

///|
/// Lightweight stateless constructor preserved for backwards compatibility with starter tests.
pub fn build_job_app(
  runtime_target~ : String = "native",
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
) -> @ciallo.App raise @ciallo.AppBuildError {
  let app = @ciallo.App::App(clock~).use_bundle(
    @actuator.ActuatorBundle::ActuatorBundle(),
  )
  ignore(
    app.get_typed(
      "/api/v1/jobs",
      _ctx => default_jobs(),
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_list",
        summary="List configured scheduled jobs",
        tags=["job"],
      ),
    ),
  )
  ignore(
    app.get_typed(
      "/api/v1/jobs/info",
      _ctx => @common.SystemInfoResp::{
        app_name: "ciallo-job-server",
        runtime_target,
        db_dialect: "none",
        server_time_ms: clock.now_ms(),
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="job_server_info",
        summary="Job server runtime metadata",
        tags=["job"],
      ),
    ),
  )
  app
}
