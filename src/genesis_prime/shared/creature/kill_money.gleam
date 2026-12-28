//// The money a killed creature drops.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/combat/kill_credit.{type Credit}
import gleam/option.{type Option, None}

/// A player's share of a kill's money before the roll, in copper.
pub fn share(
  credit _credit: Credit,
  sharers _sharers: Int,
  tables _tables: table_store.Tables,
  factor _factor: Float,
) -> Option(Float) {
  None
}

/// The money of a share once it is rolled, in copper.
pub fn amount(
  share _share: Float,
  spread _spread: Float,
  entropy _entropy: BitArray,
) -> Int {
  0
}
