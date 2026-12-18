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
  let cfg = @job_server.load_job_config(vars, dotenv_content?)
  @job_server.validate_job_config(cfg)
  let db = @common.open_database(cfg.db_url)
  errdefer (@async.protect_from_cancel(() => db.close()) catch { _ => () })
  let stores = @common.open_runtime_stores(
    redis_url?=cfg.redis_url,
    db_driver=db.driver,
    node_id=cfg.node_id,
  )
  errdefer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  let runtime = @job_server.build_job_runtime(
    db~,
    stores~,
    config=cfg,
    http_client=@ciallo_native.native_http_client(),
  )
  let app = @job_server.build_job_app_with_runtime(
    runtime,
    runtime_target="native",
    manage_resource_lifecycles=true,
  )
  @ciallo_native.serve(
    app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(
      host=cfg.host,
      port=cfg.port,
    ),
    on_listen=bound_port => {
      println(
        "ciallo-job-server [native/\{db.dialect_name}/\{stores.mode_name}] node=\{cfg.node_id} listening on http://\{cfg.host}:\{bound_port}",
      )
    },
  )
}
