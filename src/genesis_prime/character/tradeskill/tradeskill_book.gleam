//// The tradeskills a character knows, and what a fixed tradeskill reward needs of them.
////
//// - The book is the list of `store.HeldTradeskill` the character's state carries: one entry
////   for each tradeskill id, with its experience and whether it is active.
//// - The client keeps an entry for every id its list message holds, before any table lookup
////   (`0x1405e4cd0`), and stores the entry's active word as `& 1`. So the book keeps an id no
////   table names, and an entry with no experience still counts.
//// - A fixed Quest2Reward row of type 4 names a TradeskillTier row in `objectId`. At a turn-in the
////   client refuses the row when its list holds no active entry of the tradeskill that tier row
////   names (`0x140557000`), and goes on when the tier row is missing.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/gap
import genesis_prime/data/table/id.{TradeskillTierId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/store/store
import gleam/bool
import gleam/list
import gleam/result

/// Whether the book holds the tradeskill as an active entry.
pub fn holds(
  book book: List(store.HeldTradeskill),
  tradeskill_id tradeskill_id: Int,
) -> Bool {
  list.any(book, fn(entry) {
    entry.tradeskill_id == tradeskill_id && entry.active
  })
}

/// The tradeskill a Quest2Reward row needs the character to hold, or an error when the row needs none.
pub fn needed_by(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
) -> Result(Int, Nil) {
  use <- bool.guard(
    when: quest_reward_kind.of_row(reward)
      != quest_reward_kind.TradeskillExperience,
    return: Error(Nil),
  )
  tradeskill_tier.get(tables:, id: TradeskillTierId(reward.object_id))
  |> result.map(fn(tier) { tier.trade_skill_id })
}

/// What the tradeskill book does not do yet, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Tradeskills",
      missing: "a code path that writes a tradeskill row: no character holds a tradeskill, so a fixed tradeskill experience reward is refused for every player in play",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the tradeskill tier a quest's prerequisite needs: the client counts its tier from the experience as the number of leading tiers whose required experience is at most the experience, and the server's accept check still reads no tier",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the words 3 to 14 of a tradeskill record: the client stores them and the server holds no talent, so none is stored, and what they mean in the client is an open question",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "the refusal's need of a row in the client's Tradeskill table: the server does not read that table, so a tradeskill with no row there is not told apart from one with a row",
    ),
    gap.Entry(
      area: "Tradeskills",
      missing: "a chosen quest reward of type 4: the client never refuses it, and the server leaves it out with a warning",
    ),
  ]
}
