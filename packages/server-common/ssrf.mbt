///|
/// Shared upstream URL normalization and SSRF protection helpers
/// used by both `admin-server` (`service_center`) and `job-server` (`http.ping` / `proxy_health_probe`).

///|
fn parse_strict_ipv4_octets(host : String) -> (Int32, Int32, Int32, Int32)? {
  let parts : Array[String] = []
  for part in host.split(".") {
    parts.push(part.to_owned())
  }
  if parts.length() != 4 {
    return None
  }
  let nums : Array[Int32] = []
  for p in parts {
    if p.is_empty() || p.length() > 3 {
      return None
    }
    if p.length() > 1 && p.has_prefix("0") {
      return None
    }
    for ch in p {
      if ch < '0' || ch > '9' {
        return None
      }
    }
    let n = @string.parse_int(p) catch { _ => return None }
    if n < 0 || n > 255 {
      return None
    }
    nums.push(n)
  }
  Some((nums[0], nums[1], nums[2], nums[3]))
}

///|
fn parse_ipv4_component(part : String) -> (UInt64, Bool)? {
  if part.is_empty() {
    return None
  }
  let lower = part.to_lower()
  if lower.has_prefix("0x") {
    let digits = lower[2:]
    if digits.is_empty() || digits.length() > 8 {
      return None
    }
    let mut val : UInt64 = 0UL
    for ch in digits {
      let d : UInt64 = if ch >= '0' && ch <= '9' {
        (ch.to_int() - '0'.to_int()).to_uint64()
      } else if ch >= 'a' && ch <= 'f' {
        (ch.to_int() - 'a'.to_int() + 10).to_uint64()
      } else {
        return None
      }
      val = (val << 4) | d
    }
    return Some((val, true))
  }
  if lower.length() > 1 && lower.has_prefix("0") {
    let mut val : UInt64 = 0UL
    for ch in lower {
      if ch < '0' || ch > '7' {
        return None
      }
      val = (val << 3) | (ch.to_int() - '0'.to_int()).to_uint64()
      if val > 0xFFFFFFFFUL {
        return None
      }
    }
    return Some((val, true))
  }
  let mut val : UInt64 = 0UL
  for ch in lower {
    if ch < '0' || ch > '9' {
      return None
    }
    val = val * 10UL + (ch.to_int() - '0'.to_int()).to_uint64()
    if val > 0xFFFFFFFFUL {
      return None
    }
  }
  Some((val, false))
}

///|
fn is_numeric_label_candidate(label : String) -> Bool {
  if label.is_empty() {
    return false
  }
  let lower = label.to_lower()
  if lower.has_prefix("0x") {
    let rest = lower[2:]
    if rest.is_empty() {
      return false
    }
    for ch in rest {
      let ok = (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f')
      if !ok {
        return false
      }
    }
    return true
  }
  for ch in lower {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
/// Parses both canonical dotted-decimal IPv4 and non-canonical BSD/WHATWG `inet_aton` forms
/// (integer `2130706433`, hex `0x7f000001`, octal `0177.0.0.1`, shorthand `127.1`).
/// Returns `(octets, is_non_canonical)`.
fn parse_any_ipv4(host : String) -> ((Int32, Int32, Int32, Int32), Bool)? {
  let clean = if host.has_suffix(".") && host.length() > 1 {
    host[:host.length() - 1].to_owned()
  } else {
    host
  }
  let parts : Array[String] = []
  for part in clean.split(".") {
    parts.push(part.to_owned())
  }
  if parts.is_empty() || parts.length() > 4 {
    return None
  }
  let parsed : Array[UInt64] = []
  let mut non_canonical = parts.length() != 4 || host.has_suffix(".")
  for p in parts {
    match parse_ipv4_component(p) {
      Some((v, non_dec)) => {
        if non_dec {
          non_canonical = true
        }
        parsed.push(v)
      }
      None => return None
    }
  }
  let addr_u64 : UInt64 = match parsed.length() {
    1 => parsed[0]
    2 => {
      if parsed[0] > 255UL || parsed[1] > 0xFFFFFFUL {
        return None
      }
      (parsed[0] << 24) | parsed[1]
    }
    3 => {
      if parsed[0] > 255UL || parsed[1] > 255UL || parsed[2] > 0xFFFFUL {
        return None
      }
      (parsed[0] << 24) | (parsed[1] << 16) | parsed[2]
    }
    4 => {
      if parsed[0] > 255UL ||
        parsed[1] > 255UL ||
        parsed[2] > 255UL ||
        parsed[3] > 255UL {
        return None
      }
      (parsed[0] << 24) | (parsed[1] << 16) | (parsed[2] << 8) | parsed[3]
    }
    _ => return None
  }
  let a = ((addr_u64 >> 24) & 0xFFUL).to_int()
  let b = ((addr_u64 >> 16) & 0xFFUL).to_int()
  let c = ((addr_u64 >> 8) & 0xFFUL).to_int()
  let d = (addr_u64 & 0xFFUL).to_int()
  Some(((a, b, c, d), non_canonical))
}

///|
fn parse_hex_group(s : String) -> UInt32? {
  if s.is_empty() || s.length() > 4 {
    return None
  }
  let mut val : UInt32 = 0U
  for ch in s {
    let d : UInt32 = if ch >= '0' && ch <= '9' {
      (ch.to_int() - '0'.to_int()).reinterpret_as_uint()
    } else if ch >= 'a' && ch <= 'f' {
      (ch.to_int() - 'a'.to_int() + 10).reinterpret_as_uint()
    } else if ch >= 'A' && ch <= 'F' {
      (ch.to_int() - 'A'.to_int() + 10).reinterpret_as_uint()
    } else {
      return None
    }
    val = (val << 4) | d
  }
  Some(val)
}

///|
/// Full RFC 4291 IPv6 parser supporting `::` compression, leading zeros, zone IDs (`%...`),
/// and embedded dotted-decimal IPv4 tail (e.g. `0:0:0:0:0:ffff:127.0.0.1`).
fn parse_ipv6_hextets(host : String) -> FixedArray[UInt32]? {
  let raw = host.to_lower()
  let no_zone = match raw.find("%") {
    Some(idx) => raw[:idx].to_owned()
    None => raw
  }
  if no_zone.is_empty() {
    return None
  }
  let (left_str, right_opt) : (String, String?) = match no_zone.find("::") {
    Some(idx) => {
      let right = no_zone[idx + 2:].to_owned()
      if right.contains("::") {
        return None
      }
      (no_zone[:idx].to_owned(), Some(right))
    }
    None => (no_zone, None)
  }
  let parse_side = fn(side : String, allow_ipv4_tail : Bool) -> Array[UInt32]? {
    let out : Array[UInt32] = []
    if side.is_empty() {
      return Some(out)
    }
    let segs : Array[String] = []
    for seg in side.split(":") {
      segs.push(seg.to_owned())
    }
    for i in 0..<segs.length() {
      let seg = segs[i]
      if allow_ipv4_tail && i == segs.length() - 1 && seg.contains(".") {
        match parse_strict_ipv4_octets(seg) {
          Some((a, b, c, d)) => {
            out.push((a.reinterpret_as_uint() << 8) | b.reinterpret_as_uint())
            out.push((c.reinterpret_as_uint() << 8) | d.reinterpret_as_uint())
          }
          None => return None
        }
      } else {
        match parse_hex_group(seg) {
          Some(v) => out.push(v)
          None => return None
        }
      }
    }
    Some(out)
  }
  let out = FixedArray::make(8, 0U)
  match right_opt {
    None => {
      guard parse_side(left_str, true) is Some(groups) && groups.length() == 8 else {
        return None
      }
      for i in 0..<8 {
        out[i] = groups[i]
      }
      Some(out)
    }
    Some(right_str) => {
      guard parse_side(left_str, false) is Some(left_groups) else {
        return None
      }
      guard parse_side(right_str, true) is Some(right_groups) else {
        return None
      }
      let total = left_groups.length() + right_groups.length()
      if total >= 8 {
        return None
      }
      for i in 0..<left_groups.length() {
        out[i] = left_groups[i]
      }
      let right_start = 8 - right_groups.length()
      for i in 0..<right_groups.length() {
        out[right_start + i] = right_groups[i]
      }
      Some(out)
    }
  }
}

///|
fn ipv4_in_cidr(host : String, cidr : String) -> Bool {
  match cidr.find("/") {
    None => false
    Some(idx) => {
      let net_str = cidr[:idx].to_owned()
      let prefix = @string.parse_int(cidr[idx + 1:]) catch { _ => return false }
      if prefix < 0 || prefix > 32 {
        return false
      }
      match
        (parse_strict_ipv4_octets(host), parse_strict_ipv4_octets(net_str)) {
        (Some((a1, b1, c1, d1)), Some((a2, b2, c2, d2))) => {
          if prefix == 0 {
            return true
          }
          let h_u = (a1.reinterpret_as_uint() << 24) |
            (b1.reinterpret_as_uint() << 16) |
            (c1.reinterpret_as_uint() << 8) |
            d1.reinterpret_as_uint()
          let n_u = (a2.reinterpret_as_uint() << 24) |
            (b2.reinterpret_as_uint() << 16) |
            (c2.reinterpret_as_uint() << 8) |
            d2.reinterpret_as_uint()
          let mask = 0xFFFFFFFFU << (32 - prefix)
          (h_u & mask) == (n_u & mask)
        }
        _ => false
      }
    }
  }
}

///|
fn is_host_allowlisted(host : String, allowed_hosts : Array[String]) -> Bool {
  let h = host.to_lower()
  for entry in allowed_hosts {
    let p = entry.trim().to_lower().to_owned()
    if p.is_empty() {
      continue
    }
    if p == h {
      return true
    }
    if p.has_prefix("*.") {
      let suffix = p[1:].to_owned()
      if h.has_suffix(suffix) && h.length() > suffix.length() {
        return true
      }
    }
    if p.contains("/") && ipv4_in_cidr(h, p) {
      return true
    }
  }
  false
}

///|
fn is_blocked_ipv4(a : Int32, b : Int32) -> Bool {
  a == 0 ||
  a == 10 ||
  a == 127 ||
  (a == 100 && b >= 64 && b <= 127) ||
  (a == 169 && b == 254) ||
  (a == 172 && b >= 16 && b <= 31) ||
  (a == 192 && b == 168) ||
  a >= 224
}

///|
fn is_blocked_ipv6(host : String) -> Bool {
  match parse_ipv6_hextets(host) {
    None => true // fail-closed on malformed colon-containing host
    Some(g) => {
      let zero_prefix_6 = g[0] == 0U &&
        g[1] == 0U &&
        g[2] == 0U &&
        g[3] == 0U &&
        g[4] == 0U &&
        g[5] == 0U
      let zero_prefix_5 = g[0] == 0U &&
        g[1] == 0U &&
        g[2] == 0U &&
        g[3] == 0U &&
        g[4] == 0U
      // Unspecified (::), Loopback (::1), and deprecated IPv4-compatible (::/96)
      if zero_prefix_6 {
        if g[6] == 0U && (g[7] == 0U || g[7] == 1U) {
          return true
        }
        let a = (g[6] >> 8).reinterpret_as_int()
        let b = (g[6] & 0xFFU).reinterpret_as_int()
        return is_blocked_ipv4(a, b)
      }
      // IPv4-mapped (::ffff:0:0/96)
      if zero_prefix_5 && g[5] == 0xFFFFU {
        let a = (g[6] >> 8).reinterpret_as_int()
        let b = (g[6] & 0xFFU).reinterpret_as_int()
        return is_blocked_ipv4(a, b)
      }
      // IPv4-translated (::ffff:0:0:0/96)
      if g[0] == 0U &&
        g[1] == 0U &&
        g[2] == 0U &&
        g[3] == 0U &&
        g[4] == 0xFFFFU &&
        g[5] == 0U {
        let a = (g[6] >> 8).reinterpret_as_int()
        let b = (g[6] & 0xFFU).reinterpret_as_int()
        return is_blocked_ipv4(a, b)
      }
      // NAT64 well-known prefix (64:ff9b::/96)
      if g[0] == 0x0064U &&
        g[1] == 0xFF9BU &&
        g[2] == 0U &&
        g[3] == 0U &&
        g[4] == 0U &&
        g[5] == 0U {
        let a = (g[6] >> 8).reinterpret_as_int()
        let b = (g[6] & 0xFFU).reinterpret_as_int()
        return is_blocked_ipv4(a, b)
      }
      // NAT64 local-use prefix (RFC 8215, 64:ff9b:1::/48)
      if g[0] == 0x0064U && g[1] == 0xFF9BU && g[2] == 0x0001U {
        return true
      }
      // Teredo tunneling (RFC 4380, 2001::/32)
      if g[0] == 0x2001U && g[1] == 0x0000U {
        return true
      }
      // 6to4 (2002::/16)
      if g[0] == 0x2002U {
        let a = (g[1] >> 8).reinterpret_as_int()
        let b = (g[1] & 0xFFU).reinterpret_as_int()
        return is_blocked_ipv4(a, b)
      }
      // Discard-only (100::/64)
      if g[0] == 0x0100U && g[1] == 0U && g[2] == 0U && g[3] == 0U {
        return true
      }
      // ULA (fc00::/7), Link-Local (fe80::/10), Site-Local (fec0::/10), Multicast (ff00::/8)
      (g[0] & 0xFE00U) == 0xFC00U ||
      (g[0] & 0xFFC0U) == 0xFE80U ||
      (g[0] & 0xFFC0U) == 0xFEC0U ||
      (g[0] & 0xFF00U) == 0xFF00U
    }
  }
}

///|
fn is_blocked_hostname(host : String) -> Bool {
  let mut h = host.to_lower()
  while h.has_suffix(".") && h.length() > 1 {
    h = h[:h.length() - 1].to_owned()
  }
  if h.is_empty() {
    return true
  }
  // Reject malformed IPv4-like numeric TLD labels (e.g. `09.0.0.1`, `127.0.0.256`, `0x7f.1`)
  let last_label = match h.rev_find(".") {
    Some(idx) => h[idx + 1:].to_owned()
    None => h
  }
  if is_numeric_label_candidate(last_label) {
    return true
  }
  h == "localhost" ||
  h.has_suffix(".localhost") ||
  h == "localhost.localdomain" ||
  h == "metadata.google.internal" ||
  h == "metadata.goog" ||
  h == "metadata" ||
  h == "instance-data"
}

///|
fn is_valid_ipv6_literal_chars(host : String) -> Bool {
  if host.is_empty() {
    return false
  }
  for ch in host {
    let ok = (ch >= '0' && ch <= '9') ||
      (ch >= 'a' && ch <= 'f') ||
      (ch >= 'A' && ch <= 'F') ||
      ch == ':' ||
      ch == '.'
    if !ok {
      return false
    }
  }
  true
}

///|
/// Strict RFC 952/1123 ASCII LDH hostname validator.
/// Rejects percent-encoding (`%`), non-ASCII / fullwidth Unicode characters, empty labels (`..`),
/// and leading/trailing hyphens so WHATWG/IDNA parsers in JS/native HTTP clients cannot normalize
/// an obfuscated host into a loopback or link-local address.
fn is_valid_ascii_hostname(host : String) -> Bool {
  if host.is_empty() || host.length() > 253 {
    return false
  }
  let trimmed = if host.has_suffix(".") {
    host[:host.length() - 1]
  } else {
    host[:]
  }
  if trimmed.is_empty() || trimmed.has_prefix(".") || trimmed.has_suffix(".") {
    return false
  }
  for label in trimmed.split(".") {
    if label.is_empty() || label.length() > 63 {
      return false
    }
    if label.has_prefix("-") || label.has_suffix("-") {
      return false
    }
    for ch in label {
      let ok = (ch >= 'a' && ch <= 'z') ||
        (ch >= 'A' && ch <= 'Z') ||
        (ch >= '0' && ch <= '9') ||
        ch == '-'
      if !ok {
        return false
      }
    }
  }
  true
}

///|
fn extract_and_validate_host(
  raw_url : String,
) -> String raise @ciallo_core.HttpError {
  for ch in raw_url {
    let c = ch.to_int()
    if c <= 0x20 || c == 0x7F || ch == '\\' {
      raise err_bad_request("upstream URL contains invalid characters")
    }
  }
  let parsed = @url.Url::parse(raw_url[:]) catch {
    _ => raise err_bad_request("invalid upstream URL")
  }
  let scheme = parsed.scheme.to_lower()
  if scheme != "http" && scheme != "https" {
    raise err_bad_request("baseUrl must start with http:// or https://")
  }
  if parsed.host.is_empty() || parsed.host.contains("@") {
    raise err_bad_request("baseUrl contains invalid authority")
  }
  let port_str = parsed.port()
  if !port_str.is_empty() {
    let port_num = @string.parse_int(port_str) catch {
      _ => raise err_bad_request("baseUrl contains invalid port")
    }
    if port_num < 1 || port_num > 65535 {
      raise err_bad_request("baseUrl port out of range")
    }
  }
  let raw_hostname = parsed.hostname()
  if parsed.host.has_prefix("[") {
    if !raw_hostname.has_prefix("[") || !raw_hostname.has_suffix("]") {
      raise err_bad_request("baseUrl contains malformed IPv6 host")
    }
    let host = raw_hostname[1:raw_hostname.length() - 1].to_owned()
    if !is_valid_ipv6_literal_chars(host) {
      raise err_bad_request("baseUrl contains invalid IPv6 host characters")
    }
    return host
  }
  if raw_hostname.is_empty() {
    raise err_bad_request("baseUrl host must not be empty")
  }
  if raw_hostname.contains(":") {
    raise err_bad_request("baseUrl IPv6 host must be bracketed")
  }
  if !is_valid_ascii_hostname(raw_hostname) {
    raise err_bad_request(
      "baseUrl host must be a valid ASCII hostname or IP literal",
    )
  }
  raw_hostname
}

///|
/// Validates an upstream HTTP/HTTPS URL against SSRF rules using `unmbt/webstd/url`,
/// blocking private/loopback/link-local/metadata addresses across canonical & non-canonical
/// IPv4 (integer/octal/hex/shorthand), strict ASCII LDH hostnames (no `%` or non-ASCII),
/// and full RFC 4291 / NAT64 / Teredo IPv6 encodings.
///
/// Note on DNS rebinding: `unmbt/ciallo` `HttpClient` does not yet expose a pre-connect
/// resolved-IP hook; production deployments facing untrusted hostnames should additionally
/// pin `PROXY_ALLOWED_HOSTS` and enforce egress firewalling.
pub fn validate_upstream_url(
  raw : String,
  allowed_hosts~ : Array[String] = [],
  disallow_query_fragment~ : Bool = false,
) -> String raise @ciallo_core.HttpError {
  let trimmed = raw.trim().to_owned()
  if disallow_query_fragment && (trimmed.contains("?") || trimmed.contains("#")) {
    raise err_bad_request("baseUrl must not contain query string or fragment")
  }
  let host = extract_and_validate_host(trimmed)
  if !is_host_allowlisted(host, allowed_hosts) {
    let blocked = if host.contains(":") {
      is_blocked_ipv6(host)
    } else {
      match parse_any_ipv4(host) {
        Some(((a, b, _, _), non_canonical)) =>
          non_canonical || is_blocked_ipv4(a, b)
        None => is_blocked_hostname(host)
      }
    }
    if blocked {
      raise err_bad_request(
        "baseUrl target host is not allowed (SSRF protection)",
        code="SSRF_BLOCKED",
      )
    }
  }
  if trimmed.has_suffix("/") && trimmed.length() > 8 {
    trimmed[:trimmed.length() - 1].to_owned()
  } else {
    trimmed
  }
}

///|
/// Builds an `HttpSendOptions::on_redirect` guard that re-validates every redirect target
/// against `validate_upstream_url` before following it.
pub fn ssrf_redirect_guard(
  allowed_hosts~ : Array[String] = [],
) -> (Int32, String, String) -> @runtime.RedirectDecision {
  (_hop, _current_url, target_url) => {
    ignore(validate_upstream_url(target_url, allowed_hosts~)) catch {
      _ =>
        return @runtime.RedirectDecision::Reject(
          "redirect target blocked by SSRF policy",
        )
    }
    @runtime.RedirectDecision::Follow
  }
}
