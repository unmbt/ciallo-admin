///|
/// Role display-tree & RBAC grant management (`/system/roles/*`, OpenAPI tag `system-role` -> `client.systemRole.*`).

///|
async fn fetch_role_user_counts(
  db : @orm_query.Db,
) -> Map[Int64, Int64] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db, "SELECT ur.role_id, COUNT(*) AS cnt FROM sys_user_role ur INNER JOIN sys_user u ON u.id = ur.user_id WHERE u.deleted = 0 GROUP BY ur.role_id",
  )
  let out : Map[Int64, Int64] = Map([])
  for r in rows {
    let rid : Int64 = r.decode_by_name("role_id")
    let cnt : Int64 = r.decode_by_name("cnt")
    out[rid] = cnt
  }
  out
}

///|
fn decode_role_item(
  row : @orm_schema.SqlRow,
  counts : Map[Int64, Int64],
) -> @common.RoleItem raise @codec.DataError {
  let id : Int64 = row.decode_by_name("id")
  {
    id,
    parent_id: row.decode_by_name("parent_id"),
    role_code: row.decode_by_name("role_code"),
    role_name: row.decode_by_name("role_name"),
    sort_order: row.decode_by_name("sort_order"),
    status: row.decode_by_name("status"),
    data_scope: row.decode_by_name("data_scope"),
    user_count: counts.get(id).unwrap_or(0L),
    remark: row.decode_by_name("remark"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
async fn load_all_roles(
  db : @orm_query.Db,
) -> Array[@common.RoleItem] raise @codec.DataError {
  let counts = fetch_role_user_counts(db)
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db, "SELECT id, parent_id, role_code, role_name, sort_order, status, data_scope, remark, created_at, updated_at FROM sys_role WHERE deleted = 0 ORDER BY sort_order ASC, id ASC",
  )
  let out : Array[@common.RoleItem] = []
  for r in rows {
    out.push(decode_role_item(r, counts))
  }
  out
}

///|
async fn load_role_by_id(
  db : @orm_query.Db,
  role_id : Int64,
) -> @common.RoleItem? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, parent_id, role_code, role_name, sort_order, status, data_scope, remark, created_at, updated_at FROM sys_role WHERE id = :id AND deleted = 0 LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Int64(role_id))],
  )
  if rows.is_empty() {
    return None
  }
  let counts = fetch_role_user_counts(db)
  Some(decode_role_item(rows[0], counts))
}

///|
fn role_matches_filter(
  r : @common.RoleItem,
  kw_lower : String?,
  status : Int32?,
) -> Bool {
  match status {
    Some(st) if r.status != st => return false
    _ => ()
  }
  match kw_lower {
    Some(kw) =>
      r.role_code.to_lower().contains(kw) || r.role_name.to_lower().contains(kw)
    None => true
  }
}

///|
fn build_role_tree(
  roles : Array[@common.RoleItem],
  parent_id : Int64,
  included : Map[Int64, Bool]?,
) -> Array[@common.RoleTreeItem] {
  let out : Array[@common.RoleTreeItem] = []
  for r in roles {
    if r.parent_id != parent_id {
      continue
    }
    match included {
      Some(set) if !set.contains(r.id) => continue
      _ => ()
    }
    out.push({
      id: r.id,
      parent_id: r.parent_id,
      role_code: r.role_code,
      role_name: r.role_name,
      sort_order: r.sort_order,
      status: r.status,
      data_scope: r.data_scope,
      user_count: r.user_count,
      remark: r.remark,
      children: build_role_tree(roles, r.id, included),
    })
  }
  out
}

///|
/// Validates that `new_parent_id` is either 0 or an existing active role,
/// and (when `self_id` is `Some(id)`) is neither `id` nor a descendant of `id`.
async fn validate_role_parent(
  db : @orm_query.Db,
  self_id : Int64?,
  new_parent_id : Int64,
) -> Unit raise Error {
  if new_parent_id < 0L {
    raise @common.err_bad_request("parentId must be >= 0")
  }
  if new_parent_id == 0L {
    return
  }
  match self_id {
    Some(sid) if sid == new_parent_id =>
      raise @common.err_bad_request("role cannot be its own parent")
    _ => ()
  }
  let all = load_all_roles(db)
  let by_id : Map[Int64, @common.RoleItem] = Map([])
  for r in all {
    by_id[r.id] = r
  }
  if !by_id.contains(new_parent_id) {
    raise @common.err_bad_request("parent role \{new_parent_id} not found")
  }
  match self_id {
    Some(sid) => {
      let mut cur = new_parent_id
      let mut guard_steps = 0
      while cur != 0L && guard_steps <= all.length() + 1 {
        if cur == sid {
          raise @common.err_bad_request(
            "cannot move role under its own descendant",
          )
        }
        cur = match by_id.get(cur) {
          Some(p) => p.parent_id
          None => 0L
        }
        guard_steps += 1
      }
    }
    None => ()
  }
}

///|
fn mount_role_routes(
  api : @ciallo.App,
  auth_ctx : @auth.AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  // GET /system/roles/tree
  ignore(
    api.get_typed(
      "/system/roles/tree",
      ctx => {
        let q : @common.RoleFilterQuery = ctx.query_as()
        let roles = load_all_roles(auth_ctx.db)
        let kw_lower : String? = match q.keyword {
          Some(k) if !k.trim().is_empty() =>
            Some(k.trim().to_lower().to_owned())
          _ => None
        }
        let has_filter = kw_lower is Some(_) || q.status is Some(_)
        if !has_filter {
          return build_role_tree(roles, 0L, None)
        }
        let by_id : Map[Int64, @common.RoleItem] = Map([])
        for r in roles {
          by_id[r.id] = r
        }
        let included : Map[Int64, Bool] = Map([])
        for r in roles {
          if role_matches_filter(r, kw_lower, q.status) {
            let mut cur = r.id
            let mut steps = 0
            while cur != 0L && steps <= roles.length() + 1 {
              included[cur] = true
              cur = match by_id.get(cur) {
                Some(node) => node.parent_id
                None => 0L
              }
              steps += 1
            }
          }
        }
        build_role_tree(roles, 0L, Some(included))
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_tree",
        summary="Get display-only role hierarchy tree with ancestor-preserving filter",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:query")],
      ).with_query((None : @common.RoleFilterQuery?)),
    ),
  )

  // GET /system/roles/list
  ignore(
    api.get_typed(
      "/system/roles/list",
      _ctx => load_all_roles(auth_ctx.db),
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_list",
        summary="List all non-deleted roles",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:query")],
      ),
    ),
  )

  // GET /system/roles
  ignore(
    api.get_typed(
      "/system/roles",
      ctx => {
        let q : @common.RolePageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @common.like_contains(q.keyword) {
          Some(pat) => {
            let cond = @orm_ast.Expr::Or([
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_role", name="role_code"),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_role", name="role_name"),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
            ])
            where_clause = Some(and_expr(where_clause, cond))
          }
          None => ()
        }
        match q.status {
          Some(st) => {
            let cond = @orm_ast.Expr::Binary(
              left=@orm_ast.Expr::Column(table="sys_role", name="status"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
            )
            where_clause = Some(and_expr(where_clause, cond))
          }
          None => ()
        }
        let page : @schema.Page[@orm_schema.SqlRow] = auth_ctx.db.find_page(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_role",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sys_role", name="sort_order"),
                dir: @orm_ast.SortDir::Asc,
              },
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sys_role", name="id"),
                dir: @orm_ast.SortDir::Asc,
              },
            ],
          ),
          page=pg.page_num,
          page_size=pg.page_size,
        )
        let counts = fetch_role_user_counts(auth_ctx.db)
        let records : Array[@common.RoleItem] = []
        for row in page.items {
          records.push(decode_role_item(row, counts))
        }
        @common.PageResult::{
          page_num: pg.page_num,
          page_size: pg.page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_page",
        summary="List roles with pagination",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:query")],
      ).with_query((None : @common.RolePageQuery?)),
    ),
  )

  // GET /system/roles/:id
  ignore(
    api.get_typed(
      "/system/roles/:id",
      ctx => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        match load_role_by_id(auth_ctx.db, rid) {
          Some(r) => r
          None => raise @common.err_not_found("role not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_get",
        summary="Get role detail",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:query")],
      ),
    ),
  )

  // POST /system/roles
  ignore(
    api.post_typed(
      "/system/roles",
      status=201,
      (ctx, req : @common.CreateRoleReq) => {
        let parent_id = req.parent_id.unwrap_or(0L)
        validate_role_parent(auth_ctx.db, None, parent_id)
        let new_id = auth_ctx.ids.next_id() catch {
          _ => raise @ciallo.HttpError::internal("failed to generate role id")
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          @auth.current_actor_id(ctx),
          now_ms=auth_ctx.clock.now_ms(),
        )
        let remark_val = match req.remark {
          Some(s) => @orm_schema.SqlValue::Text(s)
          None => @orm_schema.SqlValue::Null
        }
        conn.transaction(tx => {
          ignore(
            tx.insert(
              @orm_ast.InsertAst::InsertAst(
                table="sys_role",
                columns=[
                  "id", "parent_id", "role_code", "role_name", "sort_order", "status",
                  "data_scope", "remark",
                ],
                values=[
                  [
                    @orm_schema.SqlValue::Int64(new_id),
                    @orm_schema.SqlValue::Int64(parent_id),
                    @orm_schema.SqlValue::Text(req.role_code.trim().to_owned()),
                    @orm_schema.SqlValue::Text(req.role_name.trim().to_owned()),
                    @orm_schema.SqlValue::Int32(req.sort_order.unwrap_or(0)),
                    @orm_schema.SqlValue::Int32(req.status.unwrap_or(1)),
                    @orm_schema.SqlValue::Int32(req.data_scope.unwrap_or(1)),
                    remark_val,
                  ],
                ],
              ),
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
        match load_role_by_id(auth_ctx.db, new_id) {
          Some(r) => r
          None =>
            raise @ciallo.HttpError::internal("failed to load created role")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_create",
        summary="Create a new role",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:create")],
      ),
    ),
  )

  // PUT /system/roles/:id
  ignore(
    api.put_typed(
      "/system/roles/:id",
      (ctx, req : @common.UpdateRoleReq) => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let existing = match load_role_by_id(auth_ctx.db, rid) {
          Some(r) => r
          None => raise @common.err_not_found("role not found")
        }
        let next_parent = req.parent_id.unwrap_or(existing.parent_id)
        if next_parent != existing.parent_id {
          validate_role_parent(auth_ctx.db, Some(rid), next_parent)
        }
        let next_status = req.status.unwrap_or(existing.status)
        if existing.role_code == "ROLE_SUPER_ADMIN" && next_status == 0 {
          raise @common.err_bad_request(
            "cannot disable built-in super admin role",
          )
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          @auth.current_actor_id(ctx),
          now_ms=auth_ctx.clock.now_ms(),
        )
        let remark_val = match req.remark {
          Some(s) => @orm_schema.SqlValue::Text(s)
          None => @orm_schema.SqlValue::Null
        }
        conn.transaction(tx => {
          ignore(
            tx.update(
              @orm_ast.UpdateAst::UpdateAst(
                table="sys_role",
                assignments=[
                  (
                    "parent_id",
                    p_val(@orm_schema.SqlValue::Int64(next_parent)),
                  ),
                  (
                    "role_name",
                    p_val(
                      @orm_schema.SqlValue::Text(
                        req.role_name.trim().to_owned(),
                      ),
                    ),
                  ),
                  (
                    "sort_order",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.sort_order.unwrap_or(existing.sort_order),
                      ),
                    ),
                  ),
                  ("status", p_val(@orm_schema.SqlValue::Int32(next_status))),
                  (
                    "data_scope",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.data_scope.unwrap_or(existing.data_scope),
                      ),
                    ),
                  ),
                  ("remark", p_val(remark_val)),
                ],
                where_clause=eq_id_not_deleted("sys_role", rid),
              ),
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
        match load_role_by_id(auth_ctx.db, rid) {
          Some(r) => r
          None => raise @common.err_not_found("role not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_update",
        summary="Update role details and display hierarchy parent",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:update")],
      ),
    ),
  )

  // DELETE /system/roles/:id (rejects if child roles exist)
  ignore(
    api.delete(
      "/system/roles/:id",
      ctx => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let existing = match load_role_by_id(auth_ctx.db, rid) {
          Some(r) => r
          None => raise @common.err_not_found("role not found")
        }
        if existing.role_code == "ROLE_SUPER_ADMIN" {
          raise @common.err_bad_request(
            "cannot delete built-in super admin role",
          )
        }
        let children : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          auth_ctx.db,
          "SELECT id FROM sys_role WHERE parent_id = :rid AND deleted = 0 LIMIT 1",
          params=[("rid", @orm_schema.SqlValue::Int64(rid))],
        )
        if !children.is_empty() {
          raise @common.err_reference_exists(
            "cannot delete role while child roles exist",
          )
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          @auth.current_actor_id(ctx),
          now_ms=auth_ctx.clock.now_ms(),
        )
        conn.transaction(tx => {
          ignore(
            tx.delete(
              @orm_ast.DeleteAst::DeleteAst(
                table="sys_role",
                soft_delete_col="deleted",
                where_clause=@orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_role", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(rid)),
                ),
              ),
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_user_role WHERE role_id = :rid",
              params=[("rid", @orm_schema.SqlValue::Int64(rid))],
            ),
          )
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_role_menu WHERE role_id = :rid",
              params=[("rid", @orm_schema.SqlValue::Int64(rid))],
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_delete",
        status=204,
        summary="Soft-delete a role (blocked if child roles exist)",
        tags=["system-role"],
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:delete")],
      ),
    ),
  )

  // GET /system/roles/:id/menu-ids
  ignore(
    api.get_typed(
      "/system/roles/:id/menu-ids",
      ctx => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        if load_role_by_id(auth_ctx.db, rid) is None {
          raise @common.err_not_found("role not found")
        }
        let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          auth_ctx.db,
          "SELECT rm.menu_id FROM sys_role_menu rm INNER JOIN sys_menu m ON m.id = rm.menu_id WHERE rm.role_id = :rid AND m.deleted = 0 ORDER BY rm.menu_id ASC",
          params=[("rid", @orm_schema.SqlValue::Int64(rid))],
        )
        let out : Array[Int64] = []
        for r in rows {
          out.push(r.decode_by_name("menu_id"))
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_menu_ids",
        summary="Get assigned menu and permission node IDs for a role",
        tags=["system-role"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:assignMenus")],
      ),
    ),
  )

  // PUT /system/roles/:id/menus
  ignore(
    api.put(
      "/system/roles/:id/menus",
      ctx => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let req : @common.AssignMenusReq = ctx.json_as()
        if load_role_by_id(auth_ctx.db, rid) is None {
          raise @common.err_not_found("role not found")
        }
        let unique_ids : Array[Int64] = []
        let seen : Map[Int64, Bool] = Map([])
        for mid in req.menu_ids {
          if mid <= 0L {
            raise @common.err_bad_request("menuId must be positive")
          }
          if !seen.contains(mid) {
            seen[mid] = true
            unique_ids.push(mid)
          }
        }
        let now_ms = auth_ctx.clock.now_ms()
        auth_ctx.db.transaction(tx => {
          if !unique_ids.is_empty() {
            let (placeholders, params) = @orm_query.named_in_params(
              unique_ids,
              prefix="mid",
            )
            let found_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
              tx,
              "SELECT id FROM sys_menu WHERE deleted = 0 AND id IN (\{placeholders})",
              params~,
            )
            let found : Map[Int64, Bool] = Map([])
            for r in found_rows {
              let id : Int64 = r.decode_by_name("id")
              found[id] = true
            }
            for mid in unique_ids {
              if !found.contains(mid) {
                raise @common.err_bad_request("menu \{mid} not found")
              }
            }
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_role_menu WHERE role_id = :rid",
              params=[("rid", @orm_schema.SqlValue::Int64(rid))],
            ),
          )
          let ins_prefix = match tx.dialect() {
            @dialect.DialectKind::MySql => "INSERT IGNORE INTO"
            _ => "INSERT OR IGNORE INTO"
          }
          for mid in unique_ids {
            let bind_id = auth_ctx.ids.next_id() catch {
              _ => raise @ciallo.HttpError::internal("failed to generate id")
            }
            ignore(
              @orm_query.raw_exec(
                tx,
                "\{ins_prefix} sys_role_menu (id, role_id, menu_id, created_at) VALUES (:id, :rid, :mid, :ts)",
                params=[
                  ("id", @orm_schema.SqlValue::Int64(bind_id)),
                  ("rid", @orm_schema.SqlValue::Int64(rid)),
                  ("mid", @orm_schema.SqlValue::Int64(mid)),
                  ("ts", @orm_schema.SqlValue::Int64(now_ms)),
                ],
              ),
            )
          }
          ignore(@auth.bump_rbac_revision(tx))
        })
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_assign_menus",
        status=204,
        summary="Replace menu and button permissions granted to a role",
        tags=["system-role"],
        body_schema=@schema.Schema::schema_ref((None : @common.AssignMenusReq?)),
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:assignMenus")],
      ),
    ),
  )

  // POST /system/roles/:id/users
  ignore(
    api.post(
      "/system/roles/:id/users",
      ctx => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let req : @common.BatchUserIdsReq = ctx.json_as()
        if load_role_by_id(auth_ctx.db, rid) is None {
          raise @common.err_not_found("role not found")
        }
        let unique_uids : Array[Int64] = []
        let seen_uids : Map[Int64, Bool] = Map([])
        for uid in req.user_ids {
          if uid <= 0L {
            raise @common.err_bad_request("userId must be positive")
          }
          if !seen_uids.contains(uid) {
            seen_uids[uid] = true
            unique_uids.push(uid)
          }
        }
        let now_ms = auth_ctx.clock.now_ms()
        auth_ctx.db.transaction(tx => {
          if !unique_uids.is_empty() {
            let (placeholders, params) = @orm_query.named_in_params(
              unique_uids,
              prefix="uid",
            )
            let found_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
              tx,
              "SELECT id FROM sys_user WHERE deleted = 0 AND id IN (\{placeholders})",
              params~,
            )
            let found : Map[Int64, Bool] = Map([])
            for r in found_rows {
              let id : Int64 = r.decode_by_name("id")
              found[id] = true
            }
            for uid in unique_uids {
              if !found.contains(uid) {
                raise @common.err_bad_request("user \{uid} not found")
              }
            }
          }
          let ins_prefix = match tx.dialect() {
            @dialect.DialectKind::MySql => "INSERT IGNORE INTO"
            _ => "INSERT OR IGNORE INTO"
          }
          for uid in unique_uids {
            let bind_id = auth_ctx.ids.next_id() catch {
              _ => raise @ciallo.HttpError::internal("failed to generate id")
            }
            ignore(
              @orm_query.raw_exec(
                tx,
                "\{ins_prefix} sys_user_role (id, user_id, role_id, created_at) VALUES (:id, :uid, :rid, :ts)",
                params=[
                  ("id", @orm_schema.SqlValue::Int64(bind_id)),
                  ("uid", @orm_schema.SqlValue::Int64(uid)),
                  ("rid", @orm_schema.SqlValue::Int64(rid)),
                  ("ts", @orm_schema.SqlValue::Int64(now_ms)),
                ],
              ),
            )
          }
          ignore(@auth.bump_rbac_revision(tx))
        })
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_add_users",
        status=204,
        summary="Batch add users to a role",
        tags=["system-role"],
        body_schema=@schema.Schema::schema_ref(
          (None : @common.BatchUserIdsReq?),
        ),
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:assignUsers")],
      ),
    ),
  )

  // DELETE /system/roles/:id/users/:user_id
  ignore(
    api.delete(
      "/system/roles/:id/users/:user_id",
      ctx => {
        let rid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let uid = @common.parse_id_param(
          ctx.param("user_id").unwrap_or(""),
          field="userId",
        )
        auth_ctx.db.transaction(tx => {
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_user_role WHERE role_id = :rid AND user_id = :uid",
              params=[
                ("rid", @orm_schema.SqlValue::Int64(rid)),
                ("uid", @orm_schema.SqlValue::Int64(uid)),
              ],
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
        })
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_role_remove_user",
        status=204,
        summary="Remove a user from a role",
        tags=["system-role"],
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:assignUsers")],
      ),
    ),
  )
}
