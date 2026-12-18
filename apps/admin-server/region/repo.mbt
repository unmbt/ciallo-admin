///|
/// Administrative Region CRUD, Closure-backed Queries, Lookup, and Streaming Import routes.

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
fn resolve_actor_numeric_id(ctx : @ciallo.Context) -> Int64 {
  let raw = resolve_actor_id(ctx)
  @string.parse_int64(raw) catch {
    _ => 1L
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
fn parse_version_query(ctx : @ciallo.Context) -> Int64 raise @ciallo.HttpError {
  let raw = match ctx.query("version") {
    Some(v) => v
    None =>
      raise @common.err_bad_request("missing required query parameter: version")
  }
  @common.parse_id_param(raw, field="version")
}

///|
async fn load_region_row_by_id(db : @orm_query.Db, id : Int64) -> RegionRow {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_region", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
      ),
      limit=1,
    ),
  )
  if rows.is_empty() {
    raise @common.err_not_found("region not found")
  }
  decode_region_row(rows[0])
}

///|
async fn load_region_row_tx(tx : @orm_query.DbTx, id : Int64) -> RegionRow {
  let rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_region", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(id)),
      ),
      limit=1,
    ),
  )
  if rows.is_empty() {
    raise @common.err_not_found("region not found")
  }
  decode_region_row(rows[0])
}

///|
fn filter_region_items(
  items : Array[RegionItem],
  keyword : String?,
  status : Int32?,
  parent_id : Int64?,
  descendant_ids : Map[Int64, Bool]?,
  effective_only : Bool,
) -> Array[RegionItem] {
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
  let out : Array[RegionItem] = []
  for it in items {
    if effective_only && !it.effective {
      continue
    }
    match status {
      Some(st) if it.status != st => continue
      _ => ()
    }
    match parent_id {
      Some(pid) if it.parent_id != pid => continue
      _ => ()
    }
    match descendant_ids {
      Some(ds) if !ds.contains(it.id) => continue
      _ => ()
    }
    match kw_lower {
      Some(kw) =>
        if !it.name.to_lower().contains(kw) && !it.code.to_lower().contains(kw) {
          continue
        }
      None => ()
    }
    out.push(it)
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
async fn load_all_enriched_regions(
  db : @orm_query.Db,
) -> Array[RegionItem] raise @codec.DataError {
  let sql_rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
      order_by=[
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_region", name="sort_order"),
          dir: @orm_ast.SortDir::Asc,
        },
        @orm_ast.OrderBy::{
          expr: @orm_ast.Expr::Column(table="sys_region", name="id"),
          dir: @orm_ast.SortDir::Asc,
        },
      ],
    ),
  )
  let rows : Array[RegionRow] = []
  for r in sql_rows {
    rows.push(decode_region_row(r))
  }
  enrich_region_items(db, rows)
}

///|
async fn load_closure_descendants(
  db : @orm_query.Db,
  ancestor_id : Int64,
) -> Map[Int64, Bool] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT descendant_id FROM sys_region_closure WHERE ancestor_id = :anc",
    params=[("anc", @orm_schema.SqlValue::Int64(ancestor_id))],
  )
  let out : Map[Int64, Bool] = Map([])
  for r in rows {
    let did : Int64 = r.decode_by_name("descendant_id")
    out[did] = true
  }
  out
}

///|
/// Mounts all Administrative Region CRUD, Lookup, and Streaming CSV/XLSX Import routes onto `api`
/// (mounted under `/api/v1` in `admin-server/app.mbt`).

///|
pub(all) struct RegionContext {
  db : @orm_query.Db
  id_factory : @common.IdFactory
  clock : &@ciallo.Clock
  require_auth : Bool
}
