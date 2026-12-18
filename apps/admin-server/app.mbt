///|
pub let admin_db_key : @ciallo.ContextKey[@orm_query.Db] = @ciallo.ContextKey::new(
  "ciallo.admin.db",
  missing_status=500,
)

///|
pub fn admin_api_info() -> @ciallo.OpenApiInfo {
  @ciallo.OpenApiInfo::OpenApiInfo(
    title="Ciallo Admin Server API",
    version="0.1.0",
    description="Enterprise fullstack admin API built with unmbt/ciallo (REST + RFC 9457 ProblemDetails + camelCase Eden TS)",
  )
}

///|
pub let default_dev_aead_master_key : String = "ciallo-admin-dev-aead-master-key-change-me"

///|
pub let default_dev_admin_password : String = "admin123"

///|
/// Runtime configuration for `apps/admin-server`, loaded via `@config.ConfigLoader`
/// supporting `.env` defaults overridden by process environment variables.
#derive(Debug, Eq)
pub(all) struct AdminServerConfig {
  app_env : String
  host : String
  port : Int32
  worker_id : Int32
  db_url : String
  redis_url : String?
  aead_master_key : @config.Secret[String]
  aead_key_id : String
  storage_local_root : String
  job_server_url : String?
  job_server_token : @config.Secret[String]?
  cors_allowed_origins : Array[String]
  cors_allow_localhost_any_port : Bool
  trust_proxy : Bool
  trusted_proxy_cidrs : Array[String]
  proxy_allowed_hosts : Array[String]
  max_concurrent_requests : Int32
  admin_init_password : @config.Secret[String]
  session_ttl_secs : Int32
  safe_auth_ttl_secs : Int32
  application_name : String
}

///|
pub fn default_cors_origins() -> Array[String] {
  [
    "http://localhost:5173", "http://localhost:5174", "http://127.0.0.1:5173", "http://127.0.0.1:5174",
  ]
}

///|
pub fn AdminServerConfig::AdminServerConfig(
  app_env~ : String = "development",
  host~ : String = "127.0.0.1",
  port~ : Int32 = 8080,
  worker_id~ : Int32 = 1,
  db_url~ : String = ":memory:",
  redis_url? : String,
  aead_master_key~ : @config.Secret[String] = @config.Secret::Secret(
    default_dev_aead_master_key,
  ),
  aead_key_id~ : String = "k1",
  storage_local_root~ : String = "./data/uploads",
  job_server_url? : String,
  job_server_token? : @config.Secret[String],
  cors_allowed_origins~ : Array[String] = default_cors_origins(),
  cors_allow_localhost_any_port~ : Bool = true,
  trust_proxy~ : Bool = false,
  trusted_proxy_cidrs~ : Array[String] = [],
  proxy_allowed_hosts~ : Array[String] = [],
  max_concurrent_requests~ : Int32 = 256,
  admin_init_password~ : @config.Secret[String] = @config.Secret::Secret(
    default_dev_admin_password,
  ),
  session_ttl_secs~ : Int32 = 7200,
  safe_auth_ttl_secs~ : Int32 = 300,
  application_name~ : String = "ciallo-admin-server",
) -> AdminServerConfig {
  let raw_aead = aead_master_key.expose().trim().to_owned()
  let effective_aead = if raw_aead.is_empty() {
    @config.Secret::Secret(default_dev_aead_master_key)
  } else {
    @config.Secret::Secret(raw_aead)
  }
  let raw_pwd = admin_init_password.expose()
  let effective_pwd = if raw_pwd.is_empty() {
    @config.Secret::Secret(default_dev_admin_password)
  } else {
    admin_init_password
  }
  let normalized_env = app_env.trim().to_lower().to_owned()
  {
    app_env: if normalized_env.is_empty() {
      "development"
    } else {
      normalized_env
    },
    host,
    port: if port > 0 {
      port
    } else {
      8080
    },
    worker_id,
    db_url,
    redis_url,
    aead_master_key: effective_aead,
    aead_key_id: if aead_key_id.trim().is_empty() {
      "k1"
    } else {
      aead_key_id.trim().to_owned()
    },
    storage_local_root: if storage_local_root.trim().is_empty() {
      "./data/uploads"
    } else {
      storage_local_root.trim().to_owned()
    },
    job_server_url,
    job_server_token,
    cors_allowed_origins,
    cors_allow_localhost_any_port,
    trust_proxy,
    trusted_proxy_cidrs,
    proxy_allowed_hosts,
    max_concurrent_requests: if max_concurrent_requests > 0 {
      max_concurrent_requests
    } else {
      256
    },
    admin_init_password: effective_pwd,
    session_ttl_secs: if session_ttl_secs > 0 {
      session_ttl_secs
    } else {
      7200
    },
    safe_auth_ttl_secs: if safe_auth_ttl_secs > 0 {
      safe_auth_ttl_secs
    } else {
      300
    },
    application_name: if application_name.trim().is_empty() {
      "ciallo-admin-server"
    } else {
      application_name.trim().to_owned()
    },
  }
}

///|
/// Validates runtime configuration safety constraints.
/// Fails fast when `worker_id` is outside Snowflake's `0..=1023` range, or when
/// `APP_ENV=production` still uses default weak secrets, missing `JOB_SERVER_TOKEN`
/// (with `JOB_SERVER_URL` configured), or `cors_allow_localhost_any_port=true`.
pub fn validate_admin_config(
  config : AdminServerConfig,
) -> Unit raise @config.ConfigError {
  if config.worker_id < 0 || config.worker_id > 1023 {
    raise @config.ConfigError::DecodeFailed(
      "WORKER_ID must be between 0 and 1023 (got \{config.worker_id})",
    )
  }
  if config.app_env.trim().to_lower() == "production" {
    let aead = config.aead_master_key.expose()
    if aead == default_dev_aead_master_key || aead.length() < 16 {
      raise @config.ConfigError::DecodeFailed(
        "production startup rejected: AEAD_MASTER_KEY must be set to a strong non-default value (>= 16 chars)",
      )
    }
    let pwd = config.admin_init_password.expose()
    if pwd == default_dev_admin_password || pwd.length() < 8 {
      raise @config.ConfigError::DecodeFailed(
        "production startup rejected: ADMIN_INIT_PASSWORD must be changed from default and >= 8 chars",
      )
    }
    match config.job_server_url {
      Some(u) if !u.trim().is_empty() => {
        let tok_ok = match config.job_server_token {
          Some(t) => !t.expose().trim().is_empty()
          None => false
        }
        if !tok_ok {
          raise @config.ConfigError::DecodeFailed(
            "production startup rejected: JOB_SERVER_TOKEN is required when JOB_SERVER_URL is set",
          )
        }
      }
      _ => ()
    }
    if config.cors_allow_localhost_any_port {
      raise @config.ConfigError::DecodeFailed(
        "production startup rejected: CORS_ALLOW_LOCALHOST_ANY_PORT must be false",
      )
    }
  }
}

///|
fn cfg_string(
  obj : Map[String, Json],
  key : String,
  fallback : String,
) -> String {
  match obj.get(key) {
    Some(String(s)) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        fallback
      } else {
        t
      }
    }
    Some(Number(n, ..)) => n.to_int().to_string()
    _ => fallback
  }
}

///|
fn cfg_opt_string(obj : Map[String, Json], key : String) -> String? {
  match obj.get(key) {
    Some(String(s)) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    _ => None
  }
}

///|
fn cfg_int32(obj : Map[String, Json], key : String, fallback : Int32) -> Int32 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int()
    Some(String(s)) => @string.parse_int(s.trim()) catch { _ => fallback }
    _ => fallback
  }
}

///|
fn cfg_bool(obj : Map[String, Json], key : String, fallback : Bool) -> Bool {
  match obj.get(key) {
    Some(True) => true
    Some(False) => false
    Some(String(s)) => {
      let low = s.trim().to_owned().to_lower()
      if low == "true" || low == "1" || low == "yes" {
        true
      } else if low == "false" || low == "0" || low == "no" {
        false
      } else {
        fallback
      }
    }
    _ => fallback
  }
}

///|
fn parse_csv_list(raw : String) -> Array[String] {
  let out : Array[String] = []
  for part in raw.split(",") {
    let trimmed = part.trim().to_owned()
    if !trimmed.is_empty() {
      out.push(trimmed)
    }
  }
  out
}

///|
/// Loads `AdminServerConfig` using `@config.ConfigLoader` (`.env` defaults overridden
/// by process environment variables).
pub fn load_admin_config(
  env_vars : Map[String, String],
  dotenv_content? : String,
) -> AdminServerConfig raise @config.ConfigError {
  let mut loader = @config.ConfigLoader::ConfigLoader()
  match dotenv_content {
    Some(raw) if !raw.trim().is_empty() => loader = loader.with_dotenv(raw)
    _ => ()
  }
  loader = loader.with_env_vars(env_vars)
  let merged = match loader.merged_raw() {
    Object(m) => m
    _ => Map([])
  }
  let cors_allowed_origins = match
    cfg_opt_string(merged, "cors_allowed_origins") {
    Some(raw) => {
      let parsed = parse_csv_list(raw)
      if parsed.is_empty() {
        default_cors_origins()
      } else {
        parsed
      }
    }
    None => default_cors_origins()
  }
  let trusted_proxy_cidrs = match
    cfg_opt_string(merged, "trusted_proxy_cidrs") {
    Some(raw) => parse_csv_list(raw)
    None => []
  }
  let proxy_allowed_hosts = match
    cfg_opt_string(merged, "proxy_allowed_hosts") {
    Some(raw) => parse_csv_list(raw)
    None => []
  }
  let job_server_token = cfg_opt_string(merged, "job_server_token").map(s => {
    @config.Secret::Secret(s)
  })
  AdminServerConfig::AdminServerConfig(
    app_env=cfg_string(merged, "app_env", "development"),
    host=cfg_string(merged, "host", "127.0.0.1"),
    port=cfg_int32(merged, "port", 8080),
    worker_id=cfg_int32(merged, "worker_id", 1),
    db_url=cfg_string(merged, "db_url", ":memory:"),
    redis_url?=cfg_opt_string(merged, "redis_url"),
    aead_master_key=@config.Secret::Secret(
      cfg_string(merged, "aead_master_key", default_dev_aead_master_key),
    ),
    aead_key_id=cfg_string(merged, "aead_key_id", "k1"),
    storage_local_root=cfg_string(
      merged, "storage_local_root", "./data/uploads",
    ),
    job_server_url?=cfg_opt_string(merged, "job_server_url"),
    job_server_token?,
    cors_allowed_origins~,
    cors_allow_localhost_any_port=cfg_bool(
      merged, "cors_allow_localhost_any_port", true,
    ),
    trust_proxy=cfg_bool(merged, "trust_proxy", false),
    trusted_proxy_cidrs~,
    proxy_allowed_hosts~,
    max_concurrent_requests=cfg_int32(merged, "max_concurrent_requests", 256),
    admin_init_password=@config.Secret::Secret(
      cfg_string(merged, "admin_init_password", default_dev_admin_password),
    ),
    session_ttl_secs=cfg_int32(merged, "session_ttl_secs", 7200),
    safe_auth_ttl_secs=cfg_int32(merged, "safe_auth_ttl_secs", 300),
    application_name=cfg_string(
      merged, "application_name", "ciallo-admin-server",
    ),
  )
}

///|
/// Builds an `@security.AeadKeyRing` from `AdminServerConfig` (deriving a 32-byte key
/// via `@security.derive_session_key` so arbitrary-length env secrets work safely).
pub fn build_aead_keyring(
  config : AdminServerConfig,
) -> @security.AeadKeyRing raise @ciallo.AppBuildError {
  let raw_bytes = @utf8.encode(config.aead_master_key.expose())
  let secret = @security.derive_session_key(raw_bytes[:])
  @security.AeadKeyRing::AeadKeyRing(
    primary_key_id=config.aead_key_id,
    primary_key=secret,
  ) catch {
    err =>
      raise @ciallo.AppBuildError::InvalidGuardConfig(
        reason="failed to build AEAD keyring: \{(err : Error).to_string()}",
        loc=None,
      )
  }
}

///|
/// Runs dialect-matched V1 migrations and idempotent starter seeds (31 tables,
/// super-admin `admin`, 3 roles, 77 RBAC menus, starter dicts, `local-default`
/// storage instance, and 3 starter jobs).
pub async fn init_admin_database(
  handle : @common.DatabaseHandle,
  admin_init_password~ : String = "admin123",
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
) -> @common.MigrateAndSeedReport {
  @common.migrate_and_seed(handle, admin_init_password~, now_ms=clock.now_ms())
}

///|
priv struct DbHealthCheck {
  db : @orm_query.Db
  clock : &@runtime.Clock
}

///|
impl @runtime.HealthCheck for DbHealthCheck with fn check_name(_self) -> String {
  "database"
}

///|
impl @runtime.HealthCheck for DbHealthCheck with fn check(self) -> @runtime.HealthStatus {
  let started = self.clock.now_micros()
  let rows : Result[Array[@orm_schema.SqlRow], Error] = Ok(
    @orm_query.raw_query(self.db, "SELECT 1 AS ok"),
  ) catch {
    err => Err(err)
  }
  let elapsed = self.clock.now_micros() - started
  match rows {
    Ok(_) =>
      @runtime.HealthStatus::{
        name: "database",
        ok: true,
        detail: Some(@common.dialect_label(self.db.dialect())),
        elapsed_micros: elapsed,
      }
    Err(err) =>
      @runtime.HealthStatus::{
        name: "database",
        ok: false,
        detail: Some(err.to_string()),
        elapsed_micros: elapsed,
      }
  }
}

///|
priv struct RedisHealthCheck {
  client : @redis_client.RedisClient
  clock : &@runtime.Clock
}

///|
impl @runtime.HealthCheck for RedisHealthCheck with fn check_name(_self) -> String {
  "redis"
}

///|
impl @runtime.HealthCheck for RedisHealthCheck with fn check(self) -> @runtime.HealthStatus {
  let started = self.clock.now_micros()
  let ping_res : Result[String, Error] = Ok(self.client.ping()) catch {
    err => Err(err)
  }
  let elapsed = self.clock.now_micros() - started
  match ping_res {
    Ok(pong) =>
      @runtime.HealthStatus::{
        name: "redis",
        ok: true,
        detail: Some(pong),
        elapsed_micros: elapsed,
      }
    Err(err) =>
      @runtime.HealthStatus::{
        name: "redis",
        ok: false,
        detail: Some(err.to_string()),
        elapsed_micros: elapsed,
      }
  }
}

///|
priv struct StorageSyncLifecycle {
  storage : @file.StorageService
  local_root : String
}

///|
impl @runtime.Lifecycle for StorageSyncLifecycle with fn lifecycle_name(_self) -> String {
  "ciallo-admin-storage-sync"
}

///|
impl @runtime.Lifecycle for StorageSyncLifecycle with fn on_start(self) -> Unit {
  self.storage.sync_from_db() catch {
    err =>
      println(
        "[ERROR] admin-server: failed to sync storage instances from DB on start: \{(err : Error).to_string()}",
      )
  }
  if self.local_root != "./data/uploads" && !self.local_root.is_empty() {
    let custom_local = @blob.FsBlobStore::FsBlobStore(
      root_dir=self.local_root,
      max_bytes=52_428_800L,
    )
    ignore(
      self.storage.registry.register(
        instance_id="local-default",
        custom_local as &@blob.BlobStore,
        is_default=self.storage.registry.default_instance_id() ==
          Some("local-default"),
      ),
    )
  }
}

///|
impl @runtime.Lifecycle for StorageSyncLifecycle with fn on_stop(_self) -> Unit {
  ()
}

///|
fn default_unavailable_http_client() -> &@runtime.HttpClient {
  @runtime.MockHttpClient::MockHttpClient(fn(_req) raise @runtime.RuntimeError {
    raise @runtime.RuntimeError::Unavailable(
      "outbound HttpClient not configured in this build_admin_app instance",
    )
  })
  as &@runtime.HttpClient
}

///|
/// Builds the complete `apps/admin-server` application with all 8 vertical slices,
/// CORS, concurrency overload protection, stateful `TokenSessionBundle`, operation audit
/// logging (`op_log_around_hook`), Actuator probes (`/healthz`, `/readyz`, `/metrics`),
/// and OpenAPI 3.1 + Scalar docs (`/openapi.json`, `/docs`).
pub fn build_admin_app(
  db~ : @orm_query.Db,
  kv? : &@runtime.KvStore,
  stores? : @common.RuntimeStoreHandle,
  db_handle? : @common.DatabaseHandle,
  http_client? : &@runtime.HttpClient,
  config~ : AdminServerConfig = AdminServerConfig::AdminServerConfig(),
  runtime_target~ : String = "native",
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  storage_service? : @file.StorageService,
  session_manager? : @security.TokenSessionManager,
  keyring? : @security.AeadKeyRing,
  manage_resource_lifecycles~ : Bool = false,
) -> @ciallo.App raise @ciallo.AppBuildError {
  validate_admin_config(config) catch {
    err =>
      raise @ciallo.AppBuildError::InvalidGuardConfig(
        reason="\{Repr(err)}",
        loc=None,
      )
  }
  let effective_kv : &@runtime.KvStore = match kv {
    Some(k) => k
    None =>
      match stores {
        Some(s) => s.kv
        None => @runtime.MemoryKv::MemoryKv(clock~) as &@runtime.KvStore
      }
  }
  let effective_keyring = match keyring {
    Some(kr) => kr
    None => build_aead_keyring(config)
  }
  let ids = @common.IdFactory::IdFactory(worker_id=config.worker_id, now_ms=() => {
    clock.now_ms()
  }) catch {
    err =>
      raise @ciallo.AppBuildError::InvalidGuardConfig(
        reason="failed to create IdFactory: \{(err : Error).to_string()}",
        loc=None,
      )
  }
  let sessions = match session_manager {
    Some(s) => s
    None =>
      @security.TokenSessionManager::TokenSessionManager(
        kv=effective_kv,
        clock~,
        key_prefix="ciallo-admin:sess:",
        ttl_secs=config.session_ttl_secs,
        sliding_ttl=true,
      )
  }
  let storage = match storage_service {
    Some(s) => s
    None =>
      @file.StorageService::StorageService(
        db~,
        ids~,
        clock~,
        keyring=effective_keyring,
        http_client?,
      )
  }
  let outbound_client : &@runtime.HttpClient = match http_client {
    Some(c) => c
    None => default_unavailable_http_client()
  }

  let auth_ctx = @auth.AuthContext::AuthContext(
    db~,
    sessions~,
    ids~,
    clock~,
    safe_ttl_secs=config.safe_auth_ttl_secs,
    session_ttl_secs=config.session_ttl_secs,
  )
  let file_ctx = @file.FileContext::FileContext(db~, ids~, clock~, storage~)
  let sc_ctx = @service_center.ServiceCenterContext::ServiceCenterContext(
    db~,
    ids~,
    clock~,
    keyring=effective_keyring,
    http_client=outbound_client,
    require_auth=true,
    allowed_upstream_hosts=config.proxy_allowed_hosts,
  )
  let job_ctx = @job_admin.JobAdminContext::JobAdminContext(
    db~,
    ids~,
    clock~,
    http_client?,
    job_server_url?=config.job_server_url,
    internal_token?=config.job_server_token.map(s => s.expose()),
    require_auth=true,
  )

  let limiter = @resilience.ConcurrencyLimiter::ConcurrencyLimiter(
    max_concurrent=config.max_concurrent_requests,
  )

  let readiness_checks : Array[&@runtime.HealthCheck] = [
    DbHealthCheck::{ db, clock, } as &@runtime.HealthCheck,
  ]
  match stores {
    Some(s) =>
      match s.redis_client {
        Some(rc) =>
          readiness_checks.push(
            RedisHealthCheck::{ client: rc, clock, } as &@runtime.HealthCheck,
          )
        None => ()
      }
    None => ()
  }

  let app = @ciallo.App::App(clock~)
    .provide(admin_db_key, db)
    .on_error(@orm_plugin.data_error_mapper)
    .on_error(@blob.blob_error_mapper)
    .use_bundle(@auth.build_token_session_bundle(db~, sessions~))
    .on_around(
      scope=@ciallo.Scope::Global,
      @resilience.concurrency_limit_guard(
        limiter,
        bypass=@resilience.default_concurrency_bypass,
      ),
    )
    .on_around(
      scope=@ciallo.Scope::Global,
      @log_mod.op_log_around_hook(
        db~,
        id_factory=ids,
        clock~,
        options=@log_mod.OpLogHookOptions::OpLogHookOptions(
          application_name=config.application_name,
        ),
      ),
    )

  ignore(
    @security.mount_cors(
      app,
      options=@security.CorsOptions::CorsOptions(
        allowed_origins=config.cors_allowed_origins,
        allowed_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allowed_headers=[
          "Content-Type", "Authorization", "satoken", "X-CSRF-Token", "X-Client-App",
          "X-Page-Path", "X-Action-Code", "X-Operation-Id", "X-Proxy-Response-Mode",
          "Range", "If-None-Match",
        ],
        exposed_headers=[
          "X-Trace-Id", "Content-Disposition", "Content-Range", "Accept-Ranges",
          "ETag", "X-Proxy-Response-Mode", "X-Proxy-Cache", "X-Proxy-Upstream-Status",
        ],
        allow_credentials=true,
        reject_disallowed_preflight=true,
        allow_localhost_any_port=config.cors_allow_localhost_any_port,
      ),
    ),
  )

  for probe in readiness_checks {
    ignore(app.register_health_check(probe))
  }
  ignore(@actuator.mount_actuator(app))
  ignore(
    app.register_lifecycle(
      StorageSyncLifecycle::{ storage, local_root: config.storage_local_root, }
      as &@runtime.Lifecycle,
    ),
  )
  if manage_resource_lifecycles {
    match stores {
      Some(s) => ignore(app.register_lifecycle(s.lifecycle()))
      None => ()
    }
    match db_handle {
      Some(h) => ignore(app.register_lifecycle(h.lifecycle()))
      None => ()
    }
  }

  let repeat_guard = @resilience.repeat_submit_guard(
    kv=effective_kv,
    interval_ms=2000,
    key_prefix="ciallo-admin:repeat:",
  )
  let api = @ciallo.App::App(clock~).on_before_handle(
    scope=@ciallo.Scope::Global,
    ctx => {
      let meth = ctx.request().meth.as_str()
      let raw_pat = ctx.route_pattern().unwrap_or(ctx.request().url.path)
      let pat = if raw_pat.has_prefix("/api/v1") {
        raw_pat[7:].to_owned()
      } else {
        raw_pat
      }
      let guarded = match (meth, pat) {
        ("POST", "/system/users")
        | ("POST", "/system/roles")
        | ("POST", "/system/menus")
        | ("POST", "/system/dict-types")
        | ("POST", "/system/dict-types/:type_id/items")
        | ("POST", "/system/jobs")
        | ("POST", "/system/jobs/:id/trigger")
        | ("POST", "/service-center/services")
        | ("PUT", "/service-center/services/:id")
        | ("POST", "/service-center/endpoints")
        | ("PUT", "/service-center/endpoints/:id")
        | ("POST", "/service-center/structures")
        | ("PUT", "/service-center/structures/:id") => true
        _ => false
      }
      if guarded {
        repeat_guard(ctx)
      } else {
        None
      }
    },
  )

  // Public runtime info route
  ignore(
    api.get_typed(
      "/system/info",
      ctx => {
        let conn = ctx.state(admin_db_key)
        @common.SystemInfoResp::{
          app_name: config.application_name,
          runtime_target,
          db_dialect: @common.dialect_label(conn.dialect()),
          server_time_ms: clock.now_ms(),
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_info_get",
        summary="Get backend runtime and database dialect metadata",
        tags=["system-info"],
      ),
    ),
  )

  // Mount all 8 vertical slices under `/api/v1`
  @auth.mount_auth_routes(api, auth_ctx)
  @rbac.mount_rbac_routes(api, auth_ctx)
  @dict.mount_dict_routes(api, db~, id_factory=ids, clock~, require_auth=true)
  @region.mount_region_routes(
    api,
    db~,
    id_factory=ids,
    clock~,
    require_auth=true,
  )
  @log_mod.mount_log_routes(
    api,
    db~,
    id_factory=ids,
    clock~,
    application_name=config.application_name,
    require_auth=true,
  )
  @file.mount_file_routes(api, file_ctx)
  @service_center.mount_service_center_routes(api, sc_ctx)
  @job_admin.mount_job_admin_routes(api, job_ctx)

  let mounted = app.mount("/api/v1", api)
  ignore(
    mounted.use_bundle(
      @ciallo.OpenApiDocsBundle::OpenApiDocsBundle(
        options=@ciallo.OpenApiDocsOptions::OpenApiDocsOptions(
          info=admin_api_info(),
          spec_path="/openapi.json",
          docs_path="/docs",
        ),
      ),
    ),
  )
  mounted
}
