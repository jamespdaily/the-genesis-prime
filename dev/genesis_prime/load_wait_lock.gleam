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

import exception
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/string
import pog

/// The value of an `Ok`; the run stops with `what` and the error otherwise, since a tool that
/// cannot lock, poll or seed has measured nothing.
pub fn expect(result result: Result(a, error), what what: String) -> a {
  case result {
    Ok(value) -> value
    Error(error) -> panic as { what <> ": " <> string.inspect(error) }
  }
}

/// Locks the rows of the characters `character_ids` in one transaction on `pool` and returns,
/// once the lock is held, the function that releases it, which returns when the transaction has
/// ended. The holder is watched: if it ends before the lock is held, the call crashes with the
/// holder's reason instead of waiting.
pub fn hold(
  pool pool: pog.Connection,
  character_ids character_ids: List(Int),
) -> fn() -> Nil {
  let locked = process.new_subject()
  let holder =
    process.spawn_unlinked(fn() {
      expect(
        pog.transaction(pool, fn(connection) {
          let _locked =
            expect(
              pog.query(
                "select character_id from character where character_id = any($1) for update",
              )
                |> pog.parameter(pog.array(pog.int, character_ids))
                |> pog.execute(connection),
              "the characters' rows were locked",
            )
          let release = process.new_subject()
          process.send(locked, release)
          process.receive_forever(release)
          Ok(Nil)
        }),
        "the lock's transaction ended",
      )
    })
  let ended = process.monitor(holder)
  let selected =
    process.new_selector()
    |> process.select_map(locked, Ok)
    |> process.select_specific_monitor(ended, Error)
    |> process.selector_receive_forever
  case selected {
    Ok(release) -> fn() {
      process.send(release, Nil)
      case
        process.new_selector()
        |> process.select_specific_monitor(ended, fn(down) { down })
        |> process.selector_receive_forever
      {
        process.ProcessDown(reason: process.Normal, ..) -> Nil
        process.ProcessDown(..) as down | process.PortDown(..) as down ->
          panic as {
            "the lock's transaction did not end cleanly: "
            <> string.inspect(down)
          }
      }
    }
    Error(down) ->
      panic as {
        "the holder ended before it held the rows: " <> string.inspect(down)
      }
  }
}

/// Holds the rows of `character_ids` while `body` runs and releases them after it, whether it
/// returns or crashes.
pub fn holding(
  pool pool: pog.Connection,
  character_ids character_ids: List(Int),
  body body: fn() -> a,
) -> a {
  let release = hold(pool:, character_ids:)
  exception.defer(release, body)
}

/// How many statements of the database of `pool` wait for a lock now.
pub fn waiting(pool pool: pog.Connection) -> Int {
  let returned =
    expect(
      pog.query(
        "select count(*)::int from pg_stat_activity where wait_event_type = 'Lock' and datname = current_database()",
      )
        |> pog.returning(decode.at([0], decode.int))
        |> pog.execute(pool),
      "the waiting statements were counted",
    )
  case returned.rows {
    [waiting] -> waiting
    [] | [_, _, ..] -> panic as "the count is one row"
  }
}
