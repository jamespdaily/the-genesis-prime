//// What the store's worker runs for the costumes: an unlock and a forget of a look, a save of a
//// costume and a wear.
////
//// ```
//// CostumeRequest ─▶ one transaction: the character's row ─▶ one statement that changes the
////                   table only for the login of the request ─▶ a row: CostumeSaved
////                                                            no row: CostumeNotSaved
//// ```

import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/store/unit_of_work.{type Pool, type RolledBack}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import pog

/// The index `wear_costume.sql` and the loads use for a character that wears no costume.
const no_costume = -1

/// Runs a `store.CostumeRequest`; `Error(Nil)` when the database is away.
pub fn run(
  pool pool: Pool,
  request request: store.CostumeRequest,
) -> Result(store.CostumesAnswer, Nil) {
  let AccountId(account_id) = request.account_id
  let character_id = store.character_id_number(request.character_id)
  let epoch = store.session_epoch_number(request.session_epoch)
  use connection <- unit_of_work.on_character_lock(
    pool:,
    account_id:,
    character_id:,
    not_held: store.CostumeNotSaved,
    refused: fn(constraint) { store.CostumeRefused(constraint:) },
  )
  change(connection:, request:, account_id:, character_id:, epoch:)
  |> result.replace(store.CostumeSaved)
}

fn change(
  connection connection: pog.Connection,
  request request: store.CostumeRequest,
  account_id account_id: Int,
  character_id character_id: Int,
  epoch epoch: Int,
) -> Result(Nil, RolledBack) {
  case request {
    store.UnlockLook(item:, flags_set:, paid:, ..) -> {
      let #(currency_type_id, held, cost) = case paid {
        Some(paid) -> #(
          paid.currency_type_id,
          paid.held,
          paid.held - paid.after,
        )
        None -> #(0, 0, 0)
      }
      sql.unlock_costume_item(
        connection,
        character_id,
        account_id,
        epoch,
        item.item_guid,
        item.item2_id.value,
        flags_set,
        currency_type_id,
        held,
        cost,
        item.location,
        item.bag_index,
      )
      |> unit_of_work.changed
      |> result.replace(Nil)
    }
    store.ForgetLook(item2_id:, ..) ->
      sql.forget_costume_item(
        connection,
        character_id,
        account_id,
        epoch,
        item2_id,
      )
      |> unit_of_work.changed
      |> result.replace(Nil)
    store.SaveCostume(costume:, paid:, ..) -> {
      let #(kind, change) = payment_columns(paid)
      sql.save_costume(
        connection,
        character_id,
        account_id,
        epoch,
        costume.index,
        costume.shown_slots,
        costume.pieces,
        costume.dyes,
        kind,
        change.currency_type_id,
        change.held,
        change.after,
      )
      |> unit_of_work.changed
      |> result.replace(Nil)
    }
    store.WearCostume(index:, ..) ->
      sql.wear_costume(
        connection,
        character_id,
        account_id,
        epoch,
        option.unwrap(index, no_costume),
      )
      |> unit_of_work.changed
      |> result.replace(Nil)
  }
}

/// What pays, as save_costume.sql and save_look.sql read it: 0 nothing, 1 the character's
/// currency, 2 the account's, with the change of the amount.
pub fn payment_columns(
  paid paid: Option(store.Payment),
) -> #(Int, store.CurrencyChange) {
  case paid {
    None -> #(0, store.CurrencyChange(0, 0, 0))
    Some(store.PaidInCredits(change:)) -> #(1, change)
    Some(store.PaidInTokens(change:)) -> #(2, change)
  }
}

/// The costume a row of the character list or of the load holds, `None` when the index says the
/// character wears none.
pub fn worn_row(
  index index: Int,
  shown_slots shown_slots: Int,
  pieces pieces: List(Int),
  dyes dyes: List(Int),
) -> Option(store.HeldCostume) {
  case index == no_costume {
    True -> None
    False -> Some(store.HeldCostume(index:, shown_slots:, pieces:, dyes:))
  }
}

/// The wardrobe a load read: the account's looks, the character's costumes and the index of the
/// one it wears.
pub fn wardrobe(
  looks looks: List(sql.LoadAccountCostumeItemsRow),
  costumes costumes: List(sql.LoadCharacterCostumesRow),
  worn worn: Int,
) -> store.HeldWardrobe {
  store.HeldWardrobe(
    looks: list.map(looks, fn(row) { row.item2_id }),
    costumes: list.map(costumes, fn(row) {
      store.HeldCostume(
        index: row.costume_index,
        shown_slots: row.shown_slots,
        pieces: row.item2_ids,
        dyes: row.dyes,
      )
    }),
    worn: case worn == no_costume {
      True -> None
      False -> Some(worn)
    },
  )
}
