///|
test "camelCase schema & JSON round-trip for snake_case DTOs and generic PageResult[T]" {
  let item : @common.UserItem = {
    user_id: 10001L,
    user_name: "admin",
    nick_name: "Administrator",
    dept_id: Some(10L),
    status: 1,
    created_at: 1_700_000_000_000L,
    password_hash: "argon2-secret",
  }
  let page : @common.PageResult[@common.UserItem] = {
    page_num: 1,
    page_size: 20,
    total_count: 1L,
    records: [item],
  }
  let j = page.to_json()
  let s = j.stringify()
  assert_true(s.contains("\"pageNum\":1"))
  assert_true(s.contains("\"pageSize\":20"))
  assert_true(s.contains("\"totalCount\":\"1\""))
  assert_true(s.contains("\"userId\":\"10001\""))
  assert_true(s.contains("\"userName\":\"admin\""))
  assert_true(s.contains("\"nickName\":\"Administrator\""))
  assert_true(s.contains("\"deptId\":\"10\""))
  // Round-trip back via generated FromJson
  let decoded : @common.PageResult[@common.UserItem] = @json.from_json(j)
  assert_eq(decoded, page)

  // Verify Schema omits sensitive passwordHash and marks contains_dynamic_or_sensitive = true
  let node = @schema.Schema::schema_node((None : @common.UserItem?))
  let compiled = @schema.CompiledSchema::compile(node)
  assert_true(
    @schema.Schema::contains_dynamic_or_sensitive((None : @common.UserItem?)),
  )
  let normalized = compiled.normalize(item.to_json())
  assert_false(normalized.stringify().contains("passwordHash"))
  assert_true(normalized.stringify().contains("\"userName\":\"admin\""))
}

///|
async test "enterprise_hooks enforce AuditHook, BlockAttackHook, and SoftDeleteHook(ZeroOrId) on MySQL dialect" {
  let mock = @driver.MemoryMockDriver::MemoryMockDriver(
    dialect=@dialect.DialectKind::MySql,
  )
  let db = @orm_query.Db::Db(
    mock,
    hooks=@common.enterprise_hooks(),
    default_ctx=@orm_query.QueryContext::QueryContext(
      actor_id="super-admin",
      now_micros=1_700_000_555_000L,
    ),
  )
  mock.push_exec_result(@driver.ExecResult::ExecResult(rows_affected=1L))
  ignore(
    db.insert(
      @orm_ast.InsertAst::InsertAst(table="sys_user", columns=["user_name"], values=[
        [@orm_schema.SqlValue::Text("alice")],
      ]),
    ),
  )
  let ins = mock.recorded_queries()[0]
  assert_true(ins.sql.contains("`created_by`"))
  assert_true(ins.sql.contains("`updated_by`"))

  let mut rejected = false
  ignore(db.delete(@orm_ast.DeleteAst::DeleteAst(table="sys_user"))) catch {
    @codec.DataError::QueryRejected(_) => rejected = true
    _ => ()
  }
  assert_true(rejected)
}
