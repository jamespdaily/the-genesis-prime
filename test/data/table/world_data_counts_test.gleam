//// The spawns that start in each world from the whole world database, loaded
//// through the content load with the client's real tables. Expected values come
//// from these places.
//// - The decode of the world spawns (its facts `world_data.creature_disposition` and
////   `world_data.spawn_checks`), re-run by a scratch Python reimplementation of
////   the selection (a quest creature starts whatever else it links to, and
////   whether or not a player faction may attack it) that gave 40,043 with the
////   rows of faction 0 left out: world 22 starts 11,248 spawns, 51 13,173, 426 376,
////   870 693, 990 739, 1061 12,897, 1387 851 and 3460 66, and the other worlds
////   none. The rows left out in all are Friendly to both 7,400, a service link 25
////   and health 0 215, which now start at full (a captured 0 is a creature just
////   killed, `spawn`'s health rule). That script counted the eight trainer rows as a service link
////   (33 then); a server choice (approved 2026-12-06) starts them, so each count of
////   a started spawn below it names holds them: 5, 2 and 1 more in worlds 22, 51 and 1061.
////   The 30 stored rows of taxi creatures (a flight master has a node and no quest) start too,
////   so a player can click them, a server choice that is the rule of `spawn.left_out_of`: no
////   stored row is left out as a service link, and the 5 of them Friendly to both start.
////   So do the stored rows of a creature the migrations make a vendor: of those the four
////   vendbots (Creature2 35997, 36130, 36131 and 36133, faction 219) are Friendly to both with
////   no quest or link, 7, 8 and 4 rows in worlds 22, 51 and 1061.
//// - The rows of faction 0 start (`0x14045a950.faction_zero`: Neutral to both player
////   factions). A scratch Python script apart from the server's code, over
////   `spawn.tsv` (faction1, entity type, stat 0) and the client's Creature2 rows
////   (the quest and service columns), counts 452 NonPlayer rows with faction 0,
////   214, 180, 20 and 38 in worlds 22, 51, 426 and 1061, none with a service link
////   and no quest and none with health 0, so all start, added to the stored
////   spawns that start below.
//// - A creature with an objective link is not left out as Friendly to both
////   (`objective_link.has_link`: the client builds it whatever its faction), so
////   the Friendly rows with a link start. They are counted apart from
////   `spawn.select`, by a scratch Python script over `spawn.tsv` and the client's
////   Creature2 (questAnimStateId, prerequisiteIdAnimState, the quest and service
////   columns, factionId), Faction2 and Faction2Relationship rows with the
////   client's faction level walk: of the 7,400 stored rows Friendly to both with
////   no quest, 599, 581, 31, 9, 60 and 610 in worlds 22, 51, 426, 870, 990 and
////   1061 have a link, none of them a service link or health 0, so they start
////   (11,852, 13,756, 407, 702, 799 and 13,508 stored spawns in those worlds, the
////   faction-0 rows above not among them, the eight trainer rows among them) and
////   5,510 stay Friendly to both.
//// - A creature that names a ResourceConversionGroup starts whatever its faction, a server
////   choice (`spawn.left_out_of`): one stored row each of Creature2 69025, 69026 and 70419 is
////   Friendly to both with no quest or link (world database spawns 70326, 20520 and 32196, in
////   worlds 22, 51 and 1061), so 11,853, 13,757 and 13,509 stored spawns start there and 5,507
////   stay Friendly to both.
//// - Harvest nodes (entity type 5) start where the server serves them (`harvest_node.of_creature`) and the row
////   records a health above 0. A scratch Python script apart from the server's code, over `spawn.tsv`'s type 5
////   rows and the client's Creature2, TradeskillHarvestingInfo and TradeskillTier rows, counts 5,015 of them:
////   1,001, 1,309 and 856 in worlds 22, 51 and 1061 are Mining (1,329), Survivalist (902) and Relic Hunter (935)
////   nodes with health, which start. So do 3 plants of world 51 (`harvest_node.is_plant`, Creature2 30796,
////   30798 and 30799, whose rows name no tier and no prerequisite). Beside them are 1,828 Farmer nodes and 18
////   whose tier has no TradeskillTier row and that have a prerequisite, which do not start.
//// - The creatures of kill objectives that the load places at their markers
////   (`objective_spawn.place`, in the worlds that hold a stored spawn) start in
////   addition: each world starts its stored spawns' decoded number below plus the
////   placed rows the selection starts (`spawn.select` over the placed rows, which
////   leaves out those Friendly to both, with a service link or with health 0 as it
////   does stored rows). How many rows the placement makes is the coverage run's
////   count, and the whole-table test of `objective_spawn_test` holds what it must
////   do for each objective, so no count of placed rows is a literal here.
//// - Migration 0027: the boss, Creature2 73499 (one of the 5 rows placed in 3460 that
////   are Friendly to both with no quest or link, QuestObjective 21296 and 21310),
////   stands with faction 233, Hostile to both player factions
////   (Faction2Relationship 746), so it starts. The left-out counts above are over the
////   stored rows alone, which it is not one of.
//// - Migration 0008: World 3460 also holds the 27 Virtual Defense Daguns, server
////   choices, which start (Hostile to Dominion), so 3460 has 66 + 27.
//// - Migration 0029: the Sim-Turrets start as creatures with factions 1441 (73494,
////   Exile) and 1442 (74862, Dominion), Hostile to their own side only. The 2 stored
////   type 13 rows of 73494 in 3460 start as creatures (so 3460 holds no static type
////   13 and 239 of the 241 remain) and hold it, so 73494 has no placed row and
////   74862's 2 rows, which has no stored row, are placed. 3460 starts 66 stored + 27
////   Daguns (migration 0008) + 2 stored 73494 rows + the placed rows the selection
////   starts.
//// - The creatures of type 5 and 32 objectives (the click targets) that have no stored
////   spawn at their objective's marker are placed there too
////   (`objective_spawn.place`'s `click_rows`): 349 rows in all, 114 of them entity
////   type 0, the units that `WorldSpawns.by_id` holds (the others stand as the
////   static objects counted below), 113, 117, 5, 2, 106, 3 and 3 of them in worlds 22,
////   51, 426, 990, 1061, 1387 and 3460 (the whole-table test of `objective_spawn_test`
////   holds the count over the client's tables and `spawn.tsv`). The selection leaves
////   out none of the type 0 rows, Creature2 13133 in world 22 (no faction) among
////   them, so the creatures that start from them are 40, 27, 3 and 39 in worlds 22,
////   51, 426 and 1061 and none in the others. The counts come from a scratch Python script apart
////   from the server's code, over the client's table dumps (Creature2, Prerequisite,
////   Quest2, QuestObjective, WorldLocation2) and the world database's typed spawn
////   rows: it places 40, 27, 3 and 39 units (CreationTypeEnum 0) in worlds 22, 51, 426
////   and 1061, of which Creature2 13133 (factionId 0 in the Creature2 table) is the one
////   of world 22 that has no faction, and the play database's rows give the same.
////   The click table's pane creatures (`objective_spawn.place`'s `clicks`) add 3 started
////   units in world 51 (Creature2 21688, 27100 and 27101) and 2 in world 22 (Creature2 29398
////   and 29400, click targets of quests 6346 and 6440), each placed at its marker. In world 22
////   Creature2 51440 stands once as the kill row of its quest 6591, which
////   its click objective shares, so its click row is not placed; the table's other candidate, objective 13760's
////   Creature2 36601 of faction 219, is Friendly to both player factions with no quest or
////   link, so the selection leaves it out and the objective stays on the stand-in.
//// - The tool table's rows (`tool_objective`): the stored spawn rows are Jim's world database,
////   a retail record. A row is pressed at a unit of the creatures in both the linked spell's
////   cast group and the objective's reward pane (`0x140550c50` counts a pane unit; the press is
////   refused 89 outside the cast group), each unit a different one, so the world of the
////   objective's marker must hold at least as many such rows as its count, and a giver of its
////   quest (Creature2 `questIdGive`).
//// The test needs the client's tables and the world database (`GENESIS_WORLD_DATA`),
//// so it is skipped where either is missing (a fork's CI run without the client's
//// data); it imports the whole file into a database of its own.

import data/world/terrain_support
import envoy
import genesis_prime
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/tool_objective
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, Quest2Id, QuestObjectiveId, Spell4BaseId, Spell4Id, WorldId,
  WorldZoneId,
}
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/world
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/combatant
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/map/objective_spawn
import genesis_prime/platform/readiness
import genesis_prime/platform/step/runtime
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/bind_creature
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type StaticObject}
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import root/ask_support
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/owned_key
import support/quest_support
import support/world_content_support
import tools/import_world_data
import tools/owned_test
import unitest

/// How the load asks: the database is up, so one attempt answers, and none ends by
/// a time of its own (`ask_support.beyond_the_test_ms`).
fn asking() -> readiness.Settings {
  readiness.Settings(
    within_ms: ask_support.beyond_the_test_ms,
    attempt_ms: ask_support.beyond_the_test_ms,
    pause_ms: 100,
  )
}

/// The spawns the selection starts, in all worlds: the world each stands in, its database id
/// number and the spawn.
fn started_in_all(
  selection selection: spawn.Selection,
) -> List(#(Int, Int, creature_spawn.Spawn)) {
  dict.to_list(selection.worlds)
  |> list.flat_map(fn(world) {
    list.map(dict.to_list({ world.1 }.by_id), fn(one) {
      let SpawnId(number) = one.0
      #(world.0, number, one.1)
    })
  })
}

/// The eight creatures that train a tradeskill and have no quest, with the world each stands
/// in: Creature2 36167, 36168, 36447, 71171 and 41107 in world 22, 36457 and 71172 in world 51,
/// 41115 in world 1061. Each has exactly one row in `spawn.tsv` (entity type 0, health stat above
/// 0, faction 170 or 171). The database numbers its spawns itself, so a row is named by its
/// world and creature and not by its `spawn.tsv` id.
const trainer_creatures = [
  #(22, 36_167),
  #(22, 36_168),
  #(22, 36_447),
  #(22, 71_171),
  #(22, 41_107),
  #(51, 36_457),
  #(51, 71_172),
  #(1061, 41_115),
]

pub fn the_whole_world_database_starts_the_decoded_number_of_spawns_in_each_world_test() -> Nil {
  // A hang guard, not a result check: the deadline is the shards' 60 s
  // (`owned_test.runner_limit_ms`). The world-data part runs this test under its
  // own 450 s limit (`part_limits` in `check`), which ends a hung test and names
  // it; a test of that part over 60 s of its own time is run again alone, and fails
  // the part when it still is (`slow_milliseconds` in `check`).
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let database = world_content_support.imported_database()
  let tables = client_tables.with_content_tables()
  let key = owned_key.new_fixture_key()
  let pool =
    database_support.config(
      database_support.settings(),
      database:,
      pool_name: process.new_name("world_data_counts_pool"),
      pool_size: 1,
    )
  let before = runtime.now().monotonic_ms
  let loaded =
    client_tables.with_language_file(fn(file) {
      content.load(
        tables:,
        migrations: genesis_prime.load_migrations(),
        pool:,
        ask: asking(),
        probe: content.pool_probe,
        terrain: terrain_support.flat_reader(),
        language_file: file,
        key:,
      )
    })
  let took = runtime.now().monotonic_ms - before
  assert loaded == Ok(Nil) as "the whole world database loads"
  let rows = content_support.stored_spawns(database:)
  // The stored Turret rows (entity type 13) stand 22 creatures, each a Turret by its own
  // creation type, so the start's type, which reads the row's entity type, and the attack
  // guess's turret test, which reads the creature's creation type, name one type. The
  // 22 are counted here from the world database's own rows: 73494, a Sim-Turret,
  // is one of them with 2 rows, and the figure of 21 an earlier issue gave is not a count of
  // these ids.
  let turret_rows =
    list.filter(rows, fn(row) {
      creature_unit_type.of_entity_type(entity_type: row.entity_type)
      == Ok(creature_unit_type.Turret)
    })
  let turret_creatures =
    list.map(turret_rows, fn(row) { row.creature_id })
    |> list.unique
    |> list.sort(int.compare)
  assert list.length(turret_rows) == 241 as "241 stored Turret rows"
  assert turret_creatures
    == [
      17_075,
      17_550,
      17_714,
      18_145,
      22_137,
      25_071,
      25_993,
      26_524,
      28_041,
      29_689,
      30_752,
      32_512,
      33_464,
      35_583,
      37_094,
      40_686,
      40_688,
      45_782,
      46_317,
      46_329,
      47_666,
      73_494,
    ]
    as "on 22 creatures"
  list.each(turret_creatures, fn(creature_id) {
    let assert Ok(creature) = creature2.get(tables, Creature2Id(creature_id))
      as "a stored Turret row's creature has a Creature2 row"
    assert creature_unit_type.of_creation_type(
        creation_type: creature.creation_type_enum,
      )
      == creature_unit_type.Turret
      as {
        "Creature2 "
        <> int.to_string(creature_id)
        <> " is a Turret by its creation type"
      }
  })
  // The kill objectives' creatures that have no stored spawn in their marker's
  // world stand at its marker (`objective_spawn.place`): the rows placed, by
  // world, are the counts named in the head of this file, and the load starts the
  // selection's share of them beside the decoded stored spawns.
  let assert Ok(faction_rows) =
    content_creature_faction.rows(db: content_support.connect(database:))
    as "the creature_faction table reads"
  let assert Ok(chosen) = creature_faction.select(rows: faction_rows, tables:)
    as "the chosen factions pass the load's own check"
  let placement =
    objective_spawn.place(
      tables:,
      stored: rows,
      factions: chosen,
      kinds: spawn_support.turret_kinds(),
      kills: content_support.objective_ids(table: kill_objective.table),
      clicks: content_support.objective_ids(table: click_objective.table),
      grounds: dict.new(),
    )
  let placed = placement.rows
  assert list.count(placed, fn(row) { row.creature_id == 74_862 }) == 2
    as "the Dominion Sim-Turret has no stored row, so its 2 are placed; the Exile Sim-Turret's 2 stored rows hold it"
  let stored_worlds = spawn_support.creature_worlds(rows:)
  assert list.all(placed, fn(row) { set.contains(stored_worlds, row.world_id) })
    as "no row is placed in a world with no stored spawn"
  // The placed rows the load starts are those the selection starts of them.
  let placed_selection =
    spawn.select(
      kills: content_support.objective_ids(table: kill_objective.table),
      rows: placed,
      tables:,
      formulas: rating.formulas(tables:),
      kinds: spawn_support.turret_kinds(),
      vendor_creatures: set.new(),
      factions: chosen,
    )
  let placed_started_in = fn(world_id) {
    list.find(placed_selection.coverage, fn(world) {
      world.world_id == world_id
    })
    |> result.map(fn(world) { world.started })
    |> result.unwrap(0)
  }
  // The kill-named creatures of Friendly To All that fight on sight (`combatant.class_of`) were
  // left out as Friendly to both factions; their stored rows now start, in the worlds they stand.
  let class =
    set.from_list(
      combatant.class_of(
        tables:,
        kills: content_support.objective_ids(table: kill_objective.table),
        has_override: fn(creature2_id) {
          result.is_ok(creature_faction.chosen_of(
            factions: chosen,
            creature2_id:,
          ))
        },
      ).fighting,
    )
  let class_started_in = fn(world_id) {
    list.count(rows, fn(row) {
      row.world_id == world_id
      && creature_unit_type.of_entity_type(entity_type: row.entity_type)
      == Ok(creature_unit_type.NonPlayer)
      && set.contains(class, row.creature_id)
    })
  }
  assert list.map(
      [22, 51, 426, 870, 990, 1061, 1387, 3460, 1535, 3022],
      class_started_in,
    )
    == [26, 2, 0, 0, 0, 0, 0, 0, 0, 0]
    as "the 28 stored spawns of the 9 creatures that fight on sight and have a world database spawn"
  let unspawned =
    list.filter(set.to_list(class), fn(creature_id) {
      !list.any(rows, fn(row) { row.creature_id == creature_id })
    })
    |> list.sort(int.compare)
  let placed_class =
    list.filter(set.to_list(class), fn(creature_id) {
      list.any(placed, fn(row) { row.creature_id == creature_id })
    })
    |> list.sort(int.compare)
  assert unspawned
    == [
      8123,
      8124,
      8125,
      9799,
      12_211,
      13_714,
      16_081,
      19_378,
      34_356,
      38_019,
      38_047,
    ]
    as "the 11 creatures that fight on sight with no stored spawn"
  assert placed_class == [12_211, 13_714, 19_378]
    as "objective_spawn places 3 of them; the objectives of the other 8 name no marker (4034, 5931, 7882) or a marker in a world with no stored spawn (13100 in 1229, 14018 in 1068)"
  // The talk, use, choice and receiver stands and the checklist units start beside them: the
  // talk, use and choice stands and the checklist units in every world with a circle, the
  // receivers' in every world that holds a stored spawn.
  let stands_selection =
    spawn.select(
      kills: content_support.objective_ids(table: kill_objective.table),
      rows: list.append(placement.stand_rows, placement.checklist_rows),
      tables:,
      formulas: rating.formulas(tables:),
      kinds: spawn_support.turret_kinds(),
      vendor_creatures: set.new(),
      factions: chosen,
    )
  let stands_started_in = fn(world_id) {
    list.find(stands_selection.coverage, fn(world) {
      world.world_id == world_id
    })
    |> result.map(fn(world) { world.started })
    |> result.unwrap(0)
  }
  let worlds_with_stored_spawns = spawn_support.creature_worlds(rows:)
  assert list.count(placement.stand_rows, fn(row) {
      !set.contains(worlds_with_stored_spawns, row.world_id)
    })
    == 323
    as "the stands in worlds that hold no stored spawn are the 323 talk, use and choice stands beyond the training world; the receivers' are in worlds that hold one"
  let clicked =
    objective_spawn.place(
      tables:,
      stored: rows,
      factions: spawn_support.the_boss_is_given_233(tables:),
      kinds: spawn_support.turret_kinds(),
      kills: content_support.objective_ids(table: kill_objective.table),
      clicks: content_support.objective_ids(table: click_objective.table),
      grounds: dict.new(),
    ).click_rows
  assert list.length(clicked) == 365
    as "the click targets' rows placed in all: 349 of the click objectives, the 15 of the collect objectives' creatures that no stored row serves (14 in World 22, 1 in World 426) and Silverblade (Creature2 56800) in World 1271, which holds stored spawns"
  assert list.count(clicked, fn(row) { row.entity_type == 0 }) == 114
    as "the click rows placed as units"
  assert list.map(
      [22, 51, 426, 870, 990, 1061, 1271, 1387, 3460, 1535, 3022],
      fn(world_id) { list.count(clicked, fn(row) { row.world_id == world_id }) },
    )
    == [127, 117, 6, 0, 2, 106, 1, 3, 3, 0, 0]
    as "the click rows placed in each world"
  assert list.map(
      [22, 51, 426, 870, 990, 1061, 1387, 3460, 1535, 3022],
      fn(world_id) { dict.size(content_spawn.world(key:, world_id:).by_id) },
    )
    == [
      // The 12, 13 and 5 stored rows of taxi creatures in worlds 22, 51 and 1061 start besides the
      // stored spawns the header counts, as do the 215 stored rows with a captured health of 0:
      // 41, 66, 9, 1, 11, 86 and 1 by world, the last term of each.
      // The 7, 8 and 4 stored rows of the vendbots (Creature2 35997, 36130, 36131 and 36133 of
      // faction 219, Friendly to both), which start because the migrations store them as vendors.
      11_853
        + 7
        + 12
        + 214
        // the Canimid of migration 0191, whose other stands of this world are
        // static objects
        + 1
        // the Defend starter of migration 0201
        + 1
        // the quest people of migration 0203's standing_creature rows
        + 8
        + placed_started_in(22)
        + stands_started_in(22)
        + 40
        + 2
        + class_started_in(22)
        // the harvest nodes
        + 1001
        // the rows captured at a health of 0
        + 41,
      13_757
        // the Calmwater chanters of migration 0184, which start because their creature has a
        // creature set
        + 3
        // Acolyte Maros of migration 0195, whose two other stands are static objects of
        // world 22
        + 1
        // the rows of the creatures migration 0199's standing_creature rows name, which the
        // load starts though Friendly to both: 13 stored or placed, and 33183's stand
        + 14
        // the quest people of migration 0203's standing_creature rows
        + 51
        + 8
        + 13
        + 180
        + placed_started_in(51)
        + stands_started_in(51)
        + 27
        + 3
        + class_started_in(51)
        + 1309
        // the plants, the three Fallen Trees
        + 3
        // the rows captured at a health of 0
        + 66,
      // + 1: the Coldburrow Xenobreeder, which migration 0072 stores in World 426
      407 + 20 + placed_started_in(426) + stands_started_in(426) + 3 + 1 + 9,
      702 + placed_started_in(870) + stands_started_in(870) + 1,
      799 + placed_started_in(990) + stands_started_in(990) + 11,
      13_509
        + 4
        + 5
        + 38
        + placed_started_in(1061)
        + stands_started_in(1061)
        + 39
        // the quest people of migration 0203's standing_creature rows, Creature2 58989 twice:
        // this database holds no place's row, so it stands at two goals' markers
        + 12
        // the dust devils of Malgrave (Creature2 36581), Friendly to both, which start
        // because they throw a player (the step_on_spell table)
        + 11
        + 856
        // the rows captured at a health of 0
        + 86
        // the destructibles, the world database's 13 rows of unit type 2
        // (`world_data.destructible_spawns`)
        + 13,
      851 + placed_started_in(1387) + stands_started_in(1387) + 1,
      66 + 27 + 2 + placed_started_in(3460) + stands_started_in(3460),
      0,
      0,
    ]
    as {
      "the spawns that start in each world; the load took "
      <> int.to_string(took)
      <> " ms"
    }
  // A kill row leaves the stand-in only when its rule can fire: for each player faction its
  // quest allows (Quest2 `questPlayerFactionEnum`: 0 Exile, 1 Dominion, 2 either), a creature
  // of its reward pane starts in the world of each of its markers, stored or placed
  // (`objective_spawn.place`), and is not Friendly to that faction, so that player can
  // fight it (`0x1403ad540`; Friendly is level 8 to 10, `0x140787830`).
  let levels = faction_level.build(tables:)
  let listed = quest_log.listed_objectives(tables:)
  let started_by_world = fn(world_id) {
    list.map(dict.values(content_spawn.world(key:, world_id:).by_id), fn(one) {
      #(one.creature_id.value, one.faction_id)
    })
  }
  // A use needs no fight, so a static object can take a click: the exit objects of the
  // start zones stand as static objects.
  let stood_by_world = fn(world_id) {
    list.append(
      started_by_world(world_id),
      list.map(
        dict.values(content_spawn.world(key:, world_id:).objects),
        fn(one) { #(one.creature_id.value, one.faction_id) },
      ),
    )
  }
  let player_factions = fn(quest_id) {
    let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(quest_id))
      as "the listing quest is in the client's table"
    quest_row.allowed_factions(quest:)
  }
  let fought_by = fn(player: Int, started: List(#(Int, Int)), pane: List(Int)) {
    list.any(started, fn(one) {
      list.contains(pane, one.0)
      && !faction_level.friendly_to(levels:, player:, unit: one.1)
    })
  }
  // A click row leaves the stand-in only when its rule can fire: for each player faction its
  // quest allows, a creature or static object of its reward pane stands in the world of each
  // of its markers and the client offers that player a click on it (`activate.offers_click`, or for a
  // path-locked creature `activate.offers_click_through_own_gate`; a Hostile unit is
  // offered no use, `activate.Withheld`).
  let clicked_by = fn(player: Int, started: List(#(Int, Int)), pane: List(Int)) {
    list.any(started, fn(one) {
      let assert Ok(row) = creature2.get(tables, Creature2Id(one.0))
        as "a started creature is in the client's table"
      list.contains(pane, one.0)
      && {
        activate.offers_click(row:)
        || activate.offers_click_through_own_gate(
          activations: activate.activations(tables:),
          row:,
        )
      }
      && !faction_level.hostile(levels:, from: player, to: one.1)
    })
  }
  let unreached = fn(objective_ids, standing_in, reached_by) {
    list.filter(objective_ids, fn(objective_id) {
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
        as "the objective is in the client's table"
      let pane =
        target_group.listed_creatures(
          tables:,
          group: row.target_group_id_reward_pane,
        )
      let assert Ok(places) = dict.get(listed, objective_id)
        as "a quest lists the objective"
      let factions =
        list.flat_map(places, fn(place) { player_factions({ place.0 }.id) })
      list.any(place_objective.markers(tables:, objective: row), fn(marker) {
        let started = standing_in(marker.world_id)
        list.any(factions, fn(player) { !reached_by(player, started, pane) })
      })
    })
  }
  assert unreached(
      set.to_list(content_support.objective_ids(table: kill_objective.table)),
      started_by_world,
      fought_by,
    )
    == []
    as "every kill row has, for each faction its quest allows, a creature of its pane that starts in each world its markers are in and that faction can fight"
  assert unreached([4282, 7272, 7491, 7492], started_by_world, fought_by)
    == [4282, 7272, 7491, 7492]
    as "the four kill rows left on the stand-in have no such creature (the CI test of the table shows their creatures are Friendly to both factions)"
  assert unreached(
      set.to_list(content_support.objective_ids(table: click_objective.table)),
      stood_by_world,
      clicked_by,
    )
    == []
    as "every click row has, for each faction its quest allows, a creature of its pane that starts in each world its markers are in and that the client offers that faction a click on"
  assert unreached([13_760], stood_by_world, clicked_by) == [13_760]
    as "objective 13760 (quest 6959), left on the stand-in, has no such creature: Creature2 36601 of faction 219 is Friendly to both player factions and the selection leaves it out"
  // A NonPlayer row placed as part of a map object (`active_prop_id` not 0) never
  // moves: `spawn.tsv` holds 630 such rows of 164 creatures, and each one that
  // starts has no run speed.
  let linked_rows =
    list.filter(rows, fn(row) {
      row.entity_type == 0 && row.world_object_id != 0
    })
  assert list.length(linked_rows) == 630
    as "the world database's NonPlayer rows placed as part of a map object"
  assert list.length(
      list.unique(list.map(linked_rows, fn(row) { row.creature_id })),
    )
    == 164
    as "and their creatures"
  let started =
    list.flat_map(world.all(tables), fn(row) {
      dict.values(content_spawn.world(key:, world_id: row.id).by_id)
    })
  let linked_started =
    list.filter(started, fn(one) {
      one.unit_type == creature_unit_type.NonPlayer && one.world_object_id != 0
    })
  assert list.all(linked_started, fn(one) { one.combat.attack.run_speed == 0.0 })
    as "none of them moves"
  // Every linked row is either started or left out for one of the selection's reasons
  // (friendly to both, a service link, health 0), so the 630 are all explained.
  let linked_selection =
    world_content_support.selected(tables:, rows: linked_rows)
  assert linked_selection.refusals == []
    as "no linked row is refused, so none is missing from the count"
  let linked_started_count =
    list.fold(linked_selection.coverage, 0, fn(total, world) {
      total + world.started
    })
  let linked_left_out_count = spawn_support.left_out_in_all(
    selection: linked_selection,
    reason: _,
  )
  assert linked_started_count
    + linked_left_out_count(spawn.FriendlyToBoth)
    + linked_left_out_count(spawn.ServiceLink)
    + linked_left_out_count(spawn.Dead)
    == 630
    as "the linked rows that start, plus those left out as friendly to both, with a service link and dead, are the 630 rows"
  assert linked_started_count == list.length(linked_started)
    as "the linked rows the load starts are the ones the selection starts"
  // The rows left out in all worlds are the selection's own count over the same
  // rows and tables: the load keeps the selection's spawns and logs these.
  let selection = world_content_support.selected(tables:, rows:)
  assert list.map(
      [spawn.FriendlyToBoth, spawn.ServiceLink, spawn.Dead],
      spawn_support.left_out_in_all(selection:, reason: _),
    )
    == [5460, 0, 0]
    as "the rows left out in all worlds: Friendly to both (5510 less the 28 rows of the creatures that fight on sight, the 5 taxi rows, the 19 vendbot rows and the 3 converter rows, and 1 for Fragment Zero's Life-Overseer, whose own row is Friendly to both: this selection reads no creature_faction row of the database, and the load gives it one; and 3 for the Calmwater chanters of migration 0184, which the load starts for their creature set and this selection, which reads no sets, leaves out; and 1 for the stand of Creature2 33183 of migration 0199, which the load starts as a standing creature and this selection, which is given none, leaves out), no service link, and no row dead"
  // The world database's spawn rows (`spawn.tsv`, counted by entity type): 171
  // type 4, 4,380 type 8, 17,904 type 10, 491 type 11, 101 type 12, 241 type 13,
  // 79 type 14 and 1,178 type 32 spawns, every one passing the client's checks,
  // the 107 of types 10 and 11 whose creatures have minLevel 0 and no stats among
  // them; world 3460 holds 302 type 10, 2 type 13 and 15 type 32. Every type 13
  // and 32 spawn outside 3460 records a health above 0 and 3460's record none,
  // so none is left out as dead.
  let objects =
    list.flat_map(world.all(tables), fn(row) {
      dict.values(content_spawn.world(key:, world_id: row.id).objects)
    })
  let of_type = fn(objects: List(StaticObject), unit_type) {
    list.count(objects, fn(object) { object.unit_type == unit_type })
  }
  assert list.map(spawn.object_types, of_type(objects, _))
    == [
      171 + 11 + 31 + 4 + 3 + 6,
      // + 12: the Memory Core Fragments of migration 0199.
      4380 + 135 + 9 + 13 + 33 + 1 + 59 + 13 + 12,
      17_904
        + 71
        + 1
        + 6
        + 15
        + 312
        + 1
        + 530
        + 3
        + 2
        + 10
        + 1
        + 5
        + 82
        + 19
        + 2
        // + 4: the Caretakers of migration 0204.
        + 4,
      491 + 4 + 20,
      101,
      239 + 1,
      79 + 2 + 1 + 1 + 2 + 1 + 1 + 1,
      44,
      1178 + 23 + 2 + 8 + 37 + 44 + 17,
    ]
    as "every static spawn of the world database loads, and the click rows placed as static types (135, 71, 4, 2 and 23 of types 8, 10, 11, 14 and 32) and the collect objectives' rows (9 of type 8 and 6 of type 10) and the stands placed as static types (1 of type 10, Juro 74778, and 2 of type 32, the Dominion's two departures terminals 74772 and 74773) and the receivers placed as static types outside World 3460 (15 of type 10) and the talk, use and choice stands beyond the training world placed as static types (13 of type 8, 312 of type 10, 1 of type 13, 1 of type 14 and 8 of type 32) and the Kel Voreth exit portal and doors and the plot's exit pad the migrations seed (1 of type 14, 11 of type 4 and 1 of type 10) and the checklist units placed as static types (33 of type 8, 530 of type 10 and 37 of type 32) and the doors, exits and teleport pads of Stormtalon's Lair and the Sanctuary of the Swordmaiden (31 of type 4, 2 of type 14 and 3 of type 10) and Silverblade's click row in the Sanctuary (1 of type 8) and the 44 pads of the hidden caves migration 0124 stores (type 32) and the doors, exit and lift console of Skullcano (4 of type 4, 1 of type 14 and 1 of type 10, migration 0129) and the receiver placed at the start of that dungeon (1 of type 10) and the doors, use objects and exit of Infestation (3 of type 4, 10 of type 10 and 1 of type 14, migrations 0138 and 0139), by type, and Fragment Zero's 6 doors, Crewmate Syrus and exit (migrations 0147 and 0148), and the 59 cargo crates of type 8 and the 2 recordings and 3 panels of type 10 of Fragment Zero's bonus goals (migration 0152), and the use objects of the optional goals of the four open dungeons (82 of type 10 and 19 of type 32, migration 0169), and the 20 lifts of Grimvault (type 11, migration 0186), and the 13 quest objects of type 8 and 19 of type 10 (migration 0191), and the 2 holdout starters of type 10 (migration 0195), and the 4 Caretakers of type 10 (migration 0204)"
  let ship = dict.values(content_spawn.world(key:, world_id: 3460).objects)
  assert list.map(spawn.object_types, of_type(ship, _))
    == [0, 0, 302 + 1, 0, 0, 0, 0, 0, 15 + 3 + 2]
    as "world 3460's static objects, by type: the 3 Dominion mines placed at their markers (Creature2 73463, 73667 and 73668) and the 2 Dominion terminals are type 32 beside its 15 stored, and Juro 74778 is type 10 beside its 302"
  // The Transmat Terminals: the client's Creature2 table has 55 rows with a bind point and
  // `spawn.tsv` holds one row of entity type 19 for 44 of them, so 11 have no spawn
  // (the investigation of the bind point, a scratch Python script over both). A later
  // import that adds a spawn changes these counts.
  let bind_listing = bind_creature.listed(tables:, rows:)
  assert list.length(bind_listing.spawned) == 44
    as "the bind creatures with a spawn row of entity type 19"
  assert list.length(bind_listing.without_spawn) == 11
    as "the bind creatures with none"
  assert dict.size(bind_creature.places(tables:, rows:)) == 44
    as "one place for each bind point whose creature has a spawn row"
  assert list.all(objects, fn(object) {
    case object.unit_type {
      static_object.Creature
      | static_object.Turret
      | static_object.SimpleCollidable ->
        case object.health {
          Some(static_object.Health(value:, ..)) -> value > 0
          None -> False
        }
      static_object.Door
      | static_object.Collectible
      | static_object.Simple
      | static_object.Platform
      | static_object.Mailbox
      | static_object.InstancePortal
      | static_object.BindPoint -> True
    }
  })
    as "every type 13 and 32 object is sent a health above 0, so the client does not create it dead"
  Nil
}

pub fn the_trainers_and_the_taxi_creatures_start_and_no_row_is_a_service_link_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256,
  )
  // Of the 38 stored NonPlayer rows whose creature has a taxi node or a trainer link and no
  // quest (a scratch Python script over `spawn.tsv` and the client's Creature2 rows), 30 have a
  // taxi node and 8 a trainer link; 5 of the 30 are Friendly to both player factions. A server
  // choice (approved 2026-12-06) starts the 8 trainer rows, and a flight master starts so a
  // player can click it, so a stored row is left out as a service link only for a portal, and
  // none has one.
  let tables = client_tables.with_content_tables()
  let rows = world_content_support.stored_rows()
  let selection = world_content_support.selection()
  assert list.map(
      [spawn.FriendlyToBoth, spawn.ServiceLink, spawn.Dead],
      spawn_support.left_out_in_all(selection:, reason: _),
    )
    == [5460, 0, 0]
    as "the rows left out in all worlds: Fragment Zero's Life-Overseer, whose own row is Friendly to both and whose creature_faction row this selection does not read, and the 3 Calmwater chanters, whose creature set it does not read, and the stand of Creature2 33183, a standing creature this selection is given none of, no service link, the 5 taxi rows, the 19 vendbot rows and the 3 converter rows Friendly to both start, and no row is dead, a captured health of 0 standing at full"
  let started_all = started_in_all(selection:)
  let started =
    list.map(started_all, fn(one) { #(one.0, { one.2.creature_id }.value) })
  assert list.all(trainer_creatures, fn(trainer) {
    list.contains(started, trainer)
  })
    as "each of the 8 trainer creatures starts in its world"
  // Each stored NonPlayer row of a taxi creature with health above 0 starts.
  let started_numbers = set.from_list(list.map(started_all, fn(one) { one.1 }))
  let taxi_rows =
    list.filter(rows, fn(row) {
      let assert Ok(creature) =
        creature2.get(tables, Creature2Id(row.creature_id))
        as "a stored row's creature is in the client's table"
      row.entity_type == 0
      && row.health != Some(0.0)
      && creature.taxi_node_id != 0
    })
  assert list.length(taxi_rows) == 30
    as "30 stored rows of taxi creatures have health above 0"
  assert list.all(taxi_rows, fn(row) {
    let SpawnId(number) = row.id
    set.contains(started_numbers, number)
  })
    as "every one of them starts"
}

pub fn no_started_trainer_fights_on_sight_test() -> Nil {
  use <- owned_test.run(450_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256,
  )
  let tables = client_tables.with_content_tables()
  let selection = world_content_support.selection()
  let kill_named =
    combatant.kill_named(
      tables:,
      kills: content_support.objective_ids(table: kill_objective.table),
    )
  let trainers =
    list.filter(started_in_all(selection:), fn(one) {
      list.contains(trainer_creatures, #(one.0, { one.2.creature_id }.value))
    })
  assert list.length(trainers) == 8 as "the 8 trainer rows start"
  // Faction2Relationship 770 (166, 170) and 686 (167, 170) give faction 170 level 10 to
  // Dominion and 0 to Exile; 771 (167, 171) and 685 (166, 171) give faction 171 level 10 to
  // Exile and 0 to Dominion: each trainer is Hostile to one player faction and Friendly to
  // the other.
  let levels = faction_level.build(tables:)
  list.each(trainers, fn(trainer) {
    let unit = trainer.2
    let name = int.to_string({ unit.creature_id }.value)
    assert unit.faction_id == 170 || unit.faction_id == 171
      as { "Creature2 " <> name <> " stands with faction 170 or 171" }
    let hostile_to = fn(player) {
      faction_level.hostile(levels:, from: player, to: unit.faction_id)
    }
    let friendly_to = fn(player) {
      faction_level.friendly_to(levels:, player:, unit: unit.faction_id)
    }
    let exile = faction_level.exile_faction
    let dominion = faction_level.dominion_faction
    assert hostile_to(exile)
      && friendly_to(dominion)
      || hostile_to(dominion)
      && friendly_to(exile)
      as {
        "Creature2 "
        <> name
        <> " is Hostile to one player faction and Friendly to the other"
      }
    // What decides whether a Hostile creature aggroes is `Combat.fights` (the creature's
    // `aggro` returns at once for a creature that does not fight): a trainer has no attack row
    // of its own, so it starts no fight even for the player faction it is Hostile to.
    assert !unit.combat.fights
      as {
        "Creature2 "
        <> name
        <> " starts no fight, though it is Hostile to a player faction"
      }
    // A creature fights on sight whatever its faction says only when a kill objective names it
    // and its faction is Friendly To All (`combatant.fights_on_sight`).
    let assert Ok(creature) = creature2.get(tables, unit.creature_id)
      as "a started creature is in the client's table"
    assert !combatant.fights_on_sight(
      kill_named:,
      has_override: False,
      creature:,
    )
      as {
        "Creature2 "
        <> name
        <> " is not a kill-named creature of Friendly To All"
      }
  })
}

pub fn world_3460_visibility_index_is_19_41795_and_41803_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  // Creature2.prerequisiteIdVisibility of the creatures that start in World 3460
  // (spawn.left_out_of): Prerequisite 19 (type 250, the Exiles' base faction),
  // 41795 (type 15 on the hologram's spell 85562) and 41803 (type 43 on the
  // tutorial's quests 10527 and 10532). Prerequisites 41959 and 42962 belong to
  // creatures Friendly to both player factions, which are left out, so no unit
  // is shown or hidden by them.
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let tables = client_tables.with_content_tables()
  let rows = content_support.stored_spawns(database:)
  let selection =
    world_content_support.selected(
      tables:,
      rows: list.filter(rows, fn(row) { row.world_id == 3460 }),
    )
  assert selection.refusals == [] as "every started spawn's prerequisite loads"
  let assert Ok(index) = dict.get(selection.visibility, 3460)
    as "World 3460 has an index"
  assert list.map(index, fn(one) { prerequisite.id(one.prerequisite).value })
    == [19, 41_795, 41_803]
    as "the World 3460 index holds the prerequisites of its started spawns and sent objects"
}

/// The place a recall lands a player at, for each of the 44 bind points whose terminal the world
/// database spawns (`bind_creature.landings`): the world and the zone it names are rows of the
/// client's World and WorldZone tables, since the map the player joins is the World row's and
/// the client names the zone from the WorldZone row. A later import that adds a spawn for
/// another of the 55 terminals changes the count.
pub fn every_bind_place_names_a_world_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let tables = client_tables.with_content_tables()
  let rows = content_support.stored_spawns(database:)
  let landings = bind_creature.landings(tables:, rows:)
  assert dict.size(landings) == 44
    as "one landing for each bind point whose creature has a spawn row"
  assert list.sort(dict.keys(landings), int.compare)
    == list.sort(dict.keys(bind_creature.places(tables:, rows:)), int.compare)
    as "the landings are for the bind points that have a place, no more and no fewer"
  let without_world =
    dict.to_list(landings)
    |> list.filter(fn(entry) {
      let world_id = start_place.world_id(entry.1)
      result.is_error(world.get(tables:, id: WorldId(world_id)))
    })
    |> list.map(fn(entry) { entry.0 })
  assert without_world == []
    as "every landing's world is a row of the client's World table"
  let without_zone =
    dict.to_list(landings)
    |> list.filter(fn(entry) {
      let zone_id = start_place.world_zone_id(entry.1)
      result.is_error(world_zone.get(tables:, id: WorldZoneId(zone_id)))
    })
    |> list.map(fn(entry) { entry.0 })
  assert without_zone == []
    as "and its zone is a row of the client's WorldZone table"
}

/// The tool table's rows with what each needs of the world: its quest, the spell it is linked
/// to and the number of spawn rows, of the world database and the place files, of the
/// creatures in both the spell's cast group and the objective's pane (the pane alone where the
/// cast group is 0), in the world of the objective's marker, that the rows of the issue's table
/// name (`table_rows -- QuestObjective <id>`, `Spell4 <spell>`, `Spell4Base`, `TargetGroup`,
/// `WorldLocation2`).
fn tool_units() -> List(#(Int, Int, Int, Int)) {
  [
    #(7367, 5041, 28_447, 82),
    #(7224, 5056, 28_353, 108),
    #(7225, 5056, 28_315, 26),
    #(7854, 5367, 29_633, 23),
    #(7961, 5395, 29_724, 51),
    #(9690, 6332, 32_748, 9),
    #(7722, 5257, 29_062, 1),
    #(8855, 5881, 31_721, 17),
    #(8965, 5881, 31_721, 27),
    #(8966, 5881, 31_721, 23),
    #(8920, 5924, 31_756, 10),
    #(10_277, 6616, 34_275, 25),
    #(13_777, 7411, 39_937, 8),
    #(13_904, 5489, 40_527, 88),
    #(13_544, 7402, 39_619, 113),
    #(14_488, 8000, 41_780, 78),
    #(13_480, 6650, 39_690, 65),
    #(8753, 5825, 31_748, 16),
    #(13_987, 7782, 41_170, 32),
  ]
}

/// The tool table's rows with no unit to stand: a spell cast on the caster and no reward pane,
/// the extractor robot of quests 5887 and 5888 (`table_rows -- QuestObjective 9215 9219`).
const rows_with_no_unit = [9215, 9219]

/// The quest whose giver (Creature2 30313) has no spawn in any world, in the world database or
/// in a place file.
const ungiven_quests = [6650]

pub fn each_tool_rows_units_stand_in_the_markers_world_in_the_number_of_its_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let tables = client_tables.shared()
  let rows = content_support.stored_spawns(database:)
  let table = content_support.objective_ids(table: tool_objective.table)
  assert list.sort(set.to_list(table), int.compare)
    == list.sort(
      list.append(list.map(tool_units(), fn(row) { row.0 }), rows_with_no_unit),
      int.compare,
    )
    as "the tool table holds the 19 rows the units are counted for and the 2 with no unit"
  list.each(rows_with_no_unit, fn(objective_id) {
    let assert Ok(objective) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as { int.to_string(objective_id) <> " is a row of the client's table" }
    assert objective.target_group_id_reward_pane == 0
      as { int.to_string(objective_id) <> " has no pane, so no unit to stand" }
  })
  list.each(tool_units(), fn(expected) {
    let #(objective_id, quest_id, spell4_id, units) = expected
    let name = int.to_string(objective_id)
    let assert Ok(objective) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as { name <> " is a row of the client's table" }
    let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(spell4_id))
      as { name <> "'s spell has a Spell4 row" }
    let assert Ok(base) =
      spell4_base.get(
        tables:,
        id: Spell4BaseId(spell.spell4_base_id_base_spell),
      )
      as { name <> "'s spell has a Spell4Base row" }
    let cast_group = base.target_group_id_cast_group
    // A type 14 row without a pane counts the group its data names.
    let pane = case objective.type_, objective.target_group_id_reward_pane {
      14, 0 -> objective.data
      _, pane -> pane
    }
    let in_group = fn(group, creature_id) {
      target_group.contains(
        tables:,
        group:,
        unit: quest_support.unit_of(creature: creature_id),
      )
    }
    let pressable = fn(creature_id) {
      in_group(pane, creature_id)
      && { cast_group == 0 || in_group(cast_group, creature_id) }
    }
    let worlds =
      place_objective.markers(tables:, objective:)
      |> list.map(fn(marker) { marker.world_id })
      |> list.unique
    assert list.length(worlds) == 1
      as { name <> "'s markers are all in one world" }
    let assert [world_id] = worlds
    let stands =
      list.filter(rows, fn(row) {
        row.world_id == world_id && pressable(row.creature_id)
      })
    assert list.length(stands) >= objective.count
      as {
        name
        <> ": "
        <> int.to_string(list.length(stands))
        <> " stored units in world "
        <> int.to_string(world_id)
        <> " for a count of "
        <> int.to_string(objective.count)
      }
    assert list.length(stands) >= units
      as {
        name
        <> ": the issue's table expects at least "
        <> int.to_string(units)
        <> " units in world "
        <> int.to_string(world_id)
      }
    let givers =
      list.filter(creature2.all(tables), fn(creature) {
        list.contains(creature_quest.given_quest_ids(creature), quest_id)
      })
      |> list.map(fn(creature) { creature.id })
    let given =
      list.any(rows, fn(row) {
        row.world_id == world_id && list.contains(givers, row.creature_id)
      })
    assert given == !list.contains(ungiven_quests, quest_id)
      as {
        name
        <> ": a giver of quest "
        <> int.to_string(quest_id)
        <> " has a stored spawn in world "
        <> int.to_string(world_id)
        <> ", except for the quests named above"
      }
  })
}

pub fn the_surface_corruptions_hold_distinct_checklist_bits_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let assert Ok(folder) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder:,
    )
    as "the world database imports"
  let tables = client_tables.shared()
  // QuestObjective 13987 is a checklist of TargetGroup 4906, Creature2 39082 alone, counted
  // by a 32-bit mask of the units' checklist indexes (`0x140611680`).
  let corruptions =
    list.filter(content_support.stored_spawns(database:), fn(row) {
      row.creature_id == 39_082
    })
  assert list.length(corruptions) == 32
    as "the world database stores 32 Surface Corruptions"
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(39_082))
    as "Creature2 39082 is a row"
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: list.map(corruptions, fn(row) {
        checklist_index.Candidate(
          spawn: row.id,
          world_id: row.world_id,
          unit: spawn.shown_unit(creature:, faction_id: row.faction_id),
        )
      }),
      counted: place_count.counted_groups(tables:),
    )
  let bits = dict.values(indexes)
  assert list.all(bits, fn(bit) { bit >= 0 && bit < 32 })
    && set.size(set.from_list(bits)) == 32
    as "each of the 32 holds a bit of its own in the 32 of the mask"
}

pub fn a_station_row_names_a_tradeskill_row_or_is_listed_as_a_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256,
  )
  // Creature2 `tradeSkillIdStation` is not 0 on 43 rows: 16 name a Tradeskill id and 27 are
  // -1, the value `0x1403a0e80` reads as any station (`0x140479560.station_kind`). The
  // measure is `spawn.station_rows` over the client's Creature2 and Tradeskill rows.
  let tables = client_tables.with_content_tables()
  let measured = spawn.station_rows(tables:)
  assert measured.named_without_tradeskill == []
    as "every station row that names a tradeskill names a Tradeskill row"
  assert measured.named == 16
    as "Creature2 rows whose station column names a Tradeskill id"
  assert measured.any == 27
    as "Creature2 rows whose station column is -1, counted by the measure"
  assert measured.friendly_to_both == 32
    as "Creature2 rows with a station that no player faction may attack by their own faction's levels, with no quest and no objective link: what a spawned NonPlayer row of them leaves out as Friendly to both"
  // The world database's rows of those creatures (`spawn.tsv`, by entity type): none is a
  // NonPlayer row, so the load starts none of them and `left_out_for` drops none; the 41 rows
  // are static objects, which the load sends whatever the creature's faction.
  let stored =
    list.filter(world_content_support.stored_rows(), fn(row) {
      let assert Ok(creature) =
        creature2.get(tables, Creature2Id(row.creature_id))
        as "a stored row's creature is in the client's table"
      creature.trade_skill_id_station != 0
    })
  assert list.filter(stored, fn(row) { row.entity_type == 0 }) == []
    as "stored NonPlayer rows of a creature with a station"
  assert list.length(stored) == 41
    as "stored rows of a creature with a station, all entity types"
  assert list.all(stored, fn(row) {
    row.entity_type == 8 || row.entity_type == 10
  })
    as "every one is a static object of entity type 8 or 10"
}
