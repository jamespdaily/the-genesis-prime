//// The rule of a look bought at a stylist (0x144).

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/data/message/new_look_request.{type NewLookRequest}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type Character, type LookEntry, type Payment,
}
import genesis_prime/shared/item/appearance
import gleam/option.{type Option}

/// The new look the store is asked to keep: the labels and values, the bone values and what
/// pays.
pub type Change {
  Change(look: List(LookEntry), bones: List(Int), paid: Option(Payment))
}

/// Why a request changes nothing.
pub type Refusal {
  NoWindow
  AnotherRaceOrSex
  WrongLabels
  NotPickable(fault: appearance.LookFault)
  WrongBones(fault: appearance.BoneFault)
  NothingChanged
  ShortOfCredits
  ShortOfTokens
}

/// What the request changes for the character, or why nothing.
pub fn judged(
  tables _tables: table_store.Tables,
  window_held _window_held: Bool,
  character _character: Character,
  currencies _currencies: currency.Currencies,
  account_currencies _account_currencies: account_currency.AccountCurrencies,
  request _request: NewLookRequest,
) -> Result(Change, Refusal) {
  Error(NoWindow)
}
