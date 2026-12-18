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
#derive(FromJson)
priv struct RawAdminConfig {
  app_env : String?
  host : String?
  port : Int32?
  worker_id : Int32?
  db_url : String?
  redis_url : String?
  aead_master_key : @config.Secret[String]?
  aead_key_id : String?
  storage_local_root : String?
  job_server_url : String?
  job_server_token : @config.Secret[String]?
  cors_allowed_origins : Array[String]?
  cors_allow_localhost_any_port : Bool?
  trust_proxy : Bool?
  trusted_proxy_cidrs : Array[String]?
  proxy_allowed_hosts : Array[String]?
  max_concurrent_requests : Int32?
  admin_init_password : @config.Secret[String]?
  session_ttl_secs : Int32?
  safe_auth_ttl_secs : Int32?
  application_name : String?
}

///|
impl @ciallo.Schema for RawAdminConfig with fn schema_node(_proxy) -> @ciallo.SchemaNode {
  let opt = (name : String, node : @ciallo.SchemaNode) => {
    @ciallo.ObjectField::ObjectField(name, node, required=false)
  }
  let str = @ciallo.SchemaNode::string()
  let int_ = @ciallo.SchemaNode::integer()
  let bool_ = @ciallo.SchemaNode::boolean()
  let str_arr = @ciallo.SchemaNode::array(str)
  @ciallo.SchemaNode::object([
    opt("app_env", str),
    opt("host", str),
    opt("port", int_),
    opt("worker_id", int_),
    opt("db_url", str),
    opt("redis_url", str),
    opt("aead_master_key", str),
    opt("aead_key_id", str),
    opt("storage_local_root", str),
    opt("job_server_url", str),
    opt("job_server_token", str),
    opt("cors_allowed_origins", str_arr),
    opt("cors_allow_localhost_any_port", bool_),
    opt("trust_proxy", bool_),
    opt("trusted_proxy_cidrs", str_arr),
    opt("proxy_allowed_hosts", str_arr),
    opt("max_concurrent_requests", int_),
    opt("admin_init_password", str),
    opt("session_ttl_secs", int_),
    opt("safe_auth_ttl_secs", int_),
    opt("application_name", str),
  ])
}

///|
fn trim_opt_non_empty(v : String?) -> String? {
  match v {
    Some(s) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    None => None
  }
}

///|
/// Loads `AdminServerConfig` using `@config.ConfigLoader::load_as` (`.env` defaults
/// overridden by process environment variables, with automatic trim and CSV splitting).
pub fn load_admin_config(
  env_vars : Map[String, String],
  dotenv_content? : String,
) -> AdminServerConfig raise @config.ConfigError {
  let mut loader = @config.ConfigLoader::ConfigLoader()
  match dotenv_content {
    Some(raw) if !raw.trim().is_empty() => loader = loader.with_dotenv(raw)
    _ => ()
  }
  let raw : RawAdminConfig = loader.with_env_vars(env_vars).load_as()
  let cors_allowed_origins = match raw.cors_allowed_origins {
    Some(arr) if !arr.is_empty() => arr
    _ => default_cors_origins()
  }
  let job_server_token = match raw.job_server_token {
    Some(s) =>
      trim_opt_non_empty(Some(s.expose())).map(v => @config.Secret::Secret(v))
    None => None
  }
  AdminServerConfig::AdminServerConfig(
    app_env?=trim_opt_non_empty(raw.app_env),
    host?=trim_opt_non_empty(raw.host),
    port?=raw.port,
    worker_id?=raw.worker_id,
    db_url?=trim_opt_non_empty(raw.db_url),
    redis_url?=trim_opt_non_empty(raw.redis_url),
    aead_master_key?=raw.aead_master_key,
    aead_key_id?=trim_opt_non_empty(raw.aead_key_id),
    storage_local_root?=trim_opt_non_empty(raw.storage_local_root),
    job_server_url?=trim_opt_non_empty(raw.job_server_url),
    job_server_token?,
    cors_allowed_origins~,
    cors_allow_localhost_any_port?=raw.cors_allow_localhost_any_port,
    trust_proxy?=raw.trust_proxy,
    trusted_proxy_cidrs?=raw.trusted_proxy_cidrs,
    proxy_allowed_hosts?=raw.proxy_allowed_hosts,
    max_concurrent_requests?=raw.max_concurrent_requests,
    admin_init_password?=raw.admin_init_password,
    session_ttl_secs?=raw.session_ttl_secs,
    safe_auth_ttl_secs?=raw.safe_auth_ttl_secs,
    application_name?=trim_opt_non_empty(raw.application_name),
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

  let db_on_close : (async () -> Unit)? = if manage_resource_lifecycles {
    match db_handle {
      Some(h) => Some(() => h.close())
      None => None
    }
  } else {
    None
  }

  let app = @ciallo.App::App(clock~)
    .on_error(@blob.blob_error_mapper)
    .use_bundle(@auth.build_token_session_bundle(db~, sessions~))
    .use_bundle(
      @orm_plugin.OrmBundle::OrmBundle(
        db~,
        name="database",
        on_close?=db_on_close,
        actor_id_extractor=ctx => {
          ctx.get(@security.token_session_key).map(s => s.subject)
        },
      ),
    )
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

  match stores {
    Some(s) =>
      match s.redis_client {
        Some(rc) =>
          ignore(
            app.register_health_check(
              @redis_plugin.RedisHealthCheck::RedisHealthCheck(rc, name="redis")
              as &@runtime.HealthCheck,
            ),
          )
        None => ()
      }
    None => ()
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
        let conn = ctx.require(@orm_plugin.db_key)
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

  // Mount all 8 vertical slices under `/api/v1` with unified `(api, slice_ctx)` signatures
  let dict_ctx = @dict.DictContext::DictContext(
    db~,
    id_factory=ids,
    clock~,
    require_auth=true,
  )
  let region_ctx = @region.RegionContext::RegionContext(
    db~,
    id_factory=ids,
    clock~,
    require_auth=true,
  )
  let log_ctx = @log_mod.LogContext::LogContext(
    db~,
    id_factory=ids,
    clock~,
    application_name=config.application_name,
    require_auth=true,
  )
  @auth.mount_auth_routes(api, auth_ctx)
  @rbac.mount_rbac_routes(api, auth_ctx)
  @dict.mount_dict_routes(api, dict_ctx)
  @region.mount_region_routes(api, region_ctx)
  @log_mod.mount_log_routes(api, log_ctx)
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

///|
/// Bootstrapped `admin-server` instance returned by `bootstrap_admin_server`.
pub struct BootstrappedAdminServer {
  config : AdminServerConfig
  app : @ciallo.App
  dialect_name : String
  store_mode : String
}

///|
/// Shared startup pipeline for both `cmd/native` and `cmd/node`: loads and validates config,
/// opens DB & runtime stores with cancel-safe `errdefer` cleanup, runs migrations/seeds, and
/// builds the `@ciallo.App` with managed resource lifecycles.
pub async fn bootstrap_admin_server(
  env_vars : Map[String, String],
  dotenv_content? : String,
  http_client~ : &@runtime.HttpClient,
  runtime_target~ : String,
  node_id~ : String,
) -> BootstrappedAdminServer {
  let config = load_admin_config(env_vars, dotenv_content?)
  validate_admin_config(config)
  let handle = @common.open_database(config.db_url)
  errdefer (@async.protect_from_cancel(() => handle.close()) catch { _ => () })
  ignore(
    init_admin_database(
      handle,
      admin_init_password=config.admin_init_password.expose(),
    ),
  )
  let stores = @common.open_runtime_stores(
    redis_url?=config.redis_url,
    db_driver=handle.driver,
    node_id~,
  )
  errdefer (@async.protect_from_cancel(() => stores.close()) catch { _ => () })
  let app = build_admin_app(
    db=handle.db,
    stores~,
    db_handle=handle,
    http_client~,
    config~,
    runtime_target~,
    manage_resource_lifecycles=true,
  )
  {
    config,
    app,
    dialect_name: handle.dialect_name,
    store_mode: stores.mode_name,
  }
}
