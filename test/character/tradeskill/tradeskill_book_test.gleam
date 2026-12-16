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
//// - A learn follows the client's trainer window (`TradeskillTrainer.lua`): at most two active
////   tradeskills (`knMaxTradeskills = 2`, lines 64 to 87 count the active entries that are not
////   hobbies), Learn offered only below the most, Swap only at the most, an active entry shown as
////   known. The Tradeskill row's flags say which tradeskills a trainer can teach: the bits 1
////   (hobby) and 16 (learned at once) mark the ones no trainer teaches (`table_rows --
////   Tradeskill`: 2 is 9, 19 is 3, 20 is 19, 22 is 16; 1, 12 to 18 and 21 have neither).
//// - `0x1405e52f0` and `0x1405e4cd0` (the client's tier of an entry): the number of leading
////   TradeskillTier rows whose requiredXp is at most the experience, with no cap, for an entry
////   whose active word is not 0 (`0x14049f0f0`); an inactive entry, or an id with no tier row,
////   measures 0.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/tradeskill_book.{
  AlreadyActive, AtMax, CannotReplaceItself, Learned, NoTradeskillRow,
  NotTrainable, Refused, ReplacedNotActive, ReplacedNotTrainable, SwapBelowMax,
}
import genesis_prime/data/table/id.{type TradeskillId, TradeskillId}
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/store/store.{type HeldTradeskill, HeldTradeskill}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import support/character_tables
import support/tradeskill_learn_support as learning
import tools/owned_test
import unitest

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

/// A learn with the book of its `Learned` answer in the order of the tradeskill ids, so that a
/// row does not pin where the book keeps an entry.
fn learned_by_id(
  book book: List(HeldTradeskill),
  tradeskill_id tradeskill_id: TradeskillId,
  replaced replaced: Option(TradeskillId),
) -> tradeskill_book.Learn {
  let by_id = fn(entries: List(HeldTradeskill)) {
    list.sort(entries, fn(a, b) {
      int.compare(a.tradeskill_id, b.tradeskill_id)
    })
  }
  case
    tradeskill_book.learn(
      book:,
      tables: character_tables.shared(),
      tradeskill_id:,
      replaced:,
    )
  {
    Learned(book:, changes:) -> Learned(book: by_id(book), changes:)
    other -> other
  }
}

type LearnRow {
  LearnRow(
    book: List(HeldTradeskill),
    asked: TradeskillId,
    replaced: Option(TradeskillId),
    result: tradeskill_book.Learn,
    why: String,
  )
}

fn assert_learns(rows rows: List(LearnRow)) -> Nil {
  list.each(rows, fn(row) {
    assert learned_by_id(
        book: row.book,
        tradeskill_id: row.asked,
        replaced: row.replaced,
      )
      == row.result
      as row.why
  })
}

pub fn a_learn_follows_the_trainer_windows_count_and_swap_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_learns([
    LearnRow(
      [],
      TradeskillId(1),
      None,
      Learned(book: [learning.held_active(1, 0)], changes: [
        learning.held_active(1, 0),
      ]),
      "an empty book learns the tradeskill, active, with no experience",
    ),
    LearnRow(
      [learning.held_active(12, 0)],
      TradeskillId(1),
      None,
      Learned(
        book: [learning.held_active(1, 0), learning.held_active(12, 0)],
        changes: [learning.held_active(1, 0)],
      ),
      "one active tradeskill leaves room for a second",
    ),
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(1),
      None,
      Refused(reason: AtMax),
      "two active: the window offers Swap at the most, never Learn",
    ),
    LearnRow(
      [learning.held_active(12, 300), learning.held_active(13, 700)],
      TradeskillId(1),
      Some(TradeskillId(13)),
      Learned(
        book: [
          learning.held_active(1, 0),
          learning.held_active(12, 300),
          learning.held_inactive(13, 700),
        ],
        changes: [
          learning.held_inactive(13, 700),
          learning.held_active(1, 0),
        ],
      ),
      "a swap drops the replaced one first, keeping its experience, then learns",
    ),
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(1),
      Some(TradeskillId(15)),
      Refused(reason: ReplacedNotActive),
      "the replaced tradeskill must be an active entry of the book",
    ),
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(1),
      Some(TradeskillId(1)),
      Refused(reason: CannotReplaceItself),
      "a tradeskill cannot replace itself",
    ),
    LearnRow(
      [learning.held_active(12, 0)],
      TradeskillId(1),
      Some(TradeskillId(12)),
      Refused(reason: SwapBelowMax),
      "the window sends a replaced id only at the most",
    ),
    LearnRow(
      [learning.held_active(1, 0)],
      TradeskillId(1),
      None,
      AlreadyActive,
      "an active entry is shown as known: the client sends no learn for it",
    ),
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(13),
      Some(TradeskillId(12)),
      AlreadyActive,
      "a held tradeskill is known before any swap is read",
    ),
  ])
}

pub fn a_hobby_or_auto_learn_tradeskill_is_neither_counted_nor_learned_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_learns([
    LearnRow(
      [
        learning.held_active(12, 0),
        learning.held_active(2, 0),
        learning.held_active(19, 0),
      ],
      TradeskillId(1),
      None,
      Learned(
        book: [
          learning.held_active(1, 0),
          learning.held_active(2, 0),
          learning.held_active(12, 0),
          learning.held_active(19, 0),
        ],
        changes: [
          learning.held_active(1, 0),
        ],
      ),
      "active hobbies 2 and 19 are not counted: a second tradeskill is learned",
    ),
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(22, 0)],
      TradeskillId(1),
      None,
      Learned(
        book: [
          learning.held_active(1, 0),
          learning.held_active(12, 0),
          learning.held_active(22, 0),
        ],
        changes: [learning.held_active(1, 0)],
      ),
      "the auto-learn tradeskill 22 is not counted",
    ),
    LearnRow(
      [],
      TradeskillId(2),
      None,
      Refused(reason: NotTrainable),
      "Cooking (flags 9) is a hobby no trainer teaches",
    ),
    LearnRow(
      [],
      TradeskillId(19),
      None,
      Refused(reason: NotTrainable),
      "Fishing (flags 3) is a hobby no trainer teaches",
    ),
    LearnRow(
      [],
      TradeskillId(20),
      None,
      Refused(reason: NotTrainable),
      "Farmer (flags 19) is no trainer's",
    ),
    LearnRow(
      [],
      TradeskillId(22),
      None,
      Refused(reason: NotTrainable),
      "Runecrafting (flags 16) is learned at once, no trainer teaches it",
    ),
    LearnRow(
      [
        learning.held_active(12, 0),
        learning.held_active(13, 0),
        learning.held_active(2, 0),
      ],
      TradeskillId(1),
      Some(TradeskillId(2)),
      Refused(reason: ReplacedNotTrainable),
      "a hobby is not a tradeskill the window offers to replace",
    ),
  ])
}

pub fn a_learn_of_an_id_with_no_tradeskill_row_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_learns(
    list.map([0, 23, 99, 4_294_967_295], fn(id) {
      LearnRow(
        [],
        TradeskillId(id),
        None,
        Refused(reason: NoTradeskillRow),
        "the id " <> int.to_string(id) <> " has no Tradeskill row",
      )
    }),
  )
}

/// The experience a dropped tradeskill keeps is a marked guess: the client overwrites its
/// experience with whatever 0x0860 says (`0x1405e52f0`), so the client does not decide it.
pub fn a_relearn_of_a_dropped_tradeskill_keeps_its_experience_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_learns([
    LearnRow(
      [learning.held_inactive(1, 500)],
      TradeskillId(1),
      None,
      Learned(book: [learning.held_active(1, 500)], changes: [
        learning.held_active(1, 500),
      ]),
      "a relearn sets the entry active and keeps its experience",
    ),
  ])
}

/// A swap costs nothing and starts no wait (Jim, 2026-12-06): `Learned` has no field for either,
/// so the answer for a swap that brings in an entry at a tier whose relearn cost is not 0 is the
/// same two changes as for one that does not.
pub fn a_swap_charges_nothing_and_starts_no_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let dear =
    list.filter(tradeskill_tier.all(tables), fn(row) {
      row.trade_skill_id == 1 && row.required_xp == 28_206
    })
  let assert [row] = dear
    as "the TradeskillTier row of tradeskill 1 that starts at 28206 experience"
  assert row.relearn_cost != 0
    as "the tier the incoming entry reaches has a relearn cost the client shows"
  assert_learns([
    LearnRow(
      [
        learning.held_active(12, 0),
        learning.held_active(13, 0),
        learning.held_inactive(1, 28_206),
      ],
      TradeskillId(1),
      Some(TradeskillId(13)),
      Learned(
        book: [
          learning.held_active(1, 28_206),
          learning.held_active(12, 0),
          learning.held_inactive(13, 0),
        ],
        changes: [
          learning.held_inactive(13, 0),
          learning.held_active(1, 28_206),
        ],
      ),
      "the swap writes the two entries and nothing else",
    ),
  ])
}

/// Archie's window (column 17) lists one tradeskill, so the client's own count would offer a
/// third; the server enforces two across the nine (a marked guess).
pub fn a_third_tradeskill_is_refused_even_at_a_trainer_that_lists_one_tradeskill_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_learns([
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(17),
      None,
      Refused(reason: AtMax),
      "two active tradeskills: a third is refused whichever trainer lists it",
    ),
  ])
}

/// The tier the book measures for a tradeskill, 0 when it measures none.
fn measured(
  book book: List(HeldTradeskill),
  tradeskill_id tradeskill_id: Int,
) -> Int {
  tradeskill_book.tiers(book:, tables: character_tables.shared())
  |> dict.get(tradeskill_id)
  |> result.unwrap(0)
}

/// The committed TradeskillTier rows of tradeskill 1 start at 0, 270, 1710, 7470, 28206 and
/// 100206 experience (rows 1 to 5 and 77): the measured value counts the leading rows. No row
/// pins Fishing (tradeskill 19, tier numbers 1 and 7): the client's measure of it is a stated
/// gap of the book.
pub fn a_book_measures_the_tier_its_experience_reaches_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #([], 1, 0, "no entry measures nothing"),
      #([learning.held_active(1, 0)], 1, 1, "0 experience is the first tier"),
      #(
        [learning.held_active(1, 269)],
        1,
        1,
        "269 is one below the second tier",
      ),
      #([learning.held_active(1, 270)], 1, 2, "270 reaches the second tier"),
      #([learning.held_active(1, 28_206)], 1, 5, "28206 reaches the fifth tier"),
      #(
        [learning.held_active(1, 100_205)],
        1,
        5,
        "100205 is one below the sixth tier",
      ),
      #(
        [learning.held_active(1, 100_206)],
        1,
        6,
        "100206 reaches the sixth tier",
      ),
      #(
        [learning.held_active(1, 4_294_967_295)],
        1,
        6,
        "the count stops at the top row: the client does not cap it",
      ),
      #(
        [learning.held_inactive(1, 28_206)],
        1,
        0,
        "an entry that is not active measures 0",
      ),
      #(
        [learning.held_active(99, 0)],
        99,
        0,
        "an id with no tier row measures 0",
      ),
    ],
    fn(row) {
      let #(book, tradeskill_id, tier, why) = row
      assert measured(book:, tradeskill_id:) == tier as why
    },
  )
}

/// The learn takes the typed ids the intent decodes (`TradeskillId`, and `Option(TradeskillId)` for
/// the drop): the decoder alone maps the wire's 0 to none (`intent_character_test`, `0x0857`
/// vectors), so a `Some` of id 0 reaching the rule is a drop named like any other id and is
/// judged as one.
pub fn tradeskill_learn_takes_typed_tradeskill_ids_and_zero_means_none_only_in_the_decoder_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_learns([
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(1),
      Some(TradeskillId(0)),
      Refused(reason: ReplacedNotActive),
      "at the most, a drop of the id 0 is a drop of a tradeskill the book does not hold, not none",
    ),
    LearnRow(
      [learning.held_active(12, 0)],
      TradeskillId(1),
      Some(TradeskillId(0)),
      Refused(reason: SwapBelowMax),
      "below the most, a drop of the id 0 is a swap the window never sends, not a plain learn",
    ),
    LearnRow(
      [learning.held_active(12, 0)],
      TradeskillId(1),
      None,
      Learned(
        book: [learning.held_active(1, 0), learning.held_active(12, 0)],
        changes: [learning.held_active(1, 0)],
      ),
      "no drop named is a plain learn",
    ),
    LearnRow(
      [learning.held_active(12, 0), learning.held_active(13, 0)],
      TradeskillId(1),
      Some(TradeskillId(13)),
      Learned(
        book: [
          learning.held_active(1, 0),
          learning.held_active(12, 0),
          learning.held_inactive(13, 0),
        ],
        changes: [learning.held_inactive(13, 0), learning.held_active(1, 0)],
      ),
      "a drop of a held tradeskill at the most is a swap",
    ),
  ])
}

pub fn the_recipe_gap_lines_name_only_what_is_still_open_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let lines =
    list.map(
      list.append(schematic_book.gaps(), tradeskill_book.gaps()),
      fn(entry) { entry.missing },
    )
  let named = fn(text) { list.any(lines, string.contains(_, text)) }
  assert !named("adds a second copy")
    as "no line says the server's set lacks the recipes the client learns for itself"
  assert !named("the server holds none of them")
    as "no line says the server holds none of the client's own recipes"
  assert named("replaces it with the stored pair")
    as "the gap says the client's reader swaps the row's pair for the stored one"
  assert named("where that pair goes after line 514 is not traced")
    as "the gap keeps the open question of what the client does with the pair"
  assert !named("no reader of the floats was traced")
    as "no line says the reader of the floats was never traced"
  assert named("GiveSchematic")
    as "a GiveSchematic row of a spell no item casts stays open"
  assert named("the tier of a tradeskill whose TradeskillTier rows")
    as "the Fishing tier column gap stays"
}
