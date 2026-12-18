///|
/// Sensitive field sanitization and Unicode-safe masking helpers for operation & action logs,
/// delegated directly to `unmbt/ciallo-security`.

///|
/// Recursively sanitizes and masks sensitive keys/values inside a `Json` payload.
pub fn sanitize_json_value(val : Json, max_depth~ : Int32 = 8) -> Json {
  @security.sanitize_json_value(val, max_depth~)
}

///|
/// Sanitizes a JSON string payload (masking passwords, secrets, tokens, phones, emails, ID/bank cards)
/// and caps output length to `max_len`. Non-JSON text is safely truncated with basic key redaction.
pub fn sanitize_json_text(raw : StringView, max_len~ : Int32 = 8192) -> String {
  @security.sanitize_json_text(raw, max_len~)
}

///|
/// Sanitizes URL query parameters (`k=v&...`) into a masked JSON object.
pub fn sanitize_query_string(raw_query : StringView) -> Json? {
  @security.sanitize_query_string(raw_query)
}
