///|
/// Dictionary item hierarchy helper (max depth 32, database-agnostic cycle-safe traversal).

///|
let max_dict_tree_depth : Int32 = 32

///|
priv struct DictItemRow {
  id : Int64
  type_id : Int64
  parent_id : Int64
  item_value : String
  label : String
  status : Int32
  sort_order : Int32
  remark : String?
  version : Int64
}

///|
priv struct DictItemTree {
  rows : Array[DictItemRow]
  by_id : Map[Int64, DictItemRow]
  type_enabled : Bool
}

///|
fn DictItemTree::new(
  rows : Array[DictItemRow],
  type_enabled : Bool,
) -> DictItemTree {
  let by_id : Map[Int64, DictItemRow] = Map([])
  for row in rows {
    by_id[row.id] = row
  }
  { rows, by_id, type_enabled, }
}

///|
/// Walks from `id` upward to root; returns empty array if broken/cyclic or deeper than `max_dict_tree_depth`.
fn DictItemTree::chain(self : DictItemTree, id : Int64) -> Array[DictItemRow] {
  let result : Array[DictItemRow] = []
  let visited : Map[Int64, Bool] = Map([])
  let mut cur = id
  while cur != 0L {
    match self.by_id.get(cur) {
      None => return []
      Some(row) => {
        if visited.contains(cur) || result.length() >= max_dict_tree_depth {
          return []
        }
        visited[cur] = true
        result.push(row)
        cur = row.parent_id
      }
    }
  }
  result
}

///|
fn DictItemTree::effective(self : DictItemTree, id : Int64) -> Bool {
  if !self.type_enabled {
    return false
  }
  let c = self.chain(id)
  if c.is_empty() {
    return false
  }
  for row in c {
    if row.status != 1 {
      return false
    }
  }
  true
}

///|
/// Returns ordered ancestor chain from root down to `id` (inclusive).
fn DictItemTree::ancestors(
  self : DictItemTree,
  id : Int64,
) -> Array[DictItemRow] raise @ciallo.HttpError {
  if !self.by_id.contains(id) {
    raise @common.err_not_found("dictionary item not found")
  }
  let c = self.chain(id)
  if c.is_empty() {
    raise @common.err_conflict(
      "dictionary item hierarchy is corrupted or cyclic",
    )
  }
  c.rev()
}

///|
fn DictItemTree::depth(
  self : DictItemTree,
  id : Int64,
) -> Int32 raise @ciallo.HttpError {
  self.ancestors(id).length() - 1
}

///|
fn DictItemTree::descendants(
  self : DictItemTree,
  ancestor_id : Int64,
) -> Map[Int64, Bool] {
  let out : Map[Int64, Bool] = Map([])
  for row in self.rows {
    let c = self.chain(row.id)
    for anc in c {
      if anc.id == ancestor_id {
        out[row.id] = true
        break
      }
    }
  }
  out
}

///|
fn DictItemTree::height(
  self : DictItemTree,
  id : Int64,
) -> Int32 raise @ciallo.HttpError {
  let base_depth = self.depth(id)
  let desc = self.descendants(id)
  let mut max_h = 0
  for row in self.rows {
    if desc.contains(row.id) {
      let d = self.chain(row.id).length() - 1
      let h = d - base_depth
      if h > max_h {
        max_h = h
      }
    }
  }
  max_h
}

///|
fn DictItemTree::to_resp(
  self : DictItemTree,
  row : DictItemRow,
) -> @common.DictItemResp {
  {
    id: row.id,
    type_id: row.type_id,
    parent_id: row.parent_id,
    value: row.item_value,
    name: row.label,
    status: row.status,
    sort_order: row.sort_order,
    remark: row.remark,
    version: row.version,
    effective: self.effective(row.id),
  }
}

///|
fn DictItemRow::to_lookup(self : DictItemRow) -> @common.DictLookupItem {
  {
    id: self.id,
    value: self.item_value,
    name: self.label,
    parent_id: self.parent_id,
  }
}

///|
/// Validates that setting `node_id`'s parent to `target_parent_id` in `parent_map`
/// does not reference a missing parent, self, cycle, or exceed max depth.
fn validate_dict_type_parent(
  parent_map : Map[Int64, Int64],
  node_id : Int64?,
  target_parent_id : Int64,
) -> Unit raise @ciallo.HttpError {
  if target_parent_id < 0L {
    raise @common.err_bad_request("parentId must be non-negative")
  }
  if target_parent_id == 0L {
    return
  }
  if !parent_map.contains(target_parent_id) {
    raise @common.err_not_found("parent dictionary type not found")
  }
  let visited : Map[Int64, Bool] = Map([])
  match node_id {
    Some(id) => {
      if id == target_parent_id {
        raise @common.err_bad_request(
          "cannot set dictionary type parent to itself",
        )
      }
      visited[id] = true
    }
    None => ()
  }
  let mut cur = target_parent_id
  let mut steps = 0
  while cur != 0L {
    if visited.contains(cur) {
      raise @common.err_bad_request(
        "cannot move dictionary type under its own descendant",
      )
    }
    if steps >= max_dict_tree_depth {
      raise @common.err_bad_request(
        "dictionary type tree exceeds maximum depth",
      )
    }
    visited[cur] = true
    steps = steps + 1
    cur = parent_map.get(cur).unwrap_or(0L)
  }
}
