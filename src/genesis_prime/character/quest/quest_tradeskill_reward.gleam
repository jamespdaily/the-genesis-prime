//// The tradeskill rewards of a quest turn-in: its Quest2Reward rows of type 4 and 5.

import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store

/// What a turn-in gives in tradeskills: the entries it changes, whole, and the rows it leaves out.
pub type Rewarded {
  Rewarded(changes: List(store.HeldTradeskill), left_out: List(Left))
}

/// A tradeskill reward row the server leaves out.
pub type Left {
  /// A row the player chooses (flags bit 0).
  ChosenRow
  /// A type 5 row whose tradeskill the book does not learn.
  NotLearned(tradeskill_id: Int, refusal: tradeskill_book.Refusal)
}

/// The tradeskill entries the rows among `given` change, for a character whose book is `book`.
pub fn rewarded(
  tables tables: table_store.Tables,
  given given: List(Quest2Reward),
  book book: List(store.HeldTradeskill),
) -> Rewarded {
  let _ = #(tables, given, book)
  Rewarded(changes: [], left_out: [])
}

/// The experience a type 4 row gives (`0x1405be210`).
pub fn quest_experience(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
) -> Int {
  let _ = #(tables, reward)
  0
}
