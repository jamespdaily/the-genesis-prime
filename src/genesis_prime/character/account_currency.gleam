//// What the account of a character holds of each account currency: the totals a login loaded
//// and the totals its own turn-ins have saved since.
////
//// ```
//// store.CharacterLoaded.account_currencies ─▶ from_held ─▶ AccountCurrencies ─▶ held(id)
//// store.TurnedIn.account_currencies        ─▶ saved(held, totals) ─▶ AccountCurrencies
//// ```
////
//// - **An account currency** is a row of the client's AccountCurrencyType table (ids 1 to 9
////   and 11 to 18). Its total belongs to the account, so every character of it reads the same
////   one; a currency with no saved row is held at 0.
//// - **The totals are a snapshot.** A login holds what it loaded and what its own turn-ins
////   saved. The store adds a turn-in's amount to the total it holds, so a total another
////   login of the account saved in between is part of the answer and the snapshot takes it.
////   The client's AccountCurrencyType table has no cap column, so no cap is applied.

import genesis_prime/platform/store/store
import gleam/dict.{type Dict}
import gleam/list
import gleam/result

/// The totals held, by AccountCurrencyType id; an id with no row is 0.
pub type AccountCurrencies {
  AccountCurrencies(amounts: Dict(Int, Int))
}

/// The totals the saved rows give.
pub fn from_held(
  held held: List(store.HeldAccountCurrency),
) -> AccountCurrencies {
  AccountCurrencies(
    amounts: dict.from_list(
      list.map(held, fn(row) { #(row.account_currency_type_id, row.amount) }),
    ),
  )
}

/// What is held of an account currency, 0 when there is no row.
pub fn held(
  account_currencies account_currencies: AccountCurrencies,
  account_currency_type_id account_currency_type_id: Int,
) -> Int {
  result.unwrap(
    dict.get(account_currencies.amounts, account_currency_type_id),
    0,
  )
}

/// The totals after a turn-in's save: each currency in `totals` takes the total the store
/// answered with, and a currency the answer does not name keeps the total held.
pub fn saved(
  account_currencies account_currencies: AccountCurrencies,
  totals totals: List(store.HeldAccountCurrency),
) -> AccountCurrencies {
  AccountCurrencies(
    amounts: list.fold(totals, account_currencies.amounts, fn(amounts, total) {
      dict.insert(amounts, total.account_currency_type_id, total.amount)
    }),
  )
}
