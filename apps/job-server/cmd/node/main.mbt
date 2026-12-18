///|
extern "js" fn js_read_env_pairs() -> FixedArray[String] =
  #| () => {
  #|   const out = [];
  #|   if (typeof process !== "undefined" && process.env) {
  #|     for (const [k, v] of Object.entries(process.env)) {
  #|       if (typeof v === "string") {
  #|         out.push(k, v);
  #|       }
  #|     }
  #|   }
  #|   return out;
  #| }

///|
extern "js" fn js_read_dotenv_file() -> @js_async.Promise[String] =
  #| async () => {
  #|   try {
  #|     const fsMod = await import("node:fs/promises");
  #|     const fs = fsMod.default || fsMod;
  #|     return await fs.readFile(".env", "utf8");
  #|   } catch (_) {
  #|     return "";
  #|   }
  #| }

///|
fn collect_js_env() -> Map[String, String] {
  let flat = js_read_env_pairs()
  let out : Map[String, String] = Map([])
  let mut i = 0
  while i + 1 < flat.length() {
    out[flat[i]] = flat[i + 1]
    i = i + 2
  }
  out
}

///|
async fn main {
  @async.pause()
  let vars = collect_js_env()
  let raw_dotenv = js_read_dotenv_file().wait() catch { _ => "" }
  let dotenv_content : String? = if raw_dotenv.trim().is_empty() {
    None
  } else {
    Some(raw_dotenv)
  }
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
    http_client=@ciallo_js.fetch_http_client(),
  )
  let app = @job_server.build_job_app_with_runtime(
    runtime,
    runtime_target="node-js",
    manage_resource_lifecycles=true,
  )
  ignore(
    @ciallo_js.serve(
      app,
      host=cfg.host,
      port=cfg.port,
      install_signal_handlers=true,
      on_listen=bound_port => {
        println(
          "ciallo-job-server [js/\{db.dialect_name}/\{stores.mode_name}] node=\{cfg.node_id} listening on http://\{cfg.host}:\{bound_port}",
        )
      },
    ),
  )
}
