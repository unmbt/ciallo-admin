///|
pub let admin_db_key : @ciallo.ContextKey[@orm_query.Db] = @ciallo.ContextKey::new(
  "ciallo.admin.db",
  missing_status=500,
)

///|
pub fn admin_api_info() -> @ciallo.OpenApiInfo {
  @ciallo.OpenApiInfo::OpenApiInfo(
    title="Ciallo Admin Server API",
    version="0.1.0",
    description="Enterprise fullstack admin API built with unmbt/ciallo (REST + RFC 9457 ProblemDetails + camelCase Eden TS)",
  )
}

///|
fn escape_like_literal(raw : StringView) -> String {
  let sb = StringBuilder(capacity=raw.length() + 4)
  for ch in raw {
    if ch == '\\' || ch == '%' || ch == '_' {
      sb.write_char('\\')
    }
    sb.write_char(ch)
  }
  sb.to_string()
}

///|
fn hash_password_argon2id(
  password : String,
  salt : Bytes,
) -> String raise @ciallo.HttpError {
  let hasher = @security.Argon2idHasher::Argon2idHasher()
  hasher.hash_password(password, salt=salt[:]) catch {
    _ => raise @ciallo.HttpError::internal("failed to hash password")
  }
}

///|
/// Initializes core starter tables (`sys_user`, `sys_dict`) for MySQL 5.7/8.0 or SQLite.
pub async fn init_admin_schema(
  db : @orm_query.Db,
) -> Unit raise @codec.DataError {
  match db.dialect() {
    @dialect.DialectKind::MySql => {
      ignore(
        @orm_query.raw_exec(
          db, "CREATE TABLE IF NOT EXISTS `sys_user` (`id` BIGINT AUTO_INCREMENT PRIMARY KEY, `user_name` VARCHAR(64) NOT NULL, `nick_name` VARCHAR(64) NOT NULL, `dept_id` BIGINT NULL, `status` INT NOT NULL DEFAULT 1, `password_hash` VARCHAR(255) NOT NULL, `deleted` BIGINT NOT NULL DEFAULT 0, `created_at` BIGINT NOT NULL DEFAULT 0, `updated_at` BIGINT NOT NULL DEFAULT 0, `created_by` VARCHAR(64) NULL, `updated_by` VARCHAR(64) NULL, UNIQUE KEY `uk_sys_user_name_deleted` (`user_name`, `deleted`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        ),
      )
      ignore(
        @orm_query.raw_exec(
          db, "CREATE TABLE IF NOT EXISTS `sys_dict` (`id` BIGINT AUTO_INCREMENT PRIMARY KEY, `dict_code` VARCHAR(64) NOT NULL, `dict_label` VARCHAR(64) NOT NULL, `dict_value` VARCHAR(64) NOT NULL, `sort_order` INT NOT NULL DEFAULT 0, `created_at` BIGINT NOT NULL DEFAULT 0, `updated_at` BIGINT NOT NULL DEFAULT 0, `created_by` VARCHAR(64) NULL, `updated_by` VARCHAR(64) NULL, UNIQUE KEY `uk_sys_dict_code_value` (`dict_code`, `dict_value`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        ),
      )
    }
    _ => {
      ignore(
        @orm_query.raw_exec(
          db, "CREATE TABLE IF NOT EXISTS sys_user (id INTEGER PRIMARY KEY AUTOINCREMENT, user_name TEXT NOT NULL, nick_name TEXT NOT NULL, dept_id INTEGER, status INTEGER NOT NULL DEFAULT 1, password_hash TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL DEFAULT 0, updated_at INTEGER NOT NULL DEFAULT 0, created_by TEXT, updated_by TEXT, UNIQUE(user_name, deleted));",
        ),
      )
      ignore(
        @orm_query.raw_exec(
          db, "CREATE TABLE IF NOT EXISTS sys_dict (id INTEGER PRIMARY KEY AUTOINCREMENT, dict_code TEXT NOT NULL, dict_label TEXT NOT NULL, dict_value TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL DEFAULT 0, updated_at INTEGER NOT NULL DEFAULT 0, created_by TEXT, updated_by TEXT, UNIQUE(dict_code, dict_value));",
        ),
      )
    }
  }
  // Atomic multi-replica idempotent seeding using ON CONFLICT DO NOTHING / INSERT IGNORE
  let seed_id_gen = @id.UuidV7Generator::UuidV7Generator(now_ms=() => 0L)
  let seed_salt = seed_id_gen.next().as_bytes()
  let hasher = @security.Argon2idHasher::Argon2idHasher()
  let seed_hash = hasher.hash_password("admin-init-locked", salt=seed_salt[:]) catch {
    _ => "$argon2id$locked"
  }
  let seeded_db = db.with_context(
    @orm_query.QueryContext::QueryContext(actor_id="system-seed"),
  )
  let do_nothing = @orm_ast.OnConflict::OnConflict(
    target_columns=[],
    action=@orm_ast.ConflictAction::DoNothing,
  )
  ignore(
    seeded_db.insert(
      @orm_ast.InsertAst::InsertAst(
        table="sys_user",
        columns=["user_name", "nick_name", "dept_id", "status", "password_hash"],
        values=[
          [
            @orm_schema.SqlValue::Text("admin"),
            @orm_schema.SqlValue::Text("Super Admin"),
            @orm_schema.SqlValue::Int64(1L),
            @orm_schema.SqlValue::Int32(1),
            @orm_schema.SqlValue::Text(seed_hash),
          ],
        ],
        on_conflict=do_nothing,
      ),
    ),
  )
  ignore(
    seeded_db.insert(
      @orm_ast.InsertAst::InsertAst(
        table="sys_dict",
        columns=["dict_code", "dict_label", "dict_value", "sort_order"],
        values=[
          [
            @orm_schema.SqlValue::Text("sys_user_status"),
            @orm_schema.SqlValue::Text("Normal"),
            @orm_schema.SqlValue::Text("1"),
            @orm_schema.SqlValue::Int32(1),
          ],
          [
            @orm_schema.SqlValue::Text("sys_user_status"),
            @orm_schema.SqlValue::Text("Disabled"),
            @orm_schema.SqlValue::Text("0"),
            @orm_schema.SqlValue::Int32(2),
          ],
        ],
        on_conflict=do_nothing,
      ),
    ),
  )
}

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
    password_hash: row.decode_by_name("password_hash"),
  }
}

///|
fn row_to_dict_item(
  row : @orm_schema.SqlRow,
) -> @common.DictItem raise @codec.DataError {
  {
    dict_code: row.decode_by_name("dict_code"),
    dict_label: row.decode_by_name("dict_label"),
    dict_value: row.decode_by_name("dict_value"),
    sort_order: row.decode_by_name("sort_order"),
  }
}

///|
fn resolve_actor_id(ctx : @ciallo.Context) -> String {
  match ctx.get_state(@security.principal_key) {
    Some(p) if !p.subject.is_empty() => p.subject
    _ => "dev-admin"
  }
}

///|
pub fn build_admin_app(
  db~ : @orm_query.Db,
  runtime_target~ : String = "native",
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  auth_secret? : Bytes,
) -> @ciallo.App raise @ciallo.AppBuildError {
  let app = @ciallo.App::App(clock~)
    .provide(admin_db_key, db)
    .on_error(@orm_plugin.data_error_mapper)
    .use_bundle(@actuator.ActuatorBundle::ActuatorBundle())

  ignore(
    @security.mount_cors(
      app,
      options=@security.CorsOptions::CorsOptions(
        allowed_origins=[
          "http://localhost:5173", "http://localhost:5174", "http://127.0.0.1:5173",
          "http://127.0.0.1:5174",
        ],
        allowed_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allowed_headers=["Content-Type", "Authorization", "X-CSRF-Token"],
        allow_credentials=true,
      ),
    ),
  )

  let salt_gen = @id.UuidV7Generator::UuidV7Generator(now_ms=() => {
    clock.now_ms()
  })
  let auth_guards : Array[async (@ciallo.Context) -> @http.Response?] = match
    auth_secret {
    Some(secret) if !secret.is_empty() =>
      [@security.jwt_auth_guard(secret~, clock~)]
    _ => []
  }
  let require_bearer = !auth_guards.is_empty()

  let api = @ciallo.App::App(clock~)

  ignore(
    api.get_typed(
      "/system/info",
      ctx => {
        let conn = ctx.state(admin_db_key)
        @common.SystemInfoResp::{
          app_name: "ciallo-admin-server",
          runtime_target,
          db_dialect: @common.dialect_label(conn.dialect()),
          server_time_ms: clock.now_ms(),
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_info_get",
        summary="Get backend runtime and database dialect metadata",
        tags=["system-info"],
      ),
    ),
  )

  ignore(
    api.get_typed(
      "/system/users",
      ctx => {
        let conn = ctx.state(admin_db_key)
        let q : @common.PageQuery = ctx.query_as()
        let page_num = q.page_num.unwrap_or(1)
        let page_size = q.page_size.unwrap_or(20)
        let where_clause : @orm_ast.Expr? = match q.keyword {
          Some(kw) if !kw.trim().is_empty() => {
            let escaped = escape_like_literal(kw.trim())
            let pat = "%\{escaped}%"
            Some(
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_user", name="user_name"),
                op=@orm_ast.BinaryOp::ILike,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(pat)),
              ),
            )
          }
          _ => None
        }
        let page : @schema.Page[@orm_schema.SqlRow] = conn.find_page(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_user",
            soft_delete_col="deleted",
            where_clause?,
            order_by=[
              @orm_ast.OrderBy::{
                expr: @orm_ast.Expr::Column(table="sys_user", name="id"),
                dir: @orm_ast.SortDir::Desc,
              },
            ],
          ),
          page=page_num,
          page_size~,
        )
        let records : Array[@common.UserItem] = []
        for row in page.items {
          records.push(row_to_user_item(row))
        }
        @common.PageResult::{
          page_num,
          page_size,
          total_count: page.total,
          records,
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_page",
        summary="List system users with camelCase pagination",
        tags=["system-user"],
        bearer_auth=require_bearer,
        before_handle=auth_guards,
      ).with_query((None : @common.PageQuery?)),
    ),
  )

  ignore(
    api.post_typed(
      "/system/users",
      status=201,
      (ctx, req : @common.CreateUserReq) => {
        let actor_id = resolve_actor_id(ctx)
        let conn = ctx
          .state(admin_db_key)
          .with_context(@orm_query.QueryContext::QueryContext(actor_id~))
        let dept_val = match req.dept_id {
          Some(d) => @orm_schema.SqlValue::Int64(d)
          None => @orm_schema.SqlValue::Null
        }
        let salt = salt_gen.next().as_bytes()
        let password_hash = hash_password_argon2id(req.password, salt)
        let ins_res = conn.insert(
          @orm_ast.InsertAst::InsertAst(
            table="sys_user",
            columns=[
              "user_name", "nick_name", "dept_id", "status", "password_hash",
            ],
            values=[
              [
                @orm_schema.SqlValue::Text(req.user_name),
                @orm_schema.SqlValue::Text(req.nick_name),
                dept_val,
                @orm_schema.SqlValue::Int32(1),
                @orm_schema.SqlValue::Text(password_hash),
              ],
            ],
          ),
        )
        let new_id = ins_res.last_insert_id.unwrap_or(0L)
        let rows : Array[@orm_schema.SqlRow] = conn.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_user",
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
          raise @ciallo.HttpError::internal("failed to read created user")
        }
        row_to_user_item(rows[0])
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_create",
        summary="Create a new system user",
        tags=["system-user"],
        bearer_auth=require_bearer,
        before_handle=auth_guards,
      ),
    ),
  )

  ignore(
    api.delete(
      "/system/users/:id",
      ctx => {
        let raw_id = ctx.param("id").unwrap_or("")
        let user_id = @string.parse_int64(raw_id) catch {
          _ => raise @ciallo.HttpError::bad_request("invalid user id")
        }
        let actor_id = resolve_actor_id(ctx)
        let conn = ctx
          .state(admin_db_key)
          .with_context(@orm_query.QueryContext::QueryContext(actor_id~))
        let res = conn.delete(
          @orm_ast.DeleteAst::DeleteAst(
            table="sys_user",
            soft_delete_col="deleted",
            where_clause=@orm_ast.Expr::Binary(
              left=@orm_ast.Expr::Column(table="sys_user", name="id"),
              op=@orm_ast.BinaryOp::Eq,
              right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(user_id)),
            ),
          ),
        )
        if res.rows_affected == 0L {
          raise @ciallo.HttpError::not_found("user not found")
        }
        @http.Response::empty(status=204)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_user_delete",
        status=204,
        summary="Soft-delete a system user (deleted = id)",
        tags=["system-user"],
        response_kind=@openapi.ResponseKind::Empty,
        bearer_auth=require_bearer,
        before_handle=auth_guards,
      ),
    ),
  )

  ignore(
    api.get_typed(
      "/system/dicts",
      ctx => {
        let conn = ctx.state(admin_db_key)
        let rows : Array[@orm_schema.SqlRow] = conn.find_all(
          @orm_ast.SelectAst::SelectAst(from_table="sys_dict", order_by=[
            @orm_ast.OrderBy::{
              expr: @orm_ast.Expr::Column(table="sys_dict", name="sort_order"),
              dir: @orm_ast.SortDir::Asc,
            },
          ]),
        )
        let out : Array[@common.DictItem] = []
        for r in rows {
          out.push(row_to_dict_item(r))
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_dict_list",
        summary="List system dictionary items",
        tags=["system-dict"],
        bearer_auth=require_bearer,
        before_handle=auth_guards,
      ),
    ),
  )

  let mounted = app.mount("/api/v1", api)
  ignore(
    mounted.use_bundle(
      @ciallo.OpenApiDocsBundle::OpenApiDocsBundle(
        options=@ciallo.OpenApiDocsOptions::OpenApiDocsOptions(
          info=admin_api_info(),
          spec_path="/openapi.json",
          docs_path="/docs",
        ),
      ),
    ),
  )
  mounted
}
