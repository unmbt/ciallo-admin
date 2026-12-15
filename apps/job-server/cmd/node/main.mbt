///|
extern "js" fn read_process_env(name : String) -> String =
  #| (name) => (typeof process !== "undefined" && process.env && process.env[name]) ? String(process.env[name]) : ""

///|
async fn main {
  @async.pause()
  let raw_port = read_process_env("JOB_PORT")
  let port : Int32 = if raw_port.is_empty() {
    8082
  } else {
    @string.parse_int(raw_port) catch {
      _ => 8082
    }
  }
  let app = @job_server.build_job_app(runtime_target="node-js")
  ignore(
    @ciallo_js.serve(
      app,
      host="127.0.0.1",
      port~,
      install_signal_handlers=true,
      on_listen=bound_port => {
        println(
          "ciallo-job-server [js] listening on http://127.0.0.1:\{bound_port}",
        )
      },
    ),
  )
}
