///|
/// Upstream URL normalization and SSRF protection helpers for Service Center.

///|
fn parse_ipv4_octets(host : String) -> (Int32, Int32, Int32, Int32)? {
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
fn ipv4_in_cidr(host : String, cidr : String) -> Bool {
  match cidr.find("/") {
    None => false
    Some(idx) => {
      let net_str = cidr[:idx].to_owned()
      let prefix = @string.parse_int(cidr[idx + 1:]) catch { _ => return false }
      if prefix < 0 || prefix > 32 {
        return false
      }
      match (parse_ipv4_octets(host), parse_ipv4_octets(net_str)) {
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
  let raw = host.to_lower()
  let h = match raw.find("%") {
    Some(idx) => raw[:idx].to_owned()
    None => raw
  }
  if h == "::1" ||
    h == "::" ||
    h == "0:0:0:0:0:0:0:1" ||
    h == "0:0:0:0:0:0:0:0" ||
    h.has_prefix("fc") ||
    h.has_prefix("fd") ||
    h.has_prefix("fe8") ||
    h.has_prefix("fe9") ||
    h.has_prefix("fea") ||
    h.has_prefix("feb") ||
    h.has_prefix("ff") {
    return true
  }
  if h.has_prefix("::ffff:") {
    match parse_ipv4_octets(h[7:].to_owned()) {
      Some((a, b, _, _)) => return is_blocked_ipv4(a, b)
      None => return true
    }
  }
  false
}

///|
fn is_blocked_hostname(host : String) -> Bool {
  let mut h = host.to_lower()
  while h.has_suffix(".") && h.length() > 1 {
    h = h[:h.length() - 1].to_owned()
  }
  h == "localhost" ||
  h.has_suffix(".localhost") ||
  h == "localhost.localdomain" ||
  h == "metadata.google.internal" ||
  h == "metadata.goog"
}

///|
fn extract_upstream_host(trimmed : String) -> String raise @ciallo.HttpError {
  let lower = trimmed.to_lower()
  let rest = if lower.has_prefix("http://") {
    trimmed[7:].to_owned()
  } else {
    trimmed[8:].to_owned()
  }
  let mut end = rest.length()
  match rest.find("/") {
    Some(i) if i < end => end = i
    _ => ()
  }
  match rest.find("?") {
    Some(i) if i < end => end = i
    _ => ()
  }
  match rest.find("#") {
    Some(i) if i < end => end = i
    _ => ()
  }
  let authority = rest[:end].to_owned()
  if authority.is_empty() || authority.contains("@") {
    raise @common.err_bad_request("baseUrl contains invalid authority")
  }
  if authority.has_prefix("[") {
    match authority.find("]") {
      Some(close_idx) => {
        let host = authority[1:close_idx].to_owned()
        let tail = authority[close_idx + 1:].to_owned()
        if !tail.is_empty() && !tail.has_prefix(":") {
          raise @common.err_bad_request("baseUrl contains invalid IPv6 host")
        }
        if host.is_empty() {
          raise @common.err_bad_request("baseUrl host must not be empty")
        }
        host
      }
      None =>
        raise @common.err_bad_request("baseUrl has unterminated IPv6 host")
    }
  } else {
    let host = match authority.find(":") {
      Some(idx) => {
        if authority.rev_find(":") != Some(idx) {
          raise @common.err_bad_request("baseUrl IPv6 host must be bracketed")
        }
        authority[:idx].to_owned()
      }
      None => authority
    }
    if host.is_empty() {
      raise @common.err_bad_request("baseUrl host must not be empty")
    }
    host
  }
}

///|
fn validate_base_url(
  raw : String,
  allowed_hosts~ : Array[String] = [],
) -> String raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  let lower = trimmed.to_lower()
  if !lower.has_prefix("http://") && !lower.has_prefix("https://") {
    raise @common.err_bad_request("baseUrl must start with http:// or https://")
  }
  let host = extract_upstream_host(trimmed)
  if !is_host_allowlisted(host, allowed_hosts) {
    let blocked = match parse_ipv4_octets(host) {
      Some((a, b, _, _)) => is_blocked_ipv4(a, b)
      None =>
        if host.contains(":") {
          is_blocked_ipv6(host)
        } else {
          is_blocked_hostname(host)
        }
    }
    if blocked {
      raise @common.err_bad_request(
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
