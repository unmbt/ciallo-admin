///|
/// Mounts Service Center management CRUD routes (`/service-center/*`) inside a single
/// `guard_group` (matching `sc_ctx.require_auth`) and mounts dynamic HTTP Proxy / Debug
/// dispatch routes (`/service-proxy/*`, `/service-center/debug/*`) directly on `api`
/// so per-endpoint `auth_mode` rules apply.
pub fn mount_service_center_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  let guards : Array[async (@ciallo.Context) -> @http.Response?] = if sc_ctx.require_auth {
    [@security.require_authenticated()]
  } else {
    []
  }
  ignore(
    api.guard_group(
      security=if sc_ctx.require_auth {
        [@ciallo.bearer_security()]
      } else {
        []
      },
      before_handle=guards,
      tags=["service-center"],
      g => {
        mount_service_crud_routes(g, sc_ctx)
        mount_endpoint_crud_routes(g, sc_ctx)
        mount_structure_crud_routes(g, sc_ctx)
      },
    ),
  )
  mount_proxy_dispatch_routes(api, sc_ctx)
}
