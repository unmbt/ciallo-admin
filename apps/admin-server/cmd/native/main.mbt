///|
async fn main {
  @async.pause()
  let vars = @ciallo_native.read_process_env()
  let dotenv_content = @ciallo_native.read_optional_text_file(".env")
  let boot = @admin_server.bootstrap_admin_server(
    vars,
    dotenv_content?,
    http_client=@ciallo_native.native_http_client(),
    runtime_target="native",
    node_id="admin-server-native",
  )
  let cfg = boot.config
  @ciallo_native.serve(
    boot.app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(
      host=cfg.host,
      port=cfg.port,
      proxy=@ciallo_native.TrustProxyOptions::TrustProxyOptions(
        enabled=cfg.trust_proxy,
        trusted_cidrs=cfg.trusted_proxy_cidrs,
      ),
    ),
    on_listen=bound_port => {
      println(
        "ciallo-admin-server [native/\{boot.dialect_name}/\{boot.store_mode}] listening on http://\{cfg.host}:\{bound_port} (docs: /docs)",
      )
    },
  )
}
