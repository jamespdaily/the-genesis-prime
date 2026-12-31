//// The drop lists written by hand for eight creatures (`priv/migrations/0183_quest_start_drops.sql`,
//// `0188_skeech_hag_drops.sql`), each holding the item that starts a quest, and what they give: a
//// creature that stands, can be attacked and drops the item. Expected values come from these places.
//// - The quest of each item is the client's Item2 `quest2IdActivation`, and its side Quest2
////   `questPlayerFactionEnum` (0 Exile, 1 Dominion, 2 both).
//// - Kills, items and drops are a table of the creature's Jabbithole page: the "Drop 5" table, and
////   for the Skeech Hag (page `skeech-hag-59`) the one table of the page, which names no version. A
////   weight is the page's count of drops, as for every list.
//// - No page lists Bulgoth's Toe (21417) or the Wildvine Chronicle (15521). The quest's own text
////   names the creature (texts 469518 and 238582, `$(creature=39644)` and `$(creature=27358)`); how
////   often each dropped, 5 of 21 kills and 3 of 12, is this server's guess.
//// - The load leaves out a deprecated item (Item2 flags 0x4000), so a list's loaded total is under
////   its page's kills. `creature_drop.pick`'s own text places a word at
////   `word x total_weight / 2^32` of the weights in item-id order, which gives each item's first and
////   last word below.

import genesis_prime/data/table/id.{Creature2Id, Item2Id, Quest2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/quest2
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/creature_drop
import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import support/client_tables
import support/content_support
import support/database_support
import support/world_content_support
import tools/owned_test
import unitest

/// The side of a quest: the value of Quest2 `questPlayerFactionEnum`.
type Side {
  Exile
  Dominion
  Both
}

/// A creature, the item that starts its quest, where the world database stands it and the words
/// that pick the item: `first_word` and `last_word` bound the item's share of the loaded list.
type Start {
  Start(
    quest: Int,
    side: Side,
    creature: Int,
    world: Int,
    item: Int,
    first_word: Int,
    last_word: Int,
  )
}

const starts = [
  Start(4832, Exile, 21_534, 51, 12_523, 1_530_390_646, 2_649_385_956),
  Start(5743, Both, 24_878, 51, 14_251, 678_152_731, 4_294_967_295),
  Start(6630, Exile, 30_321, 51, 17_621, 1_794_911_706, 2_435_951_600),
  Start(9412, Both, 35_991, 1061, 40_692, 3_022_384_394, 3_181_457_256),
  Start(7678, Dominion, 39_644, 1061, 21_417, 2_326_440_619, 3_221_225_471),
  Start(5967, Dominion, 25_989, 1387, 15_031, 1_246_925_990, 3_740_777_967),
  Start(6146, Dominion, 27_358, 22, 15_521, 2_147_483_648, 3_221_225_471),
  Start(5863, Dominion, 26_620, 1387, 15_028, 941_835_538, 4_191_414_697),
]

/// What a creature's page holds, with the guessed row of the two creatures whose page does not
/// list the item.
type Page {
  Page(
    creature: Int,
    kills: Int,
    version: String,
    captured: String,
    address: String,
    rows: List(#(Int, Int)),
  )
}

/// The rows no page lists: the creature, the item and the guessed count of drops.
const guessed = [#(39_644, 21_417, 5), #(27_358, 15_521, 3)]

const pages = [
  Page(
    creature: 21_534,
    kills: 271,
    version: "Drop 5",
    captured: "20170915072307",
    address: "http://www.jabbithole.com/npcs/site-14-augmentor-17",
    rows: [
      #(7439, 78),
      #(7661, 15),
      #(12_523, 68),
      #(14_401, 12),
      #(14_402, 39),
      #(14_775, 3),
      #(14_781, 5),
      #(14_782, 2),
      #(29_316, 1),
      #(29_604, 5),
      #(29_609, 3),
      #(34_739, 1),
      #(36_218, 5),
      #(40_213, 2),
      #(40_214, 2),
      #(50_808, 1),
      #(54_931, 1),
      #(54_937, 1),
      #(54_942, 1),
      #(54_948, 1),
      #(54_968, 1),
      #(54_975, 1),
      #(54_976, 2),
      #(54_986, 1),
      #(54_998, 1),
      #(55_015, 1),
      #(55_016, 2),
      #(55_031, 1),
      #(55_043, 1),
      #(55_064, 1),
      #(55_090, 1),
      #(55_118, 1),
      #(55_123, 2),
      #(55_126, 2),
      #(55_211, 1),
      #(55_245, 2),
      #(55_373, 1),
      #(55_390, 1),
      #(55_595, 2),
    ],
  ),
  Page(
    creature: 24_878,
    kills: 46,
    version: "Drop 5",
    captured: "20170915211001",
    address: "http://www.jabbithole.com/npcs/quartermaster-andal-417",
    rows: [
      #(7997, 6),
      #(14_251, 32),
      #(14_517, 2),
      #(14_518, 1),
      #(29_321, 5),
    ],
  ),
  Page(
    creature: 30_321,
    kills: 98,
    version: "Drop 5",
    captured: "20170911113123",
    address: "http://www.jabbithole.com/npcs/doomsting-5",
    rows: [
      #(3031, 31),
      #(7509, 10),
      #(14_287, 6),
      #(14_401, 6),
      #(14_402, 6),
      #(17_621, 10),
      #(18_639, 5),
      #(21_614, 2),
      #(21_933, 1),
      #(31_510, 2),
      #(40_216, 2),
      #(40_217, 2),
      #(50_807, 5),
      #(51_713, 1),
      #(51_743, 1),
      #(51_800, 1),
      #(51_801, 1),
      #(51_804, 1),
      #(51_814, 1),
      #(51_905, 1),
      #(51_957, 3),
    ],
  ),
  Page(
    creature: 35_991,
    kills: 35,
    version: "Drop 5",
    captured: "20170902010127",
    address: "http://www.jabbithole.com/npcs/grimclaw-328",
    rows: [
      #(20_735, 1),
      #(29_321, 4),
      #(29_322, 2),
      #(29_613, 2),
      #(30_584, 1),
      #(38_746, 13),
      #(40_305, 2),
      #(40_307, 1),
      #(40_311, 1),
      #(40_692, 1),
      #(67_667, 1),
      #(68_831, 1),
      #(68_841, 1),
      #(69_507, 1),
      #(70_675, 1),
      #(71_253, 1),
      #(71_254, 1),
    ],
  ),
  Page(
    creature: 39_644,
    kills: 21,
    version: "Drop 5",
    captured: "20170902005309",
    address: "http://www.jabbithole.com/npcs/bulgoth-the-wallbreaker-53",
    rows: [
      #(8396, 10),
      #(14_407, 2),
      #(14_423, 1),
      #(21_417, 5),
      #(21_918, 1),
      #(34_738, 1),
      #(36_229, 2),
      #(44_295, 1),
      #(68_303, 1),
      #(69_509, 1),
      #(71_337, 1),
    ],
  ),
  Page(
    creature: 25_989,
    kills: 31,
    version: "Drop 5",
    captured: "20170902103537",
    address: "http://www.jabbithole.com/npcs/eldan-augmentor-57",
    rows: [
      #(7438, 8),
      #(14_400, 1),
      #(15_031, 18),
      #(50_806, 3),
      #(50_826, 1),
    ],
  ),
  Page(
    creature: 27_358,
    kills: 12,
    version: "Drop 5",
    captured: "20170902111716",
    address: "http://www.jabbithole.com/npcs/arvin-wildvine-15",
    rows: [
      #(7465, 3),
      #(14_401, 3),
      #(14_516, 3),
      #(15_521, 3),
      #(18_065, 1),
      #(54_974, 1),
      #(55_075, 1),
    ],
  ),
  Page(
    creature: 26_620,
    kills: 1098,
    version: "none",
    captured: "20150417102239",
    address: "http://www.jabbithole.com/npcs/skeech-hag-59",
    rows: [
      #(1204, 1),
      #(1222, 1),
      #(4753, 1),
      #(7339, 1),
      #(8195, 125),
      #(8490, 1),
      #(8561, 2),
      #(8563, 1),
      #(8587, 7),
      #(10_424, 1),
      #(10_425, 2),
      #(10_426, 2),
      #(10_427, 1),
      #(10_481, 1),
      #(12_044, 9),
      #(12_046, 4),
      #(13_353, 1),
      #(13_355, 3),
      #(13_357, 2),
      #(13_359, 2),
      #(13_593, 1),
      #(13_638, 1),
      #(13_682, 2),
      #(13_713, 2),
      #(13_812, 5),
      #(13_856, 1),
      #(14_400, 32),
      #(14_516, 158),
      #(14_838, 20),
      #(15_028, 659),
      #(20_791, 16),
      #(27_582, 20),
      #(27_603, 1),
      #(27_664, 1),
      #(27_769, 3),
      #(27_819, 3),
      #(50_806, 1),
      #(50_807, 1),
      #(50_851, 1),
      #(50_873, 2),
    ],
  ),
]

pub fn each_quest_whose_start_item_has_a_hand_written_list_can_be_started_by_a_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let key = world_content_support.world_content().key
  let tables = client_tables.shared()
  list.each(starts, fn(start) {
    let named = "quest " <> int.to_string(start.quest)
    let assert Ok(item) = item2.get(tables:, id: Item2Id(start.item))
    assert item.quest2_id_activation == start.quest
      as { named <> ": its item starts it" }
    let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(start.quest))
    assert quest.quest_player_faction_enum
      == case start.side {
        Exile -> 0
        Dominion -> 1
        Both -> 2
      }
      as { named <> ": its side" }
    let spawns =
      dict.values(content_spawn.world(key:, world_id: start.world).by_id)
      |> list.filter(fn(spawn) {
        spawn.creature_id == Creature2Id(start.creature)
      })
    assert spawns != [] as { named <> ": its creature stands" }
    assert list.all(spawns, fn(spawn) {
      case start.side {
        Exile -> spawn.combat.attackable.exile
        Dominion -> spawn.combat.attackable.dominion
        Both ->
          spawn.combat.attackable.exile && spawn.combat.attackable.dominion
      }
    })
      as { named <> ": a player of its side can attack the creature" }
    let assert Ok(drops) =
      creature_drop.get(
        lists: content_creature_drop.lists(key:),
        creature_id: start.creature,
      )
      as { named <> ": its creature has a list" }
    list.each([start.first_word, start.last_word], fn(word) {
      assert creature_drop.pick(list: drops, entropy: <<word:size(32)>>)
        == start.item
        as { named <> ": word " <> int.to_string(word) <> " picks the item" }
    })
  })
}

pub fn a_hand_written_list_holds_the_rows_of_its_retail_page_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  list.each(pages, fn(page) {
    let creature = int.to_string(page.creature)
    assert content_support.psql(
        database:,
        sql: "select concat_ws(' ', kills, coalesce(version, 'none'), captured, page_url, source, rank_guess, coalesce(import_id::text, 'none'), coalesce(retired_by_import::text, 'none')) from creature_drop_list where creature_id = "
          <> creature,
      )
      == int.to_string(page.kills)
      <> " "
      <> page.version
      <> " "
      <> page.captured
      <> " "
      <> page.address
      <> " server_choice f none none"
      as { "creature " <> creature <> ": one list, active and with no run" }
    assert content_support.psql(
        database:,
        sql: "select string_agg(item2_id || ' ' || drops, ', ' order by item2_id) from creature_drop where list_id = "
          <> content_support.list_of(creature: page.creature),
      )
      == string.join(
        list.map(page.rows, fn(row) {
          int.to_string(row.0) <> " " <> int.to_string(row.1)
        }),
        ", ",
      )
      as { "creature " <> creature <> ": the page's rows" }
  })
  list.each(guessed, fn(guess) {
    let #(creature, item, drops) = guess
    assert content_support.count(
        database:,
        sql: "select drops from creature_drop where item2_id = "
          <> int.to_string(item)
          <> " and list_id = "
          <> content_support.list_of(creature:),
      )
      == drops
      as { "item " <> int.to_string(item) <> ": the guessed count" }
  })
}

pub fn the_migration_retires_the_retail_list_of_a_creature_it_writes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "quest_start_drops",
    )
  // the lists a run of the drop import wrote: the three creatures whose page lacks the item,
  // and one creature the migration writes nothing for
  content_support.change(
    database:,
    sql: "insert into content.retail_drop_import (input_sha256, lists_added, lists_retired, lists_kept) values (repeat('a', 64), 4, 0, 0);
insert into content.creature_drop_list (creature_id, kills, page_url, captured, source, import_id) values (35991, 1, 'u', '20170902095552', 'retail_record', 1), (39644, 1, 'u', '20170902095552', 'retail_record', 1), (27358, 1, 'u', '20170902095552', 'retail_record', 1), (28739, 1, 'u', '20170902095552', 'retail_record', 1);",
  )
  let assert Ok(_) =
    database_support.migrate(with: shared.settings, database:, arguments: [
      database_support.without_places,
    ])
    as "the migration applies over the lists of a run"
  assert content_support.psql(
      database:,
      sql: "select string_agg(creature_id || ' ' || source || ' ' || coalesce(retired_by_import::text, 'active'), ', ' order by creature_id, source) from content.creature_drop_list where creature_id in (35991, 39644, 27358, 28739)",
    )
    == "27358 retail_record 1, 27358 server_choice active, 28739 retail_record active, 35991 retail_record 1, 35991 server_choice active, 39644 retail_record 1, 39644 server_choice active"
    as "the three lists of the run are retired by the run that wrote them, the hand-written ones are active, and another creature's list is left alone"
}
