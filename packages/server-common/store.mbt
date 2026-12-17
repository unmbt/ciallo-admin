///|
/// Dual-mode runtime stores factory supporting:
/// 1. **Redis mode** (when `REDIS_URL` is configured, 100% Redis 3.0+ RESP2 compatible):
///    `@redis_plugin.RedisKvStore` + `@redis_client.RedisLock`.
/// 2. **Standalone in-memory mode** (when `REDIS_URL` is unset/empty):
///    `@runtime.MemoryKv` + DB lease lock (`sys_job_lease`, when `db_driver` is provided)
///    or in-process `MemoryKv` lock fallback.

///|
#non_exhaustive
#derive(Debug, Eq)
pub(all) enum RuntimeStoreMode {
  Redis
  Memory
}

///|
fn runtime_err_msg(err : @runtime.RuntimeError) -> String {
  match err {
    @runtime.RuntimeError::Unavailable(m) => m
    @runtime.RuntimeError::IoFailure(m) => m
    @runtime.RuntimeError::Timeout(m) => m
    @runtime.RuntimeError::.. => "runtime store failure"
  }
}

///|
/// Parses `redis://[user:pass@]host[:port][/db]` or `rediss://...` into a Redis 3.0+ compatible
/// `RedisConfig` (RESP2 default `protocol_version = 2`).
pub fn parse_redis_url(
  raw : StringView,
) -> @redis_client.RedisConfig raise @codec.DataError {
  let trimmed = raw.trim().to_owned()
  let (tls, rest) = if trimmed.has_prefix("rediss://") {
    (true, trimmed[9:].to_owned())
  } else if trimmed.has_prefix("redis://") {
    (false, trimmed[8:].to_owned())
  } else {
    raise @codec.DataError::DecodeFailed(
      field="redis_url",
      message="invalid REDIS_URL: must start with redis:// or rediss://",
    )
  }
  let (authority, db) = match rest.find("/") {
    Some(idx) => {
      let auth_part = rest[:idx].to_owned()
      let db_part = rest[idx + 1:].to_owned()
      let db_clean = match db_part.find("?") {
        Some(q) => db_part[:q].to_owned()
        None => db_part
      }
      let db_num : Int32 = if db_clean.is_empty() {
        0
      } else {
        @string.parse_int(db_clean) catch {
          _ =>
            raise @codec.DataError::DecodeFailed(
              field="redis_url",
              message="invalid REDIS_URL db index: '\{db_clean}'",
            )
        }
      }
      (auth_part, db_num)
    }
    None => (rest, 0)
  }
  let (username, password, host_port) : (String?, String?, String) = match
    authority.rev_find("@") {
    Some(at_idx) => {
      let creds = authority[:at_idx].to_owned()
      let hp = authority[at_idx + 1:].to_owned()
      match creds.find(":") {
        Some(c_idx) => {
          let u = creds[:c_idx].to_owned()
          let p = creds[c_idx + 1:].to_owned()
          let u_opt : String? = if u.is_empty() { None } else { Some(u) }
          let p_opt : String? = if p.is_empty() { None } else { Some(p) }
          (u_opt, p_opt, hp)
        }
        None => {
          let p_opt : String? = if creds.is_empty() {
            None
          } else {
            Some(creds)
          }
          (None, p_opt, hp)
        }
      }
    }
    None => (None, None, authority)
  }
  let (host, port) : (String, Int32) = match host_port.rev_find(":") {
    Some(colon_idx) => {
      let h = host_port[:colon_idx].to_owned()
      let p_str = host_port[colon_idx + 1:].to_owned()
      let p : Int32 = @string.parse_int(p_str) catch {
        _ =>
          raise @codec.DataError::DecodeFailed(
            field="redis_url",
            message="invalid REDIS_URL port: '\{p_str}'",
          )
      }
      (h, p)
    }
    None => (host_port, 6379)
  }
  if host.is_empty() {
    raise @codec.DataError::DecodeFailed(
      field="redis_url",
      message="invalid REDIS_URL: host is empty",
    )
  }
  @redis_client.RedisConfig::RedisConfig(
    host~,
    port~,
    username?,
    password?,
    db~,
    protocol_version=2,
    tls~,
  )
}

///|
/// Unified distributed lock lease returned by `DistributedLock::try_acquire`.
pub struct DistributedLockLease {
  key : String
  extend_fn : async (Int64) -> Bool raise @codec.DataError
  release_fn : async () -> Bool raise @codec.DataError
}

///|
pub fn DistributedLockLease::key(self : DistributedLockLease) -> String {
  self.key
}

///|
pub async fn DistributedLockLease::extend_ttl(
  self : DistributedLockLease,
  ttl_ms~ : Int64,
) -> Bool raise @codec.DataError {
  (self.extend_fn)(ttl_ms)
}

///|
pub async fn DistributedLockLease::release(
  self : DistributedLockLease,
) -> Bool raise @codec.DataError {
  (self.release_fn)()
}

///|
/// Unified distributed lock backed by Redis (`RedisLock`), SQL DB (`sys_job_lease`),
/// or in-process `MemoryKv` when running standalone without Redis/DB.
pub struct DistributedLock {
  acquire_fn : async (StringView, Int64) -> DistributedLockLease? raise @codec.DataError
}

///|
pub async fn DistributedLock::try_acquire(
  self : DistributedLock,
  key~ : StringView,
  ttl_ms~ : Int64,
) -> DistributedLockLease? raise @codec.DataError {
  (self.acquire_fn)(key, ttl_ms)
}

///|
fn redis_distributed_lock(lock : @redis_client.RedisLock) -> DistributedLock {
  {
    acquire_fn: async fn(
      key : StringView,
      ttl_ms : Int64,
    ) -> DistributedLockLease? raise @codec.DataError {
      match lock.try_acquire(key~, ttl_ms~) {
        Some(lease) =>
          Some({
            key: lease.key(),
            extend_fn: async fn(
              next_ttl_ms : Int64,
            ) -> Bool raise @codec.DataError {
              lease.extend_ttl(ttl_ms=next_ttl_ms)
            },
            release_fn: async fn() -> Bool raise @codec.DataError {
              lease.release()
            },
          })
        None => None
      }
    },
  }
}

///|
fn db_distributed_lock(
  driver : &@driver.SqlDriver,
  lock_prefix : String,
  node_id : String,
  clock : &@runtime.Clock,
) -> DistributedLock {
  let uuid_gen = @id.UuidV7Generator::UuidV7Generator(now_ms=() => {
    clock.now_ms()
  })
  {
    acquire_fn: async fn(
      key : StringView,
      ttl_ms : Int64,
    ) -> DistributedLockLease? raise @codec.DataError {
      let full_key = "\{lock_prefix}\{key}"
      let owner = "\{node_id}:\{uuid_gen.next().to_string()}"
      let now_ms = clock.now_ms()
      let ok = db_lease_try_acquire(
        driver,
        lock_key=full_key,
        owner~,
        ttl_ms~,
        now_ms~,
      )
      if !ok {
        return None
      }
      Some({
        key: full_key,
        extend_fn: async fn(
          next_ttl_ms : Int64,
        ) -> Bool raise @codec.DataError {
          db_lease_extend(
            driver,
            lock_key=full_key,
            owner~,
            ttl_ms=next_ttl_ms,
            now_ms=clock.now_ms(),
          )
        },
        release_fn: async fn() -> Bool raise @codec.DataError {
          db_lease_release(driver, lock_key=full_key, owner~)
        },
      })
    },
  }
}

///|
fn memory_kv_distributed_lock(
  kv : &@runtime.KvStore,
  lock_prefix : String,
  clock : &@runtime.Clock,
) -> DistributedLock {
  let uuid_gen = @id.UuidV7Generator::UuidV7Generator(now_ms=() => {
    clock.now_ms()
  })
  {
    acquire_fn: async fn(
      key : StringView,
      ttl_ms : Int64,
    ) -> DistributedLockLease? raise @codec.DataError {
      let full_key = "\{lock_prefix}\{key}"
      let owner = uuid_gen.next().to_string()
      let ttl_sec : Int32 = if ttl_ms <= 1000L {
        1
      } else {
        ((ttl_ms + 999L) / 1000L).to_int()
      }
      let acquired = kv.put_if_absent(full_key, owner, ttl_sec~) catch {
        err => raise @codec.DataError::ConnectionFailed(runtime_err_msg(err))
      }
      if !acquired {
        return None
      }
      Some({
        key: full_key,
        extend_fn: async fn(
          next_ttl_ms : Int64,
        ) -> Bool raise @codec.DataError {
          let cur = kv.get(full_key) catch {
            err =>
              raise @codec.DataError::ConnectionFailed(runtime_err_msg(err))
          }
          match cur {
            Some(v) if v == owner => {
              let sec : Int32 = if next_ttl_ms <= 1000L {
                1
              } else {
                ((next_ttl_ms + 999L) / 1000L).to_int()
              }
              kv.put(full_key, owner, ttl_sec=sec) catch {
                err =>
                  raise @codec.DataError::ConnectionFailed(runtime_err_msg(err))
              }
              true
            }
            _ => false
          }
        },
        release_fn: async fn() -> Bool raise @codec.DataError {
          kv.delete_if_equals(full_key, owner) catch {
            err =>
              raise @codec.DataError::ConnectionFailed(runtime_err_msg(err))
          }
        },
      })
    },
  }
}

///|
/// Combined KV & distributed lock handle for auth sessions, repeat-submit guard, and job locking.
pub struct RuntimeStoreHandle {
  mode : RuntimeStoreMode
  mode_name : String
  kv : &@runtime.KvStore
  lock : DistributedLock
  redis_client : @redis_client.RedisClient?
  close_fn : async () -> Unit
}

///|
pub async fn RuntimeStoreHandle::close(self : RuntimeStoreHandle) -> Unit {
  (self.close_fn)()
}

///|
priv struct RuntimeStoreLifecycle {
  handle : RuntimeStoreHandle
}

///|
impl @runtime.Lifecycle for RuntimeStoreLifecycle with fn lifecycle_name(_self) -> String {
  "ciallo-admin-runtime-stores"
}

///|
impl @runtime.Lifecycle for RuntimeStoreLifecycle with fn on_start(_self) -> Unit {
  ()
}

///|
impl @runtime.Lifecycle for RuntimeStoreLifecycle with fn on_stop(self) -> Unit {
  self.handle.close()
}

///|
pub fn RuntimeStoreHandle::lifecycle(
  self : RuntimeStoreHandle,
) -> &@runtime.Lifecycle {
  RuntimeStoreLifecycle::{ handle: self, } as &@runtime.Lifecycle
}

///|
/// Opens either Redis-backed stores (when `redis_url` is set & non-empty, Redis 3.0+ RESP2)
/// or standalone in-memory stores (`MemoryKv` + DB `sys_job_lease` or in-process lock fallback).
pub async fn open_runtime_stores(
  redis_url? : String,
  namespace_prefix~ : String = "ciallo-admin:",
  lock_prefix~ : String = "ciallo-admin:lock:",
  db_driver? : &@driver.SqlDriver,
  node_id~ : String = "standalone",
  clock~ : &@runtime.Clock = @runtime.SystemClock::SystemClock(),
) -> RuntimeStoreHandle raise @codec.DataError {
  match redis_url {
    Some(raw) if !raw.trim().is_empty() => {
      let cfg = parse_redis_url(raw)
      let client = @redis_client.RedisClient::connect(config=cfg)
      let kv = @redis_plugin.RedisKvStore::RedisKvStore(
        client,
        namespace_prefix~,
      )
      let rlock = @redis_client.RedisLock::RedisLock(
        client,
        key_prefix=lock_prefix,
      )
      {
        mode: RuntimeStoreMode::Redis,
        mode_name: "redis",
        kv: kv as &@runtime.KvStore,
        lock: redis_distributed_lock(rlock),
        redis_client: Some(client),
        close_fn: () => client.close(),
      }
    }
    _ => {
      let mem = @runtime.MemoryKv::MemoryKv(clock~)
      let kv = mem as &@runtime.KvStore
      let lock = match db_driver {
        Some(drv) => db_distributed_lock(drv, lock_prefix, node_id, clock)
        None => memory_kv_distributed_lock(kv, lock_prefix, clock)
      }
      {
        mode: RuntimeStoreMode::Memory,
        mode_name: "memory",
        kv,
        lock,
        redis_client: None,
        close_fn: () => (),
      }
    }
  }
}
