///|
/// Upstream URL normalization and SSRF protection helpers for Service Center.
/// Delegates to the shared `@common.validate_upstream_url` validator (`unmbt/webstd/url` +
/// full IPv4/IPv6 SSRF rules).

///|
fn validate_base_url(
  raw : String,
  allowed_hosts~ : Array[String] = [],
) -> String raise @ciallo.HttpError {
  @common.validate_upstream_url(
    raw,
    allowed_hosts~,
    disallow_query_fragment=true,
  )
}
