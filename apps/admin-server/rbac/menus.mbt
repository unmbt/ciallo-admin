///|
/// Menu & Permission point management (`/system/menus/*`, OpenAPI tag `system-menu` -> `client.systemMenu.*`).

///|
fn decode_menu_item(
  row : @orm_schema.SqlRow,
) -> MenuItem raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    parent_id: row.decode_by_name("parent_id"),
    menu_type: row.decode_by_name("menu_type"),
    menu_name: row.decode_by_name("menu_name"),
    route_path: row.decode_by_name("route_path"),
    permission_code: row.decode_by_name("permission_code"),
    icon: row.decode_by_name("icon"),
    sort_order: row.decode_by_name("sort_order"),
    status: row.decode_by_name("status"),
    visible: row.decode_by_name("visible"),
    keep_alive: row.decode_by_name("keep_alive"),
    is_external: row.decode_by_name("is_external"),
    external_url: row.decode_by_name("external_url"),
    remark: row.decode_by_name("remark"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
async fn load_all_menus(
  db : @orm_query.Db,
) -> Array[MenuItem] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db, "SELECT id, parent_id, menu_type, menu_name, route_path, permission_code, icon, sort_order, status, visible, keep_alive, is_external, external_url, remark, created_at, updated_at FROM sys_menu WHERE deleted = 0 ORDER BY sort_order ASC, id ASC",
  )
  let out : Array[MenuItem] = []
  for r in rows {
    out.push(decode_menu_item(r))
  }
  out
}

///|
async fn load_menu_by_id(
  db : @orm_query.Db,
  menu_id : Int64,
) -> MenuItem? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, parent_id, menu_type, menu_name, route_path, permission_code, icon, sort_order, status, visible, keep_alive, is_external, external_url, remark, created_at, updated_at FROM sys_menu WHERE id = :id AND deleted = 0 LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Int64(menu_id))],
  )
  if rows.is_empty() {
    None
  } else {
    Some(decode_menu_item(rows[0]))
  }
}

///|
fn validate_menu_type(raw : String) -> String raise @ciallo.HttpError {
  let up = raw.trim().to_upper().to_owned()
  match up {
    "DIR" | "MENU" | "BUTTON" => up
    _ => raise @common.err_bad_request("menuType must be DIR, MENU, or BUTTON")
  }
}

///|
async fn validate_menu_parent(
  db : @orm_query.Db,
  self_id : Int64?,
  parent_id : Int64,
) -> Unit raise Error {
  if parent_id < 0L {
    raise @common.err_bad_request("parentId must be >= 0")
  }
  if parent_id == 0L {
    return
  }
  match self_id {
    Some(sid) if sid == parent_id =>
      raise @common.err_bad_request("menu cannot be its own parent")
    _ => ()
  }
  let all = load_all_menus(db)
  let by_id : Map[Int64, MenuItem] = Map([])
  for m in all {
    by_id[m.id] = m
  }
  if !by_id.contains(parent_id) {
    raise @common.err_bad_request("parent menu \{parent_id} not found")
  }
  match self_id {
    Some(sid) => {
      let mut cur = parent_id
      let mut steps = 0
      while cur != 0L && steps <= all.length() + 1 {
        if cur == sid {
          raise @common.err_bad_request(
            "cannot move menu under its own descendant",
          )
        }
        cur = match by_id.get(cur) {
          Some(node) => node.parent_id
          None => 0L
        }
        steps += 1
      }
    }
    None => ()
  }
}

///|
fn menu_matches_filter(
  m : MenuItem,
  kw_lower : String?,
  status : Int32?,
) -> Bool {
  match status {
    Some(st) if m.status != st => return false
    _ => ()
  }
  match kw_lower {
    Some(kw) => {
      if m.menu_name.to_lower().contains(kw) {
        return true
      }
      match m.permission_code {
        Some(p) if p.to_lower().contains(kw) => return true
        _ => ()
      }
      match m.route_path {
        Some(rp) if rp.to_lower().contains(kw) => return true
        _ => false
      }
    }
    None => true
  }
}

///|
fn build_menu_tree(
  menus : Array[MenuItem],
  parent_id : Int64,
  included : Map[Int64, Bool]?,
) -> Array[MenuTreeItem] {
  let out : Array[MenuTreeItem] = []
  for m in menus {
    if m.parent_id != parent_id {
      continue
    }
    match included {
      Some(set) if !set.contains(m.id) => continue
      _ => ()
    }
    out.push({
      id: m.id,
      parent_id: m.parent_id,
      menu_type: m.menu_type,
      menu_name: m.menu_name,
      route_path: m.route_path,
      permission_code: m.permission_code,
      icon: m.icon,
      sort_order: m.sort_order,
      status: m.status,
      visible: m.visible,
      keep_alive: m.keep_alive,
      is_external: m.is_external,
      external_url: m.external_url,
      remark: m.remark,
      children: build_menu_tree(menus, m.id, included),
    })
  }
  out
}

///|
fn build_menu_select_tree(
  menus : Array[MenuItem],
  parent_id : Int64,
) -> Array[MenuSelectNode] {
  let out : Array[MenuSelectNode] = []
  for m in menus {
    if m.parent_id != parent_id || m.menu_type == "BUTTON" {
      continue
    }
    out.push({
      id: m.id,
      parent_id: m.parent_id,
      label: m.menu_name,
      menu_type: m.menu_type,
      children: build_menu_select_tree(menus, m.id),
    })
  }
  out
}

///|
fn mount_menu_routes(
  api : @ciallo.App,
  auth_ctx : @auth.AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  // GET /system/menus/tree
  ignore(
    api.get_typed(
      "/system/menus/tree",
      ctx => {
        let q : MenuFilterQuery = ctx.query_as()
        let menus = load_all_menus(auth_ctx.db)
        let kw_lower : String? = match q.keyword {
          Some(k) if !k.trim().is_empty() =>
            Some(k.trim().to_lower().to_owned())
          _ => None
        }
        let has_filter = kw_lower is Some(_) || q.status is Some(_)
        if !has_filter {
          return build_menu_tree(menus, 0L, None)
        }
        let by_id : Map[Int64, MenuItem] = Map([])
        for m in menus {
          by_id[m.id] = m
        }
        let included : Map[Int64, Bool] = Map([])
        for m in menus {
          if menu_matches_filter(m, kw_lower, q.status) {
            let mut cur = m.id
            let mut steps = 0
            while cur != 0L && steps <= menus.length() + 1 {
              included[cur] = true
              cur = match by_id.get(cur) {
                Some(node) => node.parent_id
                None => 0L
              }
              steps += 1
            }
          }
        }
        build_menu_tree(menus, 0L, Some(included))
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_menu_tree",
        summary="Get full menu and button permission tree",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:menu:query")],
      ).with_query((None : MenuFilterQuery?)),
    ),
  )

  // GET /system/menus/select-tree
  ignore(
    api.get_typed(
      "/system/menus/select-tree",
      _ctx => {
        let menus = load_all_menus(auth_ctx.db)
        build_menu_select_tree(menus, 0L)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_menu_select_tree",
        summary="Get directory/menu tree for parent selection",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:menu:query")],
      ),
    ),
  )

  // GET /system/menus/:id
  ignore(
    api.get_typed(
      "/system/menus/:id",
      ctx => {
        let mid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        match load_menu_by_id(auth_ctx.db, mid) {
          Some(m) => m
          None => raise @common.err_not_found("menu not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_menu_get",
        summary="Get menu or permission point detail",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:menu:query")],
      ),
    ),
  )

  // POST /system/menus
  ignore(
    api.post_typed(
      "/system/menus",
      status=201,
      (ctx, req : CreateMenuReq) => {
        let mtype = validate_menu_type(req.menu_type)
        let parent_id = req.parent_id.unwrap_or(0L)
        let menu_name = req.menu_name.trim().to_owned()
        if menu_name.is_empty() {
          raise @common.err_bad_request("menuName cannot be blank")
        }
        validate_menu_parent(auth_ctx.db, None, parent_id)
        let new_id = auth_ctx.ids.next_id() catch {
          _ => raise @ciallo.HttpError::internal("failed to generate menu id")
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          @auth.current_actor_id(ctx),
          now_ms=auth_ctx.clock.now_ms(),
        )
        let opt_str = fn(v : String?) -> @orm_schema.SqlValue {
          match v {
            Some(s) if !s.trim().is_empty() =>
              @orm_schema.SqlValue::Text(s.trim().to_owned())
            _ => @orm_schema.SqlValue::Null
          }
        }
        conn.transaction(tx => {
          ignore(
            tx.insert(
              @orm_ast.InsertAst::InsertAst(
                table="sys_menu",
                columns=[
                  "id", "parent_id", "menu_type", "menu_name", "route_path", "permission_code",
                  "icon", "sort_order", "status", "visible", "keep_alive", "is_external",
                  "external_url", "remark",
                ],
                values=[
                  [
                    @orm_schema.SqlValue::Int64(new_id),
                    @orm_schema.SqlValue::Int64(parent_id),
                    @orm_schema.SqlValue::Text(mtype),
                    @orm_schema.SqlValue::Text(menu_name),
                    opt_str(req.route_path),
                    opt_str(req.permission_code),
                    opt_str(req.icon),
                    @orm_schema.SqlValue::Int32(req.sort_order.unwrap_or(0)),
                    @orm_schema.SqlValue::Int32(req.status.unwrap_or(1)),
                    @orm_schema.SqlValue::Int32(
                      req.visible.unwrap_or(
                        if mtype == "BUTTON" {
                          0
                        } else {
                          1
                        },
                      ),
                    ),
                    @orm_schema.SqlValue::Int32(req.keep_alive.unwrap_or(0)),
                    @orm_schema.SqlValue::Int32(req.is_external.unwrap_or(0)),
                    opt_str(req.external_url),
                    opt_str(req.remark),
                  ],
                ],
              ),
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
        match load_menu_by_id(auth_ctx.db, new_id) {
          Some(m) => m
          None =>
            raise @ciallo.HttpError::internal("failed to load created menu")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_menu_create",
        summary="Create a directory, menu, or button permission point",
        security=[@ciallo.bearer_security()],
        before_handle=@common.with_optional_guard(
          [@security.require_permission("system:menu:create")],
          auth_ctx.repeat_guard,
        ),
      ),
    ),
  )

  // PUT /system/menus/:id
  ignore(
    api.put_typed(
      "/system/menus/:id",
      (ctx, req : UpdateMenuReq) => {
        let mid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let existing = match load_menu_by_id(auth_ctx.db, mid) {
          Some(m) => m
          None => raise @common.err_not_found("menu not found")
        }
        let mtype = validate_menu_type(req.menu_type)
        let next_parent = req.parent_id.unwrap_or(existing.parent_id)
        if next_parent != existing.parent_id {
          validate_menu_parent(auth_ctx.db, Some(mid), next_parent)
        }
        let next_menu_name = req.menu_name.trim().to_owned()
        if next_menu_name.is_empty() {
          raise @common.err_bad_request("menuName cannot be blank")
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          @auth.current_actor_id(ctx),
          now_ms=auth_ctx.clock.now_ms(),
        )
        conn.transaction(tx => {
          ignore(
            tx.update(
              @orm_ast.UpdateAst::UpdateAst(
                table="sys_menu",
                assignments=[
                  ("parent_id", p_val(@orm_schema.SqlValue::Int64(next_parent))),
                  ("menu_type", p_val(@orm_schema.SqlValue::Text(mtype))),
                  (
                    "menu_name",
                    p_val(@orm_schema.SqlValue::Text(next_menu_name)),
                  ),
                  (
                    "route_path",
                    p_val(
                      @common.merge_opt_text(
                        req.route_path,
                        existing.route_path,
                      ),
                    ),
                  ),
                  (
                    "permission_code",
                    p_val(
                      @common.merge_opt_text(
                        req.permission_code,
                        existing.permission_code,
                      ),
                    ),
                  ),
                  (
                    "icon",
                    p_val(@common.merge_opt_text(req.icon, existing.icon)),
                  ),
                  (
                    "sort_order",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.sort_order.unwrap_or(existing.sort_order),
                      ),
                    ),
                  ),
                  (
                    "status",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.status.unwrap_or(existing.status),
                      ),
                    ),
                  ),
                  (
                    "visible",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.visible.unwrap_or(existing.visible),
                      ),
                    ),
                  ),
                  (
                    "keep_alive",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.keep_alive.unwrap_or(existing.keep_alive),
                      ),
                    ),
                  ),
                  (
                    "is_external",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.is_external.unwrap_or(existing.is_external),
                      ),
                    ),
                  ),
                  (
                    "external_url",
                    p_val(
                      @common.merge_opt_text(
                        req.external_url,
                        existing.external_url,
                      ),
                    ),
                  ),
                  (
                    "remark",
                    p_val(@common.merge_opt_text(req.remark, existing.remark)),
                  ),
                ],
                where_clause=eq_id_not_deleted("sys_menu", mid),
              ),
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
        match load_menu_by_id(auth_ctx.db, mid) {
          Some(m) => m
          None => raise @common.err_not_found("menu not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_menu_update",
        summary="Update a directory, menu, or button permission point",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:menu:update")],
      ),
    ),
  )

  // DELETE /system/menus/:id
  ignore(
    api.delete_no_content(
      "/system/menus/:id",
      ctx => {
        let mid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        if load_menu_by_id(auth_ctx.db, mid) is None {
          raise @common.err_not_found("menu not found")
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          @auth.current_actor_id(ctx),
          now_ms=auth_ctx.clock.now_ms(),
        )
        conn.transaction(tx => {
          let children : Array[@orm_schema.SqlRow] = tx.find_all(
            @orm_ast.SelectAst::SelectAst(
              from_table="sys_menu",
              soft_delete_col="deleted",
              where_clause=@orm_ast.col("parent_id").eq(mid),
              limit=1,
            ),
          )
          if !children.is_empty() {
            raise @common.err_reference_exists(
              "cannot delete menu node while child items exist",
            )
          }
          ignore(
            tx.delete(
              @orm_ast.DeleteAst::DeleteAst(
                table="sys_menu",
                soft_delete_col="deleted",
                where_clause=@orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_menu", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(mid)),
                ),
              ),
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_role_menu WHERE menu_id = :mid",
              params=[("mid", @orm_schema.SqlValue::Int64(mid))],
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_menu_delete",
        summary="Soft-delete a menu node (blocked if children exist)",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:menu:delete")],
      ),
    ),
  )
}
