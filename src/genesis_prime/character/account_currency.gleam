//// What the account of a character holds of each account currency: the totals a login loaded
//// and the totals its own turn-ins and its development command have saved since.
////
//// ```
//// store.CharacterLoaded.account_currencies ─▶ from_held ─▶ AccountCurrencies ─▶ held(id)
//// store.TurnedIn.account_currencies        ─▶ saved(held, totals) ─▶ AccountCurrencies
//// store.CurrencySet (the account command)  ─▶ saved_total(held, id, total) ─▶ AccountCurrencies
//// AccountCurrencies ─▶ held(id) ─▶ total_frame(id, total) ─▶ 0x0967 (one total's new value)
//// HeldAccountCurrency list ─▶ list_frame ─▶ 0x0966 (each named total set, no gain line)
//// ```
////
//// - **An account currency** is a row of the client's AccountCurrencyType table (ids 1 to 9
////   and 11 to 18). Its total belongs to the account, so every character of it reads the same
////   one; a currency with no saved row is held at 0.
//// - **The totals are a snapshot.** A login holds what it loaded and what its own turn-ins
////   and its development command saved. The store adds a turn-in's amount to the total it holds, so a total another
////   login of the account saved in between is part of the answer and the snapshot takes it.
////   The client's AccountCurrencyType table has no cap column, so no cap is applied.

import genesis_prime/data/message/account_currency_list.{AccountCurrencyList}
import genesis_prime/data/message/account_currency_set.{AccountCurrencySet}
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/data/message/bit_stream
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/dict.{type Dict}
import gleam/int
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

/// The totals after a save, a turn-in's or the development command's: each currency in
/// `totals` takes the total the store answered with, and a currency the answer does not name
/// keeps the total held.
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

/// The totals after a save of one currency: `saved` with that currency's total alone.
pub fn saved_total(
  account_currencies account_currencies: AccountCurrencies,
  account_currency_type_id account_currency_type_id: Int,
  amount amount: Int,
) -> AccountCurrencies {
  saved(account_currencies:, totals: [
    store.HeldAccountCurrency(account_currency_type_id:, amount:),
  ])
}

/// The 0x0966 that sets each total of `totals`, in ascending id. The client stores each as the
/// held amount and raises no loot event (`opcode.0x966`).
pub fn list_frame(totals totals: List(store.HeldAccountCurrency)) -> Frame {
  let entries =
    totals
    |> list.sort(fn(a, b) {
      int.compare(a.account_currency_type_id, b.account_currency_type_id)
    })
    |> list.map(fn(held) {
      AccountCurrencyTotal(
        account_currency_type_id: held.account_currency_type_id,
        total: held.amount,
      )
    })
  Frame(
    message_id: account_currency_list.message_id,
    body: bit_stream.must(
      AccountCurrencyList(entries:),
      account_currency_list.encode,
    ),
  )
}

/// The 0x0967 that tells the client an account currency's new total. The client stores the
/// total and, for a greater one, raises its own loot event for the gain, so no 0xDD goes with
/// it (`opcode.0x967`, `opcode.0xdd.account_currency`). Both bonus words are 0, which is right while
/// the server does not send the player's reward property 39 (AccountCurrency): the client then names
/// no part in its gain line.
pub fn total_frame(
  account_currency_type_id account_currency_type_id: Int,
  total total: Int,
) -> Frame {
  Frame(
    message_id: account_currency_set.message_id,
    body: bit_stream.must(
      AccountCurrencySet(
        account_currency_type_id:,
        total:,
        signature_bonus: 0,
        field_4: 0,
      ),
      account_currency_set.encode,
    ),
  )
}
