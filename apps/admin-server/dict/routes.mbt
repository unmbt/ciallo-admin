///|
pub fn DictContext::DictContext(
  db~ : @orm_query.Db,
  id_factory~ : @common.IdFactory,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  require_auth~ : Bool = true,
  repeat_guard? : async (@ciallo.Context) -> @http.Response?,
) -> DictContext {
  { db, id_factory, clock, require_auth, repeat_guard, }
}

///|
pub fn mount_dict_routes(
  api : @ciallo.App,
  dict_ctx : DictContext,
) -> Unit raise @ciallo.AppBuildError {
  let db = dict_ctx.db
  let id_factory = dict_ctx.id_factory
  let clock = dict_ctx.clock
  let require_auth = dict_ctx.require_auth
  let repeat_guard = dict_ctx.repeat_guard
  let guards : Array[async (@ciallo.Context) -> @http.Response?] = if require_auth {
    [@security.require_authenticated()]
  } else {
    []
  }
  ignore(
    api.guard_group(
      security=if require_auth { [@ciallo.bearer_security()] } else { [] },
      before_handle=guards,
      api => {
        mount_dict_type_routes(
          api, db, id_factory, clock, require_auth, repeat_guard,
        )
        mount_dict_item_read_routes(api, db, require_auth)
        mount_dict_item_write_routes(
          api, db, id_factory, clock, require_auth, repeat_guard,
        )
        mount_dict_item_delete_route(api, db, clock, require_auth)
        mount_dict_lookup_routes(api, db, require_auth)
      },
    ),
  )
}
