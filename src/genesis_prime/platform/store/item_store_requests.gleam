//// What the store's worker runs for the item store: a purchase and the list of purchases.
////
//// ```
//// BuyOffer ─▶ one transaction: the character's row ─▶ its login ─▶ the account's row ─▶
////             buy_store_offer.sql (pay, deliver, record) ─▶ the account's totals
//// ListPurchases ─▶ list_account_purchases.sql, no lock
//// ```

import genesis_prime/platform/store/item_rows
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/store/unit_of_work.{type Pool, Failed}
import gleam/list
import gleam/result

/// Runs a `store.BuyOffer`; `Error(Nil)` when the database is away.
pub fn buy(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  offer_id offer_id: Int,
  offer_name offer_name: String,
  account_currency_type_id account_currency_type_id: Int,
  price price: Int,
  account_item_ids account_item_ids: List(Int),
) -> Result(store.AccountItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  use connection <- unit_of_work.on_character_lock(
    pool:,
    account_id:,
    character_id:,
    not_held: store.AccountItemNotSaved,
    refused: fn(constraint) { store.AccountItemSaveRefused(constraint:) },
  )
  use _ <- result.try(
    unit_of_work.changed(sql.lock_character_of_login(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
    )),
  )
  use _ <- result.try(
    sql.lock_account_no_key(connection, account_id)
    |> result.map_error(Failed),
  )
  use delivered <- result.try(
    sql.buy_store_offer(
      connection,
      account_id,
      account_currency_type_id,
      price,
      account_item_ids,
      offer_id,
      offer_name,
    )
    |> result.map_error(Failed),
  )
  use currencies <- result.map(
    sql.load_account_currencies(connection, account_id)
    |> result.map_error(Failed),
  )
  let account_currencies =
    list.map(currencies.rows, item_rows.held_account_currency)
  case delivered.rows {
    [] -> store.OfferTooDear(account_currencies:)
    rows ->
      store.OfferBought(
        entries: list.map(rows, fn(row) {
          store.HeldAccountItem(
            entry_id: row.account_item_row_id,
            account_item_id: row.account_item_id,
          )
        }),
        account_currencies:,
      )
  }
}

/// Runs a `store.ListPurchases`; `Error(Nil)` when the database is away.
pub fn purchases(
  pool pool: Pool,
  account_id account_id: store.AccountId,
) -> Result(store.AccountItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  use rows <- result.map(
    unit_of_work.query(fn() {
      unit_of_work.in_transaction(pool, sql.list_account_purchases(
        _,
        account_id,
      ))
    }),
  )
  store.PurchasesListed(
    purchases: list.map(rows, fn(row) {
      store.HeldPurchase(
        purchase_id: row.purchase_id,
        offer_name: row.offer_name,
        account_currency_type_id: row.account_currency_type_id,
        price: row.price,
        purchased_at_filetime: row.purchased_at_filetime,
      )
    }),
  )
}
