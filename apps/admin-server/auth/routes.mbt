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
      (ctx, req : LoginReq) => {
        let started_ms = auth_ctx.clock.now_ms()
        let uname = req.user_name.trim().to_owned()
        let ip = ctx.client_ip()
        let ip_key = ip.unwrap_or("unknown")
        let ua = ctx.header("user-agent")
        let tid = ctx.trace_id()
        enforce_auth_rate_limit(
          auth_ctx,
          key_prefix="ciallo-admin:rl:login:ip:",
          key=ip_key,
          limit=auth_ctx.login_ip_limit,
        )
        enforce_auth_rate_limit(
          auth_ctx,
          key_prefix="ciallo-admin:rl:login:user:",
          key=uname.to_lower(),
          limit=auth_ctx.login_user_limit,
        )
        let rows : Array[@orm_schema.SqlRow] = auth_ctx.db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_user",
            soft_delete_col="deleted",
            where_clause=@orm_ast.col("user_name").eq(uname),
            limit=1,
          ),
        )
        if rows.is_empty() {
          ignore(verify_password(req.password, dummy_password_hash))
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
        // Verify password BEFORE checking account status to prevent disabled-account enumeration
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
        // Update last_login metadata via `without_audit()` so AuditHook does not overwrite `updated_at`/`updated_by`
        let now_ms = auth_ctx.clock.now_ms()
        let ip_val = match ip {
          Some(s) => @orm_schema.SqlValue::Text(s)
          None => @orm_schema.SqlValue::Null
        }
        ignore(
          auth_ctx.db
          .without_audit()
          .update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_user",
              assignments=[
                ("last_login_at", @orm_ast.val(now_ms)),
                ("last_login_ip", @orm_ast.Expr::Param(ip_val)),
              ],
              where_clause=@orm_ast.col("id")
                .eq(uid)
                .and_(@orm_ast.col("deleted").eq(0L)),
            ),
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
        LoginResp::{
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
      security=[@ciallo.bearer_security()],
      before_handle=[@security.require_authenticated()],
      tags=["auth"],
      api => {
        // POST /auth/logout
        ignore(
          api.post_no_content(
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
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="auth_logout",
              summary="Revoke current session token",
            ),
          ),
        )

        // POST /auth/open-safe
        ignore(
          api.post_no_content_typed(
            "/auth/open-safe",
            (ctx, req : OpenSafeReq) => {
              let sess = current_session(ctx)
              let uid = current_user_id(ctx)
              enforce_auth_rate_limit(
                auth_ctx,
                key_prefix="ciallo-admin:rl:safe:user:",
                key=uid.to_string(),
                limit=auth_ctx.safe_auth_limit,
              )
              enforce_auth_rate_limit(
                auth_ctx,
                key_prefix="ciallo-admin:rl:safe:ip:",
                key=ctx.client_ip().unwrap_or("unknown"),
                limit=auth_ctx.login_ip_limit,
              )
              let rows : Array[@orm_schema.SqlRow] = auth_ctx.db.find_all(
                @orm_ast.SelectAst::SelectAst(
                  from_table="sys_user",
                  soft_delete_col="deleted",
                  where_clause=@orm_ast.col("id").eq(uid),
                  limit=1,
                ),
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
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="auth_open_safe",
              summary="Verify password to unlock one-time secondary safe auth",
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
              CurrentUserResp::{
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
            ),
          ),
        )
      },
    ),
  )
}
