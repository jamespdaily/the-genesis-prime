//// The zones: the place files (`priv/places`) with no `dungeon` row, which hold the
//// stored stands of an open-world zone. Each test takes every zone there is, so a new
//// zone is held to them by its file alone. Expected values are the client's tables:
////
//// - A step is a quest objective that names creatures (`zone_quests.asked`). A checklist
////   counts different units (`0x140550c50`), and a kill needs a unit the quest's side can
////   attack (`Faction2Relationship`, `0x1403ad540`).
//// - A unit is a stored stand, or one the server places at a circle for a step no stand
////   serves (`objective_spawn.place`).
//// - `Creature2.prerequisiteIdVisibility` hides a row from a player, so two rows of a name
////   that hide from each other are not seen together.
////
//// The tests hold only a zone that is the one zone of its world and whose world holds
//// no stored stand but the place file's: a second WorldZone in the world fails them,
//// and a stand stored before the file is not compared with it.
////
//// An entry of a list below is a case the client's data leaves unmet, with its reason; the
//// test fails when the list and the data disagree, so it cannot go stale.

import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, Quest2Id, WorldLocation2Id, WorldZoneId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/order
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import tools/import_zone/zone_quests.{type Asked, Checklist, Kill, Talk, Use}
import tools/owned_test
import tools/retail_zone_match
import unitest

/// A zone's stored stands and every unit of the worlds they are in.
type Zone {
  Zone(
    name: String,
    stands: List(Row),
    /// The stored stands and the units the server places at circles.
    units: List(Row),
    worlds: List(Int),
    /// The WorldZone over every area of the worlds' WorldLocation2 rows.
    root: Int,
  )
}

type Read {
  Read(
    tables: table_store.Tables,
    zones: List(Zone),
    asked: List(Asked),
    factions: creature_faction.Factions,
    levels: faction_level.Levels,
  )
}

/// Every zone of a database that holds the places, and what its quests ask, built once
/// for the tests here.
fn read() -> Read {
  database_support.once("zone_places_test.read", read_places)
}

fn read_places() -> Read {
  let shared = database_support.shared()
  let database = database_support.new_database_with_places(on: shared)
  let tables = client_tables.with_content_tables()
  let stored = content_support.stored_spawns(database:)
  let assert Ok(rows) =
    content_creature_faction.rows(db: content_support.connect(database:))
    as "the creature_faction rows read back"
  let assert Ok(factions) = creature_faction.select(rows:, tables:)
  let kills =
    content_support.objective_ids_in(database:, table: kill_objective.table)
  let clicks =
    content_support.objective_ids_in(database:, table: click_objective.table)
  let placed =
    objective_spawn.place(
      tables:,
      stored:,
      factions:,
      kinds: spawn_support.turret_kinds(),
      kills:,
      clicks:,
      grounds: dict.new(),
    )
  let units = list.append(stored, objective_spawn.rows_of(placed))
  let names =
    content_support.psql(
      database:,
      sql: "select distinct place from content.spawn where place <> '' and place not in (select place from content.dungeon) order by 1",
    )
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
  assert names != [] as "there is a zone"
  let zones =
    list.map(names, fn(name) {
      let ids =
        content_support.ids(
          database:,
          sql: "select id from content.spawn where place = '" <> name <> "'",
        )
        |> set.from_list
      let stands =
        list.filter(stored, fn(row) {
          let SpawnId(id) = row.id
          set.contains(ids, id)
        })
      let worlds = list.map(stands, fn(row) { row.world_id }) |> list.unique
      let assert [root] =
        world_location2.all(tables)
        |> list.filter(fn(row) {
          list.contains(worlds, row.world_id) && row.world_zone_id != 0
        })
        |> list.map(fn(row) { root_of(tables, row.world_zone_id) })
        |> list.unique
        as { name <> ": its worlds lie under one WorldZone" }
      Zone(
        name:,
        stands:,
        units: list.filter(units, fn(row) {
          list.contains(worlds, row.world_id)
        }),
        worlds:,
        root:,
      )
    })
  Read(
    tables:,
    zones:,
    asked: zone_quests.asked(tables:, kills:, clicks:),
    factions:,
    levels: faction_level.build(tables:),
  )
}

fn root_of(tables: table_store.Tables, zone: Int) -> Int {
  case world_zone.get(tables:, id: WorldZoneId(zone)) {
    Ok(row) ->
      case row.parent_zone_id {
        0 -> zone
        parent -> root_of(tables, parent)
      }
    Error(Nil) -> zone
  }
}

/// The player factions the quest is for.
fn sides(tables: table_store.Tables, quest_id: Int) -> List(Int) {
  let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(quest_id))
  case quest.quest_player_faction_enum {
    0 -> [faction_level.exile_faction]
    1 -> [faction_level.dominion_faction]
    _ -> [faction_level.exile_faction, faction_level.dominion_faction]
  }
}

/// The objectives of the zone's quests whose circles are in its worlds, or that have none.
fn steps(read: Read, zone: Zone) -> List(#(Asked, List(Int))) {
  list.filter_map(read.asked, fn(asked) {
    let assert Ok(quest) =
      quest2.get(tables: read.tables, id: Quest2Id(asked.quest_id))
    let marked =
      list.filter_map(asked.markers, fn(marker) {
        world_location2.get(tables: read.tables, id: WorldLocation2Id(marker))
      })
      |> list.map(fn(row) { row.world_id })
      |> list.unique
    case
      root_of(read.tables, quest.world_zone_id) == zone.root,
      marked == [] || list.any(marked, list.contains(zone.worlds, _))
    {
      True, True -> Ok(#(asked, marked))
      _, _ -> Error(Nil)
    }
  })
}

fn attackable(read: Read, side: Int, row: Row) -> Bool {
  faction_level.attackable_by(
    levels: read.levels,
    player: side,
    unit: creature_faction.faction_for(
      factions: read.factions,
      creature2_id: row.creature_id,
      own: row.faction_id,
    ),
  )
}

/// The steps whose count the units do not reach, each by its objective.
fn unmet(read: Read, zone: Zone) -> List(Int) {
  list.filter_map(steps(read, zone), fn(entry) {
    let #(asked, marked) = entry
    let units =
      list.filter(zone.units, fn(row) {
        list.contains(asked.creatures, row.creature_id)
      })
    let near =
      list.filter(units, fn(row) {
        marked == [] || list.contains(marked, row.world_id)
      })
    let met = case asked.ask {
      Checklist(count:) -> list.length(units) >= count
      Kill ->
        list.all(sides(read.tables, asked.quest_id), fn(side) {
          list.any(near, attackable(read, side, _))
        })
      Talk | Use -> near != []
    }
    case met {
      True -> Error(Nil)
      False -> Ok(asked.objective_id)
    }
  })
  |> list.unique
  |> list.sort(int.compare)
}

/// The steps no unit can do, and why.
const unmet_steps: List(#(Int, String)) = [
  #(
    16_502,
    "Quest2 9144 uses the Primal Matrix Stabilizer Display (Creature2 53837), which its retail page places in Illium, not in Farside",
  ),
  #(
    16_503,
    "Quest2 9145 uses the Cryogenically Frozen Squirg Display (Creature2 53877), which its retail page places in Thayd, not in Farside",
  ),
]

pub fn every_step_of_a_zone_has_the_units_its_count_needs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let read = read()
  list.each(read.zones, fn(zone) {
    assert steps(read, zone) != [] as { zone.name <> " has steps" }
  })
  assert list.flat_map(read.zones, unmet(read, _))
    == list.map(unmet_steps, fn(step) { step.0 })
}

pub fn no_giver_or_receiver_of_a_zone_can_be_attacked_by_its_quests_side_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let read = read()
  let wrong =
    list.flat_map(read.zones, fn(zone) {
      list.flat_map(zone.stands, fn(row) {
        let assert Ok(creature) =
          creature2.get(tables: read.tables, id: Creature2Id(row.creature_id))
        let quests =
          creature_quest.quest_ids(creature)
          |> list.filter(fn(quest_id) { quest_id != 0 })
        list.flat_map(quests, fn(quest_id) {
          case quest2.get(tables: read.tables, id: Quest2Id(quest_id)) {
            Error(Nil) -> []
            Ok(quest) ->
              case root_of(read.tables, quest.world_zone_id) == zone.root {
                False -> []
                True ->
                  sides(read.tables, quest_id)
                  |> list.filter(attackable(read, _, row))
                  |> list.map(fn(side) { #(row.creature_id, quest_id, side) })
              }
          }
        })
      })
    })
    |> list.unique
  assert wrong == []
}

/// Two creature rows of a name that stand too near each other and that one player sees:
/// within 4 units where both fight (`CreationTypeEnum` 0), else within 3. A creature
/// stored twice at one point is a pair with itself.
fn doubles(
  read: Read,
  zone: Zone,
  name: fn(Int) -> String,
) -> List(#(Int, Int)) {
  let hidden = fn(creature) {
    let assert Ok(row) =
      creature2.get(tables: read.tables, id: Creature2Id(creature))
    row.prerequisite_id_visibility
  }
  let by_name = list.group(zone.units, fn(row) { name(row.creature_id) })
  let fights = fn(creature) {
    kill_objective.fights(tables: read.tables, creature_id: creature)
  }
  let squared = fn(one: Row, other: Row) {
    let east = one.x -. other.x
    let up = one.y -. other.y
    let south = one.z -. other.z
    east *. east +. up *. up +. south *. south
  }
  let twice =
    list.group(zone.stands, fn(row) { row.creature_id })
    |> dict.values
    |> list.flat_map(fn(stands) {
      list.combination_pairs(stands)
      |> list.filter(fn(pair) { squared(pair.0, pair.1) <=. 0.01 })
      |> list.map(fn(pair) { #(pair.0.creature_id, pair.0.creature_id) })
    })
  list.flat_map(zone.stands, fn(stand) {
    let assert Ok(others) = dict.get(by_name, name(stand.creature_id))
    list.filter_map(others, fn(other) {
      let near =
        squared(stand, other)
        <=. case fights(stand.creature_id) && fights(other.creature_id) {
          True -> 16.0
          False -> 9.0
        }
      let apart =
        hidden(stand.creature_id) != 0
        && hidden(other.creature_id) != 0
        && hidden(stand.creature_id) != hidden(other.creature_id)
      case stand.creature_id != other.creature_id && near && !apart {
        True ->
          Ok(#(
            int.min(stand.creature_id, other.creature_id),
            int.max(stand.creature_id, other.creature_id),
          ))
        False -> Error(Nil)
      }
    })
  })
  |> list.append(twice)
  |> list.unique
}

/// The pairs a quest's objective names both of, which stand together, and why.
const needed_pairs: List(#(#(Int, Int), String)) = [
  #(
    #(29_569, 47_671),
    "QuestObjective 10057 names both Draken Prisoners: 29569 is stored, and the server puts a 47671 at the objective's circle (WorldLocation2 22807), 3.8 from it",
  ),
]

pub fn no_player_sees_two_units_of_one_name_at_one_place_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let read = read()
  client_tables.with_language_file(fn(path) {
    let assert Ok(language) = language_file.read_file(file: path)
      as "the client's texts"
    let name = fn(creature) {
      let assert Ok(row) =
        creature2.get(tables: read.tables, id: Creature2Id(creature))
      case
        language_file.text(file: language, text_id: row.localized_text_id_name)
      {
        Ok(Some(text)) -> retail_zone_match.plain_name(text) |> string.lowercase
        _ -> int.to_string(creature)
      }
    }
    assert list.flat_map(read.zones, doubles(read, _, name))
      |> list.sort(fn(a, b) {
        order.break_tie(int.compare(a.0, b.0), int.compare(a.1, b.1))
      })
      == list.map(needed_pairs, fn(pair) { pair.0 })
  })
}

pub fn every_stand_of_a_zone_has_an_area_of_that_zone_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let read = read()
  list.each(read.zones, fn(zone) {
    assert list.filter(zone.stands, fn(row) {
        row.area_id == 0 || root_of(read.tables, row.area_id) != zone.root
      })
      == []
      as zone.name
  })
}
