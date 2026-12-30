//// What the store's worker runs for a look bought at a stylist.
////
//// ```
//// StylistRequest ─▶ one transaction: the character's row ─▶ one statement that pays and writes
////                   the look only for the login of the request ─▶ a row: NewLookSaved
////                                                                 no row: NewLookNotSaved
//// ```

import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/store/unit_of_work.{type Pool}
import gleam/list
import gleam/option.{None, Some}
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
    new_body:,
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
  let #(kind, change) = store.payment_columns(paid:)
  let #(takes_body, race_id, sex) = case new_body {
    Some(store.NewBody(race_id:, sex:)) -> #(True, race_id.value, sex)
    None -> #(False, 0, 0)
  }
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
    takes_body,
    race_id,
    sex,
  )
  |> unit_of_work.changed
  |> result.replace(store.NewLookSaved)
}
