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
fn merged_string(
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
fn merged_opt_string(obj : Map[String, Json], key : String) -> String? {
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
fn merged_int32(
  obj : Map[String, Json],
  key : String,
  fallback : Int32,
) -> Int32 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int()
    Some(String(s)) => @string.parse_int(s.trim()) catch { _ => fallback }
    _ => fallback
  }
}

///|
fn merged_int64(
  obj : Map[String, Json],
  key : String,
  fallback : Int64,
) -> Int64 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int64()
    Some(String(s)) => @string.parse_int64(s.trim()) catch { _ => fallback }
    _ => fallback
  }
}

///|
fn merged_bool(obj : Map[String, Json], key : String, fallback : Bool) -> Bool {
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
/// using `@config.ConfigLoader::with_dotenv` + `with_env_vars`.
pub fn load_job_config(
  env_vars : Map[String, String],
  dotenv_content? : String,
) -> JobServerConfig raise @config.ConfigError {
  let mut loader = @config.ConfigLoader::ConfigLoader()
  match dotenv_content {
    Some(raw) if !raw.trim().is_empty() => loader = loader.with_dotenv(raw)
    _ => ()
  }
  loader = loader.with_env_vars(env_vars)
  let raw_json = loader.merged_raw()
  let obj : Map[String, Json] = match raw_json {
    Object(m) => m
    _ => Map([])
  }
  // ConfigLoader lowercases env/dotenv keys (e.g. JOB_PORT -> job_port)
  let app_env = merged_string(obj, "app_env", "development")
  let allow_insecure_dev = merged_bool(obj, "allow_insecure_dev", false)
  let host = merged_string(obj, "job_host", "127.0.0.1")
  let port = merged_int32(obj, "job_port", 8082)
  let worker_id = merged_int32(obj, "worker_id", 2)
  let db_url = merged_string(obj, "db_url", ":memory:")
  let redis_url = merged_opt_string(obj, "redis_url")
  let internal_token = @config.Secret::Secret(
    merged_string(obj, "job_internal_token", ""),
  )
  let node_id = merged_string(obj, "job_node_id", "job-node-1")
  let sync_interval_ms = merged_int32(obj, "job_sync_interval_ms", 15000)
  let max_concurrent_jobs = merged_int32(obj, "job_max_concurrent", 16)
  let shutdown_drain_ms = merged_int32(obj, "job_shutdown_drain_ms", 15000)
  let default_lock_ttl_ms = merged_int64(obj, "job_lock_ttl_ms", 60_000L)
  JobServerConfig::JobServerConfig(
    app_env~,
    allow_insecure_dev~,
    host~,
    port~,
    worker_id~,
    db_url~,
    redis_url?,
    internal_token~,
    node_id~,
    sync_interval_ms~,
    max_concurrent_jobs~,
    shutdown_drain_ms~,
    default_lock_ttl_ms~,
  )
}
