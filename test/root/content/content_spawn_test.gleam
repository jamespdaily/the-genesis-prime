//// The spawn table as the server reads it (`genesis_prime/root/content/spawn`): the
//// one query and the persistent term of each world. Expected values come from
//// these places.
//// - Migration 0008 (`priv/migrations/0008_spawn.sql`): a migrated database holds
////   the 27 Virtual Defense Daguns of the Novice training simulation (Creature2
////   73465, faction 1442 = Creature2.factionId, display 26578 =
////   Creature2DisplayGroupEntry 27216, no stats), in world 3460, and, from migration
////   0072 (`priv/migrations/0072_coldburrow_xenobreeder.sql`), one Coldburrow Xenobreeder
////   (Creature2 36884, faction 463 = Creature2.factionId, display 24656 = the one entry of
////   Creature2DisplayGroupEntry group 27243, no stats), in world 426.
//// - Migration 0102 (`priv/migrations/0102_kel_voreth_spawns.sql`): the 96 rows of
////   the Ruins of Kel Voreth, world 1336, migration 0107 its 11 doors and migration 0115
////   Darkwitch Gurka.
//// - Migrations 0126 (`priv/migrations/0126_dungeon_creatures.sql`) and 0127
////   (`priv/migrations/0127_dungeon_doors.sql`): the creatures, doors, exits and pads
////   of Stormtalon's Lair, world 382, and of the Sanctuary of the Swordmaiden, world
////   1271. Migration 0129 (`priv/migrations/0129_skullcano_spawns.sql`): the creatures,
////   doors, exit and lift console of Skullcano, world 1263. The query reads in world and id
////   order, so world 382 comes first, then 1263 and 1271 before world 1336, and world 1336
////   before world 3460.
//// - Migration 0186 (`priv/migrations/0186_lifts.sql`): 20 lifts, entity type 11, of Creature2 43196 in world 1061.
//// - The design of the world spawns (its section 1):
////   a selection's spawns are put once, one term for each world, and read by the
////   world's id; a world with none has no term and no spawns.

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import shared/creature/spawn_support
import simplifile
import support/content_support
import support/database_support
import support/owned_key
import tools/owned_test

/// The rows of the spawn table of a migrated database of the test's own.
fn rows_of_a_migrated_database() -> List(spawn.Row) {
  let database = database_support.new_database(on: database_support.shared())
  content_support.empty_later_places(database:)
  let assert Ok(rows) =
    content_spawn.rows(db: content_support.connect(database:))
    as "the query ran"
  rows
}

pub fn the_one_query_reads_every_row_of_a_migrated_database_the_27_daguns_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = rows_of_a_migrated_database()
  assert list.length(rows) == 1293
    as "migration 0008 inserts the 27 Daguns, migration 0072 the Coldburrow Xenobreeder, migrations 0102, 0107 and 0115 the 96 rows, the 11 doors and Gurka of the Ruins of Kel Voreth, migration 0103 the plot's exit pad, migration 0124 the 44 pads of the hidden caves, migrations 0126 and 0127 the 156 creatures and the 36 doors, exits and pads of those two dungeons, migration 0129 the 89 rows of Skullcano, migrations 0138 and 0139 the 34 rows of Infestation, migrations 0147 and 0148 the 423 rows and the 6 doors of Fragment Zero, migration 0152 the 99 crates, eggs, recordings and panels of its bonus goals, migration 0155 the Captain Hugo of the way back and the six Skeech that lie in wait for him, migration 0169 the 185 units of the optional goals of the four open dungeons, migration 0184 the three Calmwater chanters, migration 0186 the 20 lifts of Grimvault, migration 0191 the 33 quest creatures and objects of worlds 22 and 51, migration 0195 the 3 starters of Soldier holdouts, migration 0199 the Red Caretaker below and the 12 Memory Core Fragments, migration 0201 the starter of the Defend event of quest 6421, migration 0204 the 4 Caretakers of Augment Facility X426, and nothing else"
  let #(quest_units, rows) =
    list.partition(rows, fn(row) {
      list.contains(
        [
          22_733, 24_284, 24_294, 24_389, 24_390, 24_391, 24_392, 24_393, 24_394,
          24_395, 24_396, 24_397, 25_248, 32_986, 33_948,
        ],
        row.creature_id,
      )
    })
  assert list.map([22, 51], fn(world_id) {
      list.count(quest_units, fn(row) { row.world_id == world_id })
    })
    == [13, 20]
    && list.length(quest_units) == 33
    as "the quest creatures and objects of migration 0191"
  let #(low_level, rows) =
    list.partition(rows, fn(row) {
      list.contains([33_183, 33_847], row.creature_id)
    })
  assert list.map([#(33_183, 51), #(33_847, 22)], fn(stand) {
      list.count(low_level, fn(row) {
        #(row.creature_id, row.world_id) == stand
      })
    })
    == [1, 12]
    && list.length(low_level) == 13
    as "the stands of migration 0199"
  let #(starters, rows) =
    list.partition(rows, fn(row) {
      list.contains([23_394, 28_632, 30_248, 32_551], row.creature_id)
    })
  assert list.map(starters, fn(row) { #(row.creature_id, row.world_id) })
    == [#(30_248, 22), #(32_551, 22), #(28_632, 22), #(23_394, 51)]
    as "the holdout starters of migration 0195 and the Defend starter of 0201"
  let #(caretakers, rows) =
    list.partition(rows, fn(row) {
      list.contains([26_056, 26_058, 26_059, 26_060], row.creature_id)
    })
  assert list.map(caretakers, fn(row) { #(row.creature_id, row.world_id) })
    == [#(26_056, 51), #(26_058, 51), #(26_059, 51), #(26_060, 51)]
    as "the Caretakers of migration 0204"
  let #(lifts, rows) =
    list.partition(rows, fn(row) { row.creature_id == 43_196 })
  assert list.length(lifts) == 20
    && list.all(lifts, fn(row) { row.entity_type == 11 && row.world_id == 1061 })
    as "20 platforms of Grimvault"
  let #(cave_pads, rows) =
    list.partition(rows, fn(row) { row.creature_id == 37_865 })
  assert list.length(cave_pads) == 44
    && list.all(cave_pads, fn(row) { row.entity_type == 32 })
    as "two simple collidable pads for each of the 22 caves"
  let #(kel_voreth, others) =
    list.partition(rows, fn(row) { row.world_id == 1336 })
  assert list.length(kel_voreth) == 173 as "173 of them are in world 1336"
  let #(lair, others) = list.partition(others, fn(row) { row.world_id == 382 })
  let #(sanctuary, others) =
    list.partition(others, fn(row) { row.world_id == 1271 })
  assert list.length(lair) == 93 as "93 of them are in world 382"
  assert list.length(sanctuary) == 178 as "178 of them are in world 1271"
  let #(skullcano, others) =
    list.partition(others, fn(row) { row.world_id == 1263 })
  assert list.length(skullcano) == 130 as "130 of them are in world 1263"
  let #(infestation, others) =
    list.partition(others, fn(row) { row.world_id == 1232 })
  assert list.length(infestation) == 34 as "34 of them are in world 1232"
  let #(fragment_zero, others) =
    list.partition(others, fn(row) { row.world_id == 3180 })
  assert list.length(fragment_zero) == 535 as "535 of them are in world 3180"
  let #(chanters, others) =
    list.partition(others, fn(row) { row.world_id == 51 })
  assert list.map(chanters, fn(row) { row.creature_id })
    == [34_846, 34_846, 34_846]
    as "the three chanters are the rows of world 51"
  let #(xenobreeders, others) =
    list.partition(others, fn(row) { row.creature_id == 36_884 })
  let #(pads, daguns) =
    list.partition(others, fn(row) { row.creature_id == 6153 })
  assert list.map(pads, fn(row) { #(row.entity_type, row.world_id) })
    == [#(10, 1229)]
    as "the exit pad is one Simple of the plot's world 1229"
  assert list.length(xenobreeders) == 1 && list.length(daguns) == 27
    as "one of them is a Coldburrow Xenobreeder, one the exit pad and 27 neither"
  assert list.all(xenobreeders, fn(row) {
    row.entity_type == 0
    && row.world_id == 426
    && row.faction_id == 463
    && row.base_faction_id == 463
    && row.display_info_id == 24_656
    && row.outfit_info_id == 0
    && row.health == None
    && row.level == None
  })
    as "the Xenobreeder is a NonPlayer of world 426 with its client faction and display, and no stats"
  assert list.all(daguns, fn(row) {
    row.entity_type == 0
    && row.creature_id == 73_465
    && row.world_id == 3460
    && row.faction_id == 1442
    && row.base_faction_id == 1442
    && row.display_info_id == 26_578
    && row.outfit_info_id == 0
    && row.health == None
    && row.level == None
  })
    as "each of the others is a NonPlayer Virtual Defense Dagun of world 3460 with its client faction and display, and no stats"
  let ids = fn(from, to) {
    int.range(from:, to: to + 1, with: [], run: fn(ids, number) {
      [SpawnId(number), ..ids]
    })
    |> list.reverse
  }
  assert list.map(rows, fn(row) { row.id })
    == list.flatten([
      ids(1409, 1411),
      ids(182, 185),
      ids(195, 221),
      ids(338, 341),
      [SpawnId(369)],
      ids(1224, 1280),
      [SpawnId(28), SpawnId(125)],
      ids(463, 496),
      ids(374, 462),
      ids(1281, 1321),
      ids(186, 194),
      ids(222, 337),
      ids(342, 368),
      ids(370, 373),
      ids(1322, 1343),
      ids(29, 124),
      ids(126, 137),
      ids(1344, 1408),
      ids(497, 1031),
      ids(1, 27),
    ])
    as "in world and id order: the chanters of world 51, which migration 0184 gave 1409, the rows of world 382, the Xenobreeder of world 426, which the identity column gave 28, the exit pad of world 1229, given 125, the rows of world 1271, the rows of world 1336 from 29, its doors from 126 and Gurka as 137, the rows of world 3180, then the Daguns of world 3460 from 1; migration 0124 took the ids from 138, migration 0126 took the ids from 182, migration 0127 from 338, migration 0129 from 374, whose rows of world 1263 come before world 1271's, and migrations 0138 and 0139 from 463, whose rows of world 1232 come before those, migrations 0147, 0148, 0152 and 0155 from 497, and migration 0169 took the ids from 1224, whose rows come after their world's others"
}

pub fn each_world_is_put_before_the_next_is_judged_and_a_world_with_no_spawn_gets_its_empty_term_test() -> Nil {
  use <- owned_test.run(5000)
  let key = owned_key.new_fixture_key()
  let beasts =
    spawn.world_spawns(
      spawns: [
        spawn_support.battle_beast(number: 1, x: 0.0),
        spawn_support.battle_beast(number: 2, x: 100.0),
      ],
      objects: [],
    )
  // Worlds 3460, 22, 51 and 1 in turn: 3460 has beasts, 22 and 1 judge to no spawn and 51 to
  // nothing. World 22's call reads the term of 3460, so what it saw is what the earlier put
  // left; an empty world shares the one empty term, put after the last call.
  let seen =
    content_spawn.put_each(
      key:,
      worlds: [3460, 22, 51, 1],
      start: [],
      judge: fn(world_id, seen) {
        let before = case world_id {
          3460 -> "nothing is put yet"
          22 ->
            case content_spawn.world(key:, world_id: 3460) == beasts {
              True -> "3460 is put"
              False -> "3460 is not put"
            }
          _ -> "after 22"
        }
        let found = case world_id {
          3460 -> Some(beasts)
          22 | 1 -> Some(spawn.no_spawns())
          _ -> None
        }
        #(found, [before, ..seen])
      },
    )
  assert list.reverse(seen)
    == ["nothing is put yet", "3460 is put", "after 22", "after 22"]
    as "a world with spawns is put before the next world's judging starts"
  assert content_spawn.world(key:, world_id: 3460) == beasts
    as "the world's term is what was put"
  assert content_spawn.world(key:, world_id: 22) == spawn.no_spawns()
    as "a world of the World table with no spawn that starts reads as empty"
  assert content_spawn.world(key:, world_id: 1) == spawn.no_spawns()
    as "so does the next one"
  assert owned_key.terms_under(key) == 2
    as "one term holds the beasts of World 3460 and one all the worlds with no spawn, because a test erases each term its worlds stored"
}

/// The index that serves the page query (`load_spawn_page.sql`): a page is read in world and id
/// order after a key, so the index holds those two columns, and it holds only the rows the page
/// query reads, so its predicate is the query's own filter. On a database of a few rows the
/// planner chooses a sequential scan and a sort with or without the index, so the test reads the
/// schema for the index and plans the page with the other plans off for its use.
pub fn the_live_spawn_rows_have_an_index_on_world_and_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let matching =
    database_support.printed(
      shared:,
      database:,
      query: "select count(*) from (select string_agg(a.attname, ',' order by k.ord) as columns, pg_get_expr(i.indpred, i.indrelid) as predicate from pg_index as i cross join lateral unnest(i.indkey::int2[]) with ordinality as k(attnum, ord) join pg_attribute as a on a.attrelid = i.indrelid and a.attnum = k.attnum where i.indrelid = 'spawn'::regclass and k.ord <= i.indnkeyatts group by i.indexrelid, i.indrelid, i.indpred) as indexes where columns = 'world_id,id' and predicate = '(retired_by_import IS NULL)'",
    )
  assert matching == "1"
    as "spawn has one index on (world_id, id) where retired_by_import is null"
  // With the other plans switched off, the page after key (21, 48) can only be planned through
  // the index when the index can serve its filter and its order. Which plan is the fastest on
  // 80,000 rows is the measure of the step, not this test's.
  let page = page_after_21_48()
  // Postgres passes over an index that was built while another transaction was open, for as long
  // as an older one runs anywhere on the server (`indcheckxmin`). The test databases are copies of
  // one that was migrated beside other runs, so the copy builds the index again, with nobody else
  // in it.
  assert database_support.printed(
      shared:,
      database:,
      query: "reindex index spawn_page",
    )
    == ""
    as "the index was built again, which psql's quiet mode prints nothing for"
  let plan =
    database_support.printed(
      shared:,
      database:,
      query: "set enable_seqscan = off; set enable_sort = off; set enable_bitmapscan = off; explain "
        <> page,
    )
  assert string.contains(plan, "Index Scan using spawn_page on spawn")
    && !string.contains(plan, "Sort")
    as "the page query reads through spawn_page with no sort"
}

/// The page query (`load_spawn_page.sql`) as the load runs it for the 5000 rows after the key
/// (world 21, id 48), with the three parameters written in, so that `explain` can plan it.
fn page_after_21_48() -> String {
  let assert Ok(page_query) =
    simplifile.read("src/genesis_prime/root/content/sql/load_spawn_page.sql")
    as "the page query file was read"
  page_query
  |> string.replace("$1::int", "21")
  |> string.replace("$2::int", "48")
  |> string.replace("$3::int", "5000")
}

/// The load runs right after an import, when the planner's statistics can still describe the
/// tables as they were before it. Here they are taken on 100 spawns that each have a level
/// (stat 10) and no health (stat 0), and then 5000 spawns with three stats each arrive, with
/// autovacuum off so that nothing takes them again. A plan that reads all of `spawn_stat` then
/// does so once for each spawn of the page, and the load passes its time limit.
pub fn the_spawn_page_reads_no_whole_stat_table_on_old_statistics_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let spawns = fn(creature_id: String, count: String) {
    "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) select 'server_choice', 0, "
    <> creature_id
    <> ", 22, 0, 0, 0, 0, 0, 0, 0, 1, 0, 218, 218, 0, 0 from generate_series(1, "
    <> count
    <> "); "
  }
  assert database_support.printed(
      shared:,
      database:,
      query: "alter table spawn set (autovacuum_enabled = false); alter table spawn_stat set (autovacuum_enabled = false); "
        <> spawns("1", "100")
        <> "insert into spawn_stat select id, 10, 1 from spawn where creature_id = 1; analyze spawn; analyze spawn_stat; "
        <> spawns("2", "5000")
        <> "insert into spawn_stat select id, stat, 1 from spawn cross join unnest(array[0, 10, 15]) as stat where creature_id = 2;",
    )
    == ""
    as "the tables were filled, which psql's quiet mode prints nothing for"
  let plan =
    database_support.printed(
      shared:,
      database:,
      query: "explain " <> page_after_21_48(),
    )
  assert string.contains(plan, "on spawn_stat")
    && !string.contains(plan, "Seq Scan on spawn_stat")
    as {
      "the page reads each row's stats by its key, not all of them: " <> plan
    }
}

pub fn spawn_counts_count_rows_per_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // The `spawn` table holds one row for each spawn, with its creature_id and world_id
  // (`root/content/sql/load_spawn_page.sql`): a creature in two worlds has two rows.
  let in_world = fn(row: spawn.Row, world_id) { spawn.Row(..row, world_id:) }
  let survivor = fn(number) {
    spawn.Row(..spawn_support.beast_row(number:), creature_id: 11_070)
  }
  let other =
    spawn.Row(..spawn_support.beast_row(number: 3), creature_id: 23_568)
  assert content_spawn.counts(rows: [
      in_world(survivor(1), 22),
      in_world(survivor(2), 51),
      other,
    ])
    == dict.from_list([#(11_070, 2), #(23_568, 1)])
    as "two rows of creature 11070 in two worlds and one of 23568"
}
