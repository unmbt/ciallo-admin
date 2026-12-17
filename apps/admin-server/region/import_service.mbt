///|
/// Administrative region import staging, diff projection, preview, confirm/publish,
/// revalidate, retry, and cancel service backed by `sys_region_import_*` tables.

///|
priv struct ParsedImportRow {
  row_no : Int64
  node_id : Int64
  code : String
  name : String
  level : Int32
  parent_code : String?
  status : Int32
  sort_order : Int32
  remark : String?
}

///|
fn parse_single_import_row(
  row_no : Int64,
  cells : Array[String],
  id_factory : @common.IdFactory,
) -> Result[ParsedImportRow, String] {
  if cells.length() != 7 {
    return Err("row must have exactly 7 columns")
  }
  let raw_code = cells[0].trim().to_owned()
  let raw_name = cells[1].trim().to_owned()
  let raw_level = cells[2].trim().to_owned()
  let raw_parent = cells[3].trim().to_owned()
  let raw_status = cells[4].trim().to_owned()
  let raw_sort = cells[5].trim().to_owned()
  let raw_remark = cells[6].trim().to_owned()

  let level = @string.parse_int(raw_level) catch {
    _ => return Err("level must be an integer between 1 and 5")
  }
  let code = validate_region_code(raw_code, level) catch {
    _ =>
      return Err("code '\{raw_code}' does not match level \{level} digit rules")
  }
  if raw_name.is_empty() || raw_name.length() > 128 {
    return Err("name must be 1..128 characters")
  }
  let status = @string.parse_int(raw_status) catch {
    _ => return Err("status must be 0 or 1")
  }
  if status != 0 && status != 1 {
    return Err("status must be 0 or 1")
  }
  let sort_order = if raw_sort.is_empty() {
    0
  } else {
    @string.parse_int(raw_sort) catch {
      _ => return Err("sortOrder must be an integer")
    }
  }
  if raw_remark.length() > 500 {
    return Err("remark exceeds 500 characters")
  }
  let parent_code : String? = if raw_parent.is_empty() {
    None
  } else {
    let plen = raw_parent.length()
    if (plen != 6 && plen != 9 && plen != 12) || !is_ascii_digits(raw_parent) {
      return Err("invalid parentCode '\{raw_parent}'")
    }
    Some(raw_parent)
  }
  let node_id = id_factory.next_id() catch { _ => row_no }
  Ok({
    row_no,
    node_id,
    code,
    name: raw_name,
    level,
    parent_code,
    status,
    sort_order,
    remark: if raw_remark.is_empty() {
      None
    } else {
      Some(raw_remark)
    },
  })
}

///|
fn decode_import_job(
  row : @orm_schema.SqlRow,
) -> @common.RegionImportJobView raise @codec.DataError {
  let retry_i : Int32 = row.decode_by_name("retryable")
  {
    id: row.decode_by_name("id"),
    state: row.decode_by_name("state"),
    format: row.decode_by_name("format"),
    base_revision: row.decode_by_name("base_revision"),
    preview_version: row.decode_by_name("preview_version"),
    retryable: retry_i != 0,
    processed: row.decode_by_name("processed"),
    created_count: row.decode_by_name("created_count"),
    updated_count: row.decode_by_name("updated_count"),
    skipped_count: row.decode_by_name("skipped_count"),
    error_count: row.decode_by_name("error_count"),
    failure_code: row.decode_by_name("failure_code"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
fn decode_import_diff_row(
  row : @orm_schema.SqlRow,
) -> @common.RegionImportDiffRow raise @codec.DataError {
  let moved_i : Int32 = row.decode_by_name("moved")
  let sc_i : Int32 = row.decode_by_name("status_changed")
  {
    node_id: row.decode_by_name("node_id"),
    code: row.decode_by_name("code"),
    name: row.decode_by_name("name"),
    level: row.decode_by_name("level"),
    parent_id: row.decode_by_name("parent_id"),
    parent_code: row.decode_by_name("parent_code"),
    status: row.decode_by_name("status"),
    action: row.decode_by_name("action"),
    moved: moved_i != 0,
    status_changed: sc_i != 0,
    before_name: row.decode_by_name("before_name"),
    before_status: row.decode_by_name("before_status"),
  }
}

///|
fn decode_import_error_row(
  row : @orm_schema.SqlRow,
) -> @common.RegionImportErrorRow raise @codec.DataError {
  {
    row_no: row.decode_by_name("row_no"),
    message: row.decode_by_name("message"),
  }
}

///|
async fn load_import_job_by_id(
  db : @orm_query.Db,
  job_id : Int64,
) -> (@common.RegionImportJobView, Int64) {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT * FROM sys_region_import_job WHERE id = :id LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Int64(job_id))],
  )
  if rows.is_empty() {
    raise @common.err_not_found("region import job not found")
  }
  let owner_id : Int64 = rows[0].decode_by_name("owner_id")
  (decode_import_job(rows[0]), owner_id)
}

///|
async fn load_import_job_tx(
  tx : @orm_query.DbTx,
  job_id : Int64,
) -> (@common.RegionImportJobView, Int64) {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT * FROM sys_region_import_job WHERE id = :id LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Int64(job_id))],
  )
  if rows.is_empty() {
    raise @common.err_not_found("region import job not found")
  }
  let owner_id : Int64 = rows[0].decode_by_name("owner_id")
  (decode_import_job(rows[0]), owner_id)
}

///|
/// Computes diff projection (`sys_region_import_row`, `sys_region_import_closure`,
/// `sys_region_import_error`) from `sys_region_import_input` against live `sys_region`.
async fn build_import_projection(
  tx : @orm_query.DbTx,
  job_id : Int64,
  now_ms : Int64,
  extra_errors : Array[(Int64, String)],
) -> @common.RegionImportJobView {
  let base_rev = lock_region_revision(tx)
  ignore(
    @orm_query.raw_exec(
      tx,
      "DELETE FROM sys_region_import_row WHERE job_id = :jid",
      params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
    ),
  )
  ignore(
    @orm_query.raw_exec(
      tx,
      "DELETE FROM sys_region_import_closure WHERE job_id = :jid",
      params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
    ),
  )
  ignore(
    @orm_query.raw_exec(
      tx,
      "DELETE FROM sys_region_import_error WHERE job_id = :jid",
      params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
    ),
  )

  // Load existing active regions indexed by code and id
  let existing_rows : Array[@orm_schema.SqlRow] = tx.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_region",
      soft_delete_col="deleted",
    ),
  )
  let existing_by_code : Map[String, RegionRow] = Map([])
  let existing_by_id : Map[Int64, RegionRow] = Map([])
  for r in existing_rows {
    let reg = decode_region_row(r)
    existing_by_code[reg.code] = reg
    existing_by_id[reg.id] = reg
  }

  // Load staged input rows
  let input_sql_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx,
    "SELECT row_no, node_id, code, name, level, parent_code, status, sort_order, remark FROM sys_region_import_input WHERE job_id = :jid ORDER BY row_no ASC",
    params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
  )
  let inputs : Array[ParsedImportRow] = []
  let input_by_code : Map[String, ParsedImportRow] = Map([])
  for r in input_sql_rows {
    let item : ParsedImportRow = {
      row_no: r.decode_by_name("row_no"),
      node_id: r.decode_by_name("node_id"),
      code: r.decode_by_name("code"),
      name: r.decode_by_name("name"),
      level: r.decode_by_name("level"),
      parent_code: r.decode_by_name("parent_code"),
      status: r.decode_by_name("status"),
      sort_order: r.decode_by_name("sort_order"),
      remark: r.decode_by_name("remark"),
    }
    inputs.push(item)
    input_by_code[item.code] = item
  }

  let errors : Array[(Int64, String)] = []
  for e in extra_errors {
    errors.push(e)
  }

  // Map each code -> resolved (node_id, level, parent_id, status)
  let resolved_id_by_code : Map[String, Int64] = Map([])
  let resolved_level_by_code : Map[String, Int32] = Map([])
  existing_by_code.each((code, reg) => {
    resolved_id_by_code[code] = reg.id
    resolved_level_by_code[code] = reg.level
  })
  for inp in inputs {
    match existing_by_code.get(inp.code) {
      Some(ex) => {
        resolved_id_by_code[inp.code] = ex.id
        resolved_level_by_code[inp.code] = inp.level
      }
      None => {
        resolved_id_by_code[inp.code] = inp.node_id
        resolved_level_by_code[inp.code] = inp.level
      }
    }
  }

  // Validate parent resolution, level rules, and cycle freedom
  let merged_parent_by_id : Map[Int64, Int64] = Map([])
  existing_by_id.each((id, reg) => merged_parent_by_id[id] = reg.parent_id)
  let resolved_parents : Map[String, Int64] = Map([])
  for inp in inputs {
    let pid : Int64 = match inp.parent_code {
      None => {
        if inp.level != 1 {
          errors.push((inp.row_no, "non-root region must specify parentCode"))
          continue
        }
        0L
      }
      Some(pcode) =>
        match resolved_id_by_code.get(pcode) {
          None => {
            errors.push((inp.row_no, "parentCode '\{pcode}' not found"))
            continue
          }
          Some(p_id) => {
            let p_level = resolved_level_by_code.get(pcode)
            let ok = try {
              validate_region_parent(inp.level, p_level)
              true
            } catch {
              _ => false
            }
            if !ok {
              errors.push(
                (
                  inp.row_no,
                  "invalid parentCode '\{pcode}' level for child level \{inp.level}",
                ),
              )
              continue
            }
            p_id
          }
        }
    }
    let nid = resolved_id_by_code.get(inp.code).unwrap_or(inp.node_id)
    if nid == pid {
      errors.push((inp.row_no, "region cannot be its own parent"))
      continue
    }
    resolved_parents[inp.code] = pid
    merged_parent_by_id[nid] = pid
  }

  // Cycle and max-depth verification on merged parent map
  for inp in inputs {
    if !resolved_parents.contains(inp.code) {
      continue
    }
    let nid = resolved_id_by_code.get(inp.code).unwrap_or(inp.node_id)
    let visited : Map[Int64, Bool] = Map([])
    let mut cur = nid
    let mut depth = 0
    while cur != 0L {
      if visited.contains(cur) {
        errors.push((inp.row_no, "cycle detected in region hierarchy"))
        break
      }
      if depth >= max_region_depth {
        errors.push((inp.row_no, "region hierarchy exceeds maximum depth 5"))
        break
      }
      visited[cur] = true
      cur = merged_parent_by_id.get(cur).unwrap_or(0L)
      depth += 1
    }
  }

  // Persist errors (deduplicated by row_no)
  let seen_err_row : Map[Int64, Bool] = Map([])
  let mut err_count = 0L
  for e in errors {
    if !seen_err_row.contains(e.0) {
      seen_err_row[e.0] = true
      err_count += 1L
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO sys_region_import_error (job_id, row_no, message) VALUES (:jid, :rno, :msg)",
          params=[
            ("jid", @orm_schema.SqlValue::Int64(job_id)),
            ("rno", @orm_schema.SqlValue::Int64(e.0)),
            ("msg", @orm_schema.SqlValue::Text(e.1)),
          ],
        ),
      )
    }
  }

  let mut created_count = 0L
  let mut updated_count = 0L
  let mut skipped_count = 0L

  if err_count == 0L {
    // Compute before/after effective flags and persist diff projection rows
    let after_status_by_id : Map[Int64, Int32] = Map([])
    existing_by_id.each((id, reg) => after_status_by_id[id] = reg.status)
    for inp in inputs {
      let nid = resolved_id_by_code.get(inp.code).unwrap_or(inp.node_id)
      after_status_by_id[nid] = inp.status
    }
    let calc_effective = (
      id : Int64,
      p_map : Map[Int64, Int64],
      s_map : Map[Int64, Int32],
    ) => {
      let mut cur = id
      let mut steps = 0
      while cur != 0L && steps <= max_region_depth {
        match s_map.get(cur) {
          Some(1) => {
            cur = p_map.get(cur).unwrap_or(0L)
            steps += 1
          }
          _ => return 0
        }
      }
      1
    }
    let before_parent_map : Map[Int64, Int64] = Map([])
    let before_status_map : Map[Int64, Int32] = Map([])
    existing_by_id.each((id, reg) => {
      before_parent_map[id] = reg.parent_id
      before_status_map[id] = reg.status
    })

    for inp in inputs {
      let nid = resolved_id_by_code.get(inp.code).unwrap_or(inp.node_id)
      let pid = resolved_parents.get(inp.code).unwrap_or(0L)
      let after_eff = calc_effective(
        nid, merged_parent_by_id, after_status_by_id,
      )
      let (
        action,
        moved,
        status_changed,
        before_name,
        before_pid,
        before_status,
        before_sort,
        before_remark,
        before_eff,
        version,
      ) = match existing_by_code.get(inp.code) {
        None => {
          created_count += 1L
          (
            "CREATE",
            0,
            0,
            (None : String?),
            (None : Int64?),
            (None : Int32?),
            (None : Int32?),
            (None : String?),
            0,
            1L,
          )
        }
        Some(ex) => {
          let is_moved = if ex.parent_id != pid { 1 } else { 0 }
          let is_sc = if ex.status != inp.status { 1 } else { 0 }
          let changed = ex.name != inp.name ||
            ex.parent_id != pid ||
            ex.status != inp.status ||
            ex.sort_order != inp.sort_order ||
            ex.remark != inp.remark ||
            ex.level != inp.level
          let act = if changed {
            updated_count += 1L
            "UPDATE"
          } else {
            skipped_count += 1L
            "UNCHANGED"
          }
          let b_eff = calc_effective(
            ex.id,
            before_parent_map,
            before_status_map,
          )
          (
            act,
            is_moved,
            is_sc,
            Some(ex.name),
            Some(ex.parent_id),
            Some(ex.status),
            Some(ex.sort_order),
            ex.remark,
            b_eff,
            ex.version + 1L,
          )
        }
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO sys_region_import_row (job_id, node_id, code, name, level, parent_id, parent_code, status, sort_order, remark, before_name, before_parent_id, before_status, before_sort_order, before_remark, before_effective, after_effective, version, action, moved, status_changed) VALUES (:jid, :nid, :code, :name, :lvl, :pid, :pcode, :st, :so, :rmk, :bn, :bpid, :bst, :bso, :brmk, :beff, :aeff, :ver, :act, :mv, :sc)",
          params=[
            ("jid", @orm_schema.SqlValue::Int64(job_id)),
            ("nid", @orm_schema.SqlValue::Int64(nid)),
            ("code", @orm_schema.SqlValue::Text(inp.code)),
            ("name", @orm_schema.SqlValue::Text(inp.name)),
            ("lvl", @orm_schema.SqlValue::Int32(inp.level)),
            ("pid", @orm_schema.SqlValue::Int64(pid)),
            ("pcode", sql_opt_text(inp.parent_code)),
            ("st", @orm_schema.SqlValue::Int32(inp.status)),
            ("so", @orm_schema.SqlValue::Int32(inp.sort_order)),
            ("rmk", sql_opt_text(inp.remark)),
            ("bn", sql_opt_text(before_name)),
            ("bpid", sql_opt_i64(before_pid)),
            ("bst", sql_opt_i32(before_status)),
            ("bso", sql_opt_i32(before_sort)),
            ("brmk", sql_opt_text(before_remark)),
            ("beff", @orm_schema.SqlValue::Int32(before_eff)),
            ("aeff", @orm_schema.SqlValue::Int32(after_eff)),
            ("ver", @orm_schema.SqlValue::Int64(version)),
            ("act", @orm_schema.SqlValue::Text(action)),
            ("mv", @orm_schema.SqlValue::Int32(moved)),
            ("sc", @orm_schema.SqlValue::Int32(status_changed)),
          ],
        ),
      )

      // Persist staged closure edges for this projected node
      let mut cur = nid
      let mut depth = 0
      while cur != 0L && depth <= max_region_depth {
        ignore(
          @orm_query.raw_exec(
            tx,
            "INSERT INTO sys_region_import_closure (job_id, ancestor_id, descendant_id, depth) VALUES (:jid, :anc, :desc, :d)",
            params=[
              ("jid", @orm_schema.SqlValue::Int64(job_id)),
              ("anc", @orm_schema.SqlValue::Int64(cur)),
              ("desc", @orm_schema.SqlValue::Int64(nid)),
              ("d", @orm_schema.SqlValue::Int32(depth)),
            ],
          ),
        )
        cur = merged_parent_by_id.get(cur).unwrap_or(0L)
        depth += 1
      }
    }
  }

  let next_state = if err_count > 0L { "FAILED" } else { "PREVIEW_READY" }
  let fail_code : String? = if err_count > 0L {
    Some("VALIDATION_FAILED")
  } else {
    None
  }
  let processed = inputs.length().to_int64() + err_count
  ignore(
    @orm_query.raw_exec(
      tx,
      "UPDATE sys_region_import_job SET state = :st, base_revision = :rev, preview_version = preview_version + 1, retryable = 0, processed = :proc, created_count = :cc, updated_count = :uc, skipped_count = :sc, error_count = :ec, failure_code = :fc, updated_at = :ua WHERE id = :jid",
      params=[
        ("st", @orm_schema.SqlValue::Text(next_state)),
        ("rev", @orm_schema.SqlValue::Int64(base_rev)),
        ("proc", @orm_schema.SqlValue::Int64(processed)),
        ("cc", @orm_schema.SqlValue::Int64(created_count)),
        ("uc", @orm_schema.SqlValue::Int64(updated_count)),
        ("sc", @orm_schema.SqlValue::Int64(skipped_count)),
        ("ec", @orm_schema.SqlValue::Int64(err_count)),
        ("fc", sql_opt_text(fail_code)),
        ("ua", @orm_schema.SqlValue::Int64(now_ms)),
        ("jid", @orm_schema.SqlValue::Int64(job_id)),
      ],
    ),
  )
  let (job_view, _owner) = load_import_job_tx(tx, job_id)
  job_view
}

///|
/// Creates a region import job from uploaded CSV or XLSX bytes, streams and validates all rows,
/// and computes the preview diff projection.
async fn create_and_stage_import_job(
  db : @orm_query.Db,
  id_factory : @common.IdFactory,
  clock : &@ciallo.Clock,
  owner_id : Int64,
  filename : String,
  data : Bytes,
) -> @common.RegionImportJobView {
  let lower_name = filename.trim().to_lower().to_owned()
  let format = if lower_name.has_suffix(".xlsx") ||
    (
      data.length() >= 4 &&
      data[0] == b'\x50' &&
      data[1] == b'\x4b' &&
      data[2] == b'\x03' &&
      data[3] == b'\x04'
    ) {
    "XLSX"
  } else {
    "CSV"
  }
  let parsed_rows : Array[ParsedImportRow] = []
  let parse_errors : Array[(Int64, String)] = []
  let seen_codes : Map[String, Int64] = Map([])
  let handle_row = (row_no : Int64, cells : Array[String]) => {
    match parse_single_import_row(row_no, cells, id_factory) {
      Ok(row) =>
        match seen_codes.get(row.code) {
          Some(prev_row) =>
            parse_errors.push(
              (
                row_no,
                "duplicate code '\{row.code}' (first seen on row \{prev_row})",
              ),
            )
          None => {
            seen_codes[row.code] = row_no
            parsed_rows.push(row)
          }
        }
      Err(msg) => parse_errors.push((row_no, msg))
    }
  }
  if format == "XLSX" {
    parse_region_xlsx(data[:], handle_row)
  } else {
    parse_region_csv(data[:], handle_row)
  }

  let job_id = next_snowflake_id(id_factory)
  let now_ms = clock.now_ms()
  let sha256 = @crypto.sha256_hex(data[:])
  let actor_db = @common.db_with_actor(db, owner_id.to_string(), now_ms~)
  actor_db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO sys_region_import_job (id, owner_id, state, format, sha256, preview_version, created_at, updated_at) VALUES (:id, :oid, 'PARSING', :fmt, :sha, 0, :ca, :ua)",
        params=[
          ("id", @orm_schema.SqlValue::Int64(job_id)),
          ("oid", @orm_schema.SqlValue::Int64(owner_id)),
          ("fmt", @orm_schema.SqlValue::Text(format)),
          ("sha", @orm_schema.SqlValue::Text(sha256)),
          ("ca", @orm_schema.SqlValue::Int64(now_ms)),
          ("ua", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    for row in parsed_rows {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO sys_region_import_input (job_id, row_no, node_id, code, name, level, parent_code, status, sort_order, remark) VALUES (:jid, :rno, :nid, :code, :name, :lvl, :pcode, :st, :so, :rmk)",
          params=[
            ("jid", @orm_schema.SqlValue::Int64(job_id)),
            ("rno", @orm_schema.SqlValue::Int64(row.row_no)),
            ("nid", @orm_schema.SqlValue::Int64(row.node_id)),
            ("code", @orm_schema.SqlValue::Text(row.code)),
            ("name", @orm_schema.SqlValue::Text(row.name)),
            ("lvl", @orm_schema.SqlValue::Int32(row.level)),
            ("pcode", sql_opt_text(row.parent_code)),
            ("st", @orm_schema.SqlValue::Int32(row.status)),
            ("so", @orm_schema.SqlValue::Int32(row.sort_order)),
            ("rmk", sql_opt_text(row.remark)),
          ],
        ),
      )
    }
    build_import_projection(tx, job_id, now_ms, parse_errors)
  })
}

///|
/// Atomically confirms and publishes a `PREVIEW_READY` region import job into `sys_region`
/// and `sys_region_closure`, checking `preview_version` and `base_revision` freshness.
async fn confirm_import_job(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  actor_id : String,
  confirmed_by : Int64,
  job_id : Int64,
  expected_preview_version : Int64,
) -> @common.RegionImportJobView {
  let now_ms = clock.now_ms()
  let actor_db = @common.db_with_actor(db, actor_id, now_ms~)
  actor_db.transaction(tx => {
    let cur_rev = lock_region_revision(tx)
    let (job, _owner) = load_import_job_tx(tx, job_id)
    if job.state != "PREVIEW_READY" {
      raise @common.err_conflict(
        "import job is in state '\{job.state}' and cannot be confirmed",
      )
    }
    if job.error_count > 0L {
      raise @common.err_conflict(
        "cannot confirm import job with validation errors",
      )
    }
    if job.preview_version != expected_preview_version {
      raise @common.err_version_conflict(
        detail="import previewVersion mismatch; please refresh preview",
      )
    }
    match job.base_revision {
      Some(base) if base != cur_rev =>
        raise @common.err_version_conflict(
          detail="regions changed since preview (revision \{base} vs \{cur_rev}); please revalidate before confirming",
        )
      _ => ()
    }
    let diff_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
      tx,
      "SELECT node_id, code, name, level, parent_id, status, sort_order, remark, version, action FROM sys_region_import_row WHERE job_id = :jid ORDER BY level ASC, node_id ASC",
      params=[("jid", @orm_schema.SqlValue::Int64(job_id))],
    )
    for r in diff_rows {
      let action : String = r.decode_by_name("action")
      let node_id : Int64 = r.decode_by_name("node_id")
      let code : String = r.decode_by_name("code")
      let name : String = r.decode_by_name("name")
      let level : Int32 = r.decode_by_name("level")
      let parent_id : Int64 = r.decode_by_name("parent_id")
      let status : Int32 = r.decode_by_name("status")
      let sort_order : Int32 = r.decode_by_name("sort_order")
      let remark : String? = r.decode_by_name("remark")
      if action == "CREATE" {
        ignore(
          tx.insert(
            @orm_ast.InsertAst::InsertAst(
              table="sys_region",
              columns=[
                "id", "parent_id", "code", "name", "level", "status", "sort_order",
                "remark", "version",
              ],
              values=[
                [
                  @orm_schema.SqlValue::Int64(node_id),
                  @orm_schema.SqlValue::Int64(parent_id),
                  @orm_schema.SqlValue::Text(code),
                  @orm_schema.SqlValue::Text(name),
                  @orm_schema.SqlValue::Int32(level),
                  @orm_schema.SqlValue::Int32(status),
                  @orm_schema.SqlValue::Int32(sort_order),
                  sql_opt_text(remark),
                  @orm_schema.SqlValue::Int64(1L),
                ],
              ],
            ),
          ),
        )
      } else if action == "UPDATE" {
        ignore(
          tx.update(
            @orm_ast.UpdateAst::UpdateAst(
              table="sys_region",
              assignments=[
                (
                  "parent_id",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(parent_id)),
                ),
                ("name", @orm_ast.Expr::Param(@orm_schema.SqlValue::Text(name))),
                (
                  "level",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(level)),
                ),
                (
                  "status",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(status)),
                ),
                (
                  "sort_order",
                  @orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(sort_order)),
                ),
                ("remark", @orm_ast.Expr::Param(sql_opt_text(remark))),
                (
                  "version",
                  @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_region",
                      name="version",
                    ),
                    op=@orm_ast.BinaryOp::Add,
                    right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(1L)),
                  ),
                ),
              ],
              where_clause=@orm_ast.Expr::And([
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_region", name="id"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(
                    @orm_schema.SqlValue::Int64(node_id),
                  ),
                ),
                @orm_ast.Expr::Binary(
                  left=@orm_ast.Expr::Column(table="sys_region", name="deleted"),
                  op=@orm_ast.BinaryOp::Eq,
                  right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int64(0L)),
                ),
              ]),
            ),
          ),
        )
      }
    }
    rebuild_all_region_closures(tx)
    bump_region_revision(tx)
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE sys_region_import_job SET state = 'SUCCESS', confirmed_by = :cb, updated_at = :ua WHERE id = :jid",
        params=[
          ("cb", @orm_schema.SqlValue::Int64(confirmed_by)),
          ("ua", @orm_schema.SqlValue::Int64(now_ms)),
          ("jid", @orm_schema.SqlValue::Int64(job_id)),
        ],
      ),
    )
    let (done_view, _) = load_import_job_tx(tx, job_id)
    done_view
  })
}
