///|
/// Authorization grant candidate endpoints (`/system/authorization/*`, OpenAPI tag `system-authz` -> `client.systemAuthz.*`).
/// Aligned with `demo-starter`'s `GrantController`:
/// - `GET /system/authorization/menus`: grantable menu & permission tree (`system:role:assignMenus`)
/// - `GET /system/authorization/roles`: grantable roles including disabled roles for echo (`system:user:assignRole`)
/// - `GET /system/authorization/users`: paginated users with optional `roleId` member filter (`system:role:assignUsers`)

///|
fn mount_authz_routes(
  api : @ciallo.App,
  auth_ctx : @auth.AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  // GET /system/authorization/menus
  ignore(
    api.get_typed(
      "/system/authorization/menus",
      ctx => {
        let uid = @auth.current_user_id(ctx)
        let snap = match @auth.load_user_authz(auth_ctx.db, uid) {
          Some(s) => s
          None => raise @common.err_unauthorized("session user not found")
        }
        let all_menus = load_all_menus(auth_ctx.db)
        if snap.is_super_admin {
          return build_menu_tree(all_menus, 0L, None)
        }
        // Non-super-admin can only grant menus within their own granted scope
        let granted_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
          auth_ctx.db,
          "SELECT DISTINCT rm.menu_id FROM sys_role_menu rm INNER JOIN sys_role r ON r.id = rm.role_id INNER JOIN sys_user_role ur ON ur.role_id = r.id WHERE ur.user_id = :uid AND r.deleted = 0 AND r.status = 1",
          params=[("uid", @orm_schema.SqlValue::Int64(uid))],
        )
        let by_id : Map[Int64, @common.MenuItem] = Map([])
        for m in all_menus {
          by_id[m.id] = m
        }
        let included : Map[Int64, Bool] = Map([])
        for row in granted_rows {
          let mut cur : Int64 = row.decode_by_name("menu_id")
          let mut steps = 0
          while cur != 0L && steps <= all_menus.length() + 1 {
            included[cur] = true
            cur = match by_id.get(cur) {
              Some(node) => node.parent_id
              None => 0L
            }
            steps += 1
          }
        }
        build_menu_tree(all_menus, 0L, Some(included))
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_authz_menus",
        summary="Get grantable menu & permission tree for current operator",
        tags=["system-authz"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:assignMenus")],
      ),
    ),
  )

  // GET /system/authorization/roles
  ignore(
    api.get_typed(
      "/system/authorization/roles",
      _ctx => load_all_roles(auth_ctx.db),
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_authz_roles",
        summary="Get assignable roles (including disabled roles for edit echo)",
        tags=["system-authz"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:user:assignRole")],
      ),
    ),
  )

  // GET /system/authorization/users
  ignore(
    api.get_typed(
      "/system/authorization/users",
      ctx => {
        let q : @common.AuthzUserPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let kw_pat = @common.like_contains(q.keyword)
        match q.role_id {
          Some(rid) => {
            let count_sql = match kw_pat {
              Some(_) =>
                "SELECT COUNT(*) AS cnt FROM sys_user u INNER JOIN sys_user_role ur ON ur.user_id = u.id WHERE ur.role_id = :rid AND u.deleted = 0 AND (LOWER(u.user_name) LIKE LOWER(:kw) OR LOWER(u.nick_name) LIKE LOWER(:kw))"
              None =>
                "SELECT COUNT(*) AS cnt FROM sys_user u INNER JOIN sys_user_role ur ON ur.user_id = u.id WHERE ur.role_id = :rid AND u.deleted = 0"
            }
            let list_sql = match kw_pat {
              Some(_) =>
                "SELECT u.id, u.user_name, u.nick_name, u.dept_id, u.status, u.created_at FROM sys_user u INNER JOIN sys_user_role ur ON ur.user_id = u.id WHERE ur.role_id = :rid AND u.deleted = 0 AND (LOWER(u.user_name) LIKE LOWER(:kw) OR LOWER(u.nick_name) LIKE LOWER(:kw)) ORDER BY u.id DESC LIMIT :lim OFFSET :off"
              None =>
                "SELECT u.id, u.user_name, u.nick_name, u.dept_id, u.status, u.created_at FROM sys_user u INNER JOIN sys_user_role ur ON ur.user_id = u.id WHERE ur.role_id = :rid AND u.deleted = 0 ORDER BY u.id DESC LIMIT :lim OFFSET :off"
            }
            let base_params : Array[(String, @orm_schema.SqlValue)] = [
              ("rid", @orm_schema.SqlValue::Int64(rid)),
            ]
            match kw_pat {
              Some(pat) =>
                base_params.push(("kw", @orm_schema.SqlValue::Text(pat)))
              None => ()
            }
            let cnt_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
              auth_ctx.db,
              count_sql,
              params=base_params,
            )
            let total : Int64 = if cnt_rows.is_empty() {
              0L
            } else {
              cnt_rows[0].decode_by_name("cnt")
            }
            let list_params = base_params.copy()
            list_params.push(("lim", @orm_schema.SqlValue::Int32(pg.page_size)))
            list_params.push(("off", @orm_schema.SqlValue::Int32(pg.offset)))
            let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
              auth_ctx.db,
              list_sql,
              params=list_params,
            )
            let records : Array[@common.UserItem] = []
            for r in rows {
              records.push(row_to_user_item(r))
            }
            @common.PageResult::{
              page_num: pg.page_num,
              page_size: pg.page_size,
              total_count: total,
              records,
            }
          }
          None => {
            let where_clause : @orm_ast.Expr? = match kw_pat {
              Some(pat) =>
                Some(
                  @orm_ast.Expr::Or([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_user",
                        name="user_name",
                      ),
                      op=@orm_ast.BinaryOp::ILike,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(pat),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_user",
                        name="nick_name",
                      ),
                      op=@orm_ast.BinaryOp::ILike,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(pat),
                      ),
                    ),
                  ]),
                )
              None => None
            }
            let page : @schema.Page[@orm_schema.SqlRow] = auth_ctx.db.find_page(
              @orm_ast.SelectAst::SelectAst(
                from_table="sys_user",
                columns=user_item_columns(),
                soft_delete_col="deleted",
                where_clause?,
                order_by=[
                  @orm_ast.OrderBy::{
                    expr: @orm_ast.Expr::Column(table="sys_user", name="id"),
                    dir: @orm_ast.SortDir::Desc,
                  },
                ],
              ),
              page=pg.page_num,
              page_size=pg.page_size,
            )
            let records : Array[@common.UserItem] = []
            for r in page.items {
              records.push(row_to_user_item(r))
            }
            @common.PageResult::{
              page_num: pg.page_num,
              page_size: pg.page_size,
              total_count: page.total,
              records,
            }
          }
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_authz_users",
        summary="List manageable users or current members of a role",
        tags=["system-authz"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:role:assignUsers")],
      ).with_query((None : @common.AuthzUserPageQuery?)),
    ),
  )
}
