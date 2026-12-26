//// The drop records through the content load and the coverage measure's loot row, on
//// databases of the test's own. Expected values come from these places.
//// - CLAUDE.md: game tables load once at start into named records, and a missing row fails
////   the load; the start stops with each refused row's table, id and rule.
//// - Creature2 28739 (Supplier Ingavak) and Item2 12078 and 14838 are rows of the committed
////   fixture; Creature2 200001 is none.
//// - The measure's population is the creatures with a spawn of unit type 0 or 13
////   (`creature_unit_type`) whose Creature2 row has a Creature2Difficulty id from 1 to 6
////   (the solo ranks Fodder to Prime, the rows of `Creature2Difficulty`). Creature2 10125,
////   11705, 16645, 13802 and 12737 have difficulty 1 in the fixture, so 12737 and 13800 are
////   edited to difficulty 6 (a Turret row) and 13823 to difficulty 7 (a Group Fodder row).
//// - A list item of the client's "Quest Item" family (Item2Family 24) that a type 4
////   objective names is gated: a drop gives it only to a player who needs it. Item2 16136 is
////   named by objective 10224; 4861 (a quest start item) and 18062 (named by no row) are of the
////   family and named by no type 4 objective, so they drop for any player; 14838 and 12078 are
////   of other families. The row counts each class's distinct items and the lists that hold one.
//// - A list's item that is deprecated (`item_property.is_deprecated`) is left out of the load: 12078
////   and 29213 are of the committed fixture; 7343, 27601, 27602 and 27663 are of the client's real
////   tables (the play report of 2026-12-09: the Warped Iron Breastplate is 7343). A list left
////   with none is no list and is counted, which the refusal "the list has no row" (a list with
////   no item row at all) is not.
//// - A drop never gives an item that starts a quest of the other faction
////   (`quest_start_item`; the client's `CanAcceptQuest` 0x140552550, faction check 0x1405529c0:
////   Quest2 `questPlayerFactionEnum` 0 for Exiles only, 1 for Dominion only, 2 for both). The
////   fixture's rows: Item2 6954, 5607 and 13042 start quests of enum 0; 6359 and 6643 of enum 1;
////   4861 of enum 2. The quests of 13042 (level above 1, a repeat period and a prerequisiteId)
////   and 6643 (an exclusion) also need the player's state, which the drop does not judge; the
////   quests of the other four need none.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/gap
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/shared/creature/creature_drop.{Drop, DropList}
import genesis_prime/shared/item/item_property
import gleam/list
import gleam/string
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/retail_drops_support as support
import support/whole_data
import tools/coverage/loot
import tools/owned_test
import unitest

/// Removes the Coldburrow Xenobreeder's spawn and its drop list, which the migrations seed, so a
/// count over the lists a test plants is the test's own.
fn without_the_xenobreeder(database database: String) -> Nil {
  content_support.change(
    database:,
    sql: "delete from creature_drop where list_id = "
      <> content_support.list_of(creature: 36_884)
      <> ";
delete from creature_drop_list where creature_id = 36884;
delete from spawn where creature_id = 36884;",
  )
}

pub fn the_server_starts_with_the_drop_records_loaded_and_the_coverage_counts_them_test() -> Nil {
  use <- owned_test.run(60_000)
  // rows in a planted database appear in the term for the creature
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (28739, 20, 'u', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops) values ("
      <> content_support.list_of(creature: 28_739)
      <> ", 20, 'server_choice', 14838, 3), ("
      <> content_support.list_of(creature: 28_739)
      <> ", 20, 'server_choice', 20791, 5);",
  )
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a database with a good list loads"
  assert creature_drop.get(
      lists: content_creature_drop.lists(key:),
      creature_id: 28_739,
    )
    == Ok(DropList(
      creature_id: 28_739,
      observed_kills: 20,
      drops: [Drop(14_838, 3), Drop(20_791, 5)],
      total_weight: 8,
      rank_guess: False,
    ))
    as "the creature's term holds its list in item order with the sum of its weights"
  // a retail-record list marked as a rank guess is read back marked
  let guessed = database_support.new_database(on: database_support.shared())
  content_support.change(
    database: guessed,
    sql: "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 1, 0, 0);
insert into creature_drop_list (creature_id, kills, page_url, captured, source, import_id, rank_guess) values (28739, 20, 'u', '20170902095552', 'retail_record', 1, true);
insert into creature_drop (list_id, kills, source, item2_id, drops) values ("
      <> content_support.list_of(creature: 28_739)
      <> ", 20, 'retail_record', 14838, 5);",
  )
  let #(guess_loaded, guess_key) = content_support.load(database: guessed)
  assert guess_loaded == Ok(Nil) as "a database with a guessed list loads"
  let assert Ok(guess_list) =
    creature_drop.get(
      lists: content_creature_drop.lists(key: guess_key),
      creature_id: 28_739,
    )
  assert guess_list.rank_guess
    as "the load reads the list's marker back as a rank guess"
  // a bad row stops the start with its sentence
  let bad = database_support.new_database(on: database_support.shared())
  content_support.change(
    database: bad,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (200001, 20, 'u', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops) values ("
      <> content_support.list_of(creature: 200_001)
      <> ", 20, 'server_choice', 12078, 5);",
  )
  let #(refused, _key) = content_support.load(database: bad)
  let assert Error(content.Refused(refusals:)) = refused
    as "a list of a creature the client lacks stops the start"
  assert refusals
    == [
      Refusal(
        table: "creature_drop_list",
        row: RowId(2),
        rule: "Creature2 200001 has no row in the client's table",
      ),
    ]
    as "the refusal names the table, the list (id 2: the migrated Xenobreeder's list took id 1) and the rule"
  // the coverage row
  let measured = database_support.new_database(on: database_support.shared())
  support.plant_spawns(database: measured, spawns: [
    #(10_125, 0, 100),
    #(11_705, 0, 100),
    #(12_737, 13, 100),
    #(13_800, 13, 100),
    #(13_802, 5, 100),
    #(13_823, 0, 100),
    #(16_645, 0, 100),
  ])
  // the rows the migrations seeded are not part of the case
  content_support.change(
    database: measured,
    sql: "delete from spawn where creature_id in (73465, 17153)",
  )
  without_the_xenobreeder(database: measured)
  content_support.change(
    database: measured,
    sql: "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 0, 0, 0);
insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (10125, 10, 'u', '20170902095552', 'server_choice'), (12737, 10, 'u', '20170902095552', 'server_choice'), (28739, 10, 'u', '20170902095552', 'server_choice');
insert into creature_drop_list (creature_id, kills, page_url, captured, source, import_id, retired_by_import) values (16645, 10, 'u', '20170902095552', 'retail_record', 1, 1);
insert into creature_drop_list (creature_id, kills, page_url, captured, source, import_id) values (13823, 10, 'u', '20170902095552', 'retail_record', 1);
update creature_drop_list set source = 'retail_record', import_id = 1, rank_guess = true where creature_id = 12737;",
  )
  let row =
    fixture_tables.changes(
      edits: [
        #("Creature2", 12_737, [#("creature2DifficultyId", Integer(6))]),
        #("Creature2", 13_800, [#("creature2DifficultyId", Integer(6))]),
        #("Creature2", 13_823, [#("creature2DifficultyId", Integer(7))]),
      ],
      body: fn(tables) {
        loot.row(db: content_support.connect(database: measured), tables:)
      },
    )
  let assert Ok(text) = row as "the row is measured"
  assert string.contains(
    text,
    "Loot: 2 of 5 fighting creatures have a drop list, 3 have none",
  )
    as "included: a type 0 spawn of difficulty 1 and a Turret of difficulty 6, with and without a list, and a retired list counts as without; excluded: a type 5 spawn only, difficulty 7, and a list of a creature with no spawn"
  assert string.contains(text, "Drop lists: agree 1, rank guess 1")
    as "the row counts the guessed list apart from the agreeing one, over the same solo ranks as the Loot line (a group-rank creature with a list is in neither count); the retired list counts as neither"
  list.each(
    [
      "cash",
      "items per kill",
      "stack counts",
      "creatures with no list",
      "quest items",
      "groups and tagging",
      "loot rolls",
      "the holder's drops",
      "kinds 6 to 9",
      "join",
    ],
    fn(gap) {
      assert string.contains(text, gap) as { "the row states the gap: " <> gap }
    },
  )
  assert !string.contains(text, "10125") && !string.contains(text, "11705")
    as "the row names no creature's reason"
}

pub fn the_quest_items_on_the_lists_are_counted_by_class_test() -> Nil {
  use <- owned_test.run(60_000)
  let measured = database_support.new_database(on: database_support.shared())
  without_the_xenobreeder(database: measured)
  // Three lists: 28739 holds a vendor item, a gated quest item (16136) and a start item
  // (4861); 10125 holds the gated item again and an item no row names (18062); 11705 holds
  // vendor items only. 12737's list is retired by its import and counts nowhere.
  content_support.change(
    database: measured,
    sql: "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 0, 0, 0);
insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (28739, 10, 'u', '20170902095552', 'server_choice'), (10125, 10, 'u', '20170902095552', 'server_choice'), (11705, 10, 'u', '20170902095552', 'server_choice');
insert into creature_drop_list (creature_id, kills, page_url, captured, source, import_id, retired_by_import) values (12737, 10, 'u', '20170902095552', 'retail_record', 1, 1);
insert into creature_drop (list_id, kills, source, item2_id, drops)
select list.id, 10, item.source, item.item2_id, item.drops
from creature_drop_list as list
join (values
  (28739, 'server_choice', 14838, 3), (28739, 'server_choice', 16136, 2), (28739, 'server_choice', 4861, 1),
  (10125, 'server_choice', 16136, 2), (10125, 'server_choice', 18062, 1),
  (11705, 'server_choice', 14838, 3), (11705, 'server_choice', 12078, 1),
  (12737, 'retail_record', 4861, 1), (12737, 'retail_record', 16136, 1)
) as item (creature_id, source, item2_id, drops) on item.creature_id = list.creature_id;",
  )
  let assert Ok(text) =
    loot.row(
      db: content_support.connect(database: measured),
      tables: fixture_tables.shared(),
    )
    as "the row is measured"
  assert string.contains(
    text,
    "Quest items on drop lists: gated items 1 (on 2 lists), ungated items 2 (on 2 lists)",
  )
    as "16136 is on two lists, and 4861 and 18062 are one list each: a retired list counts nowhere, and a vendor item counts in neither class"
  // A database with no list with a quest item counts none.
  let none = plain_row()
  assert string.contains(
    none,
    "Quest items on drop lists: gated items 0 (on 0 lists), ungated items 0 (on 0 lists)",
  )
    as "no quest item on any list is counted as none"
}

pub fn the_gap_line_says_what_is_true_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let entry = quest_item_gap()
  assert entry.area == "Loot drops"
  // What is still missing, each named: a start or gate item and an item with no client tie roll
  // for any player (Jim's decision of 2026-12-03), and a quest item's stack is not capped at
  // the shortage.
  list.each(
    ["start", "gate", "no client tie", "any player", "loot_stack_count"],
    fn(words) {
      assert string.contains(entry.missing, words)
        as { "the gap line names: " <> words }
    },
  )
  assert !string.contains(entry.missing, "are not part of a list")
    as "the old line said a quest item is not part of a list, which a drop list can hold"
}

pub fn the_coverage_measure_lists_the_loot_gaps_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let missing = list.map(creature_drop.gaps(), fn(entry) { entry.missing })
  let about = fn(words) {
    list.filter(missing, fn(text) { string.contains(text, words) })
  }
  // Each gap the two steps leave is listed once, in the area of the loot drops.
  list.each(
    [
      "cash",
      "boss drops",
      "stack counts",
      "creatures with no list",
      "quest items",
      "groups and tagging",
      "loot rolls",
      "the holder's drops",
      "join",
    ],
    fn(gap) {
      assert list.length(about(gap)) == 1
        as { "the measure lists the gap once: " <> gap }
    },
  )
  assert list.all(creature_drop.gaps(), fn(entry) { entry.area == "Loot drops" })
  // Items per kill and the stack count are the server's choice, in the two game numbers.
  let assert [per_kill] = about("items per kill")
  assert string.contains(per_kill, "loot_items_per_kill")
    as "items per kill are named as the game number the server chose"
  let assert [stacks] = about("stack counts")
  assert string.contains(stacks, "loot_stack_count")
    as "stack counts are named as the game number the server chose"
  // A kill puts a drop in the killer's holder and sends it; the take and the vacuum move it to
  // the bags, so the holder's line states what the holder still lacks, and a drop that meets a
  // full bag stays in the holder.
  let assert [window] = about("the holder's drops")
  assert string.contains(window, "holder")
    && string.contains(window, "logout, a map change or a camp")
    && string.contains(window, "as long as its corpse")
    && string.contains(window, "roll time")
    && string.contains(window, "master list")
    as "the window line says what the holder does and what is missing: the loss at leaving, the corpse's lifetime guess, the roll time and the master list"
  // The pickup unit carries the creature and display the client's chooser gives the item; the
  // factions, the outfit and the unit for cash stay missing.
  assert string.contains(window, "the creature and display the client chooses")
    && string.contains(window, "factions")
    && string.contains(window, "first entry by id")
    as "the window line says the pickup unit's creature and display are the chooser's, the first entry by id of a group with several being a guess, and the factions and outfit open"
  assert !string.contains(
    window,
    "which Creature2 id the pickup unit should carry is open",
  )
    as "the creature id of the pickup unit is no longer open"
  let assert [cash] = about("cash")
  assert string.contains(cash, "pickup unit for cash")
    as "the cash line says the cash chooser is built but no drop sends a pickup unit for cash"
  let assert [kinds] = about("kinds 6 to 9")
  assert string.contains(kinds, "virtual item")
    && string.contains(kinds, "currency")
    as "the line for the other loot kinds names them"
  assert !string.contains(window, "straight into the bags")
    as "a kill no longer puts the drop into the bags"
  let assert [full] = about("full bag")
  assert string.contains(full, "stays in the holder")
    as "a drop that meets a full bag stays in the holder"
  assert !string.contains(full, "lost") as "a full bag no longer loses the drop"
}

pub fn the_cash_take_gap_says_it_runs_only_on_an_edited_drop_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  // `loot_holder.hold` makes every drop an item, so no kill gives the cash the take and the
  // vacuum are written for.
  let assert [cash] = gap_lines_about("cash") as "one gap line is about cash"
  list.each(["take", "vacuum", "no producer", "edited"], fn(words) {
    assert string.contains(cash, words) as { "the cash line names: " <> words }
  })
}

pub fn the_owed_take_gap_says_a_take_is_not_judged_again_when_it_starts_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  // `loot_take_asked` judges a take's death and range when it arrives; `loot_take_started`
  // only finds the drop, so a take owed behind another meets no second judgement.
  let assert [owed] = gap_lines_about("owed take")
    as "one gap line is about the owed take"
  list.each(
    ["on arrival", "not judged again when it starts", "death", "move"],
    fn(words) {
      assert string.contains(owed, words)
        as { "the owed take line names: " <> words }
    },
  )
}

pub fn the_pickup_look_gap_names_the_item2_rows_the_client_leaves_out_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  // The client's item info (0x1400b5df0) is nil for an Item2 row its load leaves out (0x1404422f0
  // files only the rows that pass its checks), and its chooser then picks Creature2 17512
  // (0x1403da850, 0x140416000); the server uses its own row for each.
  let assert [look] = gap_lines_about("Item2 row")
    as "one gap line is about the Item2 rows the client leaves out"
  list.each(["nil", "17512", "not counted"], fn(words) {
    assert string.contains(look, words) as { "the look line names: " <> words }
  })
}

pub fn the_coverage_run_counts_the_withheld_quest_items_per_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  let measured = database_support.new_database(on: database_support.shared())
  without_the_xenobreeder(database: measured)
  // Four lists. 28739 holds a vendor item, two Exile items (6954, 5607) and a Dominion item
  // (6359); 10125 holds an Exile item (6954 again), one that needs more than the faction
  // (13042) and a start item for either faction (4861); 11705 holds Dominion items only (6359
  // again and 6643, which needs more than the faction). 12737's list is retired and counts
  // nowhere.
  content_support.change(
    database: measured,
    sql: "insert into retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 0, 0, 0);
insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (28739, 10, 'u', '20170902095552', 'server_choice'), (10125, 10, 'u', '20170902095552', 'server_choice'), (11705, 10, 'u', '20170902095552', 'server_choice');
insert into creature_drop_list (creature_id, kills, page_url, captured, source, import_id, retired_by_import) values (12737, 10, 'u', '20170902095552', 'retail_record', 1, 1);
insert into creature_drop (list_id, kills, source, item2_id, drops)
select list.id, 10, item.source, item.item2_id, item.drops
from creature_drop_list as list
join (values
  (28739, 'server_choice', 14838, 3), (28739, 'server_choice', 6954, 2), (28739, 'server_choice', 5607, 1), (28739, 'server_choice', 6359, 1),
  (10125, 'server_choice', 6954, 2), (10125, 'server_choice', 13042, 1), (10125, 'server_choice', 4861, 1),
  (11705, 'server_choice', 6359, 3), (11705, 'server_choice', 6643, 1),
  (12737, 'retail_record', 6954, 1), (12737, 'retail_record', 6359, 1)
) as item (creature_id, source, item2_id, drops) on item.creature_id = list.creature_id;",
  )
  let assert Ok(text) =
    loot.row(
      db: content_support.connect(database: measured),
      tables: fixture_tables.shared(),
    )
    as "the row is measured"
  // A Dominion player is not given 6954 (on 28739 and 10125), 5607 (28739) and 13042 (10125):
  // 4 list items of 3 items on 2 lists, and no list is left empty. An Exile player is not
  // given 6359 (28739 and 11705) and 6643 (11705): 3 list items of 2 items on 2 lists, and
  // 11705 is left empty. 4861 is withheld from no one. 13042 and 6643 need more than the
  // faction, and 4861's quest needs level 9: three items not judged, the locked and the one for
  // either faction alike.
  assert string.contains(
    text,
    "Quest-start items withheld by faction: Dominion players: list items 4, items 3 (on 2 lists), lists left empty 0; Exile players: list items 3, items 2 (on 2 lists), lists left empty 1; items of a quest for either faction withheld from none: 1; quest-start items whose quest also needs the player's state, not judged: 3\n",
  )
    as "the line counts each faction's withheld items, the lists they empty and the quest-start items not judged, whichever faction their quest is for; a retired list counts nowhere"
  // A database with no quest-start item on a list withholds none.
  let none = plain_row()
  assert string.contains(
    none,
    "Quest-start items withheld by faction: Dominion players: list items 0, items 0 (on 0 lists), lists left empty 0; Exile players: list items 0, items 0 (on 0 lists), lists left empty 0; items of a quest for either faction withheld from none: 0; quest-start items whose quest also needs the player's state, not judged: 0\n",
  )
    as "no quest-start item on any list is counted as none"
}

pub fn the_quest_item_gap_line_states_the_narrowed_gap_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let entry = quest_item_gap()
  // The faction of a quest-start item is judged; the rest of what the client's CanAcceptQuest
  // reads about the player is not.
  list.each(
    [
      "faction",
      "CanAcceptQuest",
      "level",
      "prerequisite",
      "exclusion",
      "repeat",
      "not judged",
    ],
    fn(words) {
      assert string.contains(entry.missing, words)
        as { "the gap line names: " <> words }
    },
  )
  assert !string.contains(
    entry.missing,
    "an activation), and those with no client tie, still drop to any player",
  )
    as "the old line said an activation item drops to any player, which the faction no longer allows"
}

/// The row measured over a database whose one list holds an item that is no quest item.
fn plain_row() -> String {
  let plain = database_support.new_database(on: database_support.shared())
  without_the_xenobreeder(database: plain)
  content_support.change(
    database: plain,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (28739, 10, 'u', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops) values ("
      <> content_support.list_of(creature: 28_739)
      <> ", 10, 'server_choice', 14838, 3);",
  )
  let assert Ok(text) =
    loot.row(
      db: content_support.connect(database: plain),
      tables: fixture_tables.shared(),
    )
    as "the row is measured"
  text
}

/// The gap lines whose text holds the words.
fn gap_lines_about(words: String) -> List(String) {
  list.filter_map(creature_drop.gaps(), fn(entry) {
    case string.contains(entry.missing, words) {
      True -> Ok(entry.missing)
      False -> Error(Nil)
    }
  })
}

/// The one gap entry about quest items.
fn quest_item_gap() -> gap.Entry {
  let assert [entry] =
    list.filter(creature_drop.gaps(), fn(entry) {
      string.contains(entry.missing, "quest items")
    })
    as "one gap line is about quest items"
  entry
}

/// Every loaded list's items that are deprecated items over these tables.
fn stand_ins_held(
  key key: store.Key,
  tables tables: store.Tables,
) -> List(#(Int, Int)) {
  let lists = content_creature_drop.lists(key:)
  list.flat_map(creature_drop.creatures(lists:), fn(creature_id) {
    let assert Ok(held) = creature_drop.get(lists:, creature_id:)
    list.filter_map(held.drops, fn(drop) {
      case item_property.is_deprecated(tables:, item: Item2Id(drop.item2_id)) {
        True -> Ok(#(creature_id, drop.item2_id))
        False -> Error(Nil)
      }
    })
  })
}

/// A list of the deprecated items of the play report and one plain item, and a list of one deprecated
/// item, loaded over the tables: the deprecated rows are left out and no loaded list holds one.
fn loaded_drops_hold_no_stand_in(tables tables: store.Tables) -> Nil {
  let database = database_support.new_database(on: database_support.shared())
  without_the_xenobreeder(database:)
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (28739, 20, 'u', '20170902095552', 'server_choice'), (10125, 20, 'u', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops)
select list.id, 20, 'server_choice', item.item2_id, item.drops
from creature_drop_list as list
join (values
  (28739, 7343, 9), (28739, 27601, 8), (28739, 14838, 3), (28739, 27602, 7), (28739, 27663, 6),
  (10125, 27663, 5)
) as item (creature_id, item2_id, drops) on item.creature_id = list.creature_id;",
  )
  let #(loaded, key) = content_support.load_over(database:, tables:)
  assert loaded == Ok(Nil)
    as "a list of deprecated items loads: the rows are left out"
  assert stand_ins_held(key:, tables:) == []
    as "no loaded list holds an item whose Item2 flags have 0x4000"
  let lists = content_creature_drop.lists(key:)
  assert creature_drop.get(lists:, creature_id: 28_739)
    == Ok(DropList(
      creature_id: 28_739,
      observed_kills: 20,
      drops: [Drop(14_838, 3)],
      total_weight: 3,
      rank_guess: False,
    ))
    as "the plain item keeps its recorded weight and the four deprecated items are out"
  assert creature_drop.get(lists:, creature_id: 10_125) == Error(Nil)
    as "a list of one deprecated item is no list"
}

pub fn loaded_drops_hold_no_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  loaded_drops_hold_no_stand_in(tables: client_tables.with_content_tables())
}

/// Item2 flags 0x4000 is a proxy row (`item_property.is_deprecated`, the flag `FillItemInfo`
/// 0x1404445d0 gives the joined flags 0x10004 for). The four deprecated rows are of the play report of
/// 2026-12-09 (the Warped Iron Breastplate is 7343) and are fixture rows beside the plain 14838.
pub fn a_drop_list_item_with_item2_flags_0x4000_is_left_out_over_five_fixture_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let deprecated =
    list.map([7343, 27_601, 27_602, 27_663], fn(id) {
      fixture_tables.root(table: "Item2", id:)
    })
  assert list.all(deprecated, fn(id) {
    item_property.is_deprecated(tables:, item: Item2Id(id))
  })
    as "the four rows have Item2 flags 0x4000"
  assert !item_property.is_deprecated(
    tables:,
    item: Item2Id(fixture_tables.root(table: "Item2", id: 14_838)),
  )
    as "14838 is a plain item"
  loaded_drops_hold_no_stand_in(tables:)
}

/// Three lists over the fixture: 28739 holds the deprecated 12078 beside a plain item, 10125 holds
/// that item alone and 11705 holds two deprecated items (12078 and 29213).
fn lists_with_deprecated_items(database database: String) -> Nil {
  without_the_xenobreeder(database:)
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (28739, 20, 'u', '20170902095552', 'server_choice'), (10125, 20, 'u', '20170902095552', 'server_choice'), (11705, 20, 'u', '20170902095552', 'server_choice');
insert into creature_drop (list_id, kills, source, item2_id, drops)
select list.id, 20, 'server_choice', item.item2_id, item.drops
from creature_drop_list as list
join (values
  (28739, 12078, 5), (28739, 14838, 3), (10125, 12078, 2), (11705, 12078, 1), (11705, 29213, 1)
) as item (creature_id, item2_id, drops) on item.creature_id = list.creature_id;",
  )
}

pub fn empty_after_skip_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  lists_with_deprecated_items(database:)
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil)
    as "a list left empty by the skip is not the refusal of a list with no row"
  let lists = content_creature_drop.lists(key:)
  assert creature_drop.get(lists:, creature_id: 10_125) == Error(Nil)
    && creature_drop.get(lists:, creature_id: 11_705) == Error(Nil)
    as "a list of deprecated items only is no list"
  assert creature_drop.get(lists:, creature_id: 28_739) != Error(Nil)
    as "a list with a plain item stays"
}

pub fn loot_line_counts_skipped_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  let measured = database_support.new_database(on: database_support.shared())
  lists_with_deprecated_items(database: measured)
  // A seller of its own whose only item is the deprecated 12078.
  content_support.change(
    database: measured,
    sql: "insert into vendor (creature_id, source) values (10125, 'server_choice');
insert into vendor_item (creature_id, position, item_id, source) values (10125, 1, 12078, 'server_choice')",
  )
  let assert Ok(text) =
    loot.row(
      db: content_support.connect(database: measured),
      tables: fixture_tables.shared(),
    )
    as "the row is measured"
  assert string.contains(
    text,
    "Deprecated items left out: drop lists: list items 4, items 2 (on 3 lists), lists left empty 2; vendor stock: list items 4, items 1 (on 4 lists), lists left empty 1; quest reward item rows: 0",
  )
    as "four list rows name a deprecated item, of two items, and two lists are left with none; the vendors count the same way (the 3 stock rows the migrations seed with 12078, and the seller of 12078 alone, left with no stock), and the fixture has no reward row of one"
}
