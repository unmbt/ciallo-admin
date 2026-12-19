///|
/// Dual-mode runtime stores factory supporting:
/// 1. **Redis mode** (when `REDIS_URL` is configured, 100% Redis 3.0+ RESP2 compatible):
///    `@redis_plugin.RedisKvStore` + `@redis_plugin.RedisDistributedLock`.
/// 2. **Standalone in-memory mode** (when `REDIS_URL` is unset/empty):
///    `@runtime.MemoryKv` + `sys_job_lease` SQL adapter (when `db_driver` is provided)
///    or `@runtime.KvDistributedLock` fallback.

///|
#non_exhaustive
#derive(Debug, Eq)
pub(all) enum RuntimeStoreMode {
  Redis
  Memory
}

///|
fn data_err_to_runtime(err : @codec.DataError) -> @runtime.RuntimeError {
  match err {
    @codec.DataError::Timeout(..) | @codec.DataError::PoolExhausted(..) =>
      @runtime.RuntimeError::Timeout(err.summary())
    @codec.DataError::ConnectionFailed(_) =>
      @runtime.RuntimeError::Unavailable(err.summary())
    _ => @runtime.RuntimeError::IoFailure(err.summary())
  }
}

///|
/// Lease backed by the existing `sys_job_lease` migration table.
priv struct SysJobLeaseLockLease {
  driver : &@driver.SqlDriver
  lock_key : String
  owner : String
  clock : &@runtime.Clock
  mut released : Bool
}

///|
impl @runtime.DistributedLockLease for SysJobLeaseLockLease with fn key(self) -> String {
  self.lock_key
}

///|
impl @runtime.DistributedLockLease for SysJobLeaseLockLease with fn owner_token(
  self,
) -> String {
  self.owner
}

///|
impl @runtime.DistributedLockLease for SysJobLeaseLockLease with fn is_released(
  self,
) -> Bool {
  self.released
}

///|
impl @runtime.DistributedLockLease for SysJobLeaseLockLease with fn extend_ttl(
  self,
  ttl_ms~,
) -> Bool raise @runtime.RuntimeError {
  if self.released {
    return false
  }
  db_lease_extend(
    self.driver,
    lock_key=self.lock_key,
    owner=self.owner,
    ttl_ms~,
    now_ms=self.clock.now_ms(),
  ) catch {
    err => raise data_err_to_runtime(err)
  }
}

///|
impl @runtime.DistributedLockLease for SysJobLeaseLockLease with fn release(
  self,
) -> Bool raise @runtime.RuntimeError {
  if self.released {
    return false
  }
  let ok = db_lease_release(
    self.driver,
    lock_key=self.lock_key,
    owner=self.owner,
  ) catch {
    err => raise data_err_to_runtime(err)
  }
  self.released = true
  ok
}

///|
/// `@runtime.DistributedLock` adapter over `sys_job_lease` (keeps V1 DDL & `session_cleanup` compatible).
priv struct SysJobLeaseLock {
  driver : &@driver.SqlDriver
  lock_prefix : String
  node_id : String
  clock : &@runtime.Clock
  uuid_gen : @id.UuidV7Generator
}

///|
impl @runtime.DistributedLock for SysJobLeaseLock with fn try_acquire(
  self,
  key~,
  ttl_ms~,
) -> &@runtime.DistributedLockLease? raise @runtime.RuntimeError {
  let full_key = "\{self.lock_prefix}\{key}"
  let owner = "\{self.node_id}:\{self.uuid_gen.next().to_string()}"
  let ok = db_lease_try_acquire(
    self.driver,
    lock_key=full_key,
    owner~,
    ttl_ms~,
    now_ms=self.clock.now_ms(),
  ) catch {
    err => raise data_err_to_runtime(err)
  }
  if !ok {
    return None
  }
  Some(
    SysJobLeaseLockLease::{
      driver: self.driver,
      lock_key: full_key,
      owner,
      clock: self.clock,
      released: false,
    }
    as &@runtime.DistributedLockLease,
  )
}

///|
/// Combined KV & distributed lock handle for auth sessions, repeat-submit guard, and job locking.
pub struct RuntimeStoreHandle {
  mode : RuntimeStoreMode
  mode_name : String
  kv : &@runtime.KvStore
  lock : &@runtime.DistributedLock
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
/// or standalone in-memory stores (`MemoryKv` + `sys_job_lease` or `KvDistributedLock` fallback).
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
      let cfg = @redis_client.RedisConfig::from_url(raw)
      let client = @redis_client.RedisClient::connect(config=cfg)
      let kv = @redis_plugin.RedisKvStore::RedisKvStore(
        client,
        namespace_prefix~,
      )
      let rlock = @redis_plugin.RedisDistributedLock::RedisDistributedLock(
        client,
        key_prefix=lock_prefix,
      )
      {
        mode: RuntimeStoreMode::Redis,
        mode_name: "redis",
        kv: kv as &@runtime.KvStore,
        lock: rlock as &@runtime.DistributedLock,
        redis_client: Some(client),
        close_fn: () => client.close(),
      }
    }
    _ => {
      let mem = @runtime.MemoryKv::MemoryKv(clock~)
      let kv = mem as &@runtime.KvStore
      let lock : &@runtime.DistributedLock = match db_driver {
        Some(driver) =>
          SysJobLeaseLock::{
            driver,
            lock_prefix,
            node_id,
            clock,
            uuid_gen: @id.UuidV7Generator::UuidV7Generator(now_ms=() => {
              clock.now_ms()
            }),
          }
          as &@runtime.DistributedLock
        None =>
          @runtime.KvDistributedLock::KvDistributedLock(
            kv,
            key_prefix=lock_prefix,
            clock~,
          )
          as &@runtime.DistributedLock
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
