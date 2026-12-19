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
  let start64 = page.offset
  if start64 >= 0L && start64 < total {
    let start = start64.to_int()
    let end = if start + page.page_size > all.length() {
      all.length()
    } else {
      start + page.page_size
    }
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
  repeat_guard : (async (@ciallo.Context) -> @http.Response?)?
}
