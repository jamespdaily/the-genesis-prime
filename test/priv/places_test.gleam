//// The place files (`priv/places`), one for each place, which hold the place's content whole
//// and are edited in place, and which `scripts/data/apply_migrations.sh` puts in. Each test
//// takes every file there is, so a new place is held to them by its file alone. Expected
//// values come from these places.
////
//// - A place file replaces its place: its rows go in from nothing each time and go when the
////   file goes (the script's header).
//// - A place's rows load as the server loads them, over the client's tables and its ground.
//// - The order of a place's goals is its own rows' steps, and what a goal asks is its
////   PublicEventObjective row's: the walk reads both and states no creature, count or place
////   of its own.
////
//// - The Core (World 1982): quest 8356's consoles stand at the markers its QuestDirection
////   489 names in WorldZone 2306, and Drusera at its receiver marker (WorldLocation2 33902),
////   each facing as the marker does.
////
//// - A door is unit type 4 (`opcode.0x262.type_data`), which stays shut with no rule.
////
//// The walk goes over the steps alone, so it takes no bonus goal. It does not follow a goal
//// a walking creature does or a watched spell loses, and fails on one in a step: the first
//// place with such a step also changes this walk. It shows
//// that every goal can be done with what stands then, not that the place is in the order
//// the client has: two teams swapped, two goals in the wrong order or a boss that stands from
//// an earlier goal all pass it.

import data/world/terrain_support
import genesis_prime
import genesis_prime/data/gap.{Entry}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/table/id.{
  PublicEventObjectiveId, Quest2Id, QuestObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event as event_table
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, type Goal, AfterGoals, AfterUse, Arrived, Counted, Named,
  PropDoor, Unhit, Used, UsedOf, Walked,
}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{type State, Dead, UsedUnit} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_unit_type
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/public_event/news.{type News}
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/pair
import gleam/set.{type Set}
import gleam/string
import shared/creature/spawn_support
import simplifile
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support.{type Shared}
import support/dungeon_walk_support as walk
import support/fixture_tables
import support/owned_key
import support/place_support
import support/public_event_support as news_of
import tools/coverage/gaps
import tools/coverage/place_gaps
import tools/owned_test
import unitest

/// The files share one database, so a place costs the test one run of the script.
pub fn every_place_file_applies_twice_and_leaves_nothing_behind_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let names = database_support.place_names()
  assert names != [] as "there is a place"
  let database = database_support.new_database(on: shared)
  let without = content_rows(shared, database)
  let apply = fn(arguments) {
    let assert Ok(printed) =
      database_support.migrate(with: shared.settings, database:, arguments:)
      as { string.join(arguments, " ") <> " applied" }
    string.split(printed, "\n")
    |> list.filter(string.starts_with(_, "applying "))
  }
  list.each(names, fn(name) {
    assert apply(["--place", name]) == ["applying place/" <> name]
  })
  assert places_of(database) == names as "each file made its place"
  let applied = content_rows(shared, database)
  // As a migration leaves the records, so each file goes in over its own rows.
  content_support.change(
    database:,
    sql: "update migration.schema_migration set sha256 = repeat('0', 64) where name like 'place/%'",
  )
  assert apply([]) == list.map(names, string.append("applying place/", _))
  assert content_rows(shared, database) == applied
    as "every file goes in again to the same rows"
  let assert Ok(_) =
    database_support.apply_in_copy(
      shared:,
      database:,
      migrations: [],
      places: Some([]),
      arguments: [],
    )
    as "every place removed"
  assert content_rows(shared, database) == without
    as "the places removed leave every content table as it was"
}

/// Each content table with a digest of its rows, the numbers the database gives left out,
/// and a spawn's number where `spawn_stat` names it.
fn content_rows(shared: Shared, database: String) -> String {
  database_support.printed(
    shared:,
    database:,
    query: "select t.table_name || ' ' || md5(query_to_xml(format("
      <> "'select (to_jsonb(one_row) - %L::text[])::text as line from content.%I one_row order by 1', "
      <> "array(select c.column_name::text from information_schema.columns c where c.table_schema = 'content' and c.table_name = t.table_name and (c.is_identity = 'YES' or c.column_default like 'nextval(%' or (c.table_name = 'spawn_stat' and c.column_name = 'spawn_id'))), "
      <> "t.table_name), false, false, '')::text) "
      <> "from information_schema.tables t where t.table_schema = 'content' and t.table_type = 'BASE TABLE' order by 1",
  )
}

pub fn the_six_consoles_stand_at_their_directions_markers_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let tables = fixture_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let assert Ok(goal) =
    quest_objective.get(tables:, id: QuestObjectiveId(15_195))
  // Direction 489 names the pads on the way too, so the consoles' are those in The Core.
  let markers =
    place_count.places(tables:, objective: goal)
    |> list.filter(fn(marker) { marker.world_zone_id == 2306 })
  assert list.length(markers) == 6 as "the setup: the direction's six consoles"
  let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(8356))
  let assert Ok(receiver) =
    world_location2.get(
      tables:,
      id: WorldLocation2Id(quest.world_location2_id_receiver),
    )
  let expected =
    list.append(list.map(markers, pair.new(42_552, _)), [#(41_756, receiver)])
    |> list.map(fn(one) {
      let #(creature_id, marker) = one
      let assert Ok(place) = start_place.of_row(row: marker)
      stand(
        creature_id:,
        world_id: marker.world_id,
        area_id: marker.world_zone_id,
        x: start_place.x(place),
        y: start_place.y(place),
        z: start_place.z(place),
        yaw: start_place.facing(place).yaw,
      )
    })
  let stood =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.world_id == receiver.world_id })
    |> list.map(fn(row) {
      stand(
        creature_id: row.creature_id,
        world_id: row.world_id,
        area_id: row.area_id,
        x: row.x,
        y: row.y,
        z: row.z,
        yaw: row.rotation_x,
      )
    })
  assert list.sort(stood, string.compare) == list.sort(expected, string.compare)
}

/// A stand as one line, its place to the decimetre and its facing to a hundredth.
fn stand(
  creature_id creature_id: Int,
  world_id world_id: Int,
  area_id area_id: Int,
  x x: Float,
  y y: Float,
  z z: Float,
  yaw yaw: Float,
) -> String {
  string.join(
    list.append(list.map([creature_id, world_id, area_id], int.to_string), [
      int.to_string(float.round(x *. 10.0)),
      int.to_string(float.round(y *. 10.0)),
      int.to_string(float.round(z *. 10.0)),
      int.to_string(float.round(yaw *. 100.0)),
    ]),
    " ",
  )
}

/// The desert plants of Farside (World 1421) stand where the retail record saw them
/// (Jabbithole: 35 usable places of the Prickly Cactus, 44 of the Valo Alera), of which at
/// least the quest's 20 of each in WorldZone 2029, Arid Sands. The cacti at (3991, -1370)
/// and (4000, -1375) have a cave floor about 340 below the ground: `dungeon_scan.py floors`
/// gives -937.40 and -940.22 for the ground.
pub fn the_desert_plants_stand_in_the_arid_sands_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let plants =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) {
      row.world_id == 1421
      && { row.creature_id == 38_681 || row.creature_id == 38_682 }
    })
  assert list.all(plants, fn(row) { row.entity_type == 5 })
    as "each is a harvest node"
  let selection =
    spawn_support.selection_of(
      tables: character_tables.content_tables(),
      rows: plants,
      kinds: spawn_support.kinds(),
      sets: creature_set.none(),
    )
  let assert Ok(farside) = dict.get(selection.worlds, 1421) as "they start"
  assert list.count(dict.values(farside.by_id), fn(spawn) {
      spawn.unit_type == creature_unit_type.Plant
    })
    == 79
    as "the load starts every one as a plant"
  list.each([#(38_681, 35), #(38_682, 44)], fn(plant) {
    let #(creature_id, places) = plant
    let stands = list.filter(plants, fn(row) { row.creature_id == creature_id })
    assert list.length(stands) == places
    assert list.count(stands, fn(row) { row.area_id == 2029 }) >= 20
      as "the quest's twenty stand in the Arid Sands"
  })
  list.each([#(3991.0, -1370.0, -9374), #(4000.0, -1375.0, -9402)], fn(high) {
    let #(x, z, decimetres) = high
    let assert [cactus] =
      list.filter(plants, fn(row) { row.x == x && row.z == z })
      as "one cactus stands there"
    assert float.round(cactus.y *. 10.0) == decimetres as "on the ground"
  })
}

pub fn every_place_loads_over_the_clients_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  let shared = database_support.shared()
  let database = database_support.new_database_with_places(on: shared)
  assert places_of(database) != [] as "there is a place"
  assert places_of(database) == database_support.place_names()
    as "each file made its place"
  let pool =
    database_support.config(
      database_support.settings(),
      database:,
      pool_name: process.new_name("places_load_pool"),
      pool_size: 1,
    )
  client_tables.with_language_file(fn(language_file) {
    assert content.load(
        tables: client_tables.with_content_tables(),
        migrations: list.append(
          genesis_prime.load_migrations(),
          genesis_prime.load_places(),
        ),
        pool:,
        ask: content_support.asking(),
        probe: content.pool_probe,
        terrain: content_terrain.folder_reader(terrain_support.real_folder()),
        language_file:,
        key: owned_key.new_fixture_key(),
      )
      == Ok(Nil)
  })
}

pub fn the_gauntlet_and_outpost_m13_hold_their_quest_goals_test() -> Nil {
  use <- owned_test.run(60_000)
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  // QuestObjective 19343 (Quest2 10125), 19357 and 19358 (10132); a row with no opening goal
  // counts at the win, and each event is the one of its place's own dungeon.
  assert content_support.psql(
      database:,
      sql: "select d.place, q.quest2_id, q.objective_id, q.event_id, coalesce(q.opens_goal_id::text, 'win') from content.dungeon_quest_goal q join content.dungeon_event e using (event_id) join content.dungeon d using (world_id) where q.quest2_id in (10125, 10132) order by 1, 2, 3",
    )
    == string.join(
      [
        "outpost_m13|10125|19343|108|win",
        "the_gauntlet|10132|19357|446|1837",
        "the_gauntlet|10132|19358|446|win",
      ],
      "\n",
    )
}

/// The places whose rows the database holds, by name, from every content table that marks
/// a row's place: a place of events has no stand.
fn places_of(database: String) -> List(String) {
  let lines = fn(sql) {
    content_support.psql(database:, sql:)
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
  }
  lines(
    "select table_name from information_schema.columns where table_schema = 'content' and column_name = 'place' order by 1",
  )
  |> list.map(fn(table) {
    "select place from content." <> table <> " where place <> ''"
  })
  |> string.join(" union ")
  |> string.append(" order by 1")
  |> lines
}

pub fn every_place_goes_from_its_first_goal_to_its_end_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let shared = database_support.shared()
  let database = database_support.new_database_with_places(on: shared)
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: client_tables.with_content_tables(),
    )
  let worlds =
    content_support.ids(
      database:,
      sql: "select world_id from content.dungeon where place <> '' order by 1",
    )
  assert worlds != [] as "there is a place"
  let assert Ok(rows) =
    content_creature_faction.rows(db: content_support.connect(database:))
    as "the creature_faction rows read back"
  let assert Ok(factions) = creature_faction.select(rows:, tables:)
  let spawns = content_support.stored_spawns(database:)
  list.each(worlds, fn(world_id) {
    let stored =
      content_support.units_of_world(rows: spawns, tables:, world_id:)
    let records =
      list.filter(dungeon_event.all(tables:), fn(record) {
        let assert Ok(event) = event_table.get(tables:, id: record.event_id)
          as "the client's row of the event"
        event.world_id == world_id
      })
    assert records != [] as { "an event of " <> int.to_string(world_id) }
    list.each(records, fn(record) {
      walked(
        Place(
          world_id:,
          tables:,
          factions:,
          levels: faction_level.of(tables:),
          stored: list.index_map(stored, fn(unit, index) { #(index + 1, unit) }),
        ),
        record,
      )
    })
  })
}

pub fn every_door_of_a_place_has_a_rule_that_can_open_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: client_tables.with_content_tables(),
    )
  let worlds =
    content_support.ids(
      database:,
      sql: "select world_id from content.dungeon where place <> '' order by 1",
    )
  assert worlds != [] as "there is a place"
  let spawns = content_support.stored_spawns(database:)
  list.each(worlds, fn(world_id) {
    let stands = list.filter(spawns, fn(row) { row.world_id == world_id })
    let stored = list.filter(stands, fn(row) { row.entity_type == 4 })
    let records =
      list.filter(dungeon_event.all(tables:), fn(record) {
        let assert Ok(event) = event_table.get(tables:, id: record.event_id)
          as "the client's row of the event"
        event.world_id == world_id
      })
    let rules = list.flat_map(records, fn(record) { record.doors })
    let rules_door = fn(rule: dungeon_event.Door, row: Row) {
      rule.creature.value == row.creature_id
      && case dungeon_event.prop_of(rule) {
        None -> True
        Some(prop) -> prop == row.world_object_id
      }
    }
    list.each(stored, fn(row) {
      assert list.any(rules, rules_door(_, row))
        as {
          "World "
          <> int.to_string(world_id)
          <> ": no rule for the door of prop "
          <> int.to_string(row.world_object_id)
        }
    })
    list.each(rules, fn(rule) {
      let why = #(world_id, rule.creature.value, dungeon_event.prop_of(rule))
      assert #(why, list.any(stored, rules_door(rule, _))) == #(why, True)
    })
    list.each(records, fn(record) {
      let steps =
        list.map(record.steps, fn(step) {
          list.map(step, fn(goal) { goal.objective })
        })
      list.each(record.doors, fn(rule) {
        let why = #(world_id, rule.creature.value, dungeon_event.prop_of(rule))
        let opens = case rule {
          dungeon_event.Door(opened_by: goals, ..)
          | PropDoor(opens: AfterGoals(goals), ..) ->
            goals == [] || list.contains(steps, goals)
          PropDoor(opens: AfterUse(used), ..) ->
            list.any(stands, fn(row) { row.creature_id == used.value })
        }
        assert #(why, opens) == #(why, True)
      })
    })
  })
}

/// What the walk of one place's event reads.
type Place {
  Place(
    world_id: Int,
    tables: table_store.Tables,
    factions: creature_faction.Factions,
    levels: faction_level.Levels,
    /// Each stored unit of the world with a spawn's number of its own.
    stored: List(#(Int, target_group.Unit)),
  )
}

/// The run as far as the walk has taken it: what the one player was told, and the stored
/// units that are dead, by their numbers.
type Run {
  Run(state: State, told: List(#(UnitAddress, News)), dead: Set(Int))
}

/// The event of the record from its first goal to its end, won: each goal of a step is done
/// alone from the step's start, a kill once by each side, and then the step's goals together.
fn walked(place: Place, record: DungeonEvent) -> Nil {
  let state =
    events.new(
      tables: place.tables,
      events: public_event.of_world(
        tables: place.tables,
        world_id: place.world_id,
      ),
      records: [],
      stored: news_of.stored(list.map(place.stored, fn(one) { one.1 })),
      found: set.new(),
    )
  let run =
    taken(Run(state:, told: [], dead: set.new()), [
      news_of.loaded(1, stands_at(place, 0.0, 0.0)),
    ])
  let exile = faction_level.exile_faction
  let end =
    list.fold(record.steps, run, fn(run, step) {
      list.each(step, fn(goal) {
        let PublicEventObjectiveId(number) = goal.objective
        let sides = case goal {
          Counted(..) | Named(..) -> [exile, faction_level.dominion_faction]
          UsedOf(..) | Used(..) | Arrived(..) | Walked(..) | Unhit(..) -> [
            exile,
          ]
        }
        list.each(sides, fn(side) {
          let why = #(place.world_id, number, side)
          let assert Ok(before) = walk.stands(run.told, number)
          assert #(why, before.0) == #(why, Active)
          let assert Ok(after) =
            walk.stands(done(place, run, goal, side).told, number)
          assert #(why, after.0) == #(why, Succeeded)
        })
      })
      list.fold(step, run, fn(run, goal) { done(place, run, goal, exile) })
    })
  assert list.filter_map(end.told, fn(one) {
      case one.1 {
        news.Ended(end:) -> Ok(end.won)
        _ -> Error(Nil)
      }
    })
    == [True]
    as { "the event of " <> int.to_string(place.world_id) <> " ends, won" }
}

/// The run after the inputs, with what each of them told.
fn taken(run: Run, inputs: List(events.Input)) -> Run {
  use run, input <- list.fold(inputs, run)
  let #(state, told) = news_of.run_at_once(run.state, [input])
  Run(..run, state:, told: list.append(run.told, told))
}

fn stands_at(place: Place, x: Float, z: Float) {
  place_support.at(world_id: place.world_id, world_zone_id: 1, x:, y: 0.0, z:)
}

/// The run after the goal is done with the units that stand now: those it counts killed, by a
/// player of the faction `side`, or used, or the player at its marker and back.
fn done(place: Place, run: Run, goal: Goal, side: Int) -> Run {
  let assert Ok(row) =
    public_event_objective.get(tables: place.tables, id: goal.objective)
    as "the client's row of the goal"
  let standing =
    list.filter(place.stored, fn(one) {
      !set.contains(run.dead, one.0)
      && !events.held(state: run.state, unit: one.1, spawn: SpawnId(one.0))
    })
  case goal {
    Counted(..) -> {
      let targets =
        target_group.load(
          group: row.object_id,
          rows: target_group.rows_of(tables: place.tables),
        )
      killed(place, run, standing, side, target_group.holds(targets, _))
    }
    Named(creatures:, ..) ->
      killed(place, run, standing, side, fn(unit) {
        list.any(creatures, fn(one) { one.creature == unit.creature_id })
      })
    Used(..) -> {
      let targets =
        target_group.load(
          group: row.object_id,
          rows: target_group.rows_of(tables: place.tables),
        )
      used(run, standing, target_group.holds(targets, _))
    }
    UsedOf(creatures:, ..) ->
      used(run, standing, fn(unit) {
        list.contains(creatures, unit.creature_id)
      })
    Arrived(place: held_at, ..) -> {
      let marker =
        public_event.anchor(
          tables: place.tables,
          place: dungeon_event.arrival_location(row:, place: held_at),
        )
      taken(run, [
        news_of.moved(1, stands_at(place, marker.x, marker.z)),
        news_of.moved(1, stands_at(place, 0.0, 0.0)),
      ])
    }
    Walked(..) | Unhit(..) ->
      panic as "the shared walk does not follow a walking creature's goal or a watched spell's"
  }
}

/// The run after every standing unit the goal counts, and a player of the faction `side` can
/// attack, has died.
fn killed(
  place: Place,
  run: Run,
  standing: List(#(Int, target_group.Unit)),
  side: Int,
  counts: fn(target_group.Unit) -> Bool,
) -> Run {
  let dead =
    list.filter(standing, fn(one) {
      counts(one.1)
      && faction_level.attackable_by(
        levels: place.levels,
        player: side,
        unit: creature_faction.faction_for(
          factions: place.factions,
          creature2_id: one.1.creature_id.value,
          own: one.1.faction_id.value,
        ),
      )
    })
    |> list.fold(run.dead, fn(dead, one) { set.insert(dead, one.0) })
  let units =
    list.filter_map(place.stored, fn(one) {
      case set.contains(dead, one.0) {
        True -> Ok(one.1)
        False -> Error(Nil)
      }
    })
  taken(Run(..run, dead:), [Dead(units)])
}

/// The run after each standing unit the goal counts was used.
fn used(
  run: Run,
  standing: List(#(Int, target_group.Unit)),
  counts: fn(target_group.Unit) -> Bool,
) -> Run {
  let uses =
    list.filter(standing, fn(one) { counts(one.1) })
    |> list.index_map(fn(one, index) {
      UsedUnit(spawn: SpawnId(one.0), unit: one.1, index:)
    })
  taken(run, uses)
}

pub fn the_gap_lines_of_a_place_reach_the_coverage_measure_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["coverage", "gaps"])
  assert place_gaps.sentences(
      "-- Gap: a door is shut\n-- a reason\n  ('x'),\n-- Gap: a cart stands\n",
    )
    == ["a door is shut", "a cart stands"]
  assert place_gaps.area("algoroc_events.sql") == "Algoroc events"
  assert place_gaps.area("the_core.sql") == "Dungeons"
  let written =
    list.flat_map(database_support.place_names(), fn(name) {
      let assert Ok(text) =
        simplifile.read(database_support.places_folder <> "/" <> name <> ".sql")
        as name
      use line <- list.filter_map(string.split(text, "\n"))
      case line {
        "-- Gap: " <> sentence ->
          Ok(Entry(area: place_gaps.area(name <> ".sql"), missing: sentence))
        _ -> Error(Nil)
      }
    })
  assert written != [] as "the place files state their gaps"
  let registry = gaps.registry()
  list.each(written, fn(entry) {
    assert list.contains(registry, entry) as entry.missing
  })
  assert list.any(place_gaps.gaps(), fn(entry) {
    string.contains(entry.missing, "saved quest")
  })
    as "the gap of every place that no one file states"
}

/// One of the six primal crystals of Farside: the goal of quest 7728 or 7729 it serves; the
/// creature a player breaks and where bezgelor 3211739ae stands it (its
/// creature_spawns_jabbithole.json, heights of retail sightings); the creature a player sees
/// with its Creature2 faction; and the crystal the client's map holds, a prop of the 'PROp'
/// records of World 1421's area files (id, position, rotation quaternion y and z, x being 0),
/// typed in here: the test does not read the client's map again.
type Crystal {
  Crystal(
    goal_id: Int,
    broken: Int,
    broken_at: #(Float, Float, Float),
    seen: Int,
    faction: Int,
    prop_id: Int,
    prop_at: #(Float, Float, Float),
    turn_y: Float,
    turn_z: Float,
  )
}

const crystals = [
  Crystal(
    14_080,
    38_425,
    #(1194.0, -960.5, -1397.0),
    38_448,
    988,
    2_326_637,
    #(1194.412, -964.472, -1397.695),
    0.0,
    -0.050424,
  ),
  Crystal(
    14_081,
    38_425,
    #(1202.0, -964.5, -1672.0),
    38_448,
    988,
    2_326_636,
    #(1201.898, -966.025, -1672.776),
    0.0,
    0.0,
  ),
  Crystal(
    14_088,
    38_445,
    #(1096.0, -957.5, -1505.0),
    38_449,
    988,
    2_326_638,
    #(1096.705, -960.624, -1506.068),
    0.0,
    0.0,
  ),
  Crystal(
    14_091,
    38_445,
    #(1095.0, -958.5, -1585.0),
    38_449,
    988,
    2_326_633,
    #(1095.455, -959.52, -1585.313),
    0.078942,
    0.0,
  ),
  Crystal(
    14_090,
    38_446,
    #(1013.0, -947.5, -1469.0),
    38_450,
    219,
    2_326_639,
    #(1014.161, -951.382, -1470.019),
    -0.03177,
    0.0,
  ),
  Crystal(
    14_092,
    38_446,
    #(1025.0, -948.5, -1623.0),
    38_450,
    219,
    2_326_634,
    #(1025.495, -949.397, -1623.166),
    0.0,
    -0.01349,
  ),
]

/// The display of DisplayGroup 29030, the visual creatures' (38448 to 38450): the model of the
/// map's crystal prop. The broken creatures' display 21526 is an invisible model.
const visual_display = 26_848

pub fn the_six_crystals_stand_on_the_clients_floor_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let tables = fixture_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let stands =
    stands_of(database:, creatures: list.map(crystals, fn(one) { one.broken }))
  assert list.length(stands) == 6 as "two stands of each crystal"
  list.each(crystals, fn(crystal) {
    let stand =
      stand_at(stands:, creature_id: crystal.broken, place: crystal.broken_at)
    assert stand.entity_type == 5 as "a harvest node"
    assert_by_the_marker(tables:, goal_id: crystal.goal_id, stand:)
  })
  assert sources_of(database:, creatures: "38425, 38445, 38446") == "bezgelor"
}

pub fn the_crystals_visual_creatures_stand_with_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let tables = fixture_tables.shared()
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let stands =
    stands_of(database:, creatures: list.map(crystals, fn(one) { one.seen }))
  assert list.length(stands) == 6 as "one at each crystal"
  list.each(crystals, fn(crystal) {
    let stand =
      stand_at(stands:, creature_id: crystal.seen, place: crystal.prop_at)
    assert stand.entity_type == 10 as "a static object"
    assert stand.world_object_id == crystal.prop_id as "bound to the map's prop"
    assert stand.display_info_id == visual_display as "the crystal's model"
    assert stand.faction_id == crystal.faction
      && stand.base_faction_id == crystal.faction
    let turned =
      start_place.facing_of_quaternion(
        x: 0.0,
        y: crystal.turn_y,
        z: crystal.turn_z,
        w: w_of(crystal),
      )
    assert near(stand.rotation_x, turned.yaw, within: 0.001)
      && near(stand.rotation_y, turned.pitch, within: 0.001)
      && near(stand.rotation_z, turned.roll, within: 0.001)
      as "turned as the prop is"
    assert_by_the_marker(tables:, goal_id: crystal.goal_id, stand:)
  })
  assert sources_of(database:, creatures: "38448, 38449, 38450") == "client"
}

/// The w of the prop's quaternion, whose x is 0 and whose length is 1.
fn w_of(crystal: Crystal) -> Float {
  let assert Ok(w) =
    float.square_root(
      1.0
      -. crystal.turn_y
      *. crystal.turn_y
      -. crystal.turn_z
      *. crystal.turn_z,
    )
  w
}

fn stands_of(
  database database: String,
  creatures creatures: List(Int),
) -> List(Row) {
  list.filter(content_support.stored_spawns(database:), fn(row) {
    row.world_id == 1421 && list.contains(creatures, row.creature_id)
  })
}

/// The one stand of the creature within a centimetre of the place.
fn stand_at(
  stands stands: List(Row),
  creature_id creature_id: Int,
  place place: #(Float, Float, Float),
) -> Row {
  let assert [stand] =
    list.filter(stands, fn(row) {
      row.creature_id == creature_id
      && near(row.x, place.0, within: 0.01)
      && near(row.y, place.1, within: 0.01)
      && near(row.z, place.2, within: 0.01)
    })
    as {
      "one stand of Creature2 "
      <> int.to_string(creature_id)
      <> " at x "
      <> float.to_string(place.0)
    }
  stand
}

/// The stand lies within 1 of the goal's marker (QuestObjective.worldLocationsIdIndicator00)
/// along x and along z, in its zone: the marker names which crystal is which goal's.
fn assert_by_the_marker(
  tables tables: table_store.Tables,
  goal_id goal_id: Int,
  stand stand: Row,
) -> Nil {
  let assert Ok(goal) =
    quest_objective.get(tables:, id: QuestObjectiveId(goal_id))
  let assert Ok(marker) =
    world_location2.get(
      tables:,
      id: WorldLocation2Id(goal.world_locations_id_indicator00),
    )
  assert stand.area_id == marker.world_zone_id
    && near(stand.x, marker.position0, within: 1.0)
    && near(stand.z, marker.position2, within: 1.0)
    as { "by the marker of goal " <> int.to_string(goal_id) }
}

fn near(one: Float, other: Float, within within: Float) -> Bool {
  float.absolute_value(one -. other) <. within
}

fn sources_of(
  database database: String,
  creatures creatures: String,
) -> String {
  database_support.printed(
    shared: database_support.shared(),
    database:,
    query: "select distinct source from content.spawn where creature_id in ("
      <> creatures
      <> ")",
  )
}

// ---- Exo-Lab XC42 (World 1833) ----

/// The lab's stands: the Creature2 row, and the place whose height is the floor of the
/// client's models there (`scripts/data/dungeon_scan.py floors 1833`), typed in here: the
/// test does not read the client's map again. Which retail sightings are used is a guess.
const lab_stands = [
  #(36_265, 18.0, -0.08, -10.0),
  #(36_606, 119.0, -9.55, 190.0),
  #(35_924, -154.0, 8.12, 100.0),
  #(35_924, 16.0, -0.85, 135.0),
  #(35_925, -137.0, 8.13, 141.0),
  #(35_925, -165.0, 7.76, 119.0),
  #(35_925, -20.0, -0.85, 123.0),
  #(35_925, -15.0, -0.85, 120.0),
  #(35_925, 112.0, -9.5, 128.0),
  #(35_925, 117.0, -9.5, 139.0),
  #(35_927, -160.0, 7.76, 126.0),
  #(35_927, 44.0, -3.16, 120.0),
  #(35_927, 50.0, -4.68, 126.0),
  #(35_927, 22.0, -0.85, 82.0),
  #(35_927, 11.0, -0.85, 90.0),
  #(35_926, -130.0, 8.12, 142.0),
  #(35_926, -22.0, -0.53, 115.0),
  #(35_926, 113.0, -9.5, 147.0),
  #(35_928, -170.0, 7.76, 122.0),
  #(35_928, 92.0, -9.12, 124.0),
  #(35_928, 116.0, -8.39, 164.0),
]

/// Every stand of the database with every place file applied.
fn placed_stands() -> List(Row) {
  database_support.new_database_with_places(on: database_support.shared())
  |> content_support.stored_spawns(database: _)
}

pub fn the_lab_stands_on_the_clients_floors_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let tables = fixture_tables.shared()
  let stands = list.filter(placed_stands(), fn(row) { row.world_id == 1833 })
  assert list.length(stands) == list.length(lab_stands)
    as "the lab holds its 21 stands"
  list.each(lab_stands, fn(expected) {
    let #(creature_id, x, floor, z) = expected
    let assert [stand] =
      list.filter(stands, fn(row) {
        row.creature_id == creature_id
        && float.absolute_value(row.x -. x) <. 0.5
        && float.absolute_value(row.z -. z) <. 0.5
      })
      as { "one stand of Creature2 " <> int.to_string(creature_id) }
    assert float.absolute_value(stand.y -. floor) <=. 0.5
      as { "on its floor: Creature2 " <> int.to_string(creature_id) }
    assert list.contains(
      top_zone.chain(tables:, world_zone_id: stand.area_id),
      1978,
    )
      as {
        "in a zone of Exo-Lab XC42: Creature2 " <> int.to_string(creature_id)
      }
  })
}

pub fn the_way_to_kevo_holds_the_eight_constructs_of_7384_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let tables = fixture_tables.shared()
  let assert Ok(goal) =
    quest_objective.get(tables:, id: QuestObjectiveId(13_771))
  let constructs = target_group.listed_creatures(tables:, group: goal.data)
  // WorldZone 4237 is the east room, which the way from the landing to Kevo does not cross.
  let on_the_way =
    placed_stands()
    |> list.filter(fn(row) {
      row.world_id == 1833
      && row.area_id != 4237
      && list.contains(constructs, row.creature_id)
    })
  assert goal.count == 8 as "the setup: the goal's eight"
  assert list.length(on_the_way) >= goal.count
    as "a player on the way to Kevo passes enough constructs"
}

pub fn kevo_and_the_constructs_stand_only_in_the_lab_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let tables = fixture_tables.shared()
  let cube =
    list.flat_map([8888, 4491], target_group.listed_creatures(tables:, group: _))
  assert list.length(cube) == 6 as "the setup: Kevo and the five constructs"
  let enclave_world =
    list.filter(placed_stands(), fn(row) { row.world_id == 1061 })
  assert enclave_world != [] as "the setup: Malgrave's stands are loaded"
  assert list.filter(enclave_world, fn(row) {
      list.contains(cube, row.creature_id)
    })
    |> list.map(fn(row) { row.creature_id })
    == []
    as "none of them stands in World 1061"
}
