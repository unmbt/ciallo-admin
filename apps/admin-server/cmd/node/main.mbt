///|
async fn main {
  @async.pause()
  let vars = @ciallo_js.read_process_env()
  let dotenv_content = @ciallo_js.read_optional_text_file(".env")
  let boot = @admin_server.bootstrap_admin_server(
    vars,
    dotenv_content?,
    http_client=@ciallo_js.fetch_http_client(),
    runtime_target="node-js",
    node_id="admin-server-js",
  )
  let cfg = boot.config
  ignore(
    @ciallo_js.serve(
      boot.app,
      options=@ciallo_js.JsServeOptions::JsServeOptions(
        host=cfg.host,
        port=cfg.port,
        proxy=@ciallo_js.TrustProxyOptions::TrustProxyOptions(
          enabled=cfg.trust_proxy,
          trusted_cidrs=cfg.trusted_proxy_cidrs,
        ),
        install_signal_handlers=true,
      ),
      on_listen=bound_port => {
        println(
          "ciallo-admin-server [js/\{boot.dialect_name}/\{boot.store_mode}] listening on http://\{cfg.host}:\{bound_port} (docs: /docs)",
        )
      },
    ),
  )
}
