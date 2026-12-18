///|
async fn main {
  @async.pause()
  let vars = @ciallo_native.read_process_env()
  let dotenv_content = @ciallo_native.read_optional_text_file(".env")
  let boot = @job_server.bootstrap_job_server(
    vars,
    dotenv_content?,
    http_client=@ciallo_native.native_http_client(),
    runtime_target="native",
  )
  let cfg = boot.config
  @ciallo_native.serve(
    boot.app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(
      host=cfg.host,
      port=cfg.port,
    ),
    on_listen=bound_port => {
      println(
        "ciallo-job-server [native/\{boot.dialect_name}/\{boot.store_mode}] node=\{cfg.node_id} listening on http://\{cfg.host}:\{bound_port}",
      )
    },
  )
}
