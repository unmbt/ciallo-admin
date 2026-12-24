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
) -> UserDetailResp? raise @codec.DataError {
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
  actor_uid : Int64,
  actor_snap : @auth.UserAuthzSnapshot,
  user_id : Int64,
  target_user_is_admin : Bool,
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
  ensure_operator_can_manage_user_tx(
    tx, actor_uid, actor_snap, user_id, target_user_is_admin,
  )
  ensure_operator_can_assign_roles_tx(
    tx, actor_uid, actor_snap, target_user_is_admin, unique_ids,
  )
  ignore(
    @orm_query.raw_exec(tx, "DELETE FROM sys_user_role WHERE user_id = :uid", params=[
      ("uid", @orm_schema.SqlValue::Int64(user_id)),
    ]),
  )
  let now_ms = auth_ctx.clock.now_ms()
  let rows : Array[Array[@orm_schema.SqlValue]] = Array(
    capacity=unique_ids.length(),
  )
  for rid in unique_ids {
    let bind_id = auth_ctx.ids.next_id() catch {
      _ => raise @ciallo.HttpError::internal("failed to generate id")
    }
    rows.push([
      @orm_schema.SqlValue::Int64(bind_id),
      @orm_schema.SqlValue::Int64(user_id),
      @orm_schema.SqlValue::Int64(rid),
      @orm_schema.SqlValue::Int64(now_ms),
    ])
  }
  ignore(
    @common.insert_ignore_exec(
      tx,
      table="sys_user_role",
      columns=["id", "user_id", "role_id", "created_at"],
      rows~,
    ),
  )
  ignore(@auth.bump_rbac_revision(tx))
}

///|
async fn replace_user_roles(
  auth_ctx : @auth.AuthContext,
  actor_uid : Int64,
  actor_snap : @auth.UserAuthzSnapshot,
  user_id : Int64,
  target_user_is_admin : Bool,
  role_ids : Array[Int64],
) -> Unit raise Error {
  auth_ctx.db.transaction(tx => {
    replace_user_roles_tx(
      tx, auth_ctx, actor_uid, actor_snap, user_id, target_user_is_admin, role_ids,
    )
  })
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
fn validate_user_status(status : Int32) -> Unit raise @ciallo.HttpError {
  if status != 0 && status != 1 {
    raise @ciallo.HttpError::custom(
      status=422,
      code="INVALID_STATUS",
      message="status must be 0 (disabled) or 1 (enabled)",
    )
  }
}

///|
fn ensure_can_change_user_status(
  is_admin~ : Bool,
  uid : Int64,
  actor_uid : Int64,
  next_status : Int32,
) -> Bool raise @ciallo.HttpError {
  validate_user_status(next_status)
  let is_disabling = next_status != 1
  if is_disabling && (is_admin || uid == actor_uid) {
    raise @common.err_bad_request(
      "cannot disable built-in super administrator or current user",
    )
  }
  is_disabling
}

///|
async fn consume_safe_auth_or_raise(
  auth_ctx : @auth.AuthContext,
  sess : @security.TokenSessionRecord,
) -> Unit raise @ciallo.HttpError {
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
        let q : UserPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let mut where_clause : @orm_ast.Expr? = None
        match @orm_ast.like_contains(q.keyword) {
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
            where_clause = Some(@common.and_expr(where_clause, cond))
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
            where_clause = Some(@common.and_expr(where_clause, cond))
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
            where_clause = Some(@common.and_expr(where_clause, cond))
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
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:user:query")],
      ).with_query((None : UserPageQuery?)),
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
        security=[@ciallo.bearer_security()],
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
        if req.password.trim().is_empty() {
          raise @common.err_bad_request("password cannot be blank")
        }
        let dept_val = match req.dept_id {
          Some(d) => @orm_schema.SqlValue::Int64(d)
          None => @orm_schema.SqlValue::Null
        }
        let pw_hash = @auth.hash_password(req.password)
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
          ) catch {
            @codec.DataError::UniqueViolation(..) =>
              raise @common.err_conflict(
                "userName '\{uname}' already exists",
                code="USER_NAME_EXISTS",
              )
            err => raise err
          },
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
        security=[@ciallo.bearer_security()],
        before_handle=@common.with_optional_guard(
          [@security.require_permission("system:user:create")],
          auth_ctx.repeat_guard,
        ),
      ),
    ),
  )

  // PUT /system/users/:id
  ignore(
    api.put_typed(
      "/system/users/:id",
      (ctx, req : UpdateUserReq) => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let sess = @auth.current_session(ctx)
        let actor_id = @auth.current_actor_id(ctx)
        let (actor_uid, actor_snap) = load_operator_authz(auth_ctx.db, ctx)
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        if existing.is_admin && !actor_snap.is_super_admin {
          raise @common.err_forbidden(
            "only super administrator can modify super administrator account",
          )
        }
        let mut status_changed_to_disabled = false
        let next_status = match req.status {
          Some(st) => {
            validate_user_status(st)
            if st != existing.status {
              if !@auth.has_session_permission(sess, "system:user:changeStatus") {
                raise @common.err_forbidden(
                  "missing required permission: system:user:changeStatus",
                )
              }
              if ensure_can_change_user_status(
                  is_admin=existing.is_admin,
                  uid,
                  actor_uid,
                  st,
                ) {
                status_changed_to_disabled = true
              }
              st
            } else {
              existing.status
            }
          }
          None => existing.status
        }
        let next_nick = req.nick_name.trim().to_owned()
        if next_nick.is_empty() {
          raise @common.err_bad_request("nickName cannot be blank")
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
        let now_ms = auth_ctx.clock.now_ms()
        let conn = @common.db_with_actor(auth_ctx.db, actor_id, now_ms~)
        let dept_val = match req.dept_id {
          Some(d) => @orm_schema.SqlValue::Int64(d)
          None =>
            match existing.dept_id {
              Some(d) => @orm_schema.SqlValue::Int64(d)
              None => @orm_schema.SqlValue::Null
            }
        }
        conn.transaction(tx => {
          ensure_operator_can_manage_user_tx(
            tx,
            actor_uid,
            actor_snap,
            uid,
            existing.is_admin,
          )
          ignore(
            tx.update(
              @orm_ast.UpdateAst::UpdateAst(
                table="sys_user",
                assignments=[
                  ("nick_name", p_val(@orm_schema.SqlValue::Text(next_nick))),
                  (
                    "avatar",
                    p_val(@common.merge_opt_text(req.avatar, existing.avatar)),
                  ),
                  (
                    "phone",
                    p_val(@common.merge_opt_text(req.phone, existing.phone)),
                  ),
                  (
                    "email",
                    p_val(@common.merge_opt_text(req.email, existing.email)),
                  ),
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
                  (
                    "remark",
                    p_val(@common.merge_opt_text(req.remark, existing.remark)),
                  ),
                ],
                where_clause=eq_id_not_deleted("sys_user", uid),
              ),
            ),
          )
          match req.role_ids {
            Some(rids) =>
              replace_user_roles_tx(
                tx,
                auth_ctx,
                actor_uid,
                actor_snap,
                uid,
                existing.is_admin,
                rids,
              )
            None => ()
          }
          // Consume one-time SafeAuth token only after all DB checks & mutations succeed;
          // raising here rolls back the SQL transaction atomically.
          if status_changed_to_disabled {
            consume_safe_auth_or_raise(auth_ctx, sess)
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
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:user:update")],
      ),
    ),
  )

  // DELETE /system/users/:id (SafeAuth + super-admin & self protection + revoke sessions)
  ignore(
    api.delete_no_content(
      "/system/users/:id",
      ctx => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let (actor_uid, actor_snap) = load_operator_authz(auth_ctx.db, ctx)
        if uid == actor_uid {
          raise @common.err_bad_request("cannot delete your own account")
        }
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        if existing.is_admin {
          if !actor_snap.is_super_admin {
            raise @common.err_forbidden(
              "only super administrator can manage super administrator account",
            )
          }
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
          ensure_operator_can_manage_user_tx(
            tx,
            actor_uid,
            actor_snap,
            uid,
            existing.is_admin,
          )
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
          consume_safe_auth_or_raise(auth_ctx, @auth.current_session(ctx))
          res.rows_affected
        })
        ignore(deleted_rows)
        auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
          err =>
            println(
              "[WARN] rbac: failed to revoke sessions for deleted user \{uid}: \{Repr(err)}",
            )
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_delete",
        summary="Soft-delete a system user (SafeAuth required)",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:user:delete")],
      ),
    ),
  )

  // PUT /system/users/:id/status (SafeAuth + kick sessions on disable)
  ignore(
    api.put_no_content_typed(
      "/system/users/:id/status",
      (ctx, req : @common.ChangeStatusReq) => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let sess = @auth.current_session(ctx)
        let (actor_uid, actor_snap) = load_operator_authz(auth_ctx.db, ctx)
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        if existing.is_admin && !actor_snap.is_super_admin {
          raise @common.err_forbidden(
            "only super administrator can manage super administrator account",
          )
        }
        let is_disabling = ensure_can_change_user_status(
          is_admin=existing.is_admin,
          uid,
          actor_uid,
          req.status,
        )
        let conn = @common.db_with_actor(
          auth_ctx.db,
          actor_uid.to_string(),
          now_ms=auth_ctx.clock.now_ms(),
        )
        conn.transaction(tx => {
          ensure_operator_can_manage_user_tx(
            tx,
            actor_uid,
            actor_snap,
            uid,
            existing.is_admin,
          )
          ignore(
            tx.update(
              @orm_ast.UpdateAst::UpdateAst(
                table="sys_user",
                assignments=[
                  ("status", p_val(@orm_schema.SqlValue::Int32(req.status))),
                ],
                where_clause=eq_id_not_deleted("sys_user", uid),
              ),
            ),
          )
          consume_safe_auth_or_raise(auth_ctx, sess)
        })
        if is_disabling {
          auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
            err =>
              println(
                "[WARN] rbac: failed to revoke sessions for disabled user \{uid}: \{Repr(err)}",
              )
          }
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_change_status",
        summary="Enable or disable a system user (SafeAuth required)",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:user:changeStatus")],
      ),
    ),
  )

  // PUT /system/users/:id/reset-password (SafeAuth + revoke sessions)
  ignore(
    api.put_no_content_typed(
      "/system/users/:id/reset-password",
      (ctx, req : ResetPasswordReq) => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let sess = @auth.current_session(ctx)
        let actor_id = @auth.current_actor_id(ctx)
        let (actor_uid, actor_snap) = load_operator_authz(auth_ctx.db, ctx)
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        if existing.is_admin && !actor_snap.is_super_admin {
          raise @common.err_forbidden(
            "only super administrator can reset super administrator password",
          )
        }
        let pwd = req.new_password
        if pwd.trim().is_empty() || pwd.length() < 8 || pwd.length() > 128 {
          raise @common.err_bad_request(
            "newPassword must be between 8 and 128 non-blank characters",
          )
        }
        let pw_hash = @auth.hash_password(pwd)
        let conn = @common.db_with_actor(
          auth_ctx.db,
          actor_id,
          now_ms=auth_ctx.clock.now_ms(),
        )
        conn.transaction(tx => {
          ensure_operator_can_manage_user_tx(
            tx,
            actor_uid,
            actor_snap,
            uid,
            existing.is_admin,
          )
          ignore(
            tx.update(
              @orm_ast.UpdateAst::UpdateAst(
                table="sys_user",
                assignments=[
                  ("password_hash", p_val(@orm_schema.SqlValue::Text(pw_hash))),
                ],
                where_clause=eq_id_not_deleted("sys_user", uid),
              ),
            ),
          )
          consume_safe_auth_or_raise(auth_ctx, sess)
        })
        auth_ctx.sessions.revoke_subject(uid.to_string()[:]) catch {
          err =>
            println(
              "[WARN] rbac: failed to revoke sessions for password-reset user \{uid}: \{Repr(err)}",
            )
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_reset_password",
        summary="Reset a system user's password and revoke active sessions (SafeAuth required)",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:user:resetPwd")],
      ),
    ),
  )

  // PUT /system/users/:id/roles
  ignore(
    api.put_no_content_typed(
      "/system/users/:id/roles",
      (ctx, req : AssignRolesReq) => {
        let uid = @common.parse_id_param(ctx.param("id").unwrap_or(""))
        let (actor_uid, actor_snap) = load_operator_authz(auth_ctx.db, ctx)
        let existing = match load_user_detail(auth_ctx.db, uid) {
          Some(u) => u
          None => raise @common.err_not_found("user not found")
        }
        replace_user_roles(
          auth_ctx,
          actor_uid,
          actor_snap,
          uid,
          existing.is_admin,
          req.role_ids,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_assign_roles",
        summary="Replace role assignments for a system user",
        security=[@ciallo.bearer_security()],
        before_handle=[@security.require_permission("system:user:assignRole")],
      ),
    ),
  )
}
