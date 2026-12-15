///|
async fn main {
  @async.pause()
  let vars = @env.get_env_vars()
  let port : Int32 = match vars.get("JOB_PORT") {
    Some(p) => @string.parse_int(p) catch { _ => 8082 }
    None => 8082
  }
  let app = @job_server.build_job_app(runtime_target="native")
  @ciallo_native.serve(
    app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(port~),
    on_listen=bound_port => {
      println(
        "ciallo-job-server [native] listening on http://127.0.0.1:\{bound_port}",
      )
    },
  )
}
