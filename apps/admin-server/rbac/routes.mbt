///|
/// Mounts all RBAC vertical-slice routes (`/system/users`, `/system/roles`,
/// `/system/menus`, `/system/authorization`) inside a single authenticated `guard_group`.
/// Intentionally shares `@auth.AuthContext` with `auth` so session revocation and RBAC
/// revision helpers remain co-owned without duplicating state.
pub fn mount_rbac_routes(
  api : @ciallo.App,
  auth_ctx : @auth.AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  ignore(
    api.guard_group(
      security=[@ciallo.bearer_security()],
      before_handle=[@security.require_authenticated()],
      g => {
        ignore(
          g.guard_group(tags=["system-user"], u => {
            mount_user_routes(u, auth_ctx)
          }),
        )
        ignore(
          g.guard_group(tags=["system-role"], r => {
            mount_role_routes(r, auth_ctx)
          }),
        )
        ignore(
          g.guard_group(tags=["system-menu"], m => {
            mount_menu_routes(m, auth_ctx)
          }),
        )
        ignore(
          g.guard_group(tags=["system-authz"], a => {
            mount_authz_routes(a, auth_ctx)
          }),
        )
      },
    ),
  )
}
