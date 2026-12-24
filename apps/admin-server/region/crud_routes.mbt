///|
fn mount_region_write_routes(
  api : @ciallo.App,
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  require_auth : Bool,
) -> Unit raise @ciallo.AppBuildError {
  // 16. POST /system/regions
  ignore(
    api.post_typed(
      "/system/regions",
      status=201,
      (ctx, req : CreateRegionReq) => {
        let code = validate_region_code(req.code, req.level)
        let name = validate_region_name(req.name)
        let status = validate_region_status(req.status.unwrap_or(0))
        if status == 1 {
          check_optional_permission(
            ctx, "system:region:changeStatus", require_auth,
          )
        }
        let parent_id = req.parent_id.unwrap_or(0L)
        if parent_id < 0L {
          raise @common.err_bad_request("parentId must be non-negative")
        }
        let sort_order = req.sort_order.unwrap_or(0)
        let remark = validate_region_remark(req.remark)
        let new_id = next_snowflake_id(id_factory)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        let created_row = actor_db.transaction(tx => {
          ignore(lock_region_revision(tx))
          let parent_level : Int32? = if parent_id == 0L {
            None
          } else {
            let p = load_region_row_tx(tx, parent_id)
            if closure_depth(tx, parent_id) >= max_region_depth - 1 {
              raise @common.err_bad_request("region exceeds maximum depth 5")
            }
            Some(p.level)
          }
          validate_region_parent(req.level, parent_level)
          let _ = tx.insert(
            @orm_ast.InsertAst::InsertAst(
              table="sys_region",
              columns=[
                "id", "parent_id", "code", "name", "level", "status", "sort_order",
                "remark", "version",
              ],
              values=[
                [
                  @orm_schema.SqlValue::Int64(new_id),
                  @orm_schema.SqlValue::Int64(parent_id),
                  @orm_schema.SqlValue::Text(code),
                  @orm_schema.SqlValue::Text(name),
                  @orm_schema.SqlValue::Int32(req.level),
                  @orm_schema.SqlValue::Int32(status),
                  @orm_schema.SqlValue::Int32(sort_order),
                  sql_opt_text(remark),
                  @orm_schema.SqlValue::Int64(1L),
                ],
              ],
            ),
          ) catch {
            @codec.DataError::UniqueViolation(_) =>
              raise @common.err_conflict("region code already exists: \{code}")
            err => raise err
          }
          closure_insert_node(tx, new_id, parent_id)
          bump_region_revision(tx)
          load_region_row_tx(tx, new_id)
        })
        enrich_region_items(db, [created_row])[0]
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_create",
        summary="Create a new administrative region and update sys_region_closure",
        tags=["system-region"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:create", require_auth),
      ),
    ),
  )

  // 17. PUT /system/regions/:id
  ignore(
    api.put_typed(
      "/system/regions/:id",
      (ctx, req : UpdateRegionReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let name = validate_region_name(req.name)
        let remark = validate_region_remark(req.remark)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        let updated_row = actor_db.transaction(tx => {
          ignore(lock_region_revision(tx))
          let existing = load_region_row_tx(tx, id)
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          let next_sort = req.sort_order.unwrap_or(existing.sort_order)
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_region",
              version_col="version",
              expected_version=req.version,
              assignments=[
                ("name", @orm_ast.Expr::Param(@orm_schema.SqlValue::Text(name))),
                (
                  "sort_order",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(next_sort)),
                ),
                ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
              ],
              where_clause=@orm_ast.Expr::And([
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_region", name="deleted"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
          bump_region_revision(tx)
          load_region_row_tx(tx, id)
        })
        enrich_region_items(db, [updated_row])[0]
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_update",
        summary="Update an administrative region with optimistic version lock",
        tags=["system-region"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:update", require_auth),
      ),
    ),
  )

  // 18. PUT /system/regions/:id/status
  ignore(
    api.put_typed(
      "/system/regions/:id/status",
      (ctx, req : @common.VersionedStatusReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let status = validate_region_status(req.status)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        let updated_row = actor_db.transaction(tx => {
          ignore(lock_region_revision(tx))
          let existing = load_region_row_tx(tx, id)
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_region",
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
                  left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_region", name="deleted"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
          bump_region_revision(tx)
          load_region_row_tx(tx, id)
        })
        enrich_region_items(db, [updated_row])[0]
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_change_status",
        summary="Enable or disable an administrative region",
        tags=["system-region"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:region:changeStatus", require_auth,
        ),
      ),
    ),
  )

  // 19. PUT /system/regions/:id/parent
  ignore(
    api.put_typed(
      "/system/regions/:id/parent",
      (ctx, req : @common.MoveParentReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        if req.parent_id < 0L {
          raise @common.err_bad_request("parentId must be non-negative")
        }
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        let updated_row = actor_db.transaction(tx => {
          ignore(lock_region_revision(tx))
          let existing = load_region_row_tx(tx, id)
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          if id == req.parent_id || closure_contains(tx, id, req.parent_id) {
            raise @common.err_bad_request(
              "cannot move region under itself or its descendant",
            )
          }
          let parent_level : Int32? = if req.parent_id == 0L {
            None
          } else {
            let p = load_region_row_tx(tx, req.parent_id)
            if closure_depth(tx, req.parent_id) + 1 + closure_height(tx, id) >=
              max_region_depth {
              raise @common.err_bad_request(
                "moving region subtree exceeds maximum depth 5",
              )
            }
            Some(p.level)
          }
          validate_region_parent(existing.level, parent_level)
          closure_move_subtree(tx, id, req.parent_id)
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_region",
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
                  left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_region", name="deleted"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_version_conflict()
          }
          bump_region_revision(tx)
          load_region_row_tx(tx, id)
        })
        enrich_region_items(db, [updated_row])[0]
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_region_move",
        summary="Move a region subtree under a new parent and recompute sys_region_closure",
        tags=["system-region"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards("system:region:move", require_auth),
      ),
    ),
  )
}
