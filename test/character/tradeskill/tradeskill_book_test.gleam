//// The rules over a character's tradeskills (`tradeskill_book`). Expected values come from
//// these places.
//// - `0x140557000` (the client's check of a fixed tradeskill reward at a turn-in): it tests only a
////   Quest2Reward row of type 4 (`cmp [rax+8],4` at 0x1405570c4), reads the TradeskillTier row
////   the row's objectId names (0x1405570e4), goes on when there is none, and walks the list at
////   game+0x1698 for an entry whose id (+8) is the tier row's tradeSkillId and whose word at
////   +0xc is not 0 (0x140557144 to 0x140557160).
//// - `0x1405e4cd0`: the client stores a list record's word 2 as `& 1` in that word, and builds an
////   entry for every id the record holds, before any table lookup.
//// - The committed TradeskillTier rows: 1 is tradeSkillId 1 tier 1, 8 is tradeSkillId 13 tier 1,
////   73 is tradeSkillId 12 tier 6 with questXp 0 (`table_rows -- TradeskillTier`).

import character/quest/quest_turn_in_support as support
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/list
import support/character_tables
import tools/owned_test

pub fn an_entry_counts_only_while_it_is_active_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #([], 1, False, "no entry holds nothing"),
      #(
        [HeldTradeskill(tradeskill_id: 1, experience: 0, active: True)],
        1,
        True,
        "an entry with no experience still counts",
      ),
      #(
        [HeldTradeskill(tradeskill_id: 1, experience: 500, active: False)],
        1,
        False,
        "an entry that is not active does not count, whatever its experience",
      ),
      #(
        [HeldTradeskill(tradeskill_id: 12, experience: 0, active: True)],
        1,
        False,
        "entries match by their tradeskill id",
      ),
      #(
        [
          HeldTradeskill(tradeskill_id: 1, experience: 0, active: False),
          HeldTradeskill(tradeskill_id: 12, experience: 0, active: True),
        ],
        12,
        True,
        "an inactive entry does not hide an active one of another tradeskill",
      ),
      #(
        [HeldTradeskill(tradeskill_id: 99, experience: 0, active: True)],
        99,
        True,
        "an id no Tradeskill or tier row names counts: the client builds an entry for every id its record holds",
      ),
    ],
    fn(row) {
      let #(book, tradeskill_id, held, why) = row
      assert tradeskill_book.holds(book:, tradeskill_id:) == held as why
    },
  )
}

pub fn a_fixed_tradeskill_experience_row_needs_the_tradeskill_of_its_tier_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(
        support.reward_row(type_number: 4, object_id: 1, amount: 1),
        Ok(1),
        "TradeskillTier 1 names tradeskill 1",
      ),
      #(
        support.reward_row(type_number: 4, object_id: 8, amount: 1),
        Ok(13),
        "the objectId is a tier id: TradeskillTier 8 names tradeskill 13, not 8",
      ),
      #(
        support.reward_row(type_number: 4, object_id: 73, amount: 0),
        Ok(12),
        "a row that gives 0 experience (questXp 0) still needs its tradeskill",
      ),
      // No client row of type 4 names a tier id with no TradeskillTier row, so the row is made
      // here: the client reads the tier row first and goes on when it is missing.
      #(
        support.reward_row(type_number: 4, object_id: 9999, amount: 1),
        Error(Nil),
        "a tier id with no row needs nothing",
      ),
      #(
        support.reward_row(type_number: 5, object_id: 1, amount: 1),
        Error(Nil),
        "the client tests only a row of type 4: a new tradeskill needs none",
      ),
      #(
        support.reward_row(type_number: 3, object_id: 1, amount: 50),
        Error(Nil),
        "the client tests only a row of type 4: credits need none",
      ),
    ],
    fn(row) {
      let #(reward, needed, why) = row
      assert tradeskill_book.needed_by(tables:, reward:) == needed as why
    },
  )
}
