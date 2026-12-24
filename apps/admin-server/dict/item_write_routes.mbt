///|
fn mount_dict_item_write_routes(
  api : @ciallo.App,
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  require_auth : Bool,
  repeat_guard : (async (@ciallo.Context) -> @http.Response?)?,
) -> Unit raise @ciallo.AppBuildError {
  // 12. POST /system/dict-types/:id/items
  ignore(
    api.post_typed(
      "/system/dict-types/:id/items",
      status=201,
      (ctx, req : CreateDictItemReq) => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let item_value = validate_trimmed_text(req.value, "value", 128)
        let label = validate_trimmed_text(req.name, "name", 128)
        let status = validate_status(req.status.unwrap_or(0))
        if status == 1 {
          check_optional_permission(
            ctx, "system:dict-item:changeStatus", require_auth,
          )
        }
        let parent_id = req.parent_id.unwrap_or(0L)
        if parent_id < 0L {
          raise @common.err_bad_request("parentId must be non-negative")
        }
        let sort_order = req.sort_order.unwrap_or(0)
        let remark = validate_optional_remark(req.remark)
        let new_id = next_snowflake_id(id_factory)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          let (dtype, tree) = load_dict_item_tree_tx(tx, type_id)
          if dtype.structure == "FLAT" && parent_id != 0L {
            raise @common.err_bad_request(
              "FLAT dictionary type does not allow nested parentId",
            )
          }
          if parent_id != 0L {
            if !tree.by_id.contains(parent_id) {
              raise @common.err_not_found("parent dictionary item not found")
            }
            if tree.depth(parent_id) >= max_dict_tree_depth - 1 {
              raise @common.err_bad_request(
                "dictionary item exceeds maximum tree depth",
              )
            }
          }
          let _ = tx.insert(
            @orm_ast.InsertAst::InsertAst(
              table="sys_dict_item",
              columns=[
                "id", "type_id", "parent_id", "item_value", "label", "status", "sort_order",
                "remark", "version",
              ],
              values=[
                [
                  @orm_schema.SqlValue::Int64(new_id),
                  @orm_schema.SqlValue::Int64(type_id),
                  @orm_schema.SqlValue::Int64(parent_id),
                  @orm_schema.SqlValue::Text(item_value),
                  @orm_schema.SqlValue::Text(label),
                  @orm_schema.SqlValue::Int32(status),
                  @orm_schema.SqlValue::Int32(sort_order),
                  sql_opt_text(remark),
                  @orm_schema.SqlValue::Int64(1L),
                ],
              ],
            ),
          ) catch {
            @codec.DataError::UniqueViolation(_) =>
              raise @common.err_conflict(
                "dictionary item value already exists: \{item_value}",
              )
            err => raise err
          }
          let (_dt2, fresh_tree) = load_dict_item_tree_tx(
            tx,
            type_id,
            lock_type=false,
          )
          match fresh_tree.by_id.get(new_id) {
            Some(row) => fresh_tree.to_resp(row)
            None =>
              raise @ciallo.HttpError::internal(
                "failed to reload created dictionary item",
              )
          }
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_create",
        summary="Create a new dictionary item",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("system:dict-item:create", require_auth),
          repeat_guard,
        ),
      ),
    ),
  )

  // 13. PUT /system/dict-types/:id/items/:item_id
  ignore(
    api.put_typed(
      "/system/dict-types/:id/items/:item_id",
      (ctx, req : UpdateDictItemReq) => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let id = @common.parse_id_param(
          ctx.require_param("item_id"),
          field="item_id",
        )
        let label = validate_trimmed_text(req.name, "name", 128)
        let remark = validate_optional_remark(req.remark)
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
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          let next_sort = req.sort_order.unwrap_or(existing.sort_order)
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_dict_item",
              version_col="version",
              expected_version=req.version,
              assignments=[
                (
                  "label",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Text(label)),
                ),
                (
                  "sort_order",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(next_sort)),
                ),
                ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
              ],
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
                    name="deleted",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
          let (_dt2, fresh_tree) = load_dict_item_tree_tx(
            tx,
            type_id,
            lock_type=false,
          )
          match fresh_tree.by_id.get(id) {
            Some(row) => fresh_tree.to_resp(row)
            None => raise @common.err_not_found("dictionary item not found")
          }
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_update",
        summary="Update a dictionary item with optimistic lock",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:update", require_auth,
        ),
      ),
    ),
  )

  // 14. PUT /system/dict-types/:id/items/:item_id/status
  ignore(
    api.put_typed(
      "/system/dict-types/:id/items/:item_id/status",
      (ctx, req : @common.VersionedStatusReq) => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let id = @common.parse_id_param(
          ctx.require_param("item_id"),
          field="item_id",
        )
        let status = validate_status(req.status)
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
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_dict_item",
              version_col="version",
              expected_version=req.version,
              assignments=[
                (
                  "status",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(status)),
                ),
              ],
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
                    name="deleted",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
          let (_dt2, fresh_tree) = load_dict_item_tree_tx(
            tx,
            type_id,
            lock_type=false,
          )
          match fresh_tree.by_id.get(id) {
            Some(row) => fresh_tree.to_resp(row)
            None => raise @common.err_not_found("dictionary item not found")
          }
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_change_status",
        summary="Enable or disable a dictionary item",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-item:changeStatus", require_auth,
        ),
      ),
    ),
  )

  // 15. PUT /system/dict-types/:id/items/:item_id/parent
  ignore(
    api.put_typed(
      "/system/dict-types/:id/items/:item_id/parent",
      (ctx, req : @common.MoveParentReq) => {
        let type_id = @common.parse_id_param(
          ctx.require_param("id"),
          field="type_id",
        )
        let id = @common.parse_id_param(
          ctx.require_param("item_id"),
          field="item_id",
        )
        if req.parent_id < 0L {
          raise @common.err_bad_request("parentId must be non-negative")
        }
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          let (dtype, tree) = load_dict_item_tree_tx(tx, type_id)
          if dtype.structure == "FLAT" {
            raise @common.err_bad_request(
              "cannot reparent items in a FLAT dictionary type",
            )
          }
          let existing = match tree.by_id.get(id) {
            Some(r) => r
            None => raise @common.err_not_found("dictionary item not found")
          }
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          if req.parent_id == id || tree.descendants(id).contains(req.parent_id) {
            raise @common.err_bad_request(
              "cannot move dictionary item under itself or its descendant",
            )
          }
          if req.parent_id != 0L {
            if !tree.by_id.contains(req.parent_id) {
              raise @common.err_not_found(
                "target parent dictionary item not found",
              )
            }
            if tree.depth(req.parent_id) + 1 + tree.height(id) >=
              max_dict_tree_depth {
              raise @common.err_bad_request(
                "moving dictionary item would exceed maximum depth",
              )
            }
          }
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_dict_item",
              version_col="version",
              expected_version=req.version,
              assignments=[
                (
                  "parent_id",
                  @orm_ast.Expr::Param(
                    @orm_schema.SqlValue::Int64(req.parent_id),
                  ),
                ),
              ],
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
                    name="deleted",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
          let (_dt2, fresh_tree) = load_dict_item_tree_tx(
            tx,
            type_id,
            lock_type=false,
          )
          match fresh_tree.by_id.get(id) {
            Some(row) => fresh_tree.to_resp(row)
            None => raise @common.err_not_found("dictionary item not found")
          }
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_item_move",
        summary="Move a TREE dictionary item to a new parent",
        tags=["system-dict-item"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:dict-item:move", require_auth),
      ),
    ),
  )
}
