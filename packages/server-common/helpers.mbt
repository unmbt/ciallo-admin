///|
/// Common REST pagination, query escaping, Snowflake ID generation,
/// RFC 9457 error builders, audit context helpers, and DB lease lock.

///|
#derive(Debug, Eq)
pub(all) struct NormalizedPage {
  page_num : Int32
  page_size : Int32
  offset : Int64
}

///|
/// Normalizes 1-based pagination query parameters (`pageNum`, `pageSize`) with safe bounds.
pub fn normalize_page(
  page_num : Int32?,
  page_size : Int32?,
  default_size~ : Int32 = 20,
  max_size~ : Int32 = 100,
) -> NormalizedPage {
  let p = match page_num {
    Some(v) if v >= 1 => v
    _ => 1
  }
  let raw_sz = match page_size {
    Some(v) if v >= 1 => v
    _ => default_size
  }
  let sz = if raw_sz > max_size { max_size } else { raw_sz }
  { page_num: p, page_size: sz, offset: (p.to_int64() - 1L) * sz.to_int64(), }
}

///|
/// Parses a positive 64-bit path/query ID parameter or raises 422 Unprocessable Entity.
#callsite(autofill(loc))
pub fn parse_id_param(
  raw : StringView,
  field~ : String = "id",
  loc~ : SourceLoc,
) -> Int64 raise @ciallo_core.HttpError {
  let parsed = @string.parse_int64(raw.trim()) catch {
    _ =>
      raise @problem.unprocessable_entity(
        "invalid \{field}",
        code="INVALID_PARAMETER",
        loc~,
      ).into_http_error()
  }
  if parsed <= 0L {
    raise @problem.unprocessable_entity(
      "\{field} must be a positive integer",
      code="INVALID_PARAMETER",
      loc~,
    ).into_http_error()
  }
  parsed
}

///|
/// Shared Snowflake 64-bit ID and UUIDv7 trace/token ID generator.
pub struct IdFactory {
  snowflake : @id.SnowflakeGenerator
  uuid : @id.UuidV7Generator
  priv last_fallback_id : Ref[Int64]
}

///|
pub fn IdFactory::IdFactory(
  worker_id~ : Int32 = 1,
  now_ms~ : () -> Int64 = () => 0L,
) -> IdFactory raise @id.IdError {
  let snowflake = @id.SnowflakeGenerator::SnowflakeGenerator(
    worker_id~,
    now_ms~,
  )
  let uuid = @id.UuidV7Generator::UuidV7Generator(now_ms~)
  { snowflake, uuid, last_fallback_id: { val: 0L, }, }
}

///|
pub fn IdFactory::next_id(self : IdFactory) -> Int64 raise @id.IdError {
  self.snowflake.next().to_int64()
}

///|
/// Generates a Snowflake ID, falling back to a strictly monotonic timestamp-seeded
/// sequence that never collides within the same millisecond or across clock regression.
pub fn IdFactory::next_id_or_fallback(
  self : IdFactory,
  now_ms : Int64,
) -> Int64 {
  self.next_id() catch {
    _ => {
      let base = if now_ms > 0L { now_ms * 1000L + 1L } else { 1L }
      let next = if base <= self.last_fallback_id.val {
        self.last_fallback_id.val + 1L
      } else {
        base
      }
      self.last_fallback_id.val = next
      next
    }
  }
}

///|
pub fn IdFactory::next_uuid(self : IdFactory) -> String {
  self.uuid.next().to_string()
}

///|
/// Truncates `raw` to at most `max_len` Unicode scalar codepoints without splitting
/// UTF-16 surrogate pairs (e.g. 4-byte Emoji) and without exceeding DB column bounds.
pub fn truncate_codepoints(raw : StringView, max_len : Int32) -> String {
  if max_len <= 0 {
    return ""
  }
  let sb = StringBuilder()
  let mut count : Int32 = 0
  for ch in raw {
    if count >= max_len {
      break
    }
    sb.write_char(ch)
    count = count + 1
  }
  sb.to_string()
}

///|
/// Partial-update helper for optional text columns (`CA-06`):
/// - `None` preserves `existing_val`
/// - `Some(s)` trims whitespace and clears to `SqlValue::Null` when empty
pub fn merge_opt_text(
  req_val : String?,
  existing_val : String?,
) -> @orm_schema.SqlValue {
  match req_val {
    None =>
      match existing_val {
        Some(prev) => @orm_schema.SqlValue::Text(prev)
        None => @orm_schema.SqlValue::Null
      }
    Some(s) => {
      let trimmed = s.trim().to_owned()
      if trimmed.is_empty() {
        @orm_schema.SqlValue::Null
      } else {
        @orm_schema.SqlValue::Text(trimmed)
      }
    }
  }
}

///|
/// RFC 9457 ProblemDetails error constructors matching `ciallo-admin` wire contract.
#callsite(autofill(loc))
pub fn err_bad_request(
  detail : String,
  code~ : String = "BAD_REQUEST",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.bad_request(detail, code~, loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_unauthorized(
  detail : String,
  code~ : String = "UNAUTHORIZED",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.unauthorized(detail, code~, loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_forbidden(
  detail : String,
  code~ : String = "FORBIDDEN",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.forbidden(detail, code~, loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_safe_auth_required(
  detail~ : String = "Secondary password verification required",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.forbidden(detail, code="SAFE_AUTH_REQUIRED", loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_not_found(
  detail : String,
  code~ : String = "NOT_FOUND",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.not_found(detail, code~, loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_conflict(
  detail : String,
  code~ : String = "CONFLICT",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.conflict(detail, code~, loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_version_conflict(
  detail~ : String = "Resource was modified concurrently; please refresh and retry",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.conflict(detail, code="VERSION_CONFLICT", loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_reference_exists(
  detail : String,
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.conflict(detail, code="REFERENCE_EXISTS", loc~).into_http_error()
}

///|
#callsite(autofill(loc))
pub fn err_unprocessable(
  detail : String,
  code~ : String = "UNPROCESSABLE_ENTITY",
  loc~ : SourceLoc,
) -> @ciallo_core.HttpError {
  @problem.unprocessable_entity(detail, code~, loc~).into_http_error()
}

///|
/// Attaches actor audit metadata (`created_by`/`updated_by` + optional timestamp) to a `Db` handle.
pub fn db_with_actor(
  db : @orm_query.Db,
  actor_id : String,
  now_ms? : Int64,
  skip_soft_delete~ : Bool = false,
) -> @orm_query.Db {
  db.with_context(
    @orm_query.QueryContext::QueryContext(actor_id~, now_ms?, skip_soft_delete~),
  )
}

///|
/// Returns a `Db` context configured for append-only tables (no `deleted` column).
pub fn db_append_only(db : @orm_query.Db, actor_id? : String) -> @orm_query.Db {
  db.with_context(
    @orm_query.QueryContext::QueryContext(actor_id?, skip_soft_delete=true),
  )
}

///|
/// Combines an optional predicate with `next` using SQL `AND`.
pub fn and_expr(prev : @orm_ast.Expr?, next : @orm_ast.Expr) -> @orm_ast.Expr {
  match prev {
    None => next
    Some(p) => p.and_(next)
  }
}

///|
/// Resolves the current authenticated actor ID from session/principal, falling back to `"system"`.
pub fn current_actor_id(ctx : @ciallo_core.Context) -> String {
  match ctx.get(@security.token_session_key) {
    Some(s) if !s.subject.is_empty() => s.subject
    _ =>
      match ctx.get_state(@security.principal_key) {
        Some(p) if !p.subject.is_empty() => p.subject
        _ => "system"
      }
  }
}

///|
/// Checks whether `session` holds `perm` (exact match, `*`, `*:*:*`, or `prefix:*` wildcard).
pub fn has_session_permission(
  session : @security.TokenSessionRecord,
  perm : String,
) -> Bool {
  for granted in session.permissions {
    if granted == perm || granted == "*" || granted == "*:*:*" {
      return true
    }
    if granted.has_suffix(":*") {
      let prefix = granted[:granted.length() - 1]
      if perm.has_prefix(prefix) {
        return true
      }
    }
  }
  false
}

///|
/// Builds a permission `before_handle` guard array when `require_auth` is enabled.
pub fn perm_guards(
  perm : String,
  require_auth : Bool,
) -> Array[async (@ciallo_core.Context) -> @http.Response?] {
  if require_auth {
    [@security.require_permission(perm)]
  } else {
    []
  }
}

///|
/// Appends an optional route-level guard (e.g. `repeat_submit_guard`) to a `before_handle` list.
pub fn with_optional_guard(
  guards : Array[async (@ciallo_core.Context) -> @http.Response?],
  extra : (async (@ciallo_core.Context) -> @http.Response?)?,
) -> Array[async (@ciallo_core.Context) -> @http.Response?] {
  match extra {
    Some(g) => {
      let out = guards.copy()
      out.push(g)
      out
    }
    None => guards
  }
}

///|
/// Returns the standard cross-dialect `ON CONFLICT DO NOTHING` / `INSERT IGNORE` clause.
pub fn on_conflict_ignore() -> @orm_ast.OnConflict {
  @orm_ast.OnConflict::OnConflict(
    target_columns=[],
    action=@orm_ast.ConflictAction::DoNothing,
  )
}

///|
/// Executes a batched dialect-compiled `INSERT` with `OnConflict::DoNothing` directly via
/// `@dialect.compile_insert` (avoiding `AuditHook` injecting `created_at`/`updated_at` onto
/// join, control, or append-only tables that do not carry audit columns).
#callsite(autofill(loc))
pub async fn[E : @driver.SqlExecutor] insert_ignore_exec(
  exec : E,
  table~ : String,
  columns~ : Array[String],
  rows~ : Array[Array[@orm_schema.SqlValue]],
  loc~ : SourceLoc,
) -> Int64 raise @codec.DataError {
  if rows.is_empty() || columns.is_empty() {
    return 0L
  }
  let max_rows = if columns.length() >= 100 {
    1
  } else {
    let cap = 500 / columns.length()
    if cap < 1 {
      1
    } else if cap > 200 {
      200
    } else {
      cap
    }
  }
  let dialect = exec.dialect()
  let oc = on_conflict_ignore()
  let mut total = 0L
  let mut i = 0
  while i < rows.length() {
    let end = if i + max_rows < rows.length() {
      i + max_rows
    } else {
      rows.length()
    }
    let chunk : Array[Array[@orm_schema.SqlValue]] = Array(capacity=end - i)
    for j in i..<end {
      chunk.push(rows[j])
    }
    let compiled = @dialect.compile_insert(
      dialect,
      @orm_ast.InsertAst::InsertAst(
        table~,
        columns~,
        values=chunk,
        on_conflict=oc,
      ),
    )
    let res = exec.exec_mutate(compiled.sql, compiled.params, loc)
    total = total + res.rows_affected
    i = end
  }
  total
}

///|
/// Database-backed distributed lease lock (`sys_job_lease`), usable as a zero-Redis fallback
/// across both MySQL 5.7/8.0 and SQLite.
pub async fn db_lease_try_acquire(
  driver : &@driver.SqlDriver,
  lock_key~ : String,
  owner~ : String,
  ttl_ms~ : Int64,
  now_ms~ : Int64,
) -> Bool raise @codec.DataError {
  let until_ms = now_ms + ttl_ms
  let compiled_ins = @dialect.compile_insert(
    driver.dialect(),
    @orm_ast.InsertAst::InsertAst(
      table="sys_job_lease",
      columns=["lock_key", "lease_owner", "lease_until_ms", "updated_at"],
      values=[
        [
          @orm_schema.SqlValue::Text(lock_key),
          @orm_schema.SqlValue::Text(owner),
          @orm_schema.SqlValue::Int64(until_ms),
          @orm_schema.SqlValue::Int64(now_ms),
        ],
      ],
      on_conflict=on_conflict_ignore(),
    ),
  )
  let ins_res = driver.execute(compiled_ins.sql, compiled_ins.params)
  if ins_res.rows_affected > 0L {
    return true
  }
  let upd_sql = match driver.dialect() {
    @dialect.DialectKind::MySql =>
      "UPDATE `sys_job_lease` SET `lease_owner` = ?, `lease_until_ms` = ?, `updated_at` = ? WHERE `lock_key` = ? AND (`lease_until_ms` <= ? OR `lease_owner` = ?)"
    _ =>
      "UPDATE sys_job_lease SET lease_owner = ?, lease_until_ms = ?, updated_at = ? WHERE lock_key = ? AND (lease_until_ms <= ? OR lease_owner = ?)"
  }
  let upd_res = driver.execute(upd_sql, [
    @orm_schema.SqlValue::Text(owner),
    @orm_schema.SqlValue::Int64(until_ms),
    @orm_schema.SqlValue::Int64(now_ms),
    @orm_schema.SqlValue::Text(lock_key),
    @orm_schema.SqlValue::Int64(now_ms),
    @orm_schema.SqlValue::Text(owner),
  ])
  upd_res.rows_affected > 0L
}

///|
/// Extends an active DB lease owned by `owner`.
pub async fn db_lease_extend(
  driver : &@driver.SqlDriver,
  lock_key~ : String,
  owner~ : String,
  ttl_ms~ : Int64,
  now_ms~ : Int64,
) -> Bool raise @codec.DataError {
  let until_ms = now_ms + ttl_ms
  let sql = match driver.dialect() {
    @dialect.DialectKind::MySql =>
      "UPDATE `sys_job_lease` SET `lease_until_ms` = ?, `updated_at` = ? WHERE `lock_key` = ? AND `lease_owner` = ? AND `lease_until_ms` > ?"
    _ =>
      "UPDATE sys_job_lease SET lease_until_ms = ?, updated_at = ? WHERE lock_key = ? AND lease_owner = ? AND lease_until_ms > ?"
  }
  let res = driver.execute(sql, [
    @orm_schema.SqlValue::Int64(until_ms),
    @orm_schema.SqlValue::Int64(now_ms),
    @orm_schema.SqlValue::Text(lock_key),
    @orm_schema.SqlValue::Text(owner),
    @orm_schema.SqlValue::Int64(now_ms),
  ])
  res.rows_affected > 0L
}

///|
/// Releases a DB lease only if currently held by `owner`.
pub async fn db_lease_release(
  driver : &@driver.SqlDriver,
  lock_key~ : String,
  owner~ : String,
) -> Bool raise @codec.DataError {
  let sql = match driver.dialect() {
    @dialect.DialectKind::MySql =>
      "DELETE FROM `sys_job_lease` WHERE `lock_key` = ? AND `lease_owner` = ?"
    _ => "DELETE FROM sys_job_lease WHERE lock_key = ? AND lease_owner = ?"
  }
  let res = driver.execute(sql, [
    @orm_schema.SqlValue::Text(lock_key),
    @orm_schema.SqlValue::Text(owner),
  ])
  res.rows_affected > 0L
}
