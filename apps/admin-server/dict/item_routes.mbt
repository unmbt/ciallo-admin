///|
fn mount_dict_item_read_routes(
  api : @ciallo.App,
  db : @orm_query.Db,
  require_auth : Bool,
) -> Unit raise @ciallo.AppBuildError {
  // === Tag: system-dict-item ===

  // 8. GET /system/dict-types/:id/items/list
  ignore(
    api.get_typed(
      "/system/dict-types/:id/items/list",
      ctx => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let (_dtype, tree) = load_dict_item_tree(db, type_id)
        tree.rows.map(r => tree.to_resp(r))
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_list",
        summary="List all dictionary items under a dictionary type",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:query", require_auth,
        ),
      ),
    ),
  )

  // 9. GET /system/dict-types/:id/items
  ignore(
    api.get_typed(
      "/system/dict-types/:id/items",
      ctx => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let q : DictItemPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let (_dtype, tree) = load_dict_item_tree(db, type_id)
        let matched = filter_dict_items(
          tree,
          q.keyword,
          q.status,
          q.parent_id,
          q.ancestor_id,
          false,
        ).map(r => tree.to_resp(r))
        slice_page(matched, pg)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_page",
        summary="Page dictionary items under a dictionary type",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:query", require_auth,
        ),
      ).with_query((None : DictItemPageQuery?)),
    ),
  )

  // 10. GET /system/dict-types/:id/items/:item_id/ancestors
  ignore(
    api.get_typed(
      "/system/dict-types/:id/items/:item_id/ancestors",
      ctx => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let id = @common.parse_id_param(
          ctx.require_param("item_id"),
          field="item_id",
        )
        let (_dtype, tree) = load_dict_item_tree(db, type_id)
        tree.ancestors(id).map(r => tree.to_resp(r))
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_ancestors",
        summary="Get ordered ancestor chain for a dictionary item",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:query", require_auth,
        ),
      ),
    ),
  )

  // 11. GET /system/dict-types/:id/items/:item_id
  ignore(
    api.get_typed(
      "/system/dict-types/:id/items/:item_id",
      ctx => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let id = @common.parse_id_param(
          ctx.require_param("item_id"),
          field="item_id",
        )
        let (_dtype, tree) = load_dict_item_tree(db, type_id)
        match tree.by_id.get(id) {
          Some(row) => tree.to_resp(row)
          None => raise @common.err_not_found("dictionary item not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_get",
        summary="Get dictionary item detail by ID",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:query", require_auth,
        ),
      ),
    ),
  )
}

///|
fn mount_dict_item_delete_route(
  api : @ciallo.App,
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  require_auth : Bool,
) -> Unit raise @ciallo.AppBuildError {
  // 16. DELETE /system/dict-types/:id/items/:item_id?version=...
  ignore(
    api.delete_no_content(
      "/system/dict-types/:id/items/:item_id",
      ctx => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let id = @common.parse_id_param(
          ctx.require_param("item_id"),
          field="item_id",
        )
        let version = parse_version_query(ctx)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          let (_dtype, tree) = load_dict_item_tree_tx(tx, type_id)
          let existing = match tree.by_id.get(id) {
            Some(r) => r
            None => raise @common.err_not_found("dictionary item not found")
          }
          if existing.version != version {
            raise @common.err_version_conflict()
          }
          for row in tree.rows {
            if row.parent_id == id {
              raise @common.err_reference_exists(
                "dictionary item has child items",
              )
            }
          }
          let res = tx.delete(
            @orm_ast.DeleteAst::DeleteAst(
              table="sys_dict_item",
              soft_delete_col="deleted",
              where_clause=@orm_ast.Expr::And([
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_dict_item", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sys_dict_item",
                    name="type_id",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(
                    @orm_schema.SqlValue::Int64(type_id),
                  ),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sys_dict_item",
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
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_delete",
        summary="Soft-delete an unreferenced dictionary item",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:delete", require_auth,
        ),
      ),
    ),
  )
}
