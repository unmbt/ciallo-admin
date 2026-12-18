///|
/// Runtime configuration for `apps/job-server`, loaded via `@config.ConfigLoader`
/// supporting `.env` defaults overridden by process environment variables.
#derive(Debug, Eq)
pub(all) struct JobServerConfig {
  app_env : String
  allow_insecure_dev : Bool
  host : String
  port : Int32
  worker_id : Int32
  db_url : String
  redis_url : String?
  internal_token : @config.Secret[String]
  node_id : String
  sync_interval_ms : Int32
  max_concurrent_jobs : Int32
  shutdown_drain_ms : Int32
  default_lock_ttl_ms : Int64
}

///|
pub fn JobServerConfig::JobServerConfig(
  app_env~ : String = "development",
  allow_insecure_dev~ : Bool = false,
  host~ : String = "127.0.0.1",
  port~ : Int32 = 8082,
  worker_id~ : Int32 = 2,
  db_url~ : String = ":memory:",
  redis_url? : String,
  internal_token~ : @config.Secret[String] = @config.Secret::Secret(""),
  node_id~ : String = "job-node-1",
  sync_interval_ms~ : Int32 = 15000,
  max_concurrent_jobs~ : Int32 = 16,
  shutdown_drain_ms~ : Int32 = 15000,
  default_lock_ttl_ms~ : Int64 = 60_000L,
) -> JobServerConfig {
  let normalized_env = app_env.trim().to_lower().to_owned()
  {
    app_env: if normalized_env.is_empty() {
      "development"
    } else {
      normalized_env
    },
    allow_insecure_dev,
    host,
    port,
    worker_id,
    db_url,
    redis_url,
    internal_token,
    node_id,
    sync_interval_ms: if sync_interval_ms > 0 {
      sync_interval_ms
    } else {
      15000
    },
    max_concurrent_jobs: if max_concurrent_jobs > 0 {
      max_concurrent_jobs
    } else {
      16
    },
    shutdown_drain_ms: if shutdown_drain_ms > 0 {
      shutdown_drain_ms
    } else {
      15000
    },
    default_lock_ttl_ms: if default_lock_ttl_ms > 0L {
      default_lock_ttl_ms
    } else {
      60_000L
    },
  }
}

///|
#derive(FromJson)
priv struct RawJobConfig {
  app_env : String?
  allow_insecure_dev : Bool?
  job_host : String?
  job_port : Int32?
  worker_id : Int32?
  db_url : String?
  redis_url : String?
  job_internal_token : @config.Secret[String]?
  job_node_id : String?
  job_sync_interval_ms : Int32?
  job_max_concurrent : Int32?
  job_shutdown_drain_ms : Int32?
  job_lock_ttl_ms : Int64?
}

///|
impl @ciallo.Schema for RawJobConfig with fn schema_node(_proxy) -> @ciallo.SchemaNode {
  let opt = (name : String, node : @ciallo.SchemaNode) => {
    @ciallo.ObjectField::ObjectField(name, node, required=false)
  }
  let str = @ciallo.SchemaNode::string()
  let int_ = @ciallo.SchemaNode::integer()
  let bool_ = @ciallo.SchemaNode::boolean()
  @ciallo.SchemaNode::object([
    opt("app_env", str),
    opt("allow_insecure_dev", bool_),
    opt("job_host", str),
    opt("job_port", int_),
    opt("worker_id", int_),
    opt("db_url", str),
    opt("redis_url", str),
    opt("job_internal_token", str),
    opt("job_node_id", str),
    opt("job_sync_interval_ms", int_),
    opt("job_max_concurrent", int_),
    opt("job_shutdown_drain_ms", int_),
    opt("job_lock_ttl_ms", int_),
  ])
}

///|
fn trim_job_opt(v : String?) -> String? {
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
/// Validates `JobServerConfig` safety constraints (worker ID range and production fail-fast).
pub fn validate_job_config(
  config : JobServerConfig,
) -> Unit raise @config.ConfigError {
  if config.worker_id < 0 || config.worker_id > 1023 {
    raise @config.ConfigError::DecodeFailed(
      "WORKER_ID must be between 0 and 1023 (got \{config.worker_id})",
    )
  }
  if config.app_env.trim().to_lower() == "production" {
    if config.allow_insecure_dev {
      raise @config.ConfigError::DecodeFailed(
        "production startup rejected: ALLOW_INSECURE_DEV cannot be true",
      )
    }
    if config.internal_token.expose().trim().is_empty() {
      raise @config.ConfigError::DecodeFailed(
        "production startup rejected: JOB_INTERNAL_TOKEN must not be empty",
      )
    }
  }
}

///|
/// Loads `JobServerConfig` by layering optional `.env` file contents below process `env_vars`
/// using `@config.ConfigLoader::load_as`.
pub fn load_job_config(
  env_vars : Map[String, String],
  dotenv_content? : String,
) -> JobServerConfig raise @config.ConfigError {
  let mut loader = @config.ConfigLoader::ConfigLoader()
  match dotenv_content {
    Some(raw) if !raw.trim().is_empty() => loader = loader.with_dotenv(raw)
    _ => ()
  }
  let raw : RawJobConfig = loader.with_env_vars(env_vars).load_as()
  let internal_token = match raw.job_internal_token {
    Some(s) =>
      @config.Secret::Secret(trim_job_opt(Some(s.expose())).unwrap_or(""))
    None => @config.Secret::Secret("")
  }
  JobServerConfig::JobServerConfig(
    app_env?=trim_job_opt(raw.app_env),
    allow_insecure_dev?=raw.allow_insecure_dev,
    host?=trim_job_opt(raw.job_host),
    port?=raw.job_port,
    worker_id?=raw.worker_id,
    db_url?=trim_job_opt(raw.db_url),
    redis_url?=trim_job_opt(raw.redis_url),
    internal_token~,
    node_id?=trim_job_opt(raw.job_node_id),
    sync_interval_ms?=raw.job_sync_interval_ms,
    max_concurrent_jobs?=raw.job_max_concurrent,
    shutdown_drain_ms?=raw.job_shutdown_drain_ms,
    default_lock_ttl_ms?=raw.job_lock_ttl_ms,
  )
}
