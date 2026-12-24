///|
fn mount_dict_type_routes(
  api : @ciallo.App,
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  require_auth : Bool,
  repeat_guard : (async (@ciallo.Context) -> @http.Response?)?,
) -> Unit raise @ciallo.AppBuildError {

  // 1. GET /system/dict-types/list
  ignore(
    api.get_typed(
      "/system/dict-types/list",
      _ctx => {
        let rows : Array[@orm_schema.SqlRow] = db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_dict_type",
            soft_delete_col="deleted",
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(
                  table="sys_dict_type",
                  name="sort_order",
                ),
                dir: @orm_ast.SortDir::Asc,
              },
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sys_dict_type", name="id"),
                dir: @orm_ast.SortDir::Asc,
              },
            ],
          ),
        )
        let out : Array[DictTypeItem] = []
        for r in rows {
          out.push(row_to_dict_type(r))
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_type_list",
        summary="List all dictionary types ordered by sortOrder",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-type:query", require_auth,
        ),
      ),
    ),
  )

  // 2. GET /system/dict-types
  ignore(
    api.get_typed(
      "/system/dict-types",
      ctx => {
        let q : DictTypePageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let conds : Array[@orm_ast.Expr?] = []
        match q.status {
          Some(st) =>
            conds.push(
              Some(
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sys_dict_type",
                    name="status",
                  ),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
                ),
              ),
            )
          None => ()
        }
        match @orm_ast.like_contains(q.keyword) {
          Some(pat) =>
            conds.push(
              Some(
                @orm_ast.Expr::Or([
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="name",
                    ),
                    op=@orm_ast.BinaryOp::ILike,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
                  ),
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="code",
                    ),
                    op=@orm_ast.BinaryOp::ILike,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
                  ),
                ]),
              ),
            )
          None => ()
        }
        let page : @schema.Page[@orm_schema.SqlRow] = db.find_page(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_dict_type",
            soft_delete_col="deleted",
            where_clause?=@orm_ast.and_all(conds),
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(
                  table="sys_dict_type",
                  name="sort_order",
                ),
                dir: @orm_ast.SortDir::Asc,
              },
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sys_dict_type", name="id"),
                dir: @orm_ast.SortDir::Asc,
              },
            ],
          ),
          page=pg.page_num,
          page_size=pg.page_size,
        )
        let records : Array[DictTypeItem] = []
        for r in page.items {
          records.push(row_to_dict_type(r))
        }
        @common.PageResult::{
          page_num: pg.page_num,
          page_size: pg.page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_type_page",
        summary="Page dictionary types",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-type:query", require_auth,
        ),
      ).with_query((None : DictTypePageQuery?)),
    ),
  )

  // 3. GET /system/dict-types/:id
  ignore(
    api.get_typed(
      "/system/dict-types/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let rows : Array[@orm_schema.SqlRow] = db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_dict_type",
            soft_delete_col="deleted",
            where_clause=@orm_ast.Expr::Binary(
              left=@orm_ast.Expr::Column(table="sys_dict_type", name="id"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
            ),
            limit=1,
          ),
        )
        if rows.is_empty() {
          raise @common.err_not_found("dictionary type not found")
        }
        row_to_dict_type(rows[0])
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_type_get",
        summary="Get dictionary type detail by ID",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-type:query", require_auth,
        ),
      ),
    ),
  )

  // 4. POST /system/dict-types
  ignore(
    api.post_typed(
      "/system/dict-types",
      status=201,
      (ctx, req : CreateDictTypeReq) => {
        let code = validate_trimmed_text(req.code, "code", 64)
        let name = validate_trimmed_text(req.name, "name", 128)
        let structure = normalize_structure(req.structure)
        let status = validate_status(req.status.unwrap_or(0))
        if status == 1 {
          check_optional_permission(
            ctx, "system:dict-type:changeStatus", require_auth,
          )
        }
        let parent_id = req.parent_id.unwrap_or(0L)
        let sort_order = req.sort_order.unwrap_or(0)
        let remark = validate_optional_remark(req.remark)
        let new_id = next_snowflake_id(id_factory)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          lock_dict_type_tree(tx)
          let parent_map = load_dict_type_parent_map(tx)
          validate_dict_type_parent(parent_map, None, parent_id)
          let _ = tx.insert(
            @orm_ast.InsertAst::InsertAst(
              table="sys_dict_type",
              columns=[
                "id", "parent_id", "code", "name", "structure", "status", "sort_order",
                "remark", "version",
              ],
              values=[
                [
                  @orm_schema.SqlValue::Int64(new_id),
                  @orm_schema.SqlValue::Int64(parent_id),
                  @orm_schema.SqlValue::Text(code),
                  @orm_schema.SqlValue::Text(name),
                  @orm_schema.SqlValue::Text(structure),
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
                "dictionary type code already exists: \{code}",
              )
            err => raise err
          }
          load_dict_type_by_id(tx, new_id)
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_type_create",
        summary="Create a new dictionary type",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.with_optional_guard(
          @common.perm_guards("system:dict-type:create", require_auth),
          repeat_guard,
        ),
      ),
    ),
  )

  // 5. PUT /system/dict-types/:id
  ignore(
    api.put_typed(
      "/system/dict-types/:id",
      (ctx, req : UpdateDictTypeReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let name = validate_trimmed_text(req.name, "name", 128)
        let remark = validate_optional_remark(req.remark)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          lock_dict_type_tree(tx)
          let existing = load_dict_type_by_id(tx, id, for_update=true)
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          let next_parent = match req.parent_id {
            Some(pid) => {
              let parent_map = load_dict_type_parent_map(tx)
              validate_dict_type_parent(parent_map, Some(id), pid)
              pid
            }
            None => existing.parent_id
          }
          let next_sort = req.sort_order.unwrap_or(existing.sort_order)
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_dict_type",
              version_col="version",
              expected_version=req.version,
              assignments=[
                (
                  "parent_id",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(next_parent)),
                ),
                ("name", @orm_ast.Expr::Param(@orm_schema.SqlValue::Text(name))),
                (
                  "sort_order",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(next_sort)),
                ),
                ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
              ],
              where_clause=@orm_ast.Expr::And([
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_dict_type", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sys_dict_type",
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
          load_dict_type_by_id(tx, id)
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_type_update",
        summary="Update dictionary type metadata with optimistic lock",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-type:update", require_auth,
        ),
      ),
    ),
  )

  // 6. PUT /system/dict-types/:id/status
  ignore(
    api.put_typed(
      "/system/dict-types/:id/status",
      (ctx, req : @common.VersionedStatusReq) => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let status = validate_status(req.status)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          let existing = load_dict_type_by_id(tx, id, for_update=true)
          if existing.version != req.version {
            raise @common.err_version_conflict()
          }
          let res = tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_dict_type",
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
                  left=@orm_ast.Expr::Column(table="sys_dict_type", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sys_dict_type",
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
          load_dict_type_by_id(tx, id)
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_type_change_status",
        summary="Enable or disable a dictionary type",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-type:changeStatus", require_auth,
        ),
      ),
    ),
  )

  // 7. DELETE /system/dict-types/:id?version=...
  ignore(
    api.delete_no_content(
      "/system/dict-types/:id",
      ctx => {
        let id = @common.parse_id_param(ctx.require_param("id"))
        let version = parse_version_query(ctx)
        let actor_db = @common.db_with_actor(
          db,
          resolve_actor_id(ctx),
          now_ms=clock.now_ms(),
        )
        actor_db.transaction(tx => {
          lock_dict_type_tree(tx)
          let existing = load_dict_type_by_id(tx, id, for_update=true)
          if existing.version != version {
            raise @common.err_version_conflict()
          }
          let child_types : Array[@orm_schema.SqlRow] = tx.find_all(
            @orm_ast.SelectAst::SelectAst(
              from_table="sys_dict_type",
              soft_delete_col="deleted",
              where_clause=@orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(
                  table="sys_dict_type",
                  name="parent_id",
                ),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
              ),
              limit=1,
            ),
          )
          if !child_types.is_empty() {
            raise @common.err_reference_exists(
              "dictionary type has child dictionary types",
            )
          }
          let child_items : Array[@orm_schema.SqlRow] = tx.find_all(
            @orm_ast.SelectAst::SelectAst(
              from_table="sys_dict_item",
              soft_delete_col="deleted",
              where_clause=@orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(
                  table="sys_dict_item",
                  name="type_id",
                ),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
              ),
              limit=1,
            ),
          )
          if !child_items.is_empty() {
            raise @common.err_reference_exists(
              "dictionary type still contains dictionary items",
            )
          }
          let res = tx.delete(
            @orm_ast.DeleteAst::DeleteAst(
              table="sys_dict_type",
              soft_delete_col="deleted",
              where_clause=@orm_ast.Expr::And([
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_dict_type", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(
                    table="sys_dict_type",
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
        operation_id="system_dict_type_delete",
        summary="Soft-delete an unreferenced dictionary type",
        tags=["system-dict-type"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=@common.perm_guards(
          "system:dict-type:delete", require_auth,
        ),
      ),
    ),
  )
}
