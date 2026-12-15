///|
/// Independent `job-server` runtime host (ready for Wave 4 `CronRunner` + `RedisLock`).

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
  ]
}

///|
pub fn validate_cron(expr : String) -> Bool {
  let parsed : @queue.CronExpr? = Some(@queue.CronExpr::parse(expr)) catch {
    _ => None
  }
  parsed is Some(_)
}

///|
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
