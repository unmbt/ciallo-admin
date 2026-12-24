///|
pub fn RegionContext::RegionContext(
  db~ : @orm_query.Db,
  id_factory~ : @common.IdFactory,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  require_auth~ : Bool = true,
) -> RegionContext {
  { db, id_factory, clock, require_auth, }
}

///|
pub fn mount_region_routes(
  api : @ciallo.App,
  region_ctx : RegionContext,
) -> Unit raise @ciallo.AppBuildError {
  let db = region_ctx.db
  let id_factory = region_ctx.id_factory
  let clock = region_ctx.clock
  let require_auth = region_ctx.require_auth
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

        // 1. GET /lookup/regions
        ignore(
          api.get_typed(
            "/lookup/regions",
            ctx => {
              let q : @common.LookupPageQuery = ctx.query_as()
              let pg = @common.normalize_page(q.page_num, q.page_size)
              let all = load_all_enriched_regions(db)
              let filtered = filter_region_items(
                all,
                q.keyword,
                None,
                q.parent_id,
                None,
                true,
              ).map(it => RegionLookupItem::{
                id: it.id,
                code: it.code,
                name: it.name,
                parent_id: it.parent_id,
                level: it.level,
              })
              slice_page(filtered, pg)
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="lookup_region_page",
              summary="Page effective administrative regions for cascader/lookup",
              tags=["lookup"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=[],
            ).with_query((None : @common.LookupPageQuery?)),
          ),
        )

        // 2. POST /lookup/regions/resolve
        ignore(
          api.post_typed(
            "/lookup/regions/resolve",
            (_ctx, req : @common.BatchIdsReq) => {
              if req.ids.is_empty() || req.ids.length() > 100 {
                raise @common.err_bad_request(
                  "ids must contain between 1 and 100 items",
                )
              }
              let wanted : Map[Int64, Bool] = Map([])
              for id in req.ids {
                if id <= 0L {
                  raise @common.err_bad_request(
                    "all ids must be positive integers",
                  )
                }
                wanted[id] = true
              }
              let all = load_all_enriched_regions(db)
              let out : Array[RegionLookupItem] = []
              for it in all {
                if wanted.contains(it.id) && it.effective {
                  out.push({
                    id: it.id,
                    code: it.code,
                    name: it.name,
                    parent_id: it.parent_id,
                    level: it.level,
                  })
                }
              }
              out
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="lookup_region_resolve",
              summary="Batch resolve effective regions by IDs",
              tags=["lookup"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=[],
            ),
          ),
        )

        mount_region_import_routes(api, db, id_factory, clock, require_auth)

        // === Tag: system-region ===

        // 12. GET /system/regions/children
        ignore(
          api.get_typed(
            "/system/regions/children",
            ctx => {
              let q : RegionChildrenQuery = ctx.query_as()
              let pid = q.parent_id.unwrap_or(0L)
              if pid < 0L {
                raise @common.err_bad_request("parentId must be non-negative")
              }
              if pid != 0L {
                ignore(load_region_row_by_id(db, pid))
              }
              let all = load_all_enriched_regions(db)
              filter_region_items(
                all,
                q.keyword,
                q.status,
                Some(pid),
                None,
                false,
              )
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_region_children",
              summary="List direct children of a region node (parentId=0 for provinces)",
              tags=["system-region"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:region:query", require_auth,
              ),
            ).with_query((None : RegionChildrenQuery?)),
          ),
        )

        // 13. GET /system/regions
        ignore(
          api.get_typed(
            "/system/regions",
            ctx => {
              let q : RegionPageQuery = ctx.query_as()
              let pg = @common.normalize_page(q.page_num, q.page_size)
              let desc_ids : Map[Int64, Bool]? = match q.ancestor_id {
                Some(anc) if anc > 0L => Some(load_closure_descendants(db, anc))
                _ => None
              }
              let all = load_all_enriched_regions(db)
              let filtered = filter_region_items(
                all,
                q.keyword,
                q.status,
                q.parent_id,
                desc_ids,
                false,
              )
              slice_page(filtered, pg)
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_region_page",
              summary="Page administrative regions with closure ancestor/parent/keyword filters",
              tags=["system-region"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:region:query", require_auth,
              ),
            ).with_query((None : RegionPageQuery?)),
          ),
        )

        // 14. GET /system/regions/:id/ancestors
        ignore(
          api.get_typed(
            "/system/regions/:id/ancestors",
            ctx => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              ignore(load_region_row_by_id(db, id))
              let closure_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
                db,
                "SELECT ancestor_id, depth FROM sys_region_closure WHERE descendant_id = :id ORDER BY depth DESC",
                params=[("id", @orm_schema.SqlValue::Int64(id))],
              )
              let all = load_all_enriched_regions(db)
              let by_id : Map[Int64, RegionItem] = Map([])
              for it in all {
                by_id[it.id] = it
              }
              let out : Array[RegionItem] = []
              for r in closure_rows {
                let aid : Int64 = r.decode_by_name("ancestor_id")
                match by_id.get(aid) {
                  Some(item) => out.push(item)
                  None => ()
                }
              }
              out
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_region_ancestors",
              summary="Get ordered ancestor chain (root to node) via sys_region_closure",
              tags=["system-region"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:region:query", require_auth,
              ),
            ),
          ),
        )

        // 15. GET /system/regions/:id
        ignore(
          api.get_typed(
            "/system/regions/:id",
            ctx => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              let row = load_region_row_by_id(db, id)
              let enriched = enrich_region_items(db, [row])
              enriched[0]
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_region_get",
              summary="Get administrative region detail by ID",
              tags=["system-region"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:region:query", require_auth,
              ),
            ),
          ),
        )

        mount_region_write_routes(api, db, id_factory, clock, require_auth)

        // 20. DELETE /system/regions/:id?version=...
        ignore(
          api.delete_no_content(
            "/system/regions/:id",
            ctx => {
              let id = @common.parse_id_param(ctx.require_param("id"))
              let version = parse_version_query(ctx)
              let actor_db = @common.db_with_actor(
                db,
                resolve_actor_id(ctx),
                now_ms=clock.now_ms(),
              )
              actor_db.transaction(tx => {
                ignore(lock_region_revision(tx))
                let existing = load_region_row_tx(tx, id)
                if existing.version != version {
                  raise @common.err_version_conflict()
                }
                let children : Array[@orm_schema.SqlRow] = tx.find_all(
                  @orm_ast.SelectAst::SelectAst(
                    from_table="sys_region",
                    soft_delete_col="deleted",
                    where_clause=@orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_region",
                        name="parent_id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    limit=1,
                  ),
                )
                if !children.is_empty() {
                  raise @common.err_reference_exists("region has child regions")
                }
                let res = tx.delete(
                  @orm_ast.DeleteAst::DeleteAst(
                    table="sys_region",
                    soft_delete_col="deleted",
                    where_clause=@orm_ast.Expr::And([
                      @orm_ast.Expr::Binary(
                        left=@orm_ast.Expr::Column(
                          table="sys_region",
                          name="id",
                        ),
                        op=@orm_ast.BinaryOp::Eq,
                        right=@orm_ast.Expr::Param(
                          @orm_schema.SqlValue::Int64(id),
                        ),
                      ),
                      @orm_ast.Expr::Binary(
                        left=@orm_ast.Expr::Column(
                          table="sys_region",
                          name="version",
                        ),
                        op=@orm_ast.BinaryOp::Eq,
                        right=@orm_ast.Expr::Param(
                          @orm_schema.SqlValue::Int64(version),
                        ),
                      ),
                    ]),
                  ),
                )
                if res.rows_affected == 0L {
                  raise @common.err_version_conflict()
                }
                closure_delete_node(tx, id)
                bump_region_revision(tx)
              })
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_region_delete",
              summary="Soft-delete a leaf region and remove its sys_region_closure edges",
              tags=["system-region"],
              security=if require_auth {
                [@ciallo.bearer_security()]
              } else {
                []
              },
              before_handle=@common.perm_guards(
                "system:region:delete", require_auth,
              ),
            ),
          ),
        )
      },
    ),
  )
}
