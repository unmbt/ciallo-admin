///|
async fn main {
  @async.pause()
  let vars = @env.get_env_vars()
  let port : Int32 = match vars.get("PORT") {
    Some(p) => @string.parse_int(p) catch { _ => 8080 }
    None => 8080
  }
  let db_url = vars.get("DB_URL").unwrap_or(":memory:")
  let handle = @common.open_database(db_url)
  defer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  @admin_server.init_admin_schema(handle.db)
  let auth_secret : Bytes? = match vars.get("JWT_SECRET") {
    Some(s) if !s.is_empty() => Some(@utf8.encode(s))
    _ => None
  }
  let app = @admin_server.build_admin_app(
    db=handle.db,
    runtime_target="native",
    auth_secret?,
  )
  @ciallo_native.serve(
    app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(port~),
    on_listen=bound_port => {
      println(
        "ciallo-admin-server [native/\{handle.dialect_name}] listening on http://127.0.0.1:\{bound_port} (docs: /docs)",
      )
    },
  )
}
