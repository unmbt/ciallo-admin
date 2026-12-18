///|
async fn main {
  @async.pause()
  let vars = @ciallo_js.read_process_env()
  let dotenv_content = @ciallo_js.read_optional_text_file(".env")
  let boot = @job_server.bootstrap_job_server(
    vars,
    dotenv_content?,
    http_client=@ciallo_js.fetch_http_client(),
    runtime_target="node-js",
  )
  let cfg = boot.config
  ignore(
    @ciallo_js.serve(
      boot.app,
      options=@ciallo_js.JsServeOptions::JsServeOptions(
        host=cfg.host,
        port=cfg.port,
        install_signal_handlers=true,
      ),
      on_listen=bound_port => {
        println(
          "ciallo-job-server [js/\{boot.dialect_name}/\{boot.store_mode}] node=\{cfg.node_id} listening on http://\{cfg.host}:\{bound_port}",
        )
      },
    ),
  )
}
