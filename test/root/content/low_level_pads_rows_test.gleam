//// The creatures that stand for a quest goal (migrations 0199 and 0203), the fragments of 0199
//// and the goals beside its pads, over the whole world database with every place's rows, the
//// rows the load places at the goals' markers and the client's whole tables. Expected values
//// come from these places.
//// - The quest people of the three open worlds (`quest_people`): the Creature2 ids the talk and
////   cast goals name, each with the world and the number of stored or placed units.
//// - TargetGroup 4163, the group of the talk checklist 8209 of quest 5544: Creature2 24358 to
////   24362.
//// - The world database's rows of Creature2 30808, 31721, 32970, 32971 and 32975: their places
////   and facings.
//// - `WorldLocation2` 25322: where goal 12712 places 32994, facing as the marker does.
//// - `WorldLocation2` 25498, entry of QuestDirection 168: where 33183 stands, by migration 0199.
//// - Jabbithole's page "Memory Core Fragment" and the floor of room 3 of Exo-Lab A37 (the
////   client's room files, -1230.71): the fragments, by migration 0199.
//// - `checklist_index`: the index of a unit that is a checklist's target, which saved progress
////   is read by.

import envoy
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/standing_creature
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/cave_entrance
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/standing_creature as content_standing_creature
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/result
import gleam/set
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/whole_data
import support/world_content_support
import tools/import_world_data
import tools/owned_test
import unitest

/// The from markers of migration 0199's 32 pad rows: 16 pads and the 16 at their landings.
const new_pads = [
  16_000, 16_051, 18_545, 18_762, 19_426, 20_521, 20_522, 20_523, 24_935, 24_936,
  24_937, 24_938, 25_080, 25_081, 25_082, 25_083, 25_084, 25_326, 25_383, 25_453,
  25_464, 25_763, 25_764, 26_540, 26_552, 26_555, 38_355, 38_356, 38_357, 41_154,
  41_717, 41_718,
]

/// The creatures of migration 0199's rows, which stand for the quests of levels 8 to 17.
const low_level_people = [30_808, 31_721, 32_970, 32_971, 32_975, 32_994, 33_183]

/// The quest people and targets of the three open worlds: each creature, its world and its
/// units.
const quest_people = [
  #(13_663, 22, 1),
  #(13_809, 22, 1),
  #(13_993, 22, 1),
  #(30_224, 22, 1),
  #(39_374, 22, 1),
  #(48_657, 22, 1),
  #(58_572, 22, 1),
  #(71_582, 22, 1),
  #(24_119, 51, 1),
  #(24_120, 51, 1),
  #(24_121, 51, 1),
  #(24_122, 51, 1),
  #(24_358, 51, 1),
  #(24_359, 51, 1),
  #(24_360, 51, 1),
  #(24_361, 51, 1),
  #(24_362, 51, 1),
  #(24_376, 51, 1),
  #(26_210, 51, 1),
  #(26_286, 51, 16),
  #(26_717, 51, 1),
  #(31_054, 51, 20),
  #(33_720, 51, 1),
  #(33_887, 51, 1),
  #(35_625, 51, 1),
  #(34_727, 1061, 1),
  #(37_790, 1061, 1),
  #(41_796, 1061, 1),
  #(42_418, 1061, 1),
  #(47_030, 1061, 1),
  #(51_479, 1061, 1),
  #(58_989, 1061, 1),
  #(62_404, 1061, 1),
  #(62_418, 1061, 1),
  #(63_359, 1061, 1),
  #(70_251, 1061, 1),
]

/// What the selections over the same rows found: with the standing creatures of the stored
/// rows, with those of migration 0199 alone, and with none.
type Measured {
  Measured(
    tables: table_store.Tables,
    sets: creature_set.Sets,
    standing: spawn.Selection,
    low_level_standing: spawn.Selection,
    none_standing: spawn.Selection,
  )
}

/// A database with the whole world database imported and no place's rows deleted: what the
/// server's load reads, which takes no place's record.
fn whole_database() -> String {
  database_support.once("low_level_pads_database", fn() {
    imported(database_support.new_database(on: database_support.shared()))
  })
}

/// The database with the whole world database imported into it.
fn imported(database: String) -> String {
  let assert Ok(world_data) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw GENESIS_WORLD_DATA"
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: world_data,
    )
    as "the world database imports"
  database
}

fn measured() -> Measured {
  database_support.once("low_level_pads_measured", fn() {
    // Every place's stored rows stand too, as on a server.
    let database =
      imported(
        database_support.new_database_with_places(on: database_support.shared()),
      )
    let db = content_support.connect(database:)
    let tables = client_tables.with_content_tables()
    let assert Ok(set_rows) = content_creature_set.rows(db)
    let assert Ok(sets) = creature_set.select(rows: set_rows, tables:)
    let assert Ok(faction_rows) = content_creature_faction.rows(db)
    let factions = creature_faction.taken_of(rows: faction_rows, tables:)
    let assert Ok(vendor_rows) = content_vendor.vendor_rows(db)
    let vendor_creatures =
      set.from_list(
        list.map(vendor_rows, fn(row) { Creature2Id(row.creature_id) }),
      )
    let assert Ok(standing_rows) = content_standing_creature.rows(db)
    let assert Ok(standing_creatures) =
      standing_creature.select(rows: standing_rows, tables:)
    let kills = content_support.objective_ids(table: kill_objective.table)
    let clicks = content_support.objective_ids(table: click_objective.table)
    let stored = content_support.stored_spawns(database:)
    let placed =
      objective_spawn.place(
        tables:,
        stored:,
        factions:,
        kinds: spawn_support.kinds(),
        kills:,
        clicks:,
        grounds: dict.new(),
      )
    let rows = list.append(stored, objective_spawn.rows_of(placed))
    let formulas = rating.formulas(tables:)
    let select = fn(standing_creatures) {
      spawn.select_routed(
        rows:,
        tables:,
        kills:,
        formulas:,
        kinds: spawn_support.kinds(),
        factions:,
        sets:,
        vendor_creatures:,
        standing_creatures:,
        bound_of: spawn.no_bound,
        grounds: dict.new(),
      )
    }
    Measured(
      tables:,
      sets:,
      standing: select(standing_creatures),
      low_level_standing: select(set.from_list(low_level_people)),
      none_standing: select(set.new()),
    )
  })
}

/// Every unit of the selection by its spawn row.
fn started(selection: spawn.Selection) -> Dict(SpawnId, creature_spawn.Spawn) {
  spawn_support.started_spawns(selection)
  |> list.map(fn(one) { #(one.id, one) })
  |> dict.from_list
}

/// The units that start only with the standing creatures.
fn added(measured: Measured) -> List(creature_spawn.Spawn) {
  let before = started(measured.none_standing)
  started(measured.standing)
  |> dict.filter(fn(id, _) { !dict.has_key(before, id) })
  |> dict.values
}

/// The units of the creature that start, each as its x, y, z to 0.1 m and its yaw to 0.001.
fn stands_of(
  measured: Measured,
  creature: Int,
) -> List(#(Float, Float, Float, Float)) {
  dict.values(started(measured.standing))
  |> list.filter(fn(one) { one.creature_id.value == creature })
  |> list.map(fn(one) {
    #(
      float.to_precision(start_place.x(one.place), 1),
      float.to_precision(start_place.y(one.place), 1),
      float.to_precision(start_place.z(one.place), 1),
      float.to_precision(start_place.facing(one.place).yaw, 3),
    )
  })
  |> list.sort(fn(a, b) {
    float.compare(a.0, b.0) |> order.break_tie(float.compare(a.2, b.2))
  })
}

fn needs() -> List(whole_data.Need) {
  [
    whole_data.client_tables(),
    whole_data.world_content(),
    whole_data.spawn_file_pin(),
  ]
}

pub fn the_stored_standing_creatures_are_these_test() -> Nil {
  // deadline: the import and two selections over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let listed =
    added(measured())
    |> list.map(fn(one) {
      #(one.creature_id.value, start_place.world_id(one.place))
    })
    |> list.fold(dict.new(), fn(counts, key) {
      dict.upsert(counts, key, fn(held) { option.unwrap(held, 0) + 1 })
    })
    |> dict.to_list
    |> list.map(fn(entry) {
      let #(#(creature, world), units) = entry
      #(creature, world, units)
    })
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  let low_level = [
    #(30_808, 51, 6),
    #(31_721, 51, 3),
    #(32_970, 51, 1),
    #(32_971, 51, 1),
    #(32_975, 51, 1),
    #(32_994, 51, 1),
    #(33_183, 51, 1),
  ]
  assert listed
    == list.sort(list.append(low_level, quest_people), fn(a, b) {
      int.compare(a.0, b.0)
    })
    as "the creature, its world and how many units start only as standing"
}

/// Every unit of the creature the selection starts.
fn units_of(
  selection: spawn.Selection,
  creature: Int,
) -> List(creature_spawn.Spawn) {
  dict.values(started(selection))
  |> list.filter(fn(one) { one.creature_id.value == creature })
}

pub fn the_quest_people_of_the_open_worlds_start_test() -> Nil {
  // deadline: the import and three selections over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let measured = measured()
  assert list.length(quest_people) == 36 as "the setup: every quest person"
  list.each(quest_people, fn(person) {
    let #(creature, world, units) = person
    let name = "Creature2 " <> int.to_string(creature)
    let found = units_of(measured.standing, creature)
    assert list.map(found, fn(one) { start_place.world_id(one.place) })
      == list.repeat(world, units)
      as name
    assert units_of(measured.none_standing, creature) == []
      as { name <> " stands by no other rule, so not twice" }
    assert list.all(found, fn(one) {
      !one.combat.attackable.exile && !one.combat.attackable.dominion
    })
      as { name <> " is no player's target" }
  })
}

pub fn the_five_targets_of_the_checklist_stand_together_test() -> Nil {
  // deadline: the import and three selections over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let measured = measured()
  let bits =
    list.flat_map([24_358, 24_359, 24_360, 24_361, 24_362], fn(creature) {
      list.map(units_of(measured.standing, creature), fn(one) {
        one.checklist_index
      })
    })
  assert list.length(bits) == 5 as "one unit of each of the five"
  assert list.length(list.unique(bits)) == 5 as "five different bits"
}

pub fn the_whole_world_loads_with_the_goals_creatures_and_refuses_nothing_test() -> Nil {
  // deadline: the import and the server's load over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let database = whole_database()
  // The load asserts inside that it refuses no row, and hands back the database it read.
  let content = world_content_support.world_content_over(database:)
  assert content.database == database
}

pub fn no_stored_unit_changes_its_checklist_index_by_the_goals_creatures_test() -> Nil {
  // deadline: the import and three selections over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let measured = measured()
  let candidates = fn(selection: spawn.Selection) {
    let candidate = fn(id, place, creature_id, faction_id) {
      let assert Ok(row) = creature2.get(measured.tables, creature_id)
      spawn.checklist_candidate(
        spawn_id: id,
        world_id: start_place.world_id(place),
        creature: row,
        faction_id:,
        sets: measured.sets,
      )
    }
    list.append(
      dict.values(started(selection))
        |> list.map(fn(one) {
          candidate(one.id, one.place, one.creature_id, one.faction_id)
        }),
      dict.values(selection.worlds)
        |> list.flat_map(fn(world) { dict.values(world.objects) })
        |> list.map(fn(one) {
          candidate(one.id, one.place, one.creature_id, one.faction_id)
        }),
    )
    |> list.sort(fn(a, b) {
      let spawn_id.SpawnId(one) = a.spawn
      let spawn_id.SpawnId(other) = b.spawn
      int.compare(one, other)
    })
  }
  let indexes = fn(selection) {
    checklist_index.assign(
      tables: measured.tables,
      candidates: candidates(selection),
    )
  }
  let with_them = indexes(measured.standing)
  assert added(measured) != [] as "the setup: the standing creatures add units"
  let moved = fn(before) {
    dict.to_list(indexes(before))
    |> list.filter(fn(entry) { dict.get(with_them, entry.0) != Ok(entry.1) })
  }
  assert moved(measured.none_standing) == []
    as "a unit that stood before keeps its index"
  assert moved(measured.low_level_standing) == []
    as "a unit that stood before the quest people keeps its index"
  let checklists = fn(selection) {
    checklist_index.checklists(
      tables: measured.tables,
      candidates: candidates(selection),
    )
  }
  let before = checklists(measured.low_level_standing)
  let gained =
    checklists(measured.standing)
    |> list.filter(fn(checklist) { !list.contains(before, checklist) })
    |> list.map(fn(checklist) { checklist.counter })
  assert gained
    == [checklist_index.QuestCounter(quest_id: 5544, objective_id: 8209)]
    as "only the checklist of quest 5544 gains units"
}

pub fn celestions_quest_people_stand_at_their_places_test() -> Nil {
  // deadline: the import and two selections over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let measured = measured()
  let subjects = stands_of(measured, 30_808)
  assert list.map(subjects, fn(stand) { stand.3 }) |> list.sort(float.compare)
    == [-2.592, -2.504, -0.464, -0.02, 0.0, 1.921]
    as "Creature2 30808: the six stored rows"
  assert list.any(subjects, fn(stand) {
    #(stand.0, stand.1, stand.2) == #(1688.8, -911.6, -1871.2)
  })
  assert stands_of(measured, 31_721)
    == [
      #(1697.5, -911.0, -1858.4, 0.074),
      #(1706.1, -911.0, -1858.9, 0.843),
      #(1706.9, -911.0, -1869.0, 2.375),
    ]
    as "Creature2 31721"
  assert stands_of(measured, 32_970) == [#(2147.9, -922.3, -1981.9, -3.142)]
    as "Creature2 32970"
  assert stands_of(measured, 32_971) == [#(2199.6, -855.1, -2039.2, 1.381)]
    as "Creature2 32971"
  assert stands_of(measured, 32_975) == [#(2147.9, -882.4, -1928.4, 0.8)]
    as "Creature2 32975"
  let assert Ok(marker) =
    world_location2.get(tables: measured.tables, id: WorldLocation2Id(25_322))
  let assert Ok(marker) = start_place.of_row(row: marker)
  assert stands_of(measured, 32_994)
    == [
      #(
        2627.9,
        -951.9,
        -1723.7,
        float.to_precision(start_place.facing(marker).yaw, 3),
      ),
    ]
    as "Creature2 32994, at its goal's marker"
  assert stands_of(measured, 33_183) == [#(2810.4, -1303.3, -1478.7, 3.142)]
    as "Creature2 33183"
}

pub fn the_memory_core_fragments_stand_on_the_floor_of_their_room_test() -> Nil {
  // deadline: the import and two selections over every stored row
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  // The fragments are objects of the Simple type, which the selection sends beside its units.
  let fragments =
    dict.values(measured().standing.worlds)
    |> list.flat_map(fn(world) { dict.values(world.objects) })
    |> list.filter(fn(one) { one.creature_id.value == 33_847 })
  assert list.map(fragments, fn(one) {
      #(
        float.round(start_place.x(one.place)),
        float.round(start_place.z(one.place)),
      )
    })
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    == [
      #(-5294, 462),
      #(-5283, 440),
      #(-5282, 398),
      #(-5279, 472),
      #(-5274, 469),
      #(-5273, 449),
      #(-5271, 490),
      #(-5264, 418),
      #(-5259, 470),
      #(-5251, 456),
      #(-5240, 464),
      #(-5227, 476),
    ]
  assert list.all(fragments, fn(one) {
    start_place.world_id(one.place) == 22
    && float.absolute_value(start_place.y(one.place) +. 1230.71) <. 0.3
  })
}

pub fn the_place_goals_with_a_marker_on_a_new_pad_are_these_test() -> Nil {
  // deadline: every quest goal of the client's tables against 32 pads
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.with_content_tables()
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    cave_entrance.teleporter_rows(content_support.connect(database:))
    as "the load's query runs"
  let pads =
    list.filter_map(rows, fn(row) {
      case list.contains(new_pads, row.from_world_location2_id) {
        True ->
          world_location2.get(
            tables:,
            id: WorldLocation2Id(row.from_world_location2_id),
          )
          |> result.replace_error(Nil)
        False -> Error(Nil)
      }
    })
  assert list.length(pads) == 32 as "the setup: every new pad is stored"
  let on_a_pad =
    quest_objective.all(tables)
    |> list.filter(fn(objective) { objective.type_ == 22 })
    |> list.filter(fn(objective) {
      place_objective.markers(tables:, objective:)
      |> list.any(fn(marker) {
        list.any(pads, fn(pad) {
          let across = marker.position0 -. pad.position0
          let up = marker.position1 -. pad.position1
          let along = marker.position2 -. pad.position2
          marker.world_id == pad.world_id
          && across *. across +. up *. up +. along *. along <=. 4.0
        })
      })
    })
    |> list.map(fn(objective) { objective.id })
    |> list.sort(int.compare)
  assert on_a_pad == [12_971, 12_974]
}
