///|
/// Authentication & RBAC authorization snapshot service for `ciallo-admin-server`.
/// Backed by `@security.TokenSessionManager` (dual-mode Redis 3.0 / MemoryKv)
/// and live `sys_rbac_revision` tracking.

///|
pub let default_safe_scope : String = "admin-sensitive"

///|
/// Shared dependency bundle passed into `mount_auth_routes` and `mount_rbac_routes`.
pub struct AuthContext {
  db : @orm_query.Db
  sessions : @security.TokenSessionManager
  ids : @common.IdFactory
  kv : &@runtime.KvStore
  clock : &@runtime.Clock
  safe_ttl_secs : Int32
  session_ttl_secs : Int32
  login_ip_limit : Int32
  login_user_limit : Int32
  safe_auth_limit : Int32
  rate_limit_window_ms : Int64
  application_name : String
  repeat_guard : (async (@ciallo.Context) -> @ciallo.Response?)?
}

///|
pub fn AuthContext::AuthContext(
  db~ : @orm_query.Db,
  sessions~ : @security.TokenSessionManager,
  ids~ : @common.IdFactory,
  kv? : &@runtime.KvStore,
  clock~ : &@runtime.Clock = @runtime.SystemClock::SystemClock(),
  safe_ttl_secs~ : Int32 = 300,
  session_ttl_secs~ : Int32 = 7200,
  login_ip_limit~ : Int32 = 30,
  login_user_limit~ : Int32 = 10,
  safe_auth_limit~ : Int32 = 10,
  rate_limit_window_ms~ : Int64 = 60_000L,
  application_name~ : String = "ciallo-admin-server",
  repeat_guard? : async (@ciallo.Context) -> @ciallo.Response?,
) -> AuthContext {
  let effective_kv : &@runtime.KvStore = match kv {
    Some(k) => k
    None => @runtime.MemoryKv::MemoryKv(clock~) as &@runtime.KvStore
  }
  {
    db,
    sessions,
    ids,
    kv: effective_kv,
    clock,
    safe_ttl_secs,
    session_ttl_secs,
    login_ip_limit,
    login_user_limit,
    safe_auth_limit,
    rate_limit_window_ms,
    application_name,
    repeat_guard,
  }
}

///|
pub(all) struct UserAuthzSnapshot {
  profile : UserProfileResp
  roles : Array[String]
  permissions : Array[String]
  is_super_admin : Bool
  revision : Int64
  nav_menus : Array[NavMenuItem]
}

///|
priv struct MenuRow {
  id : Int64
  parent_id : Int64
  menu_type : String
  menu_name : String
  route_path : String?
  permission_code : String?
  icon : String?
  sort_order : Int32
  visible : Int32
  keep_alive : Int32
  is_external : Int32
  external_url : String?
}

///|
priv suberror InactiveAccountError {
  InactiveAccount
}

///|
pub fn hash_password(password : String) -> String raise @ciallo.HttpError {
  let hasher = @security.Argon2idHasher::Argon2idHasher()
  hasher.hash_password_auto(password) catch {
    _ => raise @ciallo.HttpError::internal("failed to hash password")
  }
}

///|
/// Precomputed valid Argon2id PHC hash used for constant-cost verification when a username does not exist.
let dummy_password_hash : String = "$argon2id$v=19$m=19456,t=2,p=1$Y2lhbGxvLWR1bW15LXNhbHQ$9H5t7nK4mR2xV8qL1wZ6pJ3cF0yB5sA9uE4gN2kM8hI"

///|
pub fn verify_password(password : String, stored_hash : String) -> Bool {
  let hasher = @security.Argon2idHasher::Argon2idHasher()
  hasher.verify_password(password, stored_hash) catch {
    _ => false
  }
}

///|
async fn enforce_auth_rate_limit(
  auth_ctx : AuthContext,
  key_prefix~ : String,
  key~ : String,
  limit~ : Int32,
) -> Unit raise @ciallo.HttpError {
  if limit <= 0 {
    return
  }
  let limiter = @resilience.RateLimiter::RateLimiter(
    kv=auth_ctx.kv,
    clock=auth_ctx.clock,
    config=@resilience.RateLimitConfig::RateLimitConfig(
      algorithm=@resilience.RateLimitAlgorithm::SlidingWindow,
      limit~,
      window_ms=auth_ctx.rate_limit_window_ms,
      key_prefix~,
    ),
  )
  let decision = limiter.check(key) catch { _ => return }
  if !decision.allowed {
    raise @ciallo.HttpError::custom(
      status=429,
      code="TOO_MANY_REQUESTS",
      message="too many authentication attempts, please retry later",
    )
  }
}

///|
pub fn current_actor_id(ctx : @ciallo.Context) -> String {
  @common.current_actor_id(ctx)
}

///|
pub fn current_user_id(ctx : @ciallo.Context) -> Int64 raise @ciallo.HttpError {
  match ctx.get(@security.token_session_key) {
    Some(s) =>
      @string.parse_int64(s.subject) catch {
        _ => raise @common.err_unauthorized("invalid session subject")
      }
    None => raise @common.err_unauthorized("authentication required")
  }
}

///|
pub fn current_session(
  ctx : @ciallo.Context,
) -> @security.TokenSessionRecord raise @ciallo.HttpError {
  match ctx.get(@security.token_session_key) {
    Some(s) => s
    None => raise @common.err_unauthorized("authentication required")
  }
}

///|
pub fn has_session_permission(
  session : @security.TokenSessionRecord,
  perm : String,
) -> Bool {
  @common.has_session_permission(session, perm)
}

///|
/// Reads current global RBAC authorization revision (`sys_rbac_revision.id = 1`).
pub async fn[E : @driver.SqlExecutor] load_rbac_revision(
  db : E,
) -> Int64 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db, "SELECT revision FROM sys_rbac_revision WHERE id = 1",
  )
  if rows.is_empty() {
    0L
  } else {
    rows[0].decode_by_name("revision")
  }
}

///|
/// Atomically increments `sys_rbac_revision` (`id = 1`) and returns the new revision.
pub async fn[E : @driver.SqlExecutor] bump_rbac_revision(
  db : E,
) -> Int64 raise @codec.DataError {
  let upd_sql = match db.dialect() {
    @dialect.DialectKind::MySql =>
      "UPDATE `sys_rbac_revision` SET `revision` = `revision` + 1 WHERE `id` = 1"
    _ => "UPDATE sys_rbac_revision SET revision = revision + 1 WHERE id = 1"
  }
  let res = @orm_query.raw_exec(db, upd_sql)
  if res.rows_affected == 0L {
    ignore(
      @common.insert_ignore_exec(
        db,
        table="sys_rbac_revision",
        columns=["id", "revision"],
        rows=[
          [@orm_schema.SqlValue::Int64(1L), @orm_schema.SqlValue::Int64(1L)],
        ],
      ),
    )
  }
  load_rbac_revision(db)
}

///|
fn decode_user_profile(
  row : @orm_schema.SqlRow,
) -> UserProfileResp raise @codec.DataError {
  let is_admin_int : Int32 = row.decode_by_name("is_admin")
  {
    id: row.decode_by_name("id"),
    user_name: row.decode_by_name("user_name"),
    nick_name: row.decode_by_name("nick_name"),
    avatar: row.decode_by_name("avatar"),
    phone: row.decode_by_name("phone"),
    email: row.decode_by_name("email"),
    gender: row.decode_by_name("gender"),
    status: row.decode_by_name("status"),
    is_admin: is_admin_int == 1,
    dept_id: row.decode_by_name("dept_id"),
    last_login_at: row.decode_by_name("last_login_at"),
    last_login_ip: row.decode_by_name("last_login_ip"),
    remark: row.decode_by_name("remark"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
fn decode_menu_row(row : @orm_schema.SqlRow) -> MenuRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    parent_id: row.decode_by_name("parent_id"),
    menu_type: row.decode_by_name("menu_type"),
    menu_name: row.decode_by_name("menu_name"),
    route_path: row.decode_by_name("route_path"),
    permission_code: row.decode_by_name("permission_code"),
    icon: row.decode_by_name("icon"),
    sort_order: row.decode_by_name("sort_order"),
    visible: row.decode_by_name("visible"),
    keep_alive: row.decode_by_name("keep_alive"),
    is_external: row.decode_by_name("is_external"),
    external_url: row.decode_by_name("external_url"),
  }
}

///|
fn build_nav_menu_tree(
  menus : Array[MenuRow],
  parent_id : Int64,
) -> Array[NavMenuItem] {
  let out : Array[NavMenuItem] = []
  for m in menus {
    if m.parent_id != parent_id {
      continue
    }
    if m.menu_type == "BUTTON" {
      continue
    }
    let children = build_nav_menu_tree(menus, m.id)
    // Skip empty DIR nodes that have no reachable child menus
    if m.menu_type == "DIR" && children.is_empty() {
      continue
    }
    let key = match m.route_path {
      Some(rp) if !rp.trim().is_empty() => rp.trim().to_owned()
      _ => "menu-\{m.id}"
    }
    out.push({
      id: m.id,
      parent_id: m.parent_id,
      key,
      label: m.menu_name,
      icon: m.icon,
      route_path: m.route_path,
      sort_order: m.sort_order,
      menu_type: m.menu_type,
      visible: m.visible,
      keep_alive: m.keep_alive,
      is_external: m.is_external,
      external_url: m.external_url,
      children,
    })
  }
  out
}

///|
/// Loads a user's live profile, active roles, deduplicated permission codes,
/// global RBAC revision, and authorized navigation menu tree.
/// Returns `None` if user does not exist or is soft-deleted.
pub async fn load_user_authz(
  db : @orm_query.Db,
  user_id : Int64,
) -> UserAuthzSnapshot? raise @codec.DataError {
  let user_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, user_name, nick_name, avatar, phone, email, gender, status, is_admin, dept_id, last_login_at, last_login_ip, remark, created_at, updated_at FROM sys_user WHERE id = :uid AND deleted = 0 LIMIT 1",
    params=[("uid", @orm_schema.SqlValue::Int64(user_id))],
  )
  if user_rows.is_empty() {
    return None
  }
  let profile = decode_user_profile(user_rows[0])
  let revision = load_rbac_revision(db)

  let role_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT r.role_code FROM sys_role r INNER JOIN sys_user_role ur ON ur.role_id = r.id WHERE ur.user_id = :uid AND r.deleted = 0 AND r.status = 1 ORDER BY r.sort_order ASC, r.id ASC",
    params=[("uid", @orm_schema.SqlValue::Int64(user_id))],
  )
  let roles : Array[String] = []
  for r in role_rows {
    let code : String = r.decode_by_name("role_code")
    roles.push(code)
  }

  let menu_rows_raw : Array[@orm_schema.SqlRow] = if profile.is_admin {
    db.find_all(
      @orm_ast.SelectAst::SelectAst(
        from_table="sys_menu",
        soft_delete_col="deleted",
        where_clause=@orm_ast.col("status").eq(1),
        order_by=[@orm_ast.col("sort_order").asc(), @orm_ast.col("id").asc()],
      ),
    )
  } else {
    // RAW SQL WHITELIST: 3-table INNER JOIN + DISTINCT permission menu query
    @orm_query.raw_query(
      db,
      "SELECT DISTINCT m.id, m.parent_id, m.menu_type, m.menu_name, m.route_path, m.permission_code, m.icon, m.sort_order, m.status, m.visible, m.keep_alive, m.is_external, m.external_url FROM sys_menu m INNER JOIN sys_role_menu rm ON rm.menu_id = m.id INNER JOIN sys_role r ON r.id = rm.role_id INNER JOIN sys_user_role ur ON ur.role_id = r.id WHERE ur.user_id = :uid AND m.deleted = 0 AND m.status = 1 AND r.deleted = 0 AND r.status = 1 ORDER BY m.sort_order ASC, m.id ASC",
      params=[("uid", @orm_schema.SqlValue::Int64(user_id))],
    )
  }
  let menus : Array[MenuRow] = []
  for row in menu_rows_raw {
    menus.push(decode_menu_row(row))
  }

  let permissions : Array[String] = []
  let seen_perm : Map[String, Bool] = Map([])
  if profile.is_admin {
    permissions.push("*")
    seen_perm["*"] = true
  }
  for m in menus {
    match m.permission_code {
      Some(p) if !p.trim().is_empty() => {
        let code = p.trim().to_owned()
        if !seen_perm.contains(code) {
          seen_perm[code] = true
          permissions.push(code)
        }
      }
      _ => ()
    }
  }
  let nav_menus = build_nav_menu_tree(menus, 0L)
  Some({
    profile,
    roles,
    permissions,
    is_super_admin: profile.is_admin,
    revision,
    nav_menus,
  })
}

///|
/// Builds the `@security.TokenSessionBundle` wired with:
/// - `Authorization: Bearer <token>` + `satoken` fallback header
/// - Live DB permission loader (immediately reflects role/menu grants and rejects disabled/deleted accounts)
pub fn build_token_session_bundle(
  db~ : @orm_query.Db,
  sessions~ : @security.TokenSessionManager,
) -> @security.TokenSessionBundle {
  @security.TokenSessionBundle::TokenSessionBundle(
    manager=sessions,
    fallback_headers=["satoken"],
    allow_authorization_header=true,
    permission_loader=async fn(subject, _rev) {
      let uid = @string.parse_int64(subject) catch {
        _ => raise InactiveAccountError::InactiveAccount
      }
      match load_user_authz(db, uid) {
        Some(snap) if snap.profile.status == 1 => Some(snap.permissions)
        _ => raise InactiveAccountError::InactiveAccount
      }
    },
  )
}

///|
/// Best-effort login/logout/open-safe audit log insert into `sys_login_log`.
pub async fn record_login_log(
  auth_ctx : AuthContext,
  operator_id? : Int64,
  operator_name? : String,
  operator_nickname? : String,
  attempted_username? : String,
  login_method~ : String,
  status~ : String,
  failure_reason? : String,
  error_code? : String,
  duration_ms~ : Int64 = 0L,
  client_ip? : String,
  user_agent? : String,
  trace_id? : String,
) -> Unit {
  let id = auth_ctx.ids.next_id() catch {
    err => {
      println("[WARN] auth: failed to generate login log id: \{Repr(err)}")
      return
    }
  }
  let now_ms = auth_ctx.clock.now_ms()
  let op_id_val = match operator_id {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  let opt_text = fn(v : String?) -> @orm_schema.SqlValue {
    match v {
      Some(s) => @orm_schema.SqlValue::Text(s)
      None => @orm_schema.SqlValue::Null
    }
  }
  let append_db = @common.db_append_only(auth_ctx.db)
  let app_name = @common.truncate_codepoints(auth_ctx.application_name, 64)
  ignore(
    @orm_query.raw_exec(
      append_db,
      "INSERT INTO sys_login_log (id, login_at, application_name, operator_id, operator_name, operator_nickname, attempted_username, login_method, status, failure_reason, error_code, duration_ms, client_ip, user_agent, trace_id) VALUES (:id, :login_at, :app, :op_id, :op_name, :op_nick, :attempt, :meth, :status, :fail_reason, :err_code, :dur, :ip, :ua, :tid)",
      params=[
        ("id", @orm_schema.SqlValue::Int64(id)),
        ("login_at", @orm_schema.SqlValue::Int64(now_ms)),
        ("app", @orm_schema.SqlValue::Text(app_name)),
        ("op_id", op_id_val),
        ("op_name", opt_text(operator_name)),
        ("op_nick", opt_text(operator_nickname)),
        ("attempt", opt_text(attempted_username)),
        ("meth", @orm_schema.SqlValue::Text(login_method)),
        ("status", @orm_schema.SqlValue::Text(status)),
        ("fail_reason", opt_text(failure_reason)),
        ("err_code", opt_text(error_code)),
        ("dur", @orm_schema.SqlValue::Int64(duration_ms)),
        ("ip", opt_text(client_ip)),
        ("ua", opt_text(user_agent)),
        ("tid", opt_text(trace_id)),
      ],
    ),
  ) catch {
    err =>
      println(
        "[WARN] auth: failed to persist sys_login_log (method=\{login_method}, status=\{status}): \{Repr(err)}",
      )
  }
}
