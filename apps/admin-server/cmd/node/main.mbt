///|
extern "js" fn read_process_env(name : String) -> String =
  #| (name) => (typeof process !== "undefined" && process.env && process.env[name]) ? String(process.env[name]) : ""

///|
async fn main {
  @async.pause()
  let raw_port = read_process_env("PORT")
  let port : Int32 = if raw_port.is_empty() {
    8080
  } else {
    @string.parse_int(raw_port) catch {
      _ => 8080
    }
  }
  let raw_db = read_process_env("DB_URL")
  let db_url = if raw_db.is_empty() { ":memory:" } else { raw_db }
  let handle = @common.open_database(db_url)
  errdefer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  @admin_server.init_admin_schema(handle.db)
  let raw_secret = read_process_env("JWT_SECRET")
  let auth_secret : Bytes? = if raw_secret.is_empty() {
    None
  } else {
    Some(@utf8.encode(raw_secret))
  }
  let app = @admin_server.build_admin_app(
    db=handle.db,
    runtime_target="node-js",
    auth_secret?,
  ).register_lifecycle(handle.lifecycle())
  ignore(
    @ciallo_js.serve(
      app,
      host="127.0.0.1",
      port~,
      install_signal_handlers=true,
      on_listen=bound_port => {
        println(
          "ciallo-admin-server [js/\{handle.dialect_name}] listening on http://127.0.0.1:\{bound_port} (docs: /docs)",
        )
      },
    ),
  )
}
