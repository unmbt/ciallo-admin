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
  let parsed : @queue.CronExpr? = Some(@queue.CronExpr::parse_auto(expr)) catch {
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
  try @queue.CronExpr::parse_auto(expr) catch {
    @queue.QueueError::InvalidCron(msg) =>
      { valid: false, error_message: Some(msg), next_runs_ms: [], }
    _ =>
      {
        valid: false,
        error_message: Some("invalid cron expression"),
        next_runs_ms: [],
      }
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
) -> JobRuntime raise @ciallo.AppBuildError {
  let reg = registry.unwrap_or(HandlerRegistry::with_defaults())
  let id_factory = @common.IdFactory::IdFactory(worker_id=config.worker_id, now_ms=() => {
    clock.now_ms()
  }) catch {
    err =>
      raise @ciallo.AppBuildError::InvalidGuardConfig(
        reason="job-server: failed to initialize Snowflake IdFactory (worker_id=\{config.worker_id}): \{Repr(err)}",
        loc=None,
      )
  }
  let log_writer = JobLogWriter::JobLogWriter(
    db.driver,
    id_factory,
    node_id=config.node_id,
  )
  let jobs_by_code : Map[String, @common.SysJobItem] = Map([])
  let default_lock_ttl = config.default_lock_ttl_ms

  let renew_interval_ms : Int32 = {
    let third = (default_lock_ttl / 3L).to_int()
    if third < 1000 {
      1000
    } else if third > 30_000 {
      30_000
    } else {
      third
    }
  }

  let runner = @queue.CronRunner::CronRunner(
    name="ciallo-job-cron-runner",
    clock~,
    max_concurrent_jobs=config.max_concurrent_jobs,
    shutdown_drain_ms=config.shutdown_drain_ms,
    lock_renew_interval_ms=renew_interval_ms,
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
        err => {
          println(
            "[WARN] job-server: failed to acquire lock for job '\{ctx.job_id}': \{Repr(err)}",
          )
          None
        }
      }
      lease_opt.map(lease => @queue.CronLockGuard::from_lease(lease, ttl_ms~))
    },
    on_job_start=async fn(ctx : @queue.CronJobContext) -> Unit {
      match jobs_by_code.get(ctx.job_id) {
        Some(job) =>
          ignore(log_writer.record_start(job, ctx)) catch {
            err =>
              println(
                "[WARN] job-server: failed to record start for job '\{ctx.job_id}': \{Repr(err)}",
              )
          }
        None => ()
      }
    },
    on_job_finish=async fn(ev : @queue.CronJobFinishEvent) -> Unit {
      let job_opt = jobs_by_code.get(ev.job_id)
      log_writer.record_finish(job_opt, ev) catch {
        err =>
          println(
            "[WARN] job-server: failed to record finish for job '\{ev.job_id}': \{Repr(err)}",
          )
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
fn internal_token_guard(
  expected_secret : @config.Secret[String],
  allow_insecure_dev~ : Bool = false,
) -> @ciallo_core.EarlyHook {
  ctx => {
    let expected = expected_secret.expose().trim().to_owned()
    if expected.is_empty() {
      if allow_insecure_dev {
        return None
      }
      return Some(
        @ciallo_core.HttpError::custom(
          status=503,
          code="JOB_TOKEN_NOT_CONFIGURED",
          message="JOB_INTERNAL_TOKEN is not configured; set it or enable ALLOW_INSECURE_DEV=true for local development",
        ).to_response(trace_id=ctx.trace_id(), instance=ctx.request().url.path),
      )
    }
    let provided = ctx.header("x-job-token").unwrap_or("").trim().to_owned()
    if !@crypto.constant_time_equal(
        @utf8.encode(provided)[:],
        @utf8.encode(expected)[:],
      ) {
      return Some(
        @common.err_unauthorized(
          "invalid or missing X-Job-Token",
          code="JOB_TOKEN_INVALID",
        ).to_response(trace_id=ctx.trace_id(), instance=ctx.request().url.path),
      )
    }
    None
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
  let db_on_close : (async () -> Unit)? = if manage_resource_lifecycles {
    Some(() => runtime.db.close())
  } else {
    None
  }
  let app = @ciallo.App::App(clock~)
    .use_bundle(
      @orm_plugin.OrmBundle::OrmBundle(
        db=runtime.db.db,
        name="job-server-db",
        on_close?=db_on_close,
      ),
    )
    .register_lifecycle(runtime.syncer as &@runtime.Lifecycle)
    .register_lifecycle(runtime.runner as &@runtime.Lifecycle)
  ignore(@actuator.mount_actuator(app))

  if manage_resource_lifecycles {
    ignore(app.register_lifecycle(runtime.stores.lifecycle()))
  }

  let auth_guard = internal_token_guard(
    runtime.config.internal_token,
    allow_insecure_dev=runtime.config.allow_insecure_dev,
  )

  ignore(
    app.guard_group(before_handle=[auth_guard], tags=["job"], sub => {
      ignore(
        sub.get_typed(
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
          ),
        ),
      )

      ignore(
        sub.get_typed(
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
          ),
        ),
      )

      ignore(
        sub.get_typed(
          "/api/v1/jobs/logs",
          ctx => {
            let job_code = ctx.query("jobCode")
            let limit : Int32 = match ctx.query("limit") {
              Some(s) => @string.parse_int(s.trim()) catch { _ => 20 }
              None => 20
            }
            runtime.log_writer.list_recent(job_code?, limit~) catch {
              err => {
                println(
                  "[WARN] job-server: failed to query job logs: \{err.summary()}",
                )
                raise @ciallo_core.HttpError::internal(
                  "failed to query job logs",
                )
              }
            }
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="job_logs_recent",
            summary="List recent scheduled job execution logs",
          ),
        ),
      )

      ignore(
        sub.post_typed(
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
          ),
        ),
      )

      ignore(
        sub.post(
          "/api/v1/internal/jobs/:code/trigger",
          ctx => {
            let code = ctx.param("code").unwrap_or("").trim().to_owned()
            if code.is_empty() {
              raise @common.err_bad_request("missing job code")
            }
            if runtime.runner.get_job(code) is None {
              ignore(runtime.syncer.sync_once()) catch {
                err =>
                  println(
                    "[WARN] job-server: pre-trigger sync failed for '\{code}': \{Repr(err)}",
                  )
              }
            }
            if runtime.runner.get_job(code) is None {
              raise @common.err_not_found("job not found: \{code}")
            }
            let status = runtime.runner.trigger_now(code) catch {
              @queue.QueueError::JobNotFound(_) =>
                raise @common.err_not_found("job not found: \{code}")
              err => {
                println(
                  "[WARN] job-server: failed to trigger job '\{code}': \{Repr(err)}",
                )
                raise @ciallo_core.HttpError::internal(
                  "failed to trigger job \{code}",
                )
              }
            }
            let latest_logs = runtime.log_writer.list_recent(
              job_code=code,
              limit=1,
            ) catch {
              err => {
                println(
                  "[WARN] job-server: failed to read latest log for '\{code}': \{Repr(err)}",
                )
                []
              }
            }
            let trace_id = if !latest_logs.is_empty() {
              latest_logs[0].trace_id.unwrap_or("")
            } else {
              ""
            }
            let accepted = match status {
              @queue.CronJobStatus::Succeeded
              | @queue.CronJobStatus::Failed(_) => true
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
          ),
        ),
      )

      ignore(
        sub.post(
          "/api/v1/internal/jobs/sync",
          _ctx => {
            let report = runtime.syncer.sync_once() catch {
              err =>
                raise @ciallo_core.HttpError::internal(
                  "job sync failed: \{err.summary()}",
                )
            }
            let resp = @common.JobSyncResp::{
              ok: report.invalid.is_empty(),
              synced: report.synced,
              added: report.added,
              updated: report.updated,
              removed: report.removed,
            }
            @http.Response::json(resp.to_json())
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="job_internal_sync",
            summary="Force immediate DB-to-CronRunner job reconciliation",
          ),
        ),
      )
    }),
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

///|
/// Bootstrapped `job-server` instance returned by `bootstrap_job_server`.
pub struct BootstrappedJobServer {
  config : JobServerConfig
  app : @ciallo.App
  dialect_name : String
  store_mode : String
}

///|
/// Shared startup pipeline for both `cmd/native` and `cmd/node`.
pub async fn bootstrap_job_server(
  env_vars : Map[String, String],
  dotenv_content? : String,
  http_client~ : &@runtime.HttpClient,
  runtime_target~ : String,
) -> BootstrappedJobServer {
  let config = load_job_config(env_vars, dotenv_content?)
  validate_job_config(config)
  let db = @common.open_database(config.db_url)
  errdefer (@async.protect_from_cancel(() => db.close()) catch { _ => () })
  let stores = @common.open_runtime_stores(
    redis_url?=config.redis_url,
    db_driver=db.driver,
    node_id=config.node_id,
  )
  errdefer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  let runtime = build_job_runtime(db~, stores~, config~, http_client~)
  let app = build_job_app_with_runtime(
    runtime,
    runtime_target~,
    manage_resource_lifecycles=true,
  )
  { config, app, dialect_name: db.dialect_name, store_mode: stores.mode_name, }
}
