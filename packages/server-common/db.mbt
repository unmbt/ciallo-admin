///|
/// Shared database driver factory (MySQL 5.7/8.0 & SQLite) and enterprise ORM hooks.

///|
pub struct DatabaseHandle {
  db : @orm_query.Db
  driver : &@driver.SqlDriver
  dialect_name : String
  close_fn : async () -> Unit
}

///|
pub async fn DatabaseHandle::close(self : DatabaseHandle) -> Unit {
  (self.close_fn)()
}

///|
priv struct DatabaseLifecycle {
  handle : DatabaseHandle
}

///|
impl @runtime.Lifecycle for DatabaseLifecycle with fn lifecycle_name(_self) -> String {
  "ciallo-admin-db"
}

///|
impl @runtime.Lifecycle for DatabaseLifecycle with fn on_start(_self) -> Unit {
  ()
}

///|
impl @runtime.Lifecycle for DatabaseLifecycle with fn on_stop(self) -> Unit {
  self.handle.close()
}

///|
/// Wraps `DatabaseHandle` as a `@runtime.Lifecycle` so graceful server shutdown closes DB pools cleanly.
pub fn DatabaseHandle::lifecycle(self : DatabaseHandle) -> &@runtime.Lifecycle {
  DatabaseLifecycle::{ handle: self, } as &@runtime.Lifecycle
}

///|
/// Standard enterprise ORM hook chain:
/// - `BlockAttackHook` (FIRST): blocks full-table `UPDATE`/`DELETE` without a non-tautological `WHERE`
///   before any downstream hook injects predicates
/// - `AuditHook`: fills `created_at`/`updated_at` (Millis) and `created_by`/`updated_by` from `QueryContext.actor_id`
/// - `SoftDeleteHook(ZeroOrId)`: filters `deleted = 0` and rewrites `DELETE` to `SET deleted = id`
pub fn enterprise_hooks() -> Array[&@orm_query.QueryHook] {
  [
    @orm_query.BlockAttackHook::BlockAttackHook() as &@orm_query.QueryHook,
    @orm_query.AuditHook::AuditHook(
      created_at_col="created_at",
      updated_at_col="updated_at",
      created_by_col="created_by",
      updated_by_col="updated_by",
      timestamp_unit=@orm_query.TimestampUnit::Millis,
    )
    as &@orm_query.QueryHook,
    @orm_query.SoftDeleteHook::SoftDeleteHook(
      strategy=@orm_query.SoftDeleteStrategy::ZeroOrId(id_col="id"),
    )
    as &@orm_query.QueryHook,
  ]
}

///|
/// Opens either a MySQL 5.7/8.0 pool (`mysql://...`) or SQLite database (`sqlite://...` / `:memory:` / file path).
pub async fn open_database(
  db_url : String,
) -> DatabaseHandle raise @codec.DataError {
  let trimmed = db_url.trim().to_owned()
  if trimmed.has_prefix("mysql://") {
    let mysql = @driver_mysql.MysqlDriver::from_url(trimmed)
    let drv = mysql as &@driver.SqlDriver
    let db = @orm_query.Db::Db(drv, hooks=enterprise_hooks())
    { db, driver: drv, dialect_name: "mysql", close_fn: () => mysql.close(), }
  } else {
    let sqlite_cfg = if trimmed.is_empty() ||
      trimmed == ":memory:" ||
      trimmed == "sqlite://:memory:" {
      @driver_sqlite.SqliteConfig::in_memory()
    } else {
      let path = if trimmed.has_prefix("sqlite://") {
        trimmed[9:].to_owned()
      } else {
        trimmed
      }
      @driver_sqlite.SqliteConfig::SqliteConfig(
        path~,
        wal_mode=true,
        foreign_keys=true,
        busy_timeout_ms=5000,
      )
    }
    let sqlite = @driver_sqlite.SqliteDriver::open(sqlite_cfg)
    let drv = sqlite as &@driver.SqlDriver
    let db = @orm_query.Db::Db(drv, hooks=enterprise_hooks())
    { db, driver: drv, dialect_name: "sqlite", close_fn: () => sqlite.close(), }
  }
}

///|
pub fn dialect_label(kind : @dialect.DialectKind) -> String {
  match kind {
    @dialect.DialectKind::MySql => "mysql"
    @dialect.DialectKind::Postgres => "postgres"
    @dialect.DialectKind::Sqlite => "sqlite"
  }
}
