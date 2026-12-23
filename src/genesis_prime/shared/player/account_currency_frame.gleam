//// The 0x0966 frame of an account's currency totals, which the character list's frames and the
//// account inventory's frames both send.

import genesis_prime/data/message/account_currency_list.{AccountCurrencyList}
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/data/message/bit_stream
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list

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
