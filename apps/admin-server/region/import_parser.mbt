///|
/// Bounded streaming CSV and ZIP/XLSX parsers for administrative region imports.
/// Uses `unmbt/ciallo-compress/codec` `InflateStreamDecoder` so large XLSX worksheets
/// and shared-string tables stream incrementally with bounded memory and zip-bomb protection.

///|
let max_csv_columns : Int32 = 7

///|
let max_csv_field_len : Int32 = 1002

///|
let max_xlsx_shared_strings : Int32 = 200_000

///|
let max_xlsx_inflate_bytes : Int32 = 33_554_432

///|
let max_xlsx_inflate_ratio : Int32 = 100

///|
let xlsx_inflate_chunk_size : Int32 = 16384

///|
pub let region_import_csv_header : String = "code,name,level,parentCode,status,sortOrder,remark"

///|
fn expected_header_cells() -> Array[String] {
  ["code", "name", "level", "parentcode", "status", "sortorder", "remark"]
}

///|
fn validate_import_header(
  cells : Array[String],
) -> Unit raise @ciallo.HttpError {
  let expected = expected_header_cells()
  if cells.length() != expected.length() {
    raise @common.err_bad_request(
      "import header must have 7 columns: \{region_import_csv_header}",
    )
  }
  for i in 0..<expected.length() {
    let actual = cells[i].trim().to_lower().to_owned()
    if actual != expected[i] {
      raise @common.err_bad_request(
        "unexpected import header column \{i + 1}: expected '\{expected[i]}', got '\{actual}'",
      )
    }
  }
}

///|
/// Parses a UTF-8 CSV byte stream incrementally with strict field/column bounds,
/// invoking `on_row(row_no, cells)` for each non-empty data row (1-based `row_no` starting at 2).
pub fn parse_region_csv(
  data : BytesView,
  on_row : (Int64, Array[String]) -> Unit,
) -> Unit raise @ciallo.HttpError {
  let text = @utf8.decode(data) catch {
    _ => raise @common.err_bad_request("CSV file is not valid UTF-8")
  }
  let chars : Array[Char] = []
  for ch in text {
    chars.push(ch)
  }
  let len = chars.length()
  let mut i = if len > 0 && chars[0] == '\u{FEFF}' { 1 } else { 0 }
  let mut header_seen = false
  let mut row_no = 0L
  while i < len {
    // Skip completely empty lines
    if chars[i] == '\r' || chars[i] == '\n' {
      if chars[i] == '\r' && i + 1 < len && chars[i + 1] == '\n' {
        i += 2
      } else {
        i += 1
      }
      continue
    }
    let cells : Array[String] = []
    let mut field = StringBuilder()
    let mut field_len = 0
    let mut in_quotes = false
    let mut at_field_start = true
    while i < len {
      let ch = chars[i]
      if in_quotes {
        if ch == '"' {
          if i + 1 < len && chars[i + 1] == '"' {
            field.write_char('"')
            field_len += 1
            i += 2
          } else {
            in_quotes = false
            i += 1
          }
        } else {
          field.write_char(ch)
          field_len += 1
          i += 1
        }
        if field_len > max_csv_field_len {
          raise @common.err_bad_request(
            "CSV field exceeds maximum length of \{max_csv_field_len} characters",
          )
        }
      } else if at_field_start && ch == '"' {
        in_quotes = true
        at_field_start = false
        i += 1
      } else if ch == ',' {
        cells.push(field.to_string())
        if cells.length() >= max_csv_columns {
          raise @common.err_bad_request(
            "CSV row exceeds maximum of \{max_csv_columns} columns",
          )
        }
        field = StringBuilder()
        field_len = 0
        at_field_start = true
        i += 1
      } else if ch == '\r' || ch == '\n' {
        if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          i += 2
        } else {
          i += 1
        }
        break
      } else {
        field.write_char(ch)
        field_len += 1
        at_field_start = false
        if field_len > max_csv_field_len {
          raise @common.err_bad_request(
            "CSV field exceeds maximum length of \{max_csv_field_len} characters",
          )
        }
        i += 1
      }
    }
    if in_quotes {
      raise @common.err_bad_request("unterminated quoted field in CSV")
    }
    cells.push(field.to_string())
    let mut all_blank = true
    for c in cells {
      if !c.trim().is_empty() {
        all_blank = false
        break
      }
    }
    if all_blank {
      continue
    }
    row_no = row_no + 1L
    if !header_seen {
      validate_import_header(cells)
      header_seen = true
    } else {
      on_row(row_no, cells)
    }
  }
  if !header_seen {
    raise @common.err_bad_request("CSV file is empty or missing header row")
  }
}

///|
fn read_le16(data : BytesView, off : Int32) -> Int32 {
  data[off].to_int() | (data[off + 1].to_int() << 8)
}

///|
fn read_le32_u(data : BytesView, off : Int32) -> UInt32 {
  data[off].to_uint() |
  (data[off + 1].to_uint() << 8) |
  (data[off + 2].to_uint() << 16) |
  (data[off + 3].to_uint() << 24)
}

///|
priv struct ZipEntry {
  name : String
  method_id : Int32
  compressed_size : Int32
  local_header_offset : Int32
}

///|
fn parse_zip_central_directory(
  zip : BytesView,
) -> Array[ZipEntry] raise @ciallo.HttpError {
  let total = zip.length()
  if total < 22 {
    raise @common.err_bad_request("invalid XLSX/ZIP archive: file too small")
  }
  // Locate End of Central Directory record (0x06054b50) within last 65557 bytes
  let min_eocd = if total > 65557 { total - 65557 } else { 0 }
  let mut eocd_pos = -1
  let mut pos = total - 22
  while pos >= min_eocd {
    if read_le32_u(zip, pos) == 0x06054b50U {
      eocd_pos = pos
      break
    }
    pos -= 1
  }
  if eocd_pos < 0 {
    raise @common.err_bad_request("invalid XLSX/ZIP archive: missing EOCD")
  }
  let entry_count = read_le16(zip, eocd_pos + 10)
  let cd_size = read_le32_u(zip, eocd_pos + 12).reinterpret_as_int()
  let cd_offset = read_le32_u(zip, eocd_pos + 16).reinterpret_as_int()
  if cd_offset < 0 || cd_size < 0 || cd_offset + cd_size > total {
    raise @common.err_bad_request(
      "invalid XLSX/ZIP archive: corrupt central directory bounds",
    )
  }
  let entries : Array[ZipEntry] = []
  let mut cur = cd_offset
  for _idx in 0..<entry_count {
    if cur + 46 > total || read_le32_u(zip, cur) != 0x02014b50U {
      raise @common.err_bad_request(
        "invalid XLSX/ZIP archive: corrupt central directory header",
      )
    }
    let method_id = read_le16(zip, cur + 10)
    let compressed_size = read_le32_u(zip, cur + 20).reinterpret_as_int()
    let name_len = read_le16(zip, cur + 28)
    let extra_len = read_le16(zip, cur + 30)
    let comment_len = read_le16(zip, cur + 32)
    let local_header_offset = read_le32_u(zip, cur + 42).reinterpret_as_int()
    if cur + 46 + name_len > total {
      raise @common.err_bad_request("invalid XLSX/ZIP archive: truncated entry")
    }
    let name = @utf8.decode(zip[cur + 46:cur + 46 + name_len]) catch {
      _ => raise @common.err_bad_request("invalid UTF-8 ZIP entry name")
    }
    entries.push({ name, method_id, compressed_size, local_header_offset, })
    cur = cur + 46 + name_len + extra_len + comment_len
  }
  entries
}

///|
/// Streams a ZIP entry (method 0 stored or method 8 DEFLATE) in bounded chunks through
/// `InflateStreamDecoder` (with `max_output_bytes` and `max_ratio` zip-bomb protection),
/// invoking `on_chunk` on every decoded chunk.
fn stream_zip_entry(
  zip : BytesView,
  entry : ZipEntry,
  on_chunk : (BytesView) -> Unit raise @ciallo.HttpError,
) -> Unit raise @ciallo.HttpError {
  let lfh = entry.local_header_offset
  if lfh < 0 || lfh + 30 > zip.length() || read_le32_u(zip, lfh) != 0x04034b50U {
    raise @common.err_bad_request("invalid ZIP local file header")
  }
  let name_len = read_le16(zip, lfh + 26)
  let extra_len = read_le16(zip, lfh + 28)
  let data_start = lfh + 30 + name_len + extra_len
  let data_end = data_start + entry.compressed_size
  if data_start < 0 || data_end > zip.length() || entry.compressed_size < 0 {
    raise @common.err_bad_request("corrupt ZIP entry payload bounds")
  }
  if entry.method_id == 0 {
    if entry.compressed_size > max_xlsx_inflate_bytes {
      raise @common.err_bad_request(
        "XLSX entry exceeds maximum allowed size",
        code="IMPORT_ZIP_BOMB",
      )
    }
    let mut off = data_start
    while off < data_end {
      let end = if off + xlsx_inflate_chunk_size > data_end {
        data_end
      } else {
        off + xlsx_inflate_chunk_size
      }
      on_chunk(zip[off:end])
      off = end
    }
  } else if entry.method_id == 8 {
    let decoder = @compress_codec.InflateStreamDecoder::InflateStreamDecoder(
      max_output_bytes=max_xlsx_inflate_bytes,
      max_ratio=max_xlsx_inflate_ratio,
      chunk_size=xlsx_inflate_chunk_size,
    )
    let mut off = data_start
    while off < data_end {
      let end = if off + xlsx_inflate_chunk_size > data_end {
        data_end
      } else {
        off + xlsx_inflate_chunk_size
      }
      let out_chunks = decoder.push(zip[off:end]) catch {
        @compress_codec.CompressError::OutputLimitExceeded(_) =>
          raise @common.err_bad_request(
            "XLSX entry rejected by zip-bomb protection",
            code="IMPORT_ZIP_BOMB",
          )
        @compress_codec.CompressError::CorruptStream(m) =>
          raise @common.err_bad_request("failed to inflate XLSX entry: \{m}")
        _ => raise @common.err_bad_request("failed to inflate XLSX entry")
      }
      for part in out_chunks {
        on_chunk(part[:])
      }
      off = end
    }
    decoder.finish() catch {
      @compress_codec.CompressError::OutputLimitExceeded(_) =>
        raise @common.err_bad_request(
          "XLSX entry rejected by zip-bomb protection",
          code="IMPORT_ZIP_BOMB",
        )
      @compress_codec.CompressError::CorruptStream(m) =>
        raise @common.err_bad_request("truncated or corrupt XLSX entry: \{m}")
      _ => raise @common.err_bad_request("truncated or corrupt XLSX entry")
    }
  } else {
    raise @common.err_bad_request(
      "unsupported ZIP compression method: \{entry.method_id}",
    )
  }
}

///|
fn decode_xml_entities(raw : String) -> String {
  if !raw.contains("&") {
    return raw
  }
  let chars : Array[Char] = []
  for ch in raw {
    chars.push(ch)
  }
  let sb = StringBuilder(capacity=raw.length())
  let mut i = 0
  let len = chars.length()
  while i < len {
    if chars[i] == '&' {
      let mut semi = i + 1
      while semi < len && chars[semi] != ';' && semi - i <= 12 {
        semi += 1
      }
      if semi < len && chars[semi] == ';' {
        let ent_sb = StringBuilder()
        for k in (i + 1)..<semi {
          ent_sb.write_char(chars[k])
        }
        let ent = ent_sb.to_string()
        if ent == "amp" {
          sb.write_char('&')
          i = semi + 1
          continue
        } else if ent == "lt" {
          sb.write_char('<')
          i = semi + 1
          continue
        } else if ent == "gt" {
          sb.write_char('>')
          i = semi + 1
          continue
        } else if ent == "quot" {
          sb.write_char('"')
          i = semi + 1
          continue
        } else if ent == "apos" {
          sb.write_char('\'')
          i = semi + 1
          continue
        } else if ent.has_prefix("#x") || ent.has_prefix("#X") {
          let code = @string.parse_int(ent[2:], radix=16) catch { _ => -1 }
          if code > 0 {
            match code.to_char() {
              Some(c) => {
                sb.write_char(c)
                i = semi + 1
                continue
              }
              None => ()
            }
          }
        } else if ent.has_prefix("#") {
          let code = @string.parse_int(ent[1:]) catch { _ => -1 }
          if code > 0 {
            match code.to_char() {
              Some(c) => {
                sb.write_char(c)
                i = semi + 1
                continue
              }
              None => ()
            }
          }
        }
      }
    }
    sb.write_char(chars[i])
    i += 1
  }
  sb.to_string()
}

///|
/// Extracts an XML attribute value (single or double quoted) from a raw tag body.
fn extract_xml_attr(tag_body : String, attr_name : String) -> String? {
  let needle_dq = "\{attr_name}=\""
  match tag_body.find(needle_dq) {
    Some(idx) => {
      let rest = tag_body[idx + needle_dq.length():]
      match rest.find("\"") {
        Some(end) => Some(rest[:end].to_owned())
        None => None
      }
    }
    None => {
      let needle_sq = "\{attr_name}='"
      match tag_body.find(needle_sq) {
        Some(idx) => {
          let rest = tag_body[idx + needle_sq.length():]
          match rest.find("'") {
            Some(end) => Some(rest[:end].to_owned())
            None => None
          }
        }
        None => None
      }
    }
  }
}

///|
/// Extracts the local tag name (stripping namespace prefix like `x:row` -> `row`).
fn extract_tag_name(raw_tag : String) -> (String, Bool, Bool) {
  let trimmed = raw_tag.trim().to_owned()
  if trimmed.is_empty() || trimmed.has_prefix("?") || trimmed.has_prefix("!") {
    return ("", false, false)
  }
  let is_close = trimmed.has_prefix("/")
  let is_self_close = !is_close && trimmed.has_suffix("/")
  let start = if is_close { 1 } else { 0 }
  let end = if is_self_close { trimmed.length() - 1 } else { trimmed.length() }
  let body = trimmed[start:end]
  let mut name_end = 0
  for ch in body {
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' || ch == '/' {
      break
    }
    name_end += 1
  }
  let full_name = body[:name_end].to_owned()
  let local_name = match full_name.find(":") {
    Some(colon) => full_name[colon + 1:].to_owned()
    None => full_name
  }
  (local_name, is_close, is_self_close)
}

///|
/// Converts an Excel column reference (e.g. `"A1"` -> `0`, `"G25"` -> `6`) to 0-based column index.
fn excel_col_index(cell_ref : String) -> Int32 {
  let mut col = 0
  for ch in cell_ref {
    if ch >= 'A' && ch <= 'Z' {
      col = col * 26 + (ch.to_int() - 'A'.to_int() + 1)
    } else if ch >= 'a' && ch <= 'z' {
      col = col * 26 + (ch.to_int() - 'a'.to_int() + 1)
    } else {
      break
    }
  }
  col - 1
}

///|
/// Incremental UTF-8 XML token feeder that handles arbitrary chunk splits across tags,
/// text nodes, and multi-byte UTF-8 characters.
priv struct XmlStreamFeeder {
  mut utf8_carry : Array[Byte]
  mut in_tag : Bool
  mut tag_buf : StringBuilder
  mut text_buf : StringBuilder
}

///|
fn XmlStreamFeeder::new() -> XmlStreamFeeder {
  {
    utf8_carry: [],
    in_tag: false,
    tag_buf: StringBuilder(),
    text_buf: StringBuilder(),
  }
}

///|
/// Splits off any incomplete trailing UTF-8 sequence (0..3 bytes) into `utf8_carry`.
fn XmlStreamFeeder::decode_chunk(
  self : XmlStreamFeeder,
  chunk : BytesView,
) -> String raise @ciallo.HttpError {
  let merged_buf = Buffer(capacity=self.utf8_carry.length() + chunk.length())
  for b in self.utf8_carry {
    merged_buf.write_byte(b)
  }
  merged_buf.write_bytesview(chunk)
  self.utf8_carry = []
  let bytes = merged_buf.to_bytes()
  let n = bytes.length()
  if n == 0 {
    return ""
  }
  // Find trailing incomplete UTF-8 lead byte
  let mut valid_len = n
  let scan_start = if n > 4 { n - 4 } else { 0 }
  let mut p = n - 1
  while p >= scan_start {
    let b = bytes[p].to_int()
    if (b & 0x80) == 0 {
      break
    }
    if (b & 0xC0) == 0xC0 {
      let expected = if (b & 0xF8) == 0xF0 {
        4
      } else if (b & 0xF0) == 0xE0 {
        3
      } else if (b & 0xE0) == 0xC0 {
        2
      } else {
        1
      }
      if n - p < expected {
        valid_len = p
        for k in p..<n {
          self.utf8_carry.push(bytes[k])
        }
      }
      break
    }
    p -= 1
  }
  if valid_len == 0 {
    return ""
  }
  @utf8.decode(bytes[:valid_len]) catch {
    _ => raise @common.err_bad_request("invalid UTF-8 inside XLSX XML stream")
  }
}

///|
fn XmlStreamFeeder::feed(
  self : XmlStreamFeeder,
  chunk : BytesView,
  on_text : (String) -> Unit raise @ciallo.HttpError,
  on_tag : (String) -> Unit raise @ciallo.HttpError,
) -> Unit raise @ciallo.HttpError {
  let s = self.decode_chunk(chunk)
  for ch in s {
    if self.in_tag {
      if ch == '>' {
        let raw_tag = self.tag_buf.to_string()
        self.tag_buf = StringBuilder()
        self.in_tag = false
        on_tag(raw_tag)
      } else {
        self.tag_buf.write_char(ch)
      }
    } else if ch == '<' {
      let txt = self.text_buf.to_string()
      if !txt.is_empty() {
        self.text_buf = StringBuilder()
        on_text(txt)
      }
      self.in_tag = true
    } else {
      self.text_buf.write_char(ch)
    }
  }
}

///|
/// Streams `xl/sharedStrings.xml` (if present) and the first worksheet in an `.xlsx` archive
/// using bounded `InflateStreamDecoder`, emitting parsed 7-column region rows to `on_row`.
pub fn parse_region_xlsx(
  zip_bytes : BytesView,
  on_row : (Int64, Array[String]) -> Unit,
) -> Unit raise @ciallo.HttpError {
  let entries = parse_zip_central_directory(zip_bytes)
  let mut shared_entry : ZipEntry? = None
  let mut sheet_entry : ZipEntry? = None
  for e in entries {
    let lower = e.name.to_lower()
    if lower == "xl/sharedstrings.xml" {
      shared_entry = Some(e)
    } else if lower == "xl/worksheets/sheet1.xml" {
      sheet_entry = Some(e)
    } else if sheet_entry is None &&
      lower.has_prefix("xl/worksheets/sheet") &&
      lower.has_suffix(".xml") {
      sheet_entry = Some(e)
    }
  }
  guard sheet_entry is Some(ws_entry) else {
    raise @common.err_bad_request(
      "XLSX archive is missing worksheet XML (xl/worksheets/sheet1.xml)",
    )
  }

  // 1. Stream xl/sharedStrings.xml if present
  let shared_strings : Array[String] = []
  match shared_entry {
    Some(ss_entry) => {
      let feeder = XmlStreamFeeder::new()
      let mut in_si = false
      let mut in_t = false
      let mut si_buf = StringBuilder()
      stream_zip_entry(zip_bytes, ss_entry, chunk => {
        feeder.feed(
          chunk,
          txt => {
            if in_si && in_t {
              si_buf.write_string(decode_xml_entities(txt))
            }
          },
          raw_tag => {
            let (name, is_close, is_self) = extract_tag_name(raw_tag)
            if name == "si" {
              if !is_close {
                in_si = true
                si_buf = StringBuilder()
                if is_self {
                  in_si = false
                  if shared_strings.length() >= max_xlsx_shared_strings {
                    raise @common.err_bad_request(
                      "XLSX sharedStrings exceeds safety limit",
                    )
                  }
                  shared_strings.push("")
                }
              } else {
                in_si = false
                if shared_strings.length() >= max_xlsx_shared_strings {
                  raise @common.err_bad_request(
                    "XLSX sharedStrings exceeds safety limit",
                  )
                }
                shared_strings.push(si_buf.to_string())
              }
            } else if name == "t" {
              if !is_close && !is_self {
                in_t = true
              } else if is_close {
                in_t = false
              }
            }
          },
        )
      })
    }
    None => ()
  }

  // 2. Stream worksheet XML rows incrementally via InflateStreamDecoder
  let ws_feeder = XmlStreamFeeder::new()
  let mut in_row = false
  let mut in_cell = false
  let mut in_val = false
  let mut cell_type = ""
  let mut cell_col = -1
  let mut next_col = 0
  let mut cell_val = StringBuilder()
  let mut row_cells : Array[String] = []
  let mut header_seen = false
  let mut row_no = 0L

  stream_zip_entry(zip_bytes, ws_entry, chunk => {
    ws_feeder.feed(
      chunk,
      txt => {
        if in_cell && in_val {
          cell_val.write_string(decode_xml_entities(txt))
        }
      },
      raw_tag => {
        let (name, is_close, is_self) = extract_tag_name(raw_tag)
        if name == "row" {
          if !is_close && !is_self {
            in_row = true
            row_cells = ["", "", "", "", "", "", ""]
            next_col = 0
          } else if is_close && in_row {
            in_row = false
            let mut all_blank = true
            for c in row_cells {
              if !c.trim().is_empty() {
                all_blank = false
                break
              }
            }
            if !all_blank {
              row_no = row_no + 1L
              if !header_seen {
                validate_import_header(row_cells)
                header_seen = true
              } else {
                on_row(row_no, row_cells)
              }
            }
          }
        } else if name == "c" && in_row {
          if !is_close {
            cell_type = extract_xml_attr(raw_tag, "t").unwrap_or("")
            cell_col = match extract_xml_attr(raw_tag, "r") {
              Some(ref_str) => {
                let idx = excel_col_index(ref_str)
                if idx >= 0 {
                  idx
                } else {
                  next_col
                }
              }
              None => next_col
            }
            next_col = cell_col + 1
            cell_val = StringBuilder()
            in_cell = !is_self
            in_val = false
          } else if in_cell {
            in_cell = false
            in_val = false
            let raw_v = cell_val.to_string()
            let resolved = if cell_type == "s" {
              let idx = @string.parse_int(raw_v.trim()) catch { _ => -1 }
              if idx >= 0 && idx < shared_strings.length() {
                shared_strings[idx]
              } else {
                ""
              }
            } else {
              raw_v
            }
            if cell_col >= 0 && cell_col < max_csv_columns {
              row_cells[cell_col] = resolved
            }
          }
        } else if in_cell && (name == "v" || name == "t") {
          if !is_close && !is_self {
            in_val = true
          } else if is_close {
            in_val = false
          }
        }
      },
    )
  })
  if !header_seen {
    raise @common.err_bad_request(
      "XLSX worksheet is empty or missing header row",
    )
  }
}
