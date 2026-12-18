///|
/// Dictionary Types, Dictionary Items, and Authenticated Lookup REST routes.

///|
fn resolve_actor_id(ctx : @ciallo.Context) -> String {
  match ctx.get(@security.token_session_key) {
    Some(sess) if !sess.subject.is_empty() => sess.subject
    _ =>
      match ctx.get_state(@security.principal_key) {
        Some(p) if !p.subject.is_empty() => p.subject
        _ => "system"
      }
  }
}

///|
fn check_optional_permission(
  ctx : @ciallo.Context,
  perm : String,
  require_auth : Bool,
) -> Unit raise @ciallo.HttpError {
  if !require_auth {
    return
  }
  match ctx.get(@security.token_session_key) {
    Some(sess) =>
      if !sess.permissions.contains(perm) && !sess.permissions.contains("*") {
        raise @common.err_forbidden("missing permission: \{perm}")
      }
    None => raise @common.err_unauthorized("authentication required")
  }
}

///|
fn row_to_dict_type(
  row : @orm_schema.SqlRow,
) -> @common.DictTypeItem raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    parent_id: row.decode_by_name("parent_id"),
    code: row.decode_by_name("code"),
    name: row.decode_by_name("name"),
    structure: row.decode_by_name("structure"),
    status: row.decode_by_name("status"),
    sort_order: row.decode_by_name("sort_order"),
    remark: row.decode_by_name("remark"),
    version: row.decode_by_name("version"),
  }
}

///|
fn row_to_dict_item(
  row : @orm_schema.SqlRow,
) -> DictItemRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    type_id: row.decode_by_name("type_id"),
    parent_id: row.decode_by_name("parent_id"),
    item_value: row.decode_by_name("item_value"),
    label: row.decode_by_name("label"),
    status: row.decode_by_name("status"),
    sort_order: row.decode_by_name("sort_order"),
    remark: row.decode_by_name("remark"),
    version: row.decode_by_name("version"),
  }
}

///|
fn normalize_structure(raw : String) -> String raise @ciallo.HttpError {
  let upper = raw.trim().to_upper().to_owned()
  if upper != "FLAT" && upper != "TREE" {
    raise @common.err_bad_request("structure must be FLAT or TREE")
  }
  upper
}

///|
fn validate_status(status : Int32) -> Int32 raise @ciallo.HttpError {
  if status != 0 && status != 1 {
    raise @common.err_bad_request("status must be 0 or 1")
  }
  status
}

///|
fn validate_trimmed_text(
  raw : String,
  field : String,
  max_len : Int32,
) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() || trimmed.length() > max_len {
    raise @common.err_bad_request(
      "\{field} must be between 1 and \{max_len} characters",
    )
  }
  trimmed
}

///|
fn validate_optional_remark(raw : String?) -> String? raise @ciallo.HttpError {
  match raw {
    None => None
    Some(r) => {
      let trimmed = r.trim().to_owned()
      if trimmed.is_empty() {
        None
      } else if trimmed.length() > 500 {
        raise @common.err_bad_request("remark must be at most 500 characters")
      } else {
        Some(trimmed)
      }
    }
  }
}

///|
fn sql_opt_text(v : String?) -> @orm_schema.SqlValue {
  match v {
    Some(s) => @orm_schema.SqlValue::Text(s)
    None => @orm_schema.SqlValue::Null
  }
}

///|
fn parse_version_query(ctx : @ciallo.Context) -> Int64 raise @ciallo.HttpError {
  let raw = match ctx.query("version") {
    Some(v) => v
    None =>
      raise @common.err_bad_request("missing required query parameter: version")
  }
  @common.parse_id_param(raw, field="version")
}

///|
async fn lock_dict_type_tree(
  tx : @orm_query.DbTx,
) -> Unit raise @codec.DataError {
  let lock_mode : @orm_ast.LockMode? = match tx.dialect() {
    @dialect.DialectKind::MySql => Some(@orm_ast.LockMode::ForUpdate)
    _ => None
  }
  let _ : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_dict_type_tree_lock",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_dict_type_tree_lock", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(1)),
      ),
      lock_mode?,
    ),
  )
}

///|
async fn load_dict_type_by_id(
  tx : @orm_query.DbTx,
  id : Int64,
  for_update~ : Bool = false,
) -> @common.DictTypeItem {
  let lock_mode : @orm_ast.LockMode? = if for_update {
    match tx.dialect() {
      @dialect.DialectKind::MySql => Some(@orm_ast.LockMode::ForUpdate)
      _ => None
    }
  } else {
    None
  }
  let rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_dict_type",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_dict_type", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
      ),
      limit=1,
      lock_mode?,
    ),
  )
  if rows.is_empty() {
    raise @common.err_not_found("dictionary type not found")
  }
  row_to_dict_type(rows[0])
}

///|
async fn load_dict_type_parent_map(
  tx : @orm_query.DbTx,
) -> Map[Int64, Int64] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_dict_type",
      soft_delete_col="deleted",
    ),
  )
  let map : Map[Int64, Int64] = Map([])
  for row in rows {
    let id : Int64 = row.decode_by_name("id")
    let parent_id : Int64 = row.decode_by_name("parent_id")
    map[id] = parent_id
  }
  map
}

///|
async fn load_dict_item_tree(
  db : @orm_query.Db,
  type_id : Int64,
) -> (@common.DictTypeItem, DictItemTree) {
  let type_rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_dict_type",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_dict_type", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(type_id)),
      ),
      limit=1,
    ),
  )
  if type_rows.is_empty() {
    raise @common.err_not_found("dictionary type not found")
  }
  let dtype = row_to_dict_type(type_rows[0])
  let item_rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_dict_item",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_dict_item", name="type_id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(type_id)),
      ),
      order_by=[
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_dict_item", name="sort_order"),
          dir: @orm_ast.SortDir::Asc,
        },
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_dict_item", name="id"),
          dir: @orm_ast.SortDir::Asc,
        },
      ],
    ),
  )
  let items : Array[DictItemRow] = []
  for r in item_rows {
    items.push(row_to_dict_item(r))
  }
  (dtype, DictItemTree::new(items, dtype.status == 1))
}

///|
async fn load_dict_item_tree_tx(
  tx : @orm_query.DbTx,
  type_id : Int64,
  lock_type~ : Bool = true,
) -> (@common.DictTypeItem, DictItemTree) {
  let dtype = load_dict_type_by_id(tx, type_id, for_update=lock_type)
  let item_rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_dict_item",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_dict_item", name="type_id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(type_id)),
      ),
      order_by=[
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_dict_item", name="sort_order"),
          dir: @orm_ast.SortDir::Asc,
        },
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_dict_item", name="id"),
          dir: @orm_ast.SortDir::Asc,
        },
      ],
    ),
  )
  let items : Array[DictItemRow] = []
  for r in item_rows {
    items.push(row_to_dict_item(r))
  }
  (dtype, DictItemTree::new(items, dtype.status == 1))
}

///|
fn filter_dict_items(
  tree : DictItemTree,
  keyword : String?,
  status : Int32?,
  parent_id : Int64?,
  ancestor_id : Int64?,
  effective_only : Bool,
) -> Array[DictItemRow] {
  let kw_lower : String? = match keyword {
    Some(s) => {
      let t = s.trim().to_lower().to_owned()
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    None => None
  }
  let desc_set : Map[Int64, Bool]? = match ancestor_id {
    Some(anc) if anc > 0L => Some(tree.descendants(anc))
    _ => None
  }
  let out : Array[DictItemRow] = []
  for row in tree.rows {
    if effective_only && !tree.effective(row.id) {
      continue
    }
    match status {
      Some(st) if row.status != st => continue
      _ => ()
    }
    match parent_id {
      Some(pid) if row.parent_id != pid => continue
      _ => ()
    }
    match desc_set {
      Some(ds) if !ds.contains(row.id) => continue
      _ => ()
    }
    match kw_lower {
      Some(kw) =>
        if !row.label.to_lower().contains(kw) &&
          !row.item_value.to_lower().contains(kw) {
          continue
        }
      None => ()
    }
    out.push(row)
  }
  out
}

///|
fn[T] slice_page(
  all : Array[T],
  page : @common.NormalizedPage,
) -> @common.PageResult[T] {
  let total = all.length().to_int64()
  let records : Array[T] = []
  let start = page.offset
  let end = if start + page.page_size > all.length() {
    all.length()
  } else {
    start + page.page_size
  }
  if start < all.length() {
    for i in start..<end {
      records.push(all[i])
    }
  }
  {
    page_num: page.page_num,
    page_size: page.page_size,
    total_count: total,
    records,
  }
}

///|
fn next_snowflake_id(
  id_factory : @common.IdFactory,
) -> Int64 raise @ciallo.HttpError {
  id_factory.next_id() catch {
    _ => raise @ciallo.HttpError::internal("failed to generate snowflake id")
  }
}

///|
/// Mounts all Dictionary Type, Dictionary Item, and Dictionary Lookup routes onto `api`
/// (mounted under `/api/v1` in `admin-server/app.mbt`).

///|
pub(all) struct DictContext {
  db : @orm_query.Db
  id_factory : @common.IdFactory
  clock : &@ciallo.Clock
  require_auth : Bool
}

///|
pub fn DictContext::DictContext(
  db~ : @orm_query.Db,
  id_factory~ : @common.IdFactory,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  require_auth~ : Bool = true,
) -> DictContext {
  { db, id_factory, clock, require_auth, }
}

///|
pub fn mount_dict_routes(
  api : @ciallo.App,
  dict_ctx : DictContext,
) -> Unit raise @ciallo.AppBuildError {
  let db = dict_ctx.db
  let id_factory = dict_ctx.id_factory
  let clock = dict_ctx.clock
  let require_auth = dict_ctx.require_auth
  let guards : Array[async (@ciallo.Context) -> @http.Response?] = if require_auth {
    [@security.require_authenticated()]
  } else {
    []
  }
  ignore(
    api.guard_group(bearer_auth=require_auth, before_handle=guards, api => {
      // === Tag: system-dict-type ===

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
                    expr: @orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="id",
                    ),
                    dir: @orm_ast.SortDir::Asc,
                  },
                ],
              ),
            )
            let out : Array[@common.DictTypeItem] = []
            for r in rows {
              out.push(row_to_dict_type(r))
            }
            out
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_dict_type_list",
            summary="List all dictionary types ordered by sortOrder",
            tags=["system-dict-type"],
            bearer_auth=require_auth,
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
            let q : @common.DictTypePageQuery = ctx.query_as()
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
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int32(st),
                      ),
                    ),
                  ),
                )
              None => ()
            }
            match @common.like_contains(q.keyword) {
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
                        right=@orm_ast.Expr::Param(
                          @orm_schema.SqlValue::Text(pat),
                        ),
                      ),
                      @orm_ast.Expr::Binary(
                        left=@orm_ast.Expr::Column(
                          table="sys_dict_type",
                          name="code",
                        ),
                        op=@orm_ast.BinaryOp::ILike,
                        right=@orm_ast.Expr::Param(
                          @orm_schema.SqlValue::Text(pat),
                        ),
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
                    expr: @orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="id",
                    ),
                    dir: @orm_ast.SortDir::Asc,
                  },
                ],
              ),
              page=pg.page_num,
              page_size=pg.page_size,
            )
            let records : Array[@common.DictTypeItem] = []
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-type:query", require_auth,
            ),
          ).with_query((None : @common.DictTypePageQuery?)),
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
            bearer_auth=require_auth,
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
          (ctx, req : @common.CreateDictTypeReq) => {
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-type:create", require_auth,
            ),
          ),
        ),
      )

      // 5. PUT /system/dict-types/:id
      ignore(
        api.put_typed(
          "/system/dict-types/:id",
          (ctx, req : @common.UpdateDictTypeReq) => {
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
                      @orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(next_parent),
                      ),
                    ),
                    (
                      "name",
                      @orm_ast.Expr::Param(@orm_schema.SqlValue::Text(name)),
                    ),
                    (
                      "sort_order",
                      @orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int32(next_sort),
                      ),
                    ),
                    ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
                  ],
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_type",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_type",
                        name="deleted",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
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
            bearer_auth=require_auth,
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
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_type",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_type",
                        name="deleted",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-type:changeStatus", require_auth,
            ),
          ),
        ),
      )

      // 7. DELETE /system/dict-types/:id?version=...
      ignore(
        api.delete(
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
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_type",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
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
            @http.Response::empty(status=204)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_dict_type_delete",
            status=204,
            summary="Soft-delete an unreferenced dictionary type",
            tags=["system-dict-type"],
            response_kind=@openapi.ResponseKind::Empty,
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-type:delete", require_auth,
            ),
          ),
        ),
      )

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
            bearer_auth=require_auth,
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
            let q : @common.DictItemPageQuery = ctx.query_as()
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-item:query", require_auth,
            ),
          ).with_query((None : @common.DictItemPageQuery?)),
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
            bearer_auth=require_auth,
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-item:query", require_auth,
            ),
          ),
        ),
      )

      // 12. POST /system/dict-types/:id/items
      ignore(
        api.post_typed(
          "/system/dict-types/:id/items",
          status=201,
          (ctx, req : @common.CreateDictItemReq) => {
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
                  raise @common.err_not_found(
                    "parent dictionary item not found",
                  )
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
                    "id", "type_id", "parent_id", "item_value", "label", "status",
                    "sort_order", "remark", "version",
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-item:create", require_auth,
            ),
          ),
        ),
      )

      // 13. PUT /system/dict-types/:id/items/:item_id
      ignore(
        api.put_typed(
          "/system/dict-types/:id/items/:item_id",
          (ctx, req : @common.UpdateDictItemReq) => {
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
                      @orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int32(next_sort),
                      ),
                    ),
                    ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
                  ],
                  where_clause=@orm_ast.Expr::And([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_item",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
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
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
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
            bearer_auth=require_auth,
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
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_item",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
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
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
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
            bearer_auth=require_auth,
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
              if req.parent_id == id ||
                tree.descendants(id).contains(req.parent_id) {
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
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_item",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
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
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(0L),
                      ),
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
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-item:move", require_auth,
            ),
          ),
        ),
      )

      // 16. DELETE /system/dict-types/:id/items/:item_id?version=...
      ignore(
        api.delete(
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
                      left=@orm_ast.Expr::Column(
                        table="sys_dict_item",
                        name="id",
                      ),
                      op=@orm_ast.BinaryOp::Eq,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Int64(id),
                      ),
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
            @http.Response::empty(status=204)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="system_dict_item_delete",
            status=204,
            summary="Soft-delete an unreferenced dictionary item",
            tags=["system-dict-item"],
            response_kind=@openapi.ResponseKind::Empty,
            bearer_auth=require_auth,
            before_handle=@common.perm_guards(
              "system:dict-item:delete", require_auth,
            ),
          ),
        ),
      )

      // === Tag: lookup ===

      // 17. GET /lookup/dictionaries/by-code/:code
      ignore(
        api.get_typed(
          "/lookup/dictionaries/by-code/:code",
          ctx => {
            let code = validate_trimmed_text(
              ctx.require_param("code"),
              "code",
              64,
            )
            let q : @common.LookupPageQuery = ctx.query_as()
            let pg = @common.normalize_page(q.page_num, q.page_size)
            let type_rows : Array[@orm_schema.SqlRow] = db.find_all(
              @orm_ast.SelectAst::SelectAst(
                from_table="sys_dict_type",
                soft_delete_col="deleted",
                where_clause=@orm_ast.Expr::And([
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="code",
                    ),
                    op=@orm_ast.BinaryOp::Eq,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(code)),
                  ),
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="status",
                    ),
                    op=@orm_ast.BinaryOp::Eq,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(1)),
                  ),
                ]),
                limit=1,
              ),
            )
            if type_rows.is_empty() {
              return @common.PageResult::{
                page_num: pg.page_num,
                page_size: pg.page_size,
                total_count: 0L,
                records: [],
              }
            }
            let dtype = row_to_dict_type(type_rows[0])
            let (_dt, tree) = load_dict_item_tree(db, dtype.id)
            let items = filter_dict_items(
              tree,
              q.keyword,
              None,
              q.parent_id,
              None,
              true,
            ).map(r => r.to_lookup())
            slice_page(items, pg)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="lookup_dict_by_code_page",
            summary="Page effective dictionary options by type code",
            tags=["lookup"],
            bearer_auth=require_auth,
            before_handle=[],
          ).with_query((None : @common.LookupPageQuery?)),
        ),
      )

      // 18. POST /lookup/dictionaries/by-codes (batch lookup by type codes)
      ignore(
        api.post_typed(
          "/lookup/dictionaries/by-codes",
          (_ctx, codes : Array[String]) => {
            if codes.length() > 100 {
              raise @common.err_bad_request(
                "at most 100 dictionary codes allowed",
              )
            }
            let result : Map[String, Json] = Map([])
            let unique_codes : Array[String] = []
            for raw in codes {
              let c = raw.trim().to_owned()
              if !c.is_empty() && !result.contains(c) {
                result[c] = Json::array([])
                unique_codes.push(c)
              }
            }
            if unique_codes.is_empty() {
              return Json::object(result)
            }
            let code_vals = unique_codes.map(c => @orm_schema.SqlValue::Text(c))
            let type_rows : Array[@orm_schema.SqlRow] = db.find_all(
              @orm_ast.SelectAst::SelectAst(
                from_table="sys_dict_type",
                soft_delete_col="deleted",
                where_clause=@orm_ast.Expr::And([
                  @orm_ast.Expr::InList(
                    expr=@orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="code",
                    ),
                    values=code_vals,
                    negated=false,
                  ),
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_dict_type",
                      name="status",
                    ),
                    op=@orm_ast.BinaryOp::Eq,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(1)),
                  ),
                ]),
              ),
            )
            for tr in type_rows {
              let dtype = row_to_dict_type(tr)
              let (_dt, tree) = load_dict_item_tree(db, dtype.id)
              let opts : Array[Json] = []
              for r in tree.rows {
                if tree.effective(r.id) {
                  opts.push(r.to_lookup().to_json())
                }
              }
              result[dtype.code] = Json::array(opts)
            }
            Json::object(result)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="lookup_dict_by_codes",
            summary="Batch lookup effective dictionary options by type codes",
            tags=["lookup"],
            bearer_auth=require_auth,
            before_handle=[],
          ),
        ),
      )

      // 19. GET /lookup/dictionaries/:type_id
      ignore(
        api.get_typed(
          "/lookup/dictionaries/:type_id",
          ctx => {
            let type_id = @common.parse_id_param(
              ctx.require_param("type_id"),
              field="type_id",
            )
            let q : @common.LookupPageQuery = ctx.query_as()
            let pg = @common.normalize_page(q.page_num, q.page_size)
            let (_dtype, tree) = load_dict_item_tree(db, type_id)
            let items = filter_dict_items(
              tree,
              q.keyword,
              None,
              q.parent_id,
              None,
              true,
            ).map(r => r.to_lookup())
            slice_page(items, pg)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="lookup_dict_by_id_page",
            summary="Page effective dictionary options by type ID",
            tags=["lookup"],
            bearer_auth=require_auth,
            before_handle=[],
          ).with_query((None : @common.LookupPageQuery?)),
        ),
      )

      // 20. POST /lookup/dictionaries/:type_id/resolve
      ignore(
        api.post_typed(
          "/lookup/dictionaries/:type_id/resolve",
          (ctx, req : @common.BatchIdsReq) => {
            let type_id = @common.parse_id_param(
              ctx.require_param("type_id"),
              field="type_id",
            )
            if req.ids.is_empty() || req.ids.length() > 100 {
              raise @common.err_bad_request(
                "ids must contain between 1 and 100 items",
              )
            }
            let wanted : Map[Int64, Bool] = Map([])
            for id in req.ids {
              if id <= 0L {
                raise @common.err_bad_request(
                  "all ids must be positive integers",
                )
              }
              wanted[id] = true
            }
            let (_dtype, tree) = load_dict_item_tree(db, type_id)
            let out : Array[@common.DictLookupItem] = []
            for r in tree.rows {
              if wanted.contains(r.id) && tree.effective(r.id) {
                out.push(r.to_lookup())
              }
            }
            out
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="lookup_dict_resolve",
            summary="Batch resolve effective dictionary items by IDs",
            tags=["lookup"],
            bearer_auth=require_auth,
            before_handle=[],
          ),
        ),
      )
    }),
  )
}
