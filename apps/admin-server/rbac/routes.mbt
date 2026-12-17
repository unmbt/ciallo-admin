///|
/// Mounts all RBAC vertical-slice routes (`/system/users`, `/system/roles`,
/// `/system/menus`, `/system/authorization`) onto `api`.
pub fn mount_rbac_routes(
  api : @ciallo.App,
  auth_ctx : @auth.AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  mount_user_routes(api, auth_ctx)
  mount_role_routes(api, auth_ctx)
  mount_menu_routes(api, auth_ctx)
  mount_authz_routes(api, auth_ctx)
}
