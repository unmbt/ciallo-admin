///|
/// Mounts all Service Center management CRUD routes (`/service-center/*`) and
/// dynamic HTTP Proxy / Debug dispatch routes (`/service-proxy/*`, `/service-center/debug/*`).
pub fn mount_service_center_routes(
  api : @ciallo.App,
  sc_ctx : ServiceCenterContext,
) -> Unit raise @ciallo.AppBuildError {
  mount_service_crud_routes(api, sc_ctx)
  mount_endpoint_crud_routes(api, sc_ctx)
  mount_structure_crud_routes(api, sc_ctx)
  mount_proxy_dispatch_routes(api, sc_ctx)
}
