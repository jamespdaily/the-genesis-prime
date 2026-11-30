//// The lock the wait load run (`genesis_prime/load_wait`) holds on its buyers' characters,
//// and the watch on the statements that wait for it.
////
//// ```
//// hold(pool, ids) ─ one transaction: select ... from character where character_id = any(ids) for update ─▶ release
//// waiting(pool) ─ statements of this database waiting on a lock (pg_stat_activity)
//// ```
////
//// - Every item statement of the store runs after the character's row lock in one
////   transaction (`store/worker.gleam` `locked`, `lock_character_for_save.sql`), so a buy of a
////   character whose row is held here waits until the release. It needs no hook in the server.
//// - The lock is taken on a pool of the caller's own, never the server's: a statement that waits
////   is a connection of the server's pool held, and the holder must not be one of them.

import pog

/// Locks the rows of the characters `character_ids` in one transaction on `pool` and returns,
/// once the lock is held, the function that releases it.
pub fn hold(
  pool _pool: pog.Connection,
  character_ids _character_ids: List(Int),
) -> fn() -> Nil {
  panic as "not built"
}

/// How many statements of the database of `pool` wait for a lock now.
pub fn waiting(pool _pool: pog.Connection) -> Int {
  panic as "not built"
}
