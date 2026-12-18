///|
async fn read_optional_dotenv() -> String? {
  if (@fs.exists(".env") catch { _ => false }) {
    let raw = @fs.read_text(".env") catch { _ => return None }
    Some(raw)
  } else {
    None
  }
}

///|
async fn main {
  @async.pause()
  let vars = @env.get_env_vars()
  let dotenv_content = read_optional_dotenv()
  let cfg = @admin_server.load_admin_config(vars, dotenv_content?)
  @admin_server.validate_admin_config(cfg)
  let handle = @common.open_database(cfg.db_url)
  errdefer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  ignore(
    @admin_server.init_admin_database(
      handle,
      admin_init_password=cfg.admin_init_password.expose(),
    ),
  )
  let stores = @common.open_runtime_stores(
    redis_url?=cfg.redis_url,
    db_driver=handle.driver,
    node_id="admin-server-native",
  )
  errdefer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  let app = @admin_server.build_admin_app(
    db=handle.db,
    stores~,
    db_handle=handle,
    http_client=@ciallo_native.native_http_client(),
    config=cfg,
    runtime_target="native",
    manage_resource_lifecycles=true,
  )
  @ciallo_native.serve(
    app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(
      host=cfg.host,
      port=cfg.port,
      trust_proxy=cfg.trust_proxy,
      trusted_proxy_cidrs=cfg.trusted_proxy_cidrs,
    ),
    on_listen=bound_port => {
      println(
        "ciallo-admin-server [native/\{handle.dialect_name}/\{stores.mode_name}] listening on http://\{cfg.host}:\{bound_port} (docs: /docs)",
      )
    },
  )
}
