//// What the store's worker runs for a look bought at a stylist.
////
//// ```
//// StylistRequest ─▶ one transaction: the character's row ─▶ one statement that pays and writes
////                   the look only for the login of the request ─▶ a row: NewLookSaved
////                                                                 no row: NewLookNotSaved
//// ```

import genesis_prime/platform/store/costume_requests
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/store/unit_of_work.{type Pool}
import gleam/list
import gleam/result

/// Runs a `store.StylistRequest`; `Error(Nil)` when the database is away.
pub fn run(
  pool pool: Pool,
  request request: store.StylistRequest,
) -> Result(store.StylistAnswer, Nil) {
  let store.SaveNewLook(
    account_id: AccountId(account_id),
    character_id:,
    session_epoch:,
    look:,
    bones:,
    paid:,
  ) = request
  let character_id = store.character_id_number(character_id)
  use connection <- unit_of_work.on_character_lock(
    pool:,
    account_id:,
    character_id:,
    not_held: store.NewLookNotSaved,
    refused: fn(constraint) { store.NewLookRefused(constraint:) },
  )
  let #(kind, change) = costume_requests.payment_columns(paid)
  sql.save_look(
    connection,
    character_id,
    account_id,
    store.session_epoch_number(session_epoch),
    list.map(look, fn(entry) { entry.label.value }),
    list.map(look, fn(entry) { entry.value }),
    bones,
    kind,
    change.currency_type_id,
    change.held,
    change.after,
  )
  |> unit_of_work.changed
  |> result.replace(store.NewLookSaved)
}
