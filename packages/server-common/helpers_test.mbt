///|
test "has_session_permission enforces colon boundary on wildcard grants" {
  let mk_sess = fn(perms : Array[String]) -> @security.TokenSessionRecord {
    @security.TokenSessionRecord::TokenSessionRecord(
      token_id="tok-1",
      subject="1",
      roles=[],
      permissions=perms,
      revision=1L,
      issued_at_ms=1_000L,
      expires_at_ms=2_000L,
    )
  }
  let scoped = mk_sess(["sys:user:*"])
  assert_true(@common.has_session_permission(scoped, "sys:user:list"))
  assert_true(@common.has_session_permission(scoped, "sys:user:delete"))
  // Must NOT match sibling namespace lacking the `:` boundary
  assert_false(@common.has_session_permission(scoped, "sys:user2:list"))
  assert_false(@common.has_session_permission(scoped, "sys:user"))

  let star = mk_sess(["*"])
  assert_true(@common.has_session_permission(star, "anything:here"))

  let triple = mk_sess(["*:*:*"])
  assert_true(@common.has_session_permission(triple, "sys:role:edit"))
}
