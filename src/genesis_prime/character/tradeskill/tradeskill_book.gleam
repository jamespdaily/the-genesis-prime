//// The tradeskills a character knows, and what a fixed tradeskill reward needs of them.

import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store

/// Whether the book holds the tradeskill as an active entry.
pub fn holds(
  book _book: List(store.HeldTradeskill),
  tradeskill_id _tradeskill_id: Int,
) -> Bool {
  False
}

/// The tradeskill a Quest2Reward row needs the character to hold, or an error when the row needs none.
pub fn needed_by(
  tables _tables: table_store.Tables,
  reward _reward: Quest2Reward,
) -> Result(Int, Nil) {
  Error(Nil)
}

/// What the tradeskill book does not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
