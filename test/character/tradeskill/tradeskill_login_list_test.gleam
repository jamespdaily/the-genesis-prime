//// The list of the character's tradeskills that a play sends the client (0x856,
//// `tradeskill_book.login_list`). Expected values come from these places.
//// - `opcode.0x856`, handler `0x1405e4cd0`: the message holds the whole list, so the client drops
////   what it held. Each profession record becomes an entry with the record's id, experience and
////   active word `& 1`, and the entry's tier is the number of leading TradeskillTier rows of the
////   tradeskill whose requiredXp is at most the experience (record
////   `0x1405e4cd0.tradeskill_tier`); the tier getter `0x14049f0f0` reads 0 for an entry whose
////   active word is 0.
//// - Record `0x1405e4cd0.auto_learn` (listing `0x1405e4f95` to `0x1405e4ffe`, graded sure): for each
////   record the client walks every TradeskillSchematic2 row of the record's tradeskill, ignoring
////   the active word, and adds each row with flags bit 0 and a tier at most the measured tier to
////   the learned list, with no test for a duplicate; then it appends every id the message lists,
////   skipping an id with no row, with no test either. A listed id the client already added
////   doubles, so the list names only the others. The table's flags column is at offset 32
////   (`TradeskillSchematic2.flags.0.counts`).
//// - The committed rows (`table_rows -- TradeskillSchematic2` and `-- TradeskillTier`):
////   TradeskillSchematic2 270 is tradeskill 16 tier 1 flags 9 (bit 0 and bit 3); 2955 is tradeskill
////   16 tier 1 flags 0; 277 is tradeskill 16 tier 2 flags 0; 2966 is tradeskill 16 tier 2 flags 1;
////   374 is tradeskill 17 tier 1 flags 1. These five rows were picked because no item they name
////   has an item source, so the fixture holds no ItemDisplay row for them. TradeskillTier rows hold
////   requiredXp 0, 450, 2160, 10800, 57600 and 109134 for tradeskill 16, 0 and 270 for the first
////   two tiers of tradeskill 1, 0, 270 and 1710 for tradeskill 12, 0, 1200 and 4500 for 13, 0, 25,
////   150, 640 and 2560 (twice) for 17, 0 at tier 1 and 2560 at tier 7 for 19, and 0 alone for 22;
////   none for 99.
//// - Marked guess: a book with no entry and no learned recipe sends no 0x856 (the client's list
////   is empty by default, and no retail capture or recording shows the message).
//// - The bit array of the list is sent with one zero word for every 32 listed ids, since the
////   client reads the word of each listed id's index with no bound (open question CB2); the
////   discovered list holds the listed hidden variants (`discovery_test`), of which these rows
////   list none, and the relearn time is 0.

import character/world_entry_support as support
import genesis_prime/character/character
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/profession_entry.{
  type ProfessionEntry, ProfessionEntry,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldTradeskill}
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import support/character_tables
import support/fixture_tables
import support/recipe_rows_support.{Recipe}
import support/tradeskill_learn_support as learning
import tools/owned_test

const message_0x856 = 0x0856

/// A profession record the server writes: the three words it knows and 0 in every open word.
fn record(
  id id: Int,
  experience experience: Int,
  active active: Int,
) -> ProfessionEntry {
  ProfessionEntry(
    tradeskill_id: id,
    experience:,
    active:,
    property_proficiency_mask: 0,
    talent_points: 0,
    talent_bonus_ids: <<0:size(320)>>,
  )
}

/// The frames of a play of a level 3 Medic whom the store holds these tradeskills and recipes
/// for, and the character the play builds, on these tables.
fn play_on(
  tables tables: table_store.Tables,
  book book: List(HeldTradeskill),
  recipes recipes: List(Int),
) -> #(List(Frame), character.State) {
  let #(effects, character) =
    support.entry_with_tradeskills(
      tables:,
      character: support.character(class: 4, faction: 166, level: 3),
      tradeskills: book,
      schematics: recipes,
    )
  #(support.frames_of(effects:), character)
}

/// The same on the committed rows, with the character's book.
fn play(
  book book: List(HeldTradeskill),
  recipes recipes: List(Int),
) -> #(List(Frame), List(HeldTradeskill)) {
  let #(frames, character) =
    play_on(tables: character_tables.shared(), book:, recipes:)
  #(frames, character.tradeskills)
}

pub fn the_professions_list_is_one_frame_between_the_login_lists_and_the_quest_log_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = [learning.held_active(1, 300), learning.held_inactive(12, 700)]
  let #(frames, _) = play(book:, recipes: [])
  assert list.length(support.professions_lists(frames:)) == 1
    as "a book of two entries sends one 0x856"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.drop_while(ids, fn(id) { id != 0x03A6 }) |> list.take(4)
    == [0x03A6, 0x0507, message_0x856, 0x035F]
    as "the list follows the login lists (0x3BE, 0x3A6, 0x507) and precedes the quest log 0x35F"
  let #(frames, _) = play(book: [], recipes: [])
  assert support.professions_lists(frames:) == []
    as "a character with no entry and no recipe is sent no 0x856 (a marked guess)"
}

/// The tier the client holds for a record it read from 0x856. The client fills a tier map of the
/// record's tradeskill by the rows' tier column (a tier from 1 to 10 takes its row's requiredXp,
/// `0x1405bcf90`), so a tier no row names holds 0; its tier is the number of leading tiers, up to
/// the highest named, whose requiredXp is at most the experience (`0x1405e4cd0`), read as 0 when the
/// record's active word has bit 0 clear (`0x14049f0f0`).
fn client_tier(
  record record: ProfessionEntry,
  tables tables: table_store.Tables,
) -> Int {
  case int.bitwise_and(record.active, 1) {
    0 -> 0
    _ -> {
      let rows =
        tradeskill_tier.all(tables)
        |> list.filter(fn(row) {
          row.trade_skill_id == record.tradeskill_id
          && row.tier >= 1
          && row.tier <= 10
        })
      let required_xp =
        list.fold(rows, dict.new(), fn(map, row) {
          dict.insert(map, row.tier, row.required_xp)
        })
      let highest =
        list.fold(rows, 0, fn(highest, row) { int.max(highest, row.tier) })
      int.range(from: highest, to: 0, with: [], run: list.prepend)
      |> list.take_while(fn(tier) {
        dict.get(required_xp, tier) |> result.unwrap(0) <= record.experience
      })
      |> list.length
    }
  }
}

pub fn a_relog_measures_the_same_tier_in_the_client_and_the_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // Each entry with the tier the table gives it by hand: tradeskill 1 at 0 experience has tier
  // 1; 12 at 270 has tier 2; 13 is inactive, so 0 whatever its experience (4500 would be
  // tier 3); 17 at 639 is one short of its fourth row (640), so tier 3; 22 has one row, so 1
  // at any experience; 99 has no row, so 0.
  let rows = [
    #(learning.held_active(1, 0), 1),
    #(learning.held_active(12, 270), 2),
    #(learning.held_inactive(13, 4500), 0),
    #(learning.held_active(17, 639), 3),
    #(learning.held_active(22, 4_294_967_295), 1),
    #(learning.held_active(99, 7), 0),
  ]
  let book = list.map(rows, fn(row) { row.0 })
  let #(frames, held) = play(book:, recipes: [])
  assert held == book as "the character holds the book the store gave"
  let assert [listing] = support.professions_lists(frames:)
    as "the play sends one 0x856"
  let server = tradeskill_book.tiers(book: held, tables:)
  assert list.length(listing.professions) == list.length(rows)
  list.each(list.zip(listing.professions, rows), fn(pair) {
    let #(sent, #(entry, by_hand)) = pair
    let name = int.to_string(entry.tradeskill_id)
    assert sent.tradeskill_id == entry.tradeskill_id
    assert client_tier(record: sent, tables:) == by_hand
      as {
        "the client reads tier "
        <> int.to_string(by_hand)
        <> " for tradeskill "
        <> name
      }
    assert dict.get(server, entry.tradeskill_id) |> result.unwrap(0) == by_hand
      as {
        "the server's quest check reads tier "
        <> int.to_string(by_hand)
        <> " for tradeskill "
        <> name
      }
  })
  // Tradeskill 19 (Fishing) has rows for tier 1 (requiredXp 0) and tier 7 (2560) only, and the
  // client's tier map holds 0 for tiers 2 to 6: at 0 experience it reads 6, at 2560 it reads 7.
  // The server counts the leading rows instead (a stated gap of `tradeskill_book.gaps`), so only
  // the client's reading is asserted.
  list.each([#(0, 6), #(2560, 7)], fn(pair) {
    let #(experience, by_hand) = pair
    assert client_tier(record: record(19, experience, 1), tables:) == by_hand
      as {
        "the client reads tier "
        <> int.to_string(by_hand)
        <> " for tradeskill 19 at "
        <> int.to_string(experience)
        <> " experience"
      }
  })
}

type Row {
  Row(
    book: List(HeldTradeskill),
    learned: List(Int),
    listed: List(Int),
    why: String,
  )
}

/// The ids of the 31 rows the 33-recipe case adds, which no row of the client's table holds.
fn added_ids() -> List(Int) {
  int.range(from: 900_031, to: 900_000, with: [], run: list.prepend)
}

/// The rows with 31 more TradeskillSchematic2 rows, each a copy of 2955 (tradeskill 16, tier 1,
/// flags 0) under a new id: the rule reads only the tradeskill, the tier and the flags.
fn rows_with_thirty_one_more() -> fixture_tables.Rows {
  list.fold(added_ids(), fixture_tables.rows(), fn(rows, id) {
    let assert Ok(rows) =
      fixture_tables.add(
        rows:,
        table: "TradeskillSchematic2",
        copy_of: 2955,
        id:,
        with: [],
      )
      as "the fixture holds row 2955 and no row of the added ids"
    rows
  })
}

/// One listing the rule makes for the row's book and learned recipes, against what the row
/// says it names.
fn assert_listed(row row: Row, tables tables: table_store.Tables) -> Nil {
  let frames =
    tradeskill_book.login_list(
      book: row.book,
      learned: set.from_list(row.learned),
      tables:,
      places: discovery.Places(character_id: 1, stored: dict.new()),
      talents: tradeskill_book.Talents(dict.new(), dict.new()),
    )
  assert list.length(frames) == 1 as { row.why <> ": one frame" }
  let assert [listing] = support.professions_lists(frames:)
  assert listing.learned_schematic2_ids == row.listed as row.why
  assert listing.professions
    == list.map(row.book, fn(entry) {
      record(entry.tradeskill_id, entry.experience, case entry.active {
        True -> 1
        False -> 0
      })
    })
    as { row.why <> ": the records are the book's entries" }
  assert listing.flag_words
    == list.repeat(0, { list.length(row.listed) + 31 } / 32)
    as { row.why <> ": one zero flag word for every 32 listed ids" }
  assert listing.discovered == [] as { row.why <> ": no discovered entry" }
  assert listing.relearn_seconds == 0 as { row.why <> ": no cooldown" }
}

pub fn the_login_list_names_only_the_learned_recipes_whose_flags_bit_0_is_clear_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each([270, 2955, 277, 2966, 374], fn(id) {
    fixture_tables.root(table: "TradeskillSchematic2", id:)
  })
  list.each(
    [
      Row(
        book: [learning.held_active(16, 0)],
        learned: [2955, 270, 277],
        listed: [277, 2955],
        why: "270 has flags 9 (bit 0 set) and tier 1, at most the measured tier 1: the client adds it, so it is left out; the two with flags 0 are listed, lowest id first, whatever their tier",
      ),
      Row(
        book: [learning.held_active(16, 0)],
        learned: [2966],
        listed: [2966],
        why: "2966 has flags 1 but tier 2, above the measured tier 1: the client does not add it, so it is listed",
      ),
      Row(
        book: [learning.held_active(16, 450)],
        learned: [2966, 277],
        listed: [277],
        why: "at 450 experience the measured tier is 2: 2966 is added by the client and left out, 277 has flags 0",
      ),
      Row(
        book: [learning.held_inactive(16, 0)],
        learned: [270, 2955],
        listed: [2955],
        why: "an inactive entry is walked the same way: the client ignores the active word",
      ),
      Row(
        book: [learning.held_active(16, 0)],
        learned: [],
        listed: [],
        why: "a character with no learned recipes sends a zero count",
      ),
      Row(
        book: [learning.held_active(16, 0)],
        learned: [374],
        listed: [374],
        why: "374 has flags 1 but its tradeskill 17 has no entry in the book: the client walks only the tradeskills of the records, so it is listed",
      ),
      Row(
        book: [learning.held_active(16, 0)],
        learned: [2955, 99_999_999],
        listed: [2955],
        why: "an id with no TradeskillSchematic2 row is skipped by the client, so it is not sent",
      ),
      Row(
        book: [learning.held_active(1, 300), learning.held_inactive(12, 700)],
        learned: [],
        listed: [],
        why: "the records are the book's entries in its order, with the experience as stored and the active word 1 and 0",
      ),
      Row(
        book: [],
        learned: [2955],
        listed: [2955],
        why: "a recipe with no entry is still listed: the client makes an entry for a listed id",
      ),
    ],
    assert_listed(_, tables:),
  )
  // 33 listed ids need two flag words: the two real rows with flags 0, and 31 copies of 2955.
  let thirty_three = list.append([2955, 277], added_ids())
  fixture_tables.on_rows(
    rows: rows_with_thirty_one_more(),
    reaching: [],
    body: fn(tables) {
      assert_listed(
        row: Row(
          book: [learning.held_active(16, 4_294_967_295)],
          learned: thirty_three,
          listed: list.sort(thirty_three, int.compare),
          why: "33 recipes with flags 0 are all listed, lowest id first, and need two flag words",
        ),
        tables:,
      )
    },
  )
}

pub fn a_character_entering_at_tier_3_holds_its_auto_recipes_and_learning_one_is_already_known_test() -> Nil {
  use <- owned_test.run(60_000)
  // Tradeskill 16 at 2160 experience is tier 3. The committed rows give it 270 (tier 1) and 2966
  // (tier 2) with flags bit 0; the two rows added are tier 3 and tier 4 with flags 1.
  use tables, added <- recipe_rows_support.with_recipes(
    recipes: [
      Recipe(tradeskill: 16, tier: 3, flags: 1),
      Recipe(tradeskill: 16, tier: 4, flags: 1),
    ],
    changes: [],
  )
  let assert [tier_3, tier_4] = added
  let #(frames, character) =
    play_on(tables:, book: [learning.held_active(16, 2160)], recipes: [])
  assert set.to_list(character.schematics) |> list.sort(int.compare)
    == list.sort([270, 2966, tier_3], int.compare)
    as "the set holds the recipes of tiers 1 to 3 with flags bit 0 and not the tier 4 one"
  assert !set.contains(character.schematics, tier_4)
    as "a recipe above the measured tier is not held"
  let assert [listing] = support.professions_lists(frames:)
    as "the play sends one 0x856"
  assert listing.learned_schematic2_ids == []
    as "the login list names none of them: the client adds them itself"
  assert schematic_book.learn(
      known: character.schematics,
      tables:,
      schematic: tier_3,
      places: discovery.Places(character_id: 1, stored: dict.new()),
    )
    == schematic_book.AlreadyKnown
    as "learning one of them is told nothing and saved nowhere: the set holds it"
}

pub fn a_stored_recipe_row_of_an_auto_recipe_is_not_told_twice_and_not_saved_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // Tradeskill 16 at 2160 experience is tier 3. Row 270 (tier 1, flags 9) is one the client learns
  // itself; 2955 (flags 0) is not; the row added is tier 3 with flags 1. A character stored with
  // 270 and 2955 is from before the set held the auto recipes.
  use tables, added <- recipe_rows_support.with_recipes(
    recipes: [Recipe(tradeskill: 16, tier: 3, flags: 1)],
    changes: [],
  )
  let assert [tier_3] = added
  let #(frames, character) =
    play_on(tables:, book: [learning.held_active(16, 2160)], recipes: [
      270,
      2955,
    ])
  assert set.to_list(character.schematics) |> list.sort(int.compare)
    == list.sort([270, 2955, 2966, tier_3], int.compare)
    as "the set holds the stored auto recipe once, the stored manual one and the unstored auto ones"
  let assert [listing] = support.professions_lists(frames:)
    as "the play sends one 0x856"
  assert listing.learned_schematic2_ids == [2955]
    as "the login list names the stored recipe the client does not learn itself and not the others"
  assert schematic_book.learn(
      known: character.schematics,
      tables:,
      schematic: 270,
      places: discovery.Places(character_id: 1, stored: dict.new()),
    )
    == schematic_book.AlreadyKnown
    as "a learn of the stored auto recipe asks the store for nothing"
}
