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
      bearer_auth=true,
      before_handle=[@security.require_authenticated()],
      g => {
        mount_user_routes(g, auth_ctx)
        mount_role_routes(g, auth_ctx)
        mount_menu_routes(g, auth_ctx)
        mount_authz_routes(g, auth_ctx)
      },
    ),
  )
}
