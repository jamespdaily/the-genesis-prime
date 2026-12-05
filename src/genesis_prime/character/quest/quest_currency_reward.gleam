//// The currencies besides credits a quest turn-in gives: its Quest2Reward rows of type 3.
//// Not built yet.

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store

/// What a turn-in gives in other currencies: the changes, and the currency numbers of the
/// type 3 rows the server does not keep.
pub type Rewarded {
  Rewarded(changes: List(store.CurrencyChange), left_out: List(Int))
}

/// The other currencies the rows among `given` give a character holding `held`.
pub fn rewarded(
  tables _tables: table_store.Tables,
  given _given: List(Quest2Reward),
  held _held: Currencies,
) -> Rewarded {
  Rewarded(changes: [], left_out: [])
}
