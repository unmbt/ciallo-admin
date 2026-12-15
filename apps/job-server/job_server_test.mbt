///|
async test "job-server exposes camelCase job list and validates 5-field CronExpr" {
  for j in @job_server.default_jobs() {
    assert_true(@job_server.validate_cron(j.cron_expr))
  }
  assert_false(@job_server.validate_cron("invalid cron"))
  let app = @job_server.build_job_app(runtime_target="test")
  let client = @testing.TestClient::TestClient(app)
  let resp = client.get("/api/v1/jobs")
  assert_eq(resp.status, 200)
  let body = resp.body.read_all_text()
  assert_true(body.contains("\"jobCode\":\"audit_log_archive\""))
  assert_true(body.contains("\"cronExpr\":\"0 2 * * *\""))
}
