///|
/// Administrative region validation rules and `sys_region_closure` maintenance helpers.

///|
let max_region_depth : Int32 = 5

///|
fn is_ascii_digits(s : StringView) -> Bool {
  if s.is_empty() {
    return false
  }
  for ch in s {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
/// Validates region code length and digits against level (1..3 -> 6 digits, 4 -> 9 digits, 5 -> 12 digits).
pub fn validate_region_code(
  code : StringView,
  level : Int32,
) -> String raise @ciallo.HttpError {
  if level < 1 || level > 5 {
    raise @common.err_bad_request("region level must be between 1 and 5")
  }
  let expected_len = if level <= 3 { 6 } else if level == 4 { 9 } else { 12 }
  let trimmed = code.trim().to_owned()
  if trimmed.length() != expected_len || !is_ascii_digits(trimmed) {
    raise @common.err_bad_request(
      "region code '\{trimmed}' must be \{expected_len} ASCII digits for level \{level}",
    )
  }
  trimmed
}

///|
/// Validates parent-child level relationship (supports direct-administered municipalities/counties).
pub fn validate_region_parent(
  level : Int32,
  parent_level : Int32?,
) -> Unit raise @ciallo.HttpError {
  let valid = match parent_level {
    None => level == 1
    Some(1) => level == 2 || level == 3
    Some(2) => level == 3 || level == 4
    Some(3) => level == 4
    Some(4) => level == 5
    _ => false
  }
  if !valid {
    raise @common.err_bad_request(
      "invalid region parent-child level relationship",
    )
  }
}

///|
fn validate_region_status(status : Int32) -> Int32 raise @ciallo.HttpError {
  if status != 0 && status != 1 {
    raise @common.err_bad_request("status must be 0 or 1")
  }
  status
}

///|
fn validate_region_name(raw : String) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() || trimmed.length() > 128 {
    raise @common.err_bad_request("name must be between 1 and 128 characters")
  }
  trimmed
}

///|
fn validate_region_remark(raw : String?) -> String? raise @ciallo.HttpError {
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
fn sql_opt_i64(v : Int64?) -> @orm_schema.SqlValue {
  match v {
    Some(n) => @orm_schema.SqlValue::Int64(n)
    None => @orm_schema.SqlValue::Null
  }
}

///|
fn sql_opt_i32(v : Int32?) -> @orm_schema.SqlValue {
  match v {
    Some(n) => @orm_schema.SqlValue::Int32(n)
    None => @orm_schema.SqlValue::Null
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
priv struct RegionRow {
  id : Int64
  parent_id : Int64
  code : String
  name : String
  level : Int32
  status : Int32
  sort_order : Int32
  remark : String?
  version : Int64
}

///|
fn decode_region_row(
  row : @orm_schema.SqlRow,
) -> RegionRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    parent_id: row.decode_by_name("parent_id"),
    code: row.decode_by_name("code"),
    name: row.decode_by_name("name"),
    level: row.decode_by_name("level"),
    status: row.decode_by_name("status"),
    sort_order: row.decode_by_name("sort_order"),
    remark: row.decode_by_name("remark"),
    version: row.decode_by_name("version"),
  }
}

///|
async fn lock_region_revision(
  tx : @orm_query.DbTx,
) -> Int64 raise @codec.DataError {
  let lock_mode : @orm_ast.LockMode? = match tx.dialect() {
    @dialect.DialectKind::MySql => Some(@orm_ast.LockMode::ForUpdate)
    _ => None
  }
  let rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region_revision",
      where_clause=@orm_ast.Expr::Binary(
        left=@orm_ast.Expr::Column(table="sys_region_revision", name="id"),
        op=@orm_ast.BinaryOp::Eq,
        right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(1)),
      ),
      lock_mode?,
    ),
  )
  if rows.is_empty() {
    1L
  } else {
    rows[0].decode_by_name("revision")
  }
}

///|
async fn bump_region_revision(
  tx : @orm_query.DbTx,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      tx,
      "UPDATE sys_region_revision SET revision = revision + 1 WHERE id = :id",
      params=[("id", @orm_schema.SqlValue::Int32(1))],
    ),
  )
}

///|
async fn closure_insert_node(
  tx : @orm_query.DbTx,
  id : Int64,
  parent_id : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      tx,
      "INSERT INTO sys_region_closure (ancestor_id, descendant_id, depth) VALUES (:id, :id2, 0)",
      params=[
        ("id", @orm_schema.SqlValue::Int64(id)),
        ("id2", @orm_schema.SqlValue::Int64(id)),
      ],
    ),
  )
  if parent_id != 0L {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO sys_region_closure (ancestor_id, descendant_id, depth) SELECT ancestor_id, :desc_id, depth + 1 FROM sys_region_closure WHERE descendant_id = :pid",
        params=[
          ("desc_id", @orm_schema.SqlValue::Int64(id)),
          ("pid", @orm_schema.SqlValue::Int64(parent_id)),
        ],
      ),
    )
  }
}

///|
async fn closure_contains(
  tx : @orm_query.DbTx,
  ancestor_id : Int64,
  descendant_id : Int64,
) -> Bool raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT depth FROM sys_region_closure WHERE ancestor_id = :anc AND descendant_id = :desc LIMIT 1",
    params=[
      ("anc", @orm_schema.SqlValue::Int64(ancestor_id)),
      ("desc", @orm_schema.SqlValue::Int64(descendant_id)),
    ],
  )
  !rows.is_empty()
}

///|
async fn closure_depth(
  tx : @orm_query.DbTx,
  id : Int64,
) -> Int32 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT COALESCE(MAX(depth), 0) AS d FROM sys_region_closure WHERE descendant_id = :id",
    params=[("id", @orm_schema.SqlValue::Int64(id))],
  )
  if rows.is_empty() {
    0
  } else {
    rows[0].decode_by_name("d")
  }
}

///|
async fn closure_height(
  tx : @orm_query.DbTx,
  id : Int64,
) -> Int32 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT COALESCE(MAX(depth), 0) AS h FROM sys_region_closure WHERE ancestor_id = :id",
    params=[("id", @orm_schema.SqlValue::Int64(id))],
  )
  if rows.is_empty() {
    0
  } else {
    rows[0].decode_by_name("h")
  }
}

///|
async fn closure_move_subtree(
  tx : @orm_query.DbTx,
  id : Int64,
  new_parent_id : Int64,
) -> Unit raise @codec.DataError {
  // Collect subtree node IDs and external ancestor IDs in memory to stay 100% compatible
  // across MySQL 5.7 (which forbids DELETE FROM t WHERE x IN (SELECT ... FROM t)) and SQLite.
  let sub_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT descendant_id, depth FROM sys_region_closure WHERE ancestor_id = :id",
    params=[("id", @orm_schema.SqlValue::Int64(id))],
  )
  let sub_nodes : Array[(Int64, Int32)] = []
  let sub_set : Map[Int64, Bool] = Map([])
  for r in sub_rows {
    let did : Int64 = r.decode_by_name("descendant_id")
    let d : Int32 = r.decode_by_name("depth")
    sub_nodes.push((did, d))
    sub_set[did] = true
  }
  let old_anc_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT ancestor_id FROM sys_region_closure WHERE descendant_id = :id AND depth > 0",
    params=[("id", @orm_schema.SqlValue::Int64(id))],
  )
  for ar in old_anc_rows {
    let anc_id : Int64 = ar.decode_by_name("ancestor_id")
    if !sub_set.contains(anc_id) {
      for pair in sub_nodes {
        ignore(
          @orm_query.raw_exec(
            tx,
            "DELETE FROM sys_region_closure WHERE ancestor_id = :anc AND descendant_id = :desc",
            params=[
              ("anc", @orm_schema.SqlValue::Int64(anc_id)),
              ("desc", @orm_schema.SqlValue::Int64(pair.0)),
            ],
          ),
        )
      }
    }
  }
  if new_parent_id != 0L {
    let new_anc_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
      tx,
      "SELECT ancestor_id, depth FROM sys_region_closure WHERE descendant_id = :pid",
      params=[("pid", @orm_schema.SqlValue::Int64(new_parent_id))],
    )
    for ar in new_anc_rows {
      let anc_id : Int64 = ar.decode_by_name("ancestor_id")
      let anc_depth : Int32 = ar.decode_by_name("depth")
      for pair in sub_nodes {
        ignore(
          @orm_query.raw_exec(
            tx,
            "INSERT INTO sys_region_closure (ancestor_id, descendant_id, depth) VALUES (:anc, :desc, :d)",
            params=[
              ("anc", @orm_schema.SqlValue::Int64(anc_id)),
              ("desc", @orm_schema.SqlValue::Int64(pair.0)),
              ("d", @orm_schema.SqlValue::Int32(anc_depth + pair.1 + 1)),
            ],
          ),
        )
      }
    }
  }
}

///|
async fn closure_delete_node(
  tx : @orm_query.DbTx,
  id : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      tx,
      "DELETE FROM sys_region_closure WHERE ancestor_id = :id1 OR descendant_id = :id2",
      params=[
        ("id1", @orm_schema.SqlValue::Int64(id)),
        ("id2", @orm_schema.SqlValue::Int64(id)),
      ],
    ),
  )
}

///|
/// Rebuilds `sys_region_closure` for all active (`deleted = 0`) regions inside `tx`.
async fn rebuild_all_region_closures(
  tx : @orm_query.DbTx,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(tx, "DELETE FROM sys_region_closure WHERE depth >= 0"),
  )
  let rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
    ),
  )
  let parent_of : Map[Int64, Int64] = Map([])
  let ids : Array[Int64] = []
  for r in rows {
    let id : Int64 = r.decode_by_name("id")
    let pid : Int64 = r.decode_by_name("parent_id")
    parent_of[id] = pid
    ids.push(id)
  }
  for id in ids {
    let mut cur = id
    let mut depth = 0
    let visited : Map[Int64, Bool] = Map([])
    while cur != 0L && depth <= max_region_depth && !visited.contains(cur) {
      visited[cur] = true
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO sys_region_closure (ancestor_id, descendant_id, depth) VALUES (:anc, :desc, :d)",
          params=[
            ("anc", @orm_schema.SqlValue::Int64(cur)),
            ("desc", @orm_schema.SqlValue::Int64(id)),
            ("d", @orm_schema.SqlValue::Int32(depth)),
          ],
        ),
      )
      cur = parent_of.get(cur).unwrap_or(0L)
      depth = depth + 1
    }
  }
}

///|
/// Computes `effective` and `has_children` for a batch of region rows using `sys_region_closure`.
async fn enrich_region_items(
  db : @orm_query.Db,
  rows : Array[RegionRow],
) -> Array[@common.RegionItem] raise @codec.DataError {
  if rows.is_empty() {
    return []
  }
  let all_active : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
    ),
  )
  let status_by_id : Map[Int64, Int32] = Map([])
  let parent_by_id : Map[Int64, Int64] = Map([])
  let has_child_map : Map[Int64, Bool] = Map([])
  for r in all_active {
    let id : Int64 = r.decode_by_name("id")
    let pid : Int64 = r.decode_by_name("parent_id")
    let st : Int32 = r.decode_by_name("status")
    status_by_id[id] = st
    parent_by_id[id] = pid
    if pid != 0L {
      has_child_map[pid] = true
    }
  }
  let is_effective = (id : Int64) => {
    let mut cur = id
    let mut steps = 0
    while cur != 0L && steps <= max_region_depth {
      match status_by_id.get(cur) {
        Some(1) => {
          cur = parent_by_id.get(cur).unwrap_or(0L)
          steps = steps + 1
        }
        _ => return false
      }
    }
    true
  }
  let out : Array[@common.RegionItem] = []
  for row in rows {
    out.push({
      id: row.id,
      parent_id: row.parent_id,
      code: row.code,
      name: row.name,
      level: row.level,
      status: row.status,
      sort_order: row.sort_order,
      remark: row.remark,
      version: row.version,
      effective: is_effective(row.id),
      has_children: has_child_map.contains(row.id),
    })
  }
  out
}
