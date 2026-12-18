///|
/// System User CRUD, status toggle (SafeAuth + kick), password reset (SafeAuth + kick),
/// and role assignment routes (`/system/users/*`, OpenAPI tag `system-user` -> `client.systemUser.*`).

///|
fn row_to_user_item(
  row : @orm_schema.SqlRow,
) -> @common.UserItem raise @codec.DataError {
  {
    user_id: row.decode_by_name("id"),
    user_name: row.decode_by_name("user_name"),
    nick_name: row.decode_by_name("nick_name"),
    dept_id: row.decode_by_name("dept_id"),
    status: row.decode_by_name("status"),
    created_at: row.decode_by_name("created_at"),
    password_hash: "",
  }
}

///|
fn user_item_columns() -> Array[@orm_ast.SelectColumn] {
  [
    @orm_ast.SelectColumn::{
      expr: @orm_ast.Expr::Column(table="sys_user", name="id"),
      alias_: None,
    },
    @orm_ast.SelectColumn::{
      expr: @orm_ast.Expr::Column(table="sys_user", name="user_name"),
      alias_: None,
    },
    @orm_ast.SelectColumn::{
      expr: @orm_ast.Expr::Column(table="sys_user", name="nick_name"),
      alias_: None,
    },
    @orm_ast.SelectColumn::{
      expr: @orm_ast.Expr::Column(table="sys_user", name="dept_id"),
      alias_: None,
    },
    @orm_ast.SelectColumn::{
      expr: @orm_ast.Expr::Column(table="sys_user", name="status"),
      alias_: None,
    },
    @orm_ast.SelectColumn::{
      expr: @orm_ast.Expr::Column(table="sys_user", name="created_at"),
      alias_: None,
    },
  ]
}

///|
async fn fetch_user_role_ids(
  db : @orm_query.Db,
  user_id : Int64,
) -> Array[Int64] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT ur.role_id FROM sys_user_role ur INNER JOIN sys_role r ON r.id = ur.role_id WHERE ur.user_id = :uid AND r.deleted = 0 ORDER BY ur.role_id ASC",
    params=[("uid", @orm_schema.SqlValue::Int64(user_id))],
  )
  let out : Array[Int64] = []
  for r in rows {
    out.push(r.decode_by_name("role_id"))
  }
  out
}

///|
async fn load_user_detail(
  db : @orm_query.Db,
  user_id : Int64,
) -> @common.UserDetailResp? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, user_name, nick_name, avatar, phone, email, gender, status, is_admin, dept_id, remark, created_at, updated_at FROM sys_user WHERE id = :uid AND deleted = 0 LIMIT 1",
    params=[("uid", @orm_schema.SqlValue::Int64(user_id))],
  )
  if rows.is_empty() {
    return None
  }
  let r = rows[0]
  let is_admin_int : Int32 = r.decode_by_name("is_admin")
  let role_ids = fetch_user_role_ids(db, user_id)
  Some({
    id: r.decode_by_name("id"),
    user_name: r.decode_by_name("user_name"),
    nick_name: r.decode_by_name("nick_name"),
    avatar: r.decode_by_name("avatar"),
    phone: r.decode_by_name("phone"),
    email: r.decode_by_name("email"),
    gender: r.decode_by_name("gender"),
    status: r.decode_by_name("status"),
    is_admin: is_admin_int == 1,
    dept_id: r.decode_by_name("dept_id"),
    remark: r.decode_by_name("remark"),
    role_ids,
    created_at: r.decode_by_name("created_at"),
    updated_at: r.decode_by_name("updated_at"),
  })
}

///|
async fn replace_user_roles_tx(
  tx : @orm_query.DbTx,
  auth_ctx : @auth.AuthContext,
  user_id : Int64,
  role_ids : Array[Int64],
) -> Unit raise Error {
  // Deduplicate and batch-verify all target roles exist & are not deleted (avoids N+1)
  let unique_ids : Array[Int64] = []
  let seen : Map[Int64, Bool] = Map([])
  for rid in role_ids {
    if rid <= 0L {
      raise @common.err_bad_request("roleId must be positive")
    }
    if !seen.contains(rid) {
      seen[rid] = true
      unique_ids.push(rid)
    }
  }
  if !unique_ids.is_empty() {
    let (placeholders, params) = @orm_query.named_in_params(
      unique_ids,
      prefix="rid",
    )
    let found_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
      tx,
      "SELECT id FROM sys_role WHERE deleted = 0 AND id IN (\{placeholders})",
      params~,
    )
    let found : Map[Int64, Bool] = Map([])
    for r in found_rows {
      let id : Int64 = r.decode_by_name("id")
      found[id] = true
    }
    for rid in unique_ids {
      if !found.contains(rid) {
        raise @common.err_bad_request("role \{rid} does not exist")
      }
    }
  }
  ignore(
    @orm_query.raw_exec(
      tx,
      "DELETE FROM sys_user_role WHERE user_id = :uid",
      params=[("uid", @orm_schema.SqlValue::Int64(user_id))],
    ),
  )
  let now_ms = auth_ctx.clock.now_ms()
  let ins_prefix = match tx.dialect() {
    @dialect.DialectKind::MySql => "INSERT IGNORE INTO"
    _ => "INSERT OR IGNORE INTO"
  }
  for rid in unique_ids {
    let bind_id = auth_ctx.ids.next_id() catch {
      _ => raise @ciallo.HttpError::internal("failed to generate id")
    }
    ignore(
      @orm_query.raw_exec(
        tx,
        "\{ins_prefix} sys_user_role (id, user_id, role_id, created_at) VALUES (:id, :uid, :rid, :ts)",
        params=[
          ("id", @orm_schema.SqlValue::Int64(bind_id)),
          ("uid", @orm_schema.SqlValue::Int64(user_id)),
          ("rid", @orm_schema.SqlValue::Int64(rid)),
          ("ts", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
  }
  ignore(@auth.bump_rbac_revision(tx))
}

///|
async fn replace_user_roles(
  auth_ctx : @auth.AuthContext,
  user_id : Int64,
  role_ids : Array[Int64],
) -> Unit raise Error {
  auth_ctx.db.transaction(tx => {
    replace_user_roles_tx(tx, auth_ctx, user_id, role_ids)
  })
}

///|
fn and_expr(a : @orm_ast.Expr?, b : @orm_ast.Expr) -> @orm_ast.Expr {
  match a {
    Some(prev) => prev.and_(b)
    None => b
  }
}

///|
fn p_val(v : @orm_schema.SqlValue) -> @orm_ast.Expr {
  @orm_ast.Expr::Param(v)
}

///|
fn eq_id_not_deleted(table : String, id : Int64) -> @orm_ast.Expr {
  @orm_ast.Expr::And([
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="id"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
    ),
    @orm_ast.Expr::Binary(
      left=@orm_ast.Expr::Column(table~, name="deleted"),
      op=@orm_ast.BinaryOp::Eq,
      right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
    ),
  ])
}

///|
fn mount_user_routes(
  api : @ciallo.App,
  auth_ctx : @auth.AuthContext,
) -> Unit raise @ciallo.AppBuildError {
  // GET /system/users
  ignore(
    api.get_typed(
      "/system/users",
      ctx => {
        let q : @common.UserPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @common.like_contains(q.keyword) {
          Some(pat) => {
            let cond = @orm_ast.Expr::Or([
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_user", name="user_name"),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_user", name="nick_name"),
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
              left=@orm_ast.Expr::Column(table="sys_user", name="status"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(st)),
            )
            where_clause = Some(and_expr(where_clause, cond))
          }
          None => ()
        }
        match q.dept_id {
          Some(did) => {
            let cond = @orm_ast.Expr::Binary(
              left=@orm_ast.Expr::Column(table="sys_user", name="dept_id"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(did)),
            )
            where_clause = Some(and_expr(where_clause, cond))
          }
          None => ()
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
        for row in page.items {
          records.push(row_to_user_item(row))
        }
        @common.PageResult::{
          page_num: pg.page_num,
          page_size: pg.page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_page",
        summary="List system users with pagination and filters",
        tags=["system-user"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:user:query")],
      ).with_query((None : @common.UserPageQuery?)),
    ),
  )

  // GET /system/users/:id
  ignore(
    api.get_typed(
      "/system/users/:id",
      ctx => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        match load_user_detail(auth_ctx.db, uid) {
          Some(detail) => detail
          None => raise @common.err_not_found("user not found")
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_get",
        summary="Get system user detail including assigned role IDs",
        tags=["system-user"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:user:query")],
      ),
    ),
  )

  // POST /system/users
  ignore(
    api.post_typed(
      "/system/users",
      status=201,
      (ctx, req : @common.CreateUserReq) => {
        let actor_id = @auth.current_actor_id(ctx)
        let now_ms = auth_ctx.clock.now_ms()
        let conn = @common.db_with_actor(auth_ctx.db, actor_id, now_ms~)
        let new_id = auth_ctx.ids.next_id() catch {
          _ => raise @ciallo.HttpError::internal("failed to generate user id")
        }
        let uname = req.user_name.trim().to_owned()
        let nick = req.nick_name.trim().to_owned()
        if uname.is_empty() || nick.is_empty() {
          raise @common.err_bad_request("userName and nickName cannot be blank")
        }
        let dept_val = match req.dept_id {
          Some(d) => @orm_schema.SqlValue::Int64(d)
          None => @orm_schema.SqlValue::Null
        }
        let pw_hash = @auth.hash_password(req.password, auth_ctx.ids)
        ignore(
          conn.insert(
            @orm_ast.InsertAst::InsertAst(
              table="sys_user",
              columns=[
                "id", "user_name", "nick_name", "dept_id", "status", "is_admin",
                "gender", "password_hash",
              ],
              values=[
                [
                  @orm_schema.SqlValue::Int64(new_id),
                  @orm_schema.SqlValue::Text(uname),
                  @orm_schema.SqlValue::Text(nick),
                  dept_val,
                  @orm_schema.SqlValue::Int32(1),
                  @orm_schema.SqlValue::Int32(0),
                  @orm_schema.SqlValue::Int32(0),
                  @orm_schema.SqlValue::Text(pw_hash),
                ],
              ],
            ),
          ),
        )
        let rows : Array[@orm_schema.SqlRow] = conn.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_user",
            columns=user_item_columns(),
            soft_delete_col="deleted",
            where_clause=@orm_ast.Expr::Binary(
              left=@orm_ast.Expr::Column(table="sys_user", name="id"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(new_id)),
            ),
            limit=1,
          ),
        )
        if rows.is_empty() {
          raise @ciallo.HttpError::internal("failed to load created user")
        }
        row_to_user_item(rows[0])
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_create",
        summary="Create a new system user",
        tags=["system-user"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:user:create")],
      ),
    ),
  )

  // PUT /system/users/:id
  ignore(
    api.put_typed(
      "/system/users/:id",
      (ctx, req : @common.UpdateUserReq) => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let sess = @auth.current_session(ctx)
        let actor_id = @auth.current_actor_id(ctx)
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        let mut status_changed_to_disabled = false
        let next_status = match req.status {
          Some(st) if st != existing.status => {
            if !@auth.has_session_permission(sess, "system:user:changeStatus") {
              raise @common.err_forbidden(
                "missing required permission: system:user:changeStatus",
              )
            }
            if st == 0 && (existing.is_admin || uid == @auth.current_user_id(ctx)) {
              raise @common.err_bad_request(
                "cannot disable super administrator or current user",
              )
            }
            if st == 0 {
              status_changed_to_disabled = true
            }
            st
          }
          _ => existing.status
        }
        match req.role_ids {
          Some(_) =>
            if !@auth.has_session_permission(sess, "system:user:assignRole") {
              raise @common.err_forbidden(
                "missing required permission: system:user:assignRole",
              )
            }
          None => ()
        }
        if status_changed_to_disabled {
          let consumed = auth_ctx.sessions.consume_safe_token(
            sess.token_id[:],
            scope=@auth.default_safe_scope,
          ) catch {
            _ => false
          }
          if !consumed {
            raise @common.err_safe_auth_required()
          }
        }
        let now_ms = auth_ctx.clock.now_ms()
        let conn = @common.db_with_actor(auth_ctx.db, actor_id, now_ms~)
        let opt_str = fn(v : String?) -> @orm_schema.SqlValue {
          match v {
            Some(s) => @orm_schema.SqlValue::Text(s)
            None => @orm_schema.SqlValue::Null
          }
        }
        let dept_val = match req.dept_id {
          Some(d) => @orm_schema.SqlValue::Int64(d)
          None =>
            match existing.dept_id {
              Some(d) => @orm_schema.SqlValue::Int64(d)
              None => @orm_schema.SqlValue::Null
            }
        }
        conn.transaction(tx => {
          ignore(
            tx.update(
              @orm_ast.UpdateAst::UpdateAst(
                table="sys_user",
                assignments=[
                  (
                    "nick_name",
                    p_val(
                      @orm_schema.SqlValue::Text(
                        req.nick_name.trim().to_owned(),
                      ),
                    ),
                  ),
                  ("avatar", p_val(opt_str(req.avatar))),
                  ("phone", p_val(opt_str(req.phone))),
                  ("email", p_val(opt_str(req.email))),
                  (
                    "gender",
                    p_val(
                      @orm_schema.SqlValue::Int32(
                        req.gender.unwrap_or(existing.gender),
                      ),
                    ),
                  ),
                  ("status", p_val(@orm_schema.SqlValue::Int32(next_status))),
                  ("dept_id", p_val(dept_val)),
                  ("remark", p_val(opt_str(req.remark))),
                ],
                where_clause=eq_id_not_deleted("sys_user", uid),
              ),
            ),
          )
          match req.role_ids {
            Some(rids) => replace_user_roles_tx(tx, auth_ctx, uid, rids)
            None => ()
          }
        })
        if status_changed_to_disabled {
          auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
            err =>
              println(
                "[WARN] rbac: failed to revoke sessions for disabled user \{uid}: \{Repr(err)}",
              )
          }
        }
        let rows : Array[@orm_schema.SqlRow] = conn.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_user",
            columns=user_item_columns(),
            soft_delete_col="deleted",
            where_clause=@orm_ast.Expr::Binary(
              left=@orm_ast.Expr::Column(table="sys_user", name="id"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(uid)),
            ),
            limit=1,
          ),
        )
        if rows.is_empty() {
          raise @common.err_not_found("user not found")
        }
        row_to_user_item(rows[0])
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_update",
        summary="Update an existing system user",
        tags=["system-user"],
        bearer_auth=true,
        before_handle=[@security.require_permission("system:user:update")],
      ),
    ),
  )

  // DELETE /system/users/:id (SafeAuth + super-admin & self protection + revoke sessions)
  ignore(
    api.delete(
      "/system/users/:id",
      ctx => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let actor_uid = @auth.current_user_id(ctx)
        if uid == actor_uid {
          raise @common.err_bad_request("cannot delete your own account")
        }
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        if existing.is_admin {
          raise @common.err_bad_request(
            "cannot delete built-in super administrator",
          )
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          actor_uid.to_string(),
          now_ms=auth_ctx.clock.now_ms(),
        )
        let deleted_rows = conn.transaction(tx => {
          let res = tx.delete(
            @orm_ast.DeleteAst::DeleteAst(
              table="sys_user",
              soft_delete_col="deleted",
              where_clause=@orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_user", name="id"),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(uid)),
              ),
            ),
          )
          if res.rows_affected == 0L {
            raise @common.err_not_found("user not found")
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM sys_user_role WHERE user_id = :uid",
              params=[("uid", @orm_schema.SqlValue::Int64(uid))],
            ),
          )
          ignore(@auth.bump_rbac_revision(tx))
          res.rows_affected
        })
        ignore(deleted_rows)
        auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
          err =>
            println(
              "[WARN] rbac: failed to revoke sessions for deleted user \{uid}: \{Repr(err)}",
            )
        }
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_delete",
        status=204,
        summary="Soft-delete a system user (SafeAuth required)",
        tags=["system-user"],
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[
          @security.require_permission("system:user:delete"),
          @security.require_safe_once(scope=@auth.default_safe_scope),
        ],
      ),
    ),
  )

  // PUT /system/users/:id/status (SafeAuth + kick sessions on disable)
  ignore(
    api.put(
      "/system/users/:id/status",
      ctx => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let req : @common.ChangeStatusReq = ctx.json_as()
        let actor_uid = @auth.current_user_id(ctx)
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        if req.status == 0 && (existing.is_admin || uid == actor_uid) {
          raise @common.err_bad_request(
            "cannot disable built-in super administrator or current user",
          )
        }
        let conn = @common.db_with_actor(
          auth_ctx.db,
          actor_uid.to_string(),
          now_ms=auth_ctx.clock.now_ms(),
        )
        ignore(
          conn.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_user",
              assignments=[
                ("status", p_val(@orm_schema.SqlValue::Int32(req.status))),
              ],
              where_clause=eq_id_not_deleted("sys_user", uid),
            ),
          ),
        )
        if req.status == 0 {
          auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
            err =>
              println(
                "[WARN] rbac: failed to revoke sessions for disabled user \{uid}: \{Repr(err)}",
              )
          }
        }
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_change_status",
        status=204,
        summary="Enable or disable a system user (SafeAuth required)",
        tags=["system-user"],
        body_schema=@schema.Schema::schema_ref(
          (None : @common.ChangeStatusReq?),
        ),
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[
          @security.require_permission("system:user:changeStatus"),
          @security.require_safe_once(scope=@auth.default_safe_scope),
        ],
      ),
    ),
  )

  // PUT /system/users/:id/reset-password (SafeAuth + revoke sessions)
  ignore(
    api.put(
      "/system/users/:id/reset-password",
      ctx => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let req : @common.ResetPasswordReq = ctx.json_as()
        let actor_id = @auth.current_actor_id(ctx)
        if load_user_detail(auth_ctx.db, uid) is None {
          raise @common.err_not_found("user not found")
        }
        let pw_hash = @auth.hash_password(req.new_password, auth_ctx.ids)
        let conn = @common.db_with_actor(
          auth_ctx.db,
          actor_id,
          now_ms=auth_ctx.clock.now_ms(),
        )
        ignore(
          conn.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_user",
              assignments=[
                ("password_hash", p_val(@orm_schema.SqlValue::Text(pw_hash))),
              ],
              where_clause=eq_id_not_deleted("sys_user", uid),
            ),
          ),
        )
        auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
          err =>
            println(
              "[WARN] rbac: failed to revoke sessions for password-reset user \{uid}: \{Repr(err)}",
            )
        }
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_reset_password",
        status=204,
        summary="Reset a system user's password and revoke active sessions (SafeAuth required)",
        tags=["system-user"],
        body_schema=@schema.Schema::schema_ref(
          (None : @common.ResetPasswordReq?),
        ),
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[
          @security.require_permission("system:user:resetPwd"),
          @security.require_safe_once(scope=@auth.default_safe_scope),
        ],
      ),
    ),
  )

  // PUT /system/users/:id/roles
  ignore(
    api.put(
      "/system/users/:id/roles",
      ctx => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let req : @common.AssignRolesReq = ctx.json_as()
        if load_user_detail(auth_ctx.db, uid) is None {
          raise @common.err_not_found("user not found")
        }
        replace_user_roles(auth_ctx, uid, req.role_ids)
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_assign_roles",
        status=204,
        summary="Replace role assignments for a system user",
        tags=["system-user"],
        body_schema=@schema.Schema::schema_ref((None : @common.AssignRolesReq?)),
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=true,
        before_handle=[@security.require_permission("system:user:assignRole")],
      ),
    ),
  )
}
