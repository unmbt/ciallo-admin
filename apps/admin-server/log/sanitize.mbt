///|
/// Sensitive field sanitization and Unicode-safe masking helpers for operation & action logs,
/// powered by `unmbt/ciallo-security` (`mask_phone`, `mask_email`, `mask_id_card`, `mask_bank_card`, `mask_name`).

///|
fn normalize_key(key : StringView) -> String {
  let sb = StringBuilder(capacity=key.length())
  for ch in key {
    if ch != '_' && ch != '-' && ch != ' ' {
      let c = ch.to_int()
      if c >= 65 && c <= 90 {
        sb.write_char((c + 32).unsafe_to_char())
      } else {
        sb.write_char(ch)
      }
    }
  }
  sb.to_string()
}

///|
fn is_full_redact_key(norm : String) -> Bool {
  norm.contains("password") ||
  norm.contains("passwd") ||
  norm.contains("pwd") ||
  norm.contains("secret") ||
  norm.contains("token") ||
  norm.contains("authorization") ||
  norm.contains("cookie") ||
  norm.contains("apikey") ||
  norm.contains("accesskey") ||
  norm.contains("privatekey") ||
  norm.contains("credential") ||
  norm.contains("ciphertext") ||
  norm == "salt"
}

///|
fn mask_sensitive_string(key_norm : String, raw : String) -> String {
  if raw.is_empty() {
    return raw
  }
  if is_full_redact_key(key_norm) {
    return "***"
  }
  if raw.has_prefix("Bearer ") || raw.has_prefix("bearer ") {
    return "Bearer ***"
  }
  if key_norm.contains("phone") ||
    key_norm.contains("mobile") ||
    key_norm == "tel" {
    return @security.mask_phone(raw)
  }
  if key_norm.contains("email") || key_norm == "mail" {
    return @security.mask_email(raw)
  }
  if key_norm.contains("idcard") || key_norm.contains("identityno") {
    return @security.mask_id_card(raw)
  }
  if key_norm.contains("bankcard") || key_norm.contains("cardno") {
    return @security.mask_bank_card(raw)
  }
  if key_norm == "realname" || key_norm == "idname" {
    return @security.mask_name(raw)
  }
  raw
}

///|
fn sanitize_json_inner(val : Json, key_norm : String, depth : Int32) -> Json {
  if depth <= 0 {
    return Json::string("[truncated]")
  }
  match val {
    String(s) => Json::string(mask_sensitive_string(key_norm, s))
    Object(m) => {
      let out : Map[String, Json] = Map([])
      m.each((k, v) => {
        let kn = normalize_key(k)
        if is_full_redact_key(kn) {
          out[k] = Json::string("***")
        } else {
          out[k] = sanitize_json_inner(v, kn, depth - 1)
        }
      })
      Json::object(out)
    }
    Array(arr) => {
      let out : Array[Json] = Array(capacity=arr.length())
      for item in arr {
        out.push(sanitize_json_inner(item, key_norm, depth - 1))
      }
      Json::array(out)
    }
    other =>
      if is_full_redact_key(key_norm) {
        Json::string("***")
      } else {
        other
      }
  }
}

///|
/// Recursively sanitizes and masks sensitive keys/values inside a `Json` payload.
pub fn sanitize_json_value(val : Json, max_depth~ : Int32 = 8) -> Json {
  sanitize_json_inner(val, "", if max_depth > 0 { max_depth } else { 8 })
}

///|
fn truncate_unicode(raw : String, max_len : Int32) -> String {
  if max_len <= 0 {
    return raw
  }
  let sb = StringBuilder(capacity=raw.length())
  let mut count : Int32 = 0
  for ch in raw {
    if count >= max_len {
      sb.write_string("...[truncated]")
      return sb.to_string()
    }
    sb.write_char(ch)
    count = count + 1
  }
  raw
}

///|
/// Sanitizes a JSON string payload (masking passwords, secrets, tokens, phones, emails, ID/bank cards)
/// and caps output length to `max_len`. Non-JSON text is safely truncated with basic key redaction.
pub fn sanitize_json_text(raw : StringView, max_len~ : Int32 = 8192) -> String {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() {
    return ""
  }
  let parsed : Json? = Some(@json.parse(trimmed)) catch { _ => None }
  match parsed {
    Some(j) => truncate_unicode(sanitize_json_value(j).stringify(), max_len)
    None => {
      let lower = trimmed.to_lower()
      if lower.contains("password") ||
        lower.contains("secret") ||
        lower.contains("token") {
        "[redacted non-json payload]"
      } else {
        truncate_unicode(trimmed, max_len)
      }
    }
  }
}

///|
/// Sanitizes URL query parameters (`k=v&...`) into a masked JSON object string.
pub fn sanitize_query_string(raw_query : StringView) -> Json? {
  let trimmed = raw_query.trim().to_owned()
  if trimmed.is_empty() {
    return None
  }
  let out : Map[String, Json] = Map([])
  for pair in trimmed.split("&") {
    let p = pair.to_owned()
    if p.is_empty() {
      continue
    }
    match p.find("=") {
      Some(idx) => {
        let k = p[:idx].to_owned()
        let v = p[idx + 1:].to_owned()
        let kn = normalize_key(k)
        out[k] = Json::string(mask_sensitive_string(kn, v))
      }
      None => out[p] = Json::string("")
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(Json::object(out))
  }
}
