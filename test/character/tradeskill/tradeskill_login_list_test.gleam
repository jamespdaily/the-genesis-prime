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
////   TradeskillSchematic2 5599 is tradeskill 1 tier 1 flags 1; 5605 and 5606 are tradeskill 1
////   tier 1 flags 0; 5617 is tradeskill 1 tier 2 flags 1; 5623 is tradeskill 1 tier 2 flags 0;
////   5707 is tradeskill 12 tier 1 flags 1. TradeskillTier rows hold requiredXp 0 and 270 for the
////   first two tiers of tradeskill 1, 0, 270 and 1710 for tradeskill 12, 0, 1200 and 4500 for 13,
////   0, 25, 150, 640 and 2560 (twice) for 17, and 0 alone for 22; none for 99.
//// - Marked guess: a book with no entry and no learned recipe sends no 0x856 (the client's list
////   is empty by default, and no retail capture or recording shows the message).
//// - The bit array of the list is sent with one zero word for every 32 listed ids, since the
////   client reads the word of each listed id's index with no bound (open question CB2); the
////   discovered list is sent empty and the relearn time 0.

import character/world_entry_support as support
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/profession_entry.{
  type ProfessionEntry, ProfessionEntry,
}
import genesis_prime/data/message/professions_list.{type ProfessionsList}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldTradeskill, HeldTradeskill}
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import support/character_tables
import support/fixture_tables
import tools/owned_test

const message_0x856 = 0x0856

fn on(id: Int, experience: Int) -> HeldTradeskill {
  HeldTradeskill(tradeskill_id: id, experience:, active: True)
}

fn off(id: Int, experience: Int) -> HeldTradeskill {
  HeldTradeskill(tradeskill_id: id, experience:, active: False)
}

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
    field_4: 0,
    field_5: 0,
    field_6: <<0:size(320)>>,
  )
}

/// The 0x856 lists among the frames, read by the codec.
fn lists_in(frames frames: List(Frame)) -> List(ProfessionsList) {
  list.filter(frames, fn(frame) { frame.message_id == message_0x856 })
  |> list.map(fn(frame) {
    let assert Ok(listing) = professions_list.decode(frame.body)
      as "a 0x856 the server writes is a body the codec reads"
    listing
  })
}

/// The frames of a play of a level 3 Medic whom the store holds these tradeskills and recipes
/// for, and the character the play builds.
fn play(
  book book: List(HeldTradeskill),
  recipes recipes: List(Int),
) -> #(List(Frame), List(HeldTradeskill)) {
  let #(effects, character) =
    support.entry_with_tradeskills(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      tradeskills: book,
      schematics: recipes,
    )
  #(support.frames_of(effects:), character.tradeskills)
}

pub fn the_professions_list_holds_each_stored_entry_in_the_books_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = [on(1, 300), off(12, 700)]
  let #(frames, _) = play(book:, recipes: [])
  let assert [listing] = lists_in(frames:)
    as "a book of two entries sends one 0x856"
  assert listing.professions == [record(1, 300, 1), record(12, 700, 0)]
    as "both entries, in the book's order, with the experience as stored and the active word 1 and 0"
  assert listing.learned_schematic2_ids == []
    as "no recipe is learned, so none is listed"
  assert listing.discovered == [] as "the discovered list is sent empty"
  assert listing.flag_words == [] as "no listed id needs a flag word"
  assert listing.relearn_seconds == 0
    as "the cooldown word is 0, which clears the timer"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.drop_while(ids, fn(id) { id != 0x03A6 }) |> list.take(3)
    == [0x03A6, message_0x856, 0x035F]
    as "the list follows the login lists (0x3BE, 0x3A6) and precedes the quest log 0x35F"
  let #(frames, _) = play(book: [], recipes: [])
  assert lists_in(frames:) == []
    as "a character with no entry and no recipe is sent no 0x856 (a marked guess)"
  let #(frames, _) = play(book: [], recipes: [5605])
  let assert [listing] = lists_in(frames:)
    as "a recipe with no entry is still listed: the client makes an entry for a listed id"
  assert listing.professions == []
  assert listing.learned_schematic2_ids == [5605]
}

/// The tier the client holds for a record it read from 0x856: the number of leading
/// TradeskillTier rows of the record's tradeskill whose requiredXp is at most its experience
/// (`0x1405e4cd0`), read as 0 when the record's active word has bit 0 clear (`0x14049f0f0`).
fn client_tier(
  record record: ProfessionEntry,
  tables tables: table_store.Tables,
) -> Int {
  case int.bitwise_and(record.active, 1) {
    0 -> 0
    _ ->
      tradeskill_tier.all(tables)
      |> list.filter(fn(row) { row.trade_skill_id == record.tradeskill_id })
      |> list.take_while(fn(row) { row.required_xp <= record.experience })
      |> list.length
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
    #(on(1, 0), 1),
    #(on(12, 270), 2),
    #(off(13, 4500), 0),
    #(on(17, 639), 3),
    #(on(22, 4_294_967_295), 1),
    #(on(99, 7), 0),
  ]
  let book = list.map(rows, fn(row) { row.0 })
  let #(frames, held) = play(book:, recipes: [])
  assert held == book as "the character holds the book the store gave"
  let assert [listing] = lists_in(frames:) as "the play sends one 0x856"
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
}

type Row {
  Row(
    book: List(HeldTradeskill),
    learned: List(Int),
    listed: List(Int),
    why: String,
  )
}

/// The ids of the 30 rows the 33-recipe case adds, which no row of the client's table holds.
fn added_ids() -> List(Int) {
  int.range(from: 900_030, to: 900_000, with: [], run: list.prepend)
}

/// The rows with 30 more TradeskillSchematic2 rows, each a copy of 5605 (tradeskill 1, tier 1,
/// flags 0) under a new id: the rule reads only the tradeskill, the tier and the flags.
fn rows_with_thirty_more() -> fixture_tables.Rows {
  list.fold(added_ids(), fixture_tables.rows(), fn(rows, id) {
    let assert Ok(rows) =
      fixture_tables.add(
        rows:,
        table: "TradeskillSchematic2",
        copy_of: 5605,
        id:,
        with: [],
      )
      as "the fixture holds row 5605 and no row of the added ids"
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
    )
  assert list.length(frames) == 1 as { row.why <> ": one frame" }
  let assert [listing] = lists_in(frames:)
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
  list.each([5599, 5605, 5606, 5617, 5623, 5707], fn(id) {
    fixture_tables.root(table: "TradeskillSchematic2", id:)
  })
  list.each(
    [
      Row(
        book: [on(1, 0)],
        learned: [5606, 5599, 5605],
        listed: [5605, 5606],
        why: "5599 has flags 1 and tier 1, at most the measured tier 1: the client adds it, so it is left out; the two with flags 0 are listed, lowest id first",
      ),
      Row(
        book: [on(1, 0)],
        learned: [5617],
        listed: [5617],
        why: "5617 has flags 1 but tier 2, above the measured tier 1: the client does not add it, so it is listed",
      ),
      Row(
        book: [on(1, 270)],
        learned: [5617, 5623],
        listed: [5623],
        why: "at 270 experience the measured tier is 2: 5617 is added by the client and left out, 5623 has flags 0",
      ),
      Row(
        book: [off(1, 0)],
        learned: [5599, 5605],
        listed: [5605],
        why: "an inactive entry is walked the same way: the client ignores the active word",
      ),
      Row(
        book: [on(1, 0)],
        learned: [],
        listed: [],
        why: "a character with no learned recipes sends a zero count",
      ),
      Row(
        book: [on(1, 0)],
        learned: [5707],
        listed: [5707],
        why: "5707 has flags 1 but its tradeskill 12 has no entry in the book: the client walks only the tradeskills of the records, so it is listed",
      ),
      Row(
        book: [on(1, 0)],
        learned: [5605, 99_999_999],
        listed: [5605],
        why: "an id with no TradeskillSchematic2 row is skipped by the client, so it is not sent",
      ),
    ],
    assert_listed(_, tables:),
  )
  // 33 listed ids need two flag words: the three real rows with flags 0, and 30 copies of 5605.
  let thirty_three = list.append([5605, 5606, 5623], added_ids())
  fixture_tables.on_rows(
    rows: rows_with_thirty_more(),
    reaching: [],
    body: fn(tables) {
      assert_listed(
        row: Row(
          book: [on(1, 4_294_967_295)],
          learned: thirty_three,
          listed: list.sort(thirty_three, int.compare),
          why: "33 recipes with flags 0 are all listed, lowest id first, and need two flag words",
        ),
        tables:,
      )
    },
  )
}
