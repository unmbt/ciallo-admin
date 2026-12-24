///|
test "substitute_secret_placeholders is single-pass and prevents chained secret exfiltration" {
  let secrets : Map[String, String] = Map([
    ("a", "${secret:b}"),
    ("b", "TOP_SECRET_VALUE"),
  ])
  let out = substitute_secret_placeholders("Bearer ${secret:a}", secrets)
  assert_eq(out, "Bearer ${secret:b}")
  assert_false(out.contains("TOP_SECRET_VALUE"))
}

///|
test "join_upstream_url percent-encodes preset and caller query values" {
  let preset : Map[String, String] = Map([("token", "a&admin=1#frag")])
  let url = join_upstream_url(
    "https://api.example.com",
    "/v1/data",
    preset,
    Some("q=hello%20world&extra=1"),
    Map([]),
  )
  assert_true(url.contains("token=a%26admin%3D1%23frag"))
  assert_false(url.contains("&admin=1"))
  assert_true(url.contains("extra=1"))
}

///|
test "build_proxy_cache_key isolates cached responses by session subject" {
  let hdrs = @http.Headers::Headers()
  let k1 = build_proxy_cache_key(
    1L,
    "1001",
    "svc",
    "ep",
    "RAW",
    "https://api.example.com/v1/me",
    hdrs,
    [],
  )
  let k2 = build_proxy_cache_key(
    1L,
    "1002",
    "svc",
    "ep",
    "RAW",
    "https://api.example.com/v1/me",
    hdrs,
    [],
  )
  assert_not_eq(k1, k2)
  assert_true(k1.contains("subj:1001"))
  assert_true(k2.contains("subj:1002"))
}
