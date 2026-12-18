///|
/// Authentication HTTP routes (`/auth/*`, OpenAPI tag `auth` -> Eden `client.auth.*`).

///|
/// Mounts `/auth/login`, `/auth/logout`, `/auth/open-safe`, `/auth/current-user`, `/auth/nav-menus`.
pub fn mount_auth_routes(
  api : @ciallo.App,
  auth_ctx : AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  // POST /auth/login
  ignore(
    api.post_typed(
      "/auth/login",
      (ctx, req : @common.LoginReq) => {
        let started_ms = auth_ctx.clock.now_ms()
        let uname = req.user_name.trim().to_owned()
        let ip = ctx.client_ip()
        let ua = ctx.header("user-agent")
        let tid = ctx.trace_id()
        let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          auth_ctx.db,
          "SELECT id, user_name, password_hash, nick_name, status FROM sys_user WHERE user_name = :uname AND deleted = 0 LIMIT 1",
          params=[("uname", @orm_schema.SqlValue::Text(uname))],
        )
        if rows.is_empty() {
          record_login_log(
            auth_ctx,
            attempted_username=uname,
            login_method="PASSWORD",
            status="FAILURE",
            failure_reason="USER_NOT_FOUND",
            error_code="INVALID_CREDENTIALS",
            duration_ms=auth_ctx.clock.now_ms() - started_ms,
            client_ip?=ip,
            user_agent?=ua,
            trace_id=tid,
          )
          raise @common.err_unauthorized(
            "invalid username or password",
            code="INVALID_CREDENTIALS",
          )
        }
        let uid : Int64 = rows[0].decode_by_name("id")
        let stored_hash : String = rows[0].decode_by_name("password_hash")
        let nick : String = rows[0].decode_by_name("nick_name")
        let status : Int32 = rows[0].decode_by_name("status")
        if status != 1 {
          record_login_log(
            auth_ctx,
            operator_id=uid,
            operator_name=uname,
            operator_nickname=nick,
            attempted_username=uname,
            login_method="PASSWORD",
            status="FAILURE",
            failure_reason="ACCOUNT_DISABLED",
            error_code="ACCOUNT_DISABLED",
            duration_ms=auth_ctx.clock.now_ms() - started_ms,
            client_ip?=ip,
            user_agent?=ua,
            trace_id=tid,
          )
          raise @common.err_forbidden(
            "account is disabled",
            code="ACCOUNT_DISABLED",
          )
        }
        if !verify_password(req.password, stored_hash) {
          record_login_log(
            auth_ctx,
            operator_id=uid,
            operator_name=uname,
            operator_nickname=nick,
            attempted_username=uname,
            login_method="PASSWORD",
            status="FAILURE",
            failure_reason="BAD_PASSWORD",
            error_code="INVALID_CREDENTIALS",
            duration_ms=auth_ctx.clock.now_ms() - started_ms,
            client_ip?=ip,
            user_agent?=ua,
            trace_id=tid,
          )
          raise @common.err_unauthorized(
            "invalid username or password",
            code="INVALID_CREDENTIALS",
          )
        }
        // Update last_login metadata directly without overwriting updated_by/updated_at audit
        let now_ms = auth_ctx.clock.now_ms()
        let ip_val = match ip {
          Some(s) => @orm_schema.SqlValue::Text(s)
          None => @orm_schema.SqlValue::Null
        }
        ignore(
          @orm_query.raw_exec(
            auth_ctx.db,
            "UPDATE sys_user SET last_login_at = :ts, last_login_ip = :ip WHERE id = :uid AND deleted = 0",
            params=[
              ("ts", @orm_schema.SqlValue::Int64(now_ms)),
              ("ip", ip_val),
              ("uid", @orm_schema.SqlValue::Int64(uid)),
            ],
          ),
        )
        let snap = match load_user_authz(auth_ctx.db, uid) {
          Some(s) => s
          None => raise @common.err_unauthorized("user no longer exists")
        }
        let (raw_token, rec) = auth_ctx.sessions.issue(
          subject=uid.to_string(),
          roles=snap.roles,
          permissions=snap.permissions,
          revision=snap.revision,
          ttl_secs=auth_ctx.session_ttl_secs,
        ) catch {
          _ =>
            raise @ciallo.HttpError::internal("failed to issue session token")
        }
        record_login_log(
          auth_ctx,
          operator_id=uid,
          operator_name=uname,
          operator_nickname=nick,
          attempted_username=uname,
          login_method="PASSWORD",
          status="SUCCESS",
          duration_ms=auth_ctx.clock.now_ms() - started_ms,
          client_ip?=ip,
          user_agent?=ua,
          trace_id=tid,
        )
        @common.LoginResp::{
          token: raw_token,
          token_type: "Bearer",
          expires_at: rec.expires_at_ms,
          user_info: snap.profile,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="auth_login",
        summary="Authenticate user with username and password",
        tags=["auth"],
      ),
    ),
  )

  // Protected auth endpoints share a single authenticated guard_group
  ignore(
    api.guard_group(
      bearer_auth=true,
      before_handle=[@security.require_authenticated()],
      api => {
        // POST /auth/logout
        ignore(
          api.post(
            "/auth/logout",
            ctx => {
              let sess = current_session(ctx)
              auth_ctx.sessions.revoke_token_id(sess.token_id[:]) catch {
                _ => ()
              }
              let uid : Int64? = Some(@string.parse_int64(sess.subject)) catch {
                _ => None
              }
              record_login_log(
                auth_ctx,
                operator_id?=uid,
                login_method="LOGOUT",
                status="SUCCESS",
                client_ip?=ctx.client_ip(),
                user_agent?=ctx.header("user-agent"),
                trace_id=ctx.trace_id(),
              )
              @http.Response::empty(status=204)
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="auth_logout",
              status=204,
              summary="Revoke current session token",
              tags=["auth"],
              response_kind=@openapi.ResponseKind::Empty,
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // POST /auth/open-safe
        ignore(
          api.post(
            "/auth/open-safe",
            ctx => {
              let req : @common.OpenSafeReq = ctx.json_as()
              let sess = current_session(ctx)
              let uid = current_user_id(ctx)
              let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
                auth_ctx.db,
                "SELECT user_name, nick_name, password_hash, status FROM sys_user WHERE id = :uid AND deleted = 0 LIMIT 1",
                params=[("uid", @orm_schema.SqlValue::Int64(uid))],
              )
              if rows.is_empty() {
                raise @common.err_unauthorized("account not found")
              }
              let status : Int32 = rows[0].decode_by_name("status")
              if status != 1 {
                raise @common.err_forbidden(
                  "account is disabled",
                  code="ACCOUNT_DISABLED",
                )
              }
              let uname : String = rows[0].decode_by_name("user_name")
              let nick : String = rows[0].decode_by_name("nick_name")
              let stored_hash : String = rows[0].decode_by_name("password_hash")
              if !verify_password(req.password, stored_hash) {
                record_login_log(
                  auth_ctx,
                  operator_id=uid,
                  operator_name=uname,
                  operator_nickname=nick,
                  attempted_username=uname,
                  login_method="SAFE_AUTH",
                  status="FAILURE",
                  failure_reason="BAD_PASSWORD",
                  error_code="INVALID_PASSWORD",
                  client_ip?=ctx.client_ip(),
                  trace_id=ctx.trace_id(),
                )
                raise @common.err_bad_request(
                  "secondary password verification failed",
                  code="INVALID_PASSWORD",
                )
              }
              let scope = match req.scope {
                Some(s) if !s.trim().is_empty() => s.trim().to_owned()
                _ => default_safe_scope
              }
              auth_ctx.sessions.grant_safe_token(
                sess.token_id[:],
                scope~,
                ttl_secs=auth_ctx.safe_ttl_secs,
              ) catch {
                _ =>
                  raise @ciallo.HttpError::internal(
                    "failed to grant safe token",
                  )
              }
              record_login_log(
                auth_ctx,
                operator_id=uid,
                operator_name=uname,
                operator_nickname=nick,
                attempted_username=uname,
                login_method="SAFE_AUTH",
                status="SUCCESS",
                client_ip?=ctx.client_ip(),
                trace_id=ctx.trace_id(),
              )
              @http.Response::empty(status=204)
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="auth_open_safe",
              status=204,
              summary="Verify password to unlock one-time secondary safe auth",
              tags=["auth"],
              body_schema=@schema.Schema::schema_ref(
                (None : @common.OpenSafeReq?),
              ),
              response_kind=@openapi.ResponseKind::Empty,
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // GET /auth/current-user
        ignore(
          api.get_typed(
            "/auth/current-user",
            ctx => {
              let uid = current_user_id(ctx)
              let snap = match load_user_authz(auth_ctx.db, uid) {
                Some(s) if s.profile.status == 1 => s
                _ => raise @common.err_unauthorized("session user is inactive")
              }
              @common.CurrentUserResp::{
                user_info: snap.profile,
                roles: snap.roles,
                permissions: snap.permissions,
                is_super_admin: snap.is_super_admin,
                revision: snap.revision,
                nav_menus: snap.nav_menus,
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="auth_current_user",
              summary="Get current user profile, roles, permissions, and nav menus",
              tags=["auth"],
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // GET /auth/nav-menus
        ignore(
          api.get_typed(
            "/auth/nav-menus",
            ctx => {
              let uid = current_user_id(ctx)
              let snap = match load_user_authz(auth_ctx.db, uid) {
                Some(s) if s.profile.status == 1 => s
                _ => raise @common.err_unauthorized("session user is inactive")
              }
              snap.nav_menus
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="auth_nav_menus",
              summary="Get dynamic authorized sidebar navigation menu tree",
              tags=["auth"],
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )
      },
    ),
  )
}
