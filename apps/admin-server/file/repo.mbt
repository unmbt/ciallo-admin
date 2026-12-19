///|
/// Unified File Storage & Storage Instance HTTP routes:
/// - Storage instances (`/system/files/storages*`, OpenAPI tag `system-storage` -> `client.systemStorage.*`)
/// - Files (`/system/files*`, OpenAPI tag `system-file` -> `client.systemFile.*`)

///|
pub struct FileContext {
  db : @orm_query.Db
  ids : @common.IdFactory
  clock : &@runtime.Clock
  storage : StorageService
  max_upload_bytes : Int64
}

///|
pub fn FileContext::FileContext(
  db~ : @orm_query.Db,
  ids~ : @common.IdFactory,
  clock~ : &@runtime.Clock,
  storage~ : StorageService,
  max_upload_bytes~ : Int64 = 52_428_800L,
) -> FileContext {
  let limit = if max_upload_bytes <= 0L {
    52_428_800L
  } else {
    max_upload_bytes
  }
  { db, ids, clock, storage, max_upload_bytes: limit, }
}

///|
priv struct FileRecordRow {
  id : Int64
  storage_id : String
  object_id : String
  original_filename : String
  size : Int64
  content_type : String
  sha256 : String
  created_at : Int64
  created_by : String?
}

///|
fn FileRecordRow::to_resp(self : FileRecordRow) -> FileInfoResp {
  {
    id: self.id,
    storage_id: self.storage_id,
    original_filename: self.original_filename,
    size: self.size,
    content_type: self.content_type,
    sha256: self.sha256,
    created_at: self.created_at,
    created_by: self.created_by,
  }
}

///|
fn row_to_file_record(
  row : @orm_schema.SqlRow,
) -> FileRecordRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    storage_id: row.decode_by_name("storage_id"),
    object_id: row.decode_by_name("object_id"),
    original_filename: row.decode_by_name("original_filename"),
    size: row.decode_by_name("size"),
    content_type: row.decode_by_name("content_type"),
    sha256: row.decode_by_name("sha256"),
    created_at: row.decode_by_name("created_at"),
    created_by: row.decode_by_name("created_by"),
  }
}

///|
async fn load_file_record(
  db : @orm_query.Db,
  file_id : Int64,
) -> FileRecordRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = db.find_all(
    @orm_ast.SelectAst::SelectAst(
      from_table="sys_file",
      soft_delete_col="deleted",
      where_clause=@orm_ast.col("id").eq(file_id),
      limit=1,
    ),
  )
  if rows.is_empty() {
    None
  } else {
    Some(row_to_file_record(rows[0]))
  }
}

///|
fn sanitize_original_filename(raw : String?) -> String raise @ciallo.HttpError {
  let s = match raw {
    Some(v) => v
    None => "unnamed"
  }
  let mut last_sep = -1
  let mut idx = 0
  for ch in s {
    if ch == '/' || ch == '\\' {
      last_sep = idx
    }
    idx += 1
  }
  let sb = StringBuilder()
  let mut cur = 0
  for ch in s {
    if cur > last_sep {
      let c = ch.to_int()
      if c < 32 || c == 127 {
        raise @common.err_bad_request(
          "filename must not contain control characters",
        )
      }
      sb.write_char(ch)
    }
    cur += 1
  }
  let cleaned = sb.to_string().trim().to_owned()
  let final_name = if cleaned.is_empty() { "unnamed" } else { cleaned }
  if final_name.length() > 512 {
    raise @common.err_bad_request("filename exceeds 512 characters")
  }
  final_name
}

///|
fn extract_safe_extension(filename : String) -> String {
  let mut dot_pos = -1
  let mut i = 0
  for ch in filename {
    if ch == '.' {
      dot_pos = i
    }
    i += 1
  }
  if dot_pos < 0 || dot_pos + 1 >= filename.length() {
    return ""
  }
  let sb = StringBuilder()
  sb.write_char('.')
  let mut count = 0
  let mut pos = 0
  for ch in filename {
    if pos > dot_pos {
      let c = ch.to_int()
      let is_alnum = (c >= 48 && c <= 57) ||
        (c >= 65 && c <= 90) ||
        (c >= 97 && c <= 122)
      if !is_alnum || count >= 16 {
        return ""
      }
      if c >= 65 && c <= 90 {
        sb.write_char((c + 32).unsafe_to_char())
      } else {
        sb.write_char(ch)
      }
      count += 1
    }
    pos += 1
  }
  if count == 0 {
    ""
  } else {
    sb.to_string()
  }
}

///|
fn sanitize_mime_type(raw : String) -> String {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() || trimmed.length() > 255 {
    return "application/octet-stream"
  }
  for ch in trimmed {
    let c = ch.to_int()
    if ch == '\r' || ch == '\n' || c < 32 || c == 127 {
      return "application/octet-stream"
    }
  }
  trimmed
}

///|
/// Strict inline preview MIME allowlist (excludes `text/html` and `image/svg+xml` to prevent stored XSS).
pub fn is_safe_inline_mime(content_type : StringView) -> Bool {
  let base = match content_type.find(";") {
    Some(idx) => content_type[:idx].trim().to_owned().to_lower()
    None => content_type.trim().to_owned().to_lower()
  }
  match base {
    "image/jpeg"
    | "image/png"
    | "image/gif"
    | "image/webp"
    | "image/bmp"
    | "application/pdf"
    | "text/plain" => true
    _ => base.has_prefix("audio/") || base.has_prefix("video/")
  }
}

///|
fn build_object_key(
  now_ms : Int64,
  file_id : Int64,
  filename : String,
) -> String {
  let (_, date_stamp) = @blob.format_amz_date(now_ms)
  let yyyy = if date_stamp.length() >= 4 {
    date_stamp[:4].to_owned()
  } else {
    "1970"
  }
  let mm = if date_stamp.length() >= 6 {
    date_stamp[4:6].to_owned()
  } else {
    "01"
  }
  let ext = extract_safe_extension(filename)
  "\{yyyy}/\{mm}/\{file_id}\{ext}"
}

///|
/// Enforces read access control on `sys_file` records (`CA-02`):
/// callers with `system:file:query` may access any file; other authenticated users
/// may only access files they uploaded themselves (`created_by == session.subject`).
fn ensure_file_read_access(
  ctx : @ciallo.Context,
  row : FileRecordRow,
) -> Unit raise @ciallo.HttpError {
  let session = match ctx.get(@security.token_session_key) {
    Some(s) => s
    None => raise @common.err_unauthorized("authentication required")
  }
  if @common.has_session_permission(session, "system:file:query") {
    return
  }
  match row.created_by {
    Some(owner) if !owner.is_empty() && owner == session.subject => ()
    _ =>
      raise @common.err_forbidden(
        "missing required permission: system:file:query",
      )
  }
}

///|
async fn handle_stream_file(
  ctx : @ciallo.Context,
  file_ctx : FileContext,
  force_attachment~ : Bool,
) -> @http.Response raise Error {
  let file_id = @common.parse_id_param(ctx.param("id").unwrap_or(""))
  let row = match load_file_record(file_ctx.db, file_id) {
    Some(r) => r
    None => raise @common.err_not_found("file not found")
  }
  ensure_file_read_access(ctx, row)
  let etag = "\"\{row.sha256}\""
  let inline_disposition = !force_attachment &&
    is_safe_inline_mime(row.content_type)
  let cache_control = "private, max-age=3600"

  // Short-circuit 304 Not Modified without opening the underlying blob stream
  if ctx.etag_matches(etag) {
    return ctx.stream_file_response(
      stream=None,
      total_size=row.size,
      content_type=row.content_type,
      filename=row.original_filename,
      inline_disposition~,
      etag~,
      cache_control~,
    )
  }

  let store = file_ctx.storage.resolve_store(row.storage_id)
  match ctx.request().header("range") {
    Some(range_hdr) =>
      match @http.parse_byte_range(range_hdr, row.size) {
        @http.RangeResult::Unsatisfiable =>
          ctx.stream_file_response(
            stream=None,
            total_size=row.size,
            content_type=row.content_type,
            filename=row.original_filename,
            inline_disposition~,
            etag~,
            cache_control~,
            unsatisfiable=true,
          )
        @http.RangeResult::Single(r) =>
          match store.get_stream(key=row.object_id, range=r) {
            Some((_, stream)) =>
              ctx.stream_file_response(
                stream=Some(stream),
                total_size=row.size,
                content_type=row.content_type,
                filename=row.original_filename,
                inline_disposition~,
                etag~,
                cache_control~,
                range=r,
              )
            None => raise @common.err_not_found("blob payload not found")
          }
        _ =>
          match store.get_stream(key=row.object_id) {
            Some((_, stream)) =>
              ctx.stream_file_response(
                stream=Some(stream),
                total_size=row.size,
                content_type=row.content_type,
                filename=row.original_filename,
                inline_disposition~,
                etag~,
                cache_control~,
              )
            None => raise @common.err_not_found("blob payload not found")
          }
      }
    None =>
      match store.get_stream(key=row.object_id) {
        Some((_, stream)) =>
          ctx.stream_file_response(
            stream=Some(stream),
            total_size=row.size,
            content_type=row.content_type,
            filename=row.original_filename,
            inline_disposition~,
            etag~,
            cache_control~,
          )
        None => raise @common.err_not_found("blob payload not found")
      }
  }
}
