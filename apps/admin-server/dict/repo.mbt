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
) -> DictTypeItem raise @codec.DataError {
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
) -> DictTypeItem {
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
) -> (DictTypeItem, DictItemTree) {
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
) -> (DictTypeItem, DictItemTree) {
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
