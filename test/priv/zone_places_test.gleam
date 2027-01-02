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
//// - A zone is the top WorldZone over the areas of its file's stands. Files may share one
////   in worlds of their own, as The Core lies under Grimvault's: a step is met by the units
////   of any of them. A file's world may
////   hold other zones and stored stands of the world database, so the tests read one
////   database with the places and the world database (`GENESIS_WORLD_DATA`) and run
////   where `GENESIS_WHOLE_DATA` is 1: in `./check part spawn-counts`, all in one run.
////
//// `drusera_portals` is no zone: it holds the portals of one quest chain in the two
//// capitals and the exit teleporters of two story worlds, so its stands lie under no one
//// WorldZone and no step is its own. `drusera_portals_test` checks its stands.
////
//// An entry of a list below is a case the client's data leaves unmet, with its reason; the
//// test fails when the list and the data disagree, so it cannot go stale.

import data/world/terrain_support
import genesis_prime
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/virtual_pane
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, Quest2Id, QuestObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/content
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import simplifile
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/owned_key
import support/whole_data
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
    /// The top WorldZone of its stands' areas.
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
    /// Every unit with the places.
    units: List(Row),
    /// The units with no place file: the world database's and the migrations'.
    alone: List(Row),
    /// Every stored stand, and those of the zones' files.
    stored: List(Row),
    of_zones: set.Set(Int),
    database: String,
  )
}

/// The database of the places and the world database, and what the quests ask of it,
/// built once for the tests here.
fn read() -> Read {
  database_support.once("zone_places_test.read", read_places)
}

fn read_places() -> Read {
  let world = collect.places_and_world_database()
  let collect.World(database:, tables:, factions:, kills:, clicks:, stored:) =
    world
  let with_circles = fn(stored) {
    list.append(
      stored,
      objective_spawn.rows_of(collect.placed_beside(world:, stored:)),
    )
  }
  let ids = fn(where) {
    content_support.ids(
      database:,
      sql: "select id from content.spawn where " <> where,
    )
    |> set.from_list
  }
  let among = fn(found: set.Set(Int)) {
    fn(row: Row) {
      let SpawnId(id) = row.id
      set.contains(found, id)
    }
  }
  let units = with_circles(stored)
  let of_places = ids("place <> ''")
  let alone =
    with_circles(list.filter(stored, fn(row) { !among(of_places)(row) }))
  let names =
    content_support.psql(
      database:,
      sql: "select distinct place from content.spawn where place not in ('', 'drusera_portals') and place not in (select place from content.dungeon) order by 1",
    )
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
  assert names != [] as "there is a zone"
  let zones =
    list.map(names, fn(name) {
      let stands = list.filter(stored, among(ids("place = '" <> name <> "'")))
      let worlds = list.map(stands, fn(row) { row.world_id }) |> list.unique
      let assert [root] =
        list.filter(stands, fn(row) { row.area_id != 0 })
        |> list.map(fn(row) { root_of(tables, row.area_id) })
        |> list.unique
        as { name <> ": its stands lie under one WorldZone" }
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
    units:,
    alone:,
    stored:,
    of_zones: ids("place in ('" <> string.join(names, "', '") <> "')"),
    database:,
  )
}

fn root_of(tables: table_store.Tables, zone: Int) -> Int {
  top_zone.of(top_zones: top_zone.top_zones(tables:), world_zone_id: zone)
  |> result.unwrap(zone)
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

/// The worlds of the objective's circles.
fn marked(read: Read, asked: Asked) -> List(Int) {
  list.filter_map(asked.markers, fn(marker) {
    world_location2.get(tables: read.tables, id: WorldLocation2Id(marker))
  })
  |> list.map(fn(row) { row.world_id })
  |> list.unique
}

/// The objectives of the zone's quests whose circles are in its worlds, or that have none.
fn steps(read: Read, zone: Zone) -> List(Asked) {
  list.filter(read.asked, fn(asked) {
    let assert Ok(quest) =
      quest2.get(tables: read.tables, id: Quest2Id(asked.quest_id))
    let marked = marked(read, asked)
    root_of(read.tables, quest.world_zone_id) == zone.root
    && { marked == [] || list.any(marked, list.contains(zone.worlds, _)) }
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

/// Whether the units reach the step's count, a unit by its Creature2 id.
fn met(read: Read, units: dict.Dict(Int, List(Row)), asked: Asked) -> Bool {
  let units =
    list.flat_map(asked.creatures, fn(creature) {
      dict.get(units, creature) |> result.unwrap([])
    })
  let marked = marked(read, asked)
  let near =
    list.filter(units, fn(row) {
      marked == [] || list.contains(marked, row.world_id)
    })
  case asked.ask {
    Checklist(count:) -> list.length(units) >= count
    Kill ->
      list.all(sides(read.tables, asked.quest_id), fn(side) {
        list.any(near, attackable(read, side, _))
      })
    Talk | Use -> near != []
  }
}

fn by_creature(units: List(Row)) -> dict.Dict(Int, List(Row)) {
  list.group(units, fn(row) { row.creature_id })
}

/// The steps whose count the units do not reach in the world of any file of the zone's top
/// WorldZone, each by its objective.
fn unmet(read: Read, zone: Zone) -> List(Int) {
  let worlds =
    list.filter(read.zones, fn(other) { other.root == zone.root })
    |> list.map(fn(other) { by_creature(other.units) })
  list.filter(steps(read, zone), fn(asked) {
    !list.any(worlds, met(read, _, asked))
  })
  |> list.map(fn(asked) { asked.objective_id })
}

/// The steps no unit can do, and why.
const unmet_steps: List(#(Int, String)) = [
  #(
    15_863,
    "Quest2 8833 kills units of TargetGroup 6593 (Creature2 47365, 47367, 47368 and 47370 to 47374), which no row stands",
  ),
  #(16_257, "Quest2 8993 names the client's test group"),
  #(
    16_492,
    "Quest2 9138 uses the museum display (Creature2 53803), which comes with Illium's own file",
  ),
  #(
    16_497,
    "Quest2 9141 uses the museum display (Creature2 53836), which comes with Illium's own file",
  ),
  #(
    16_498,
    "Quest2 9142 uses the museum display that stands in Thayd, met for a player: the test looks in the zone's own world alone",
  ),
  #(
    16_502,
    "Quest2 9144 uses the Primal Matrix Stabilizer Display (Creature2 53837), which its retail page places in Illium, not in Farside",
  ),
  #(
    16_503,
    "Quest2 9145 uses the Cryogenically Frozen Squirg Display (Creature2 53877), which its retail page places in Thayd, not in Farside",
  ),
  #(
    16_504,
    "Quest2 9146 uses the museum display (Creature2 53856), which comes with Illium's own file",
  ),
  #(
    16_505,
    "Quest2 9147 uses the museum display that stands in Thayd, met for a player: the test looks in the zone's own world alone",
  ),
  #(
    16_506,
    "Quest2 9148 uses the museum display that stands in Thayd, met for a player: the test looks in the zone's own world alone",
  ),
  #(17_863, "Quest2 9368 counts 8 of Creature2 57065, which no row stands"),
  #(
    18_663,
    "Quest2 9729 talks to Creature2 67338, which stands in World 1061 alone: the test looks in the zone's own world",
  ),
  #(18_690, "Quest2 9755 uses Creature2 67598, which no row stands"),
  #(
    18_709,
    "Quest2 9757 uses Creature2 67621, which stands in World 51 alone: the test looks in the zone's own world",
  ),
  #(
    19_020,
    "Quest2 9966 uses the chute (Creature2 53718), with no row in bezgelor's files",
  ),
  #(
    19_021,
    "Quest2 9967 uses the cannon (Creature2 53719), with no row in bezgelor's files",
  ),
]

pub fn every_step_of_a_zone_has_the_units_its_count_needs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let read = read()
  list.each(read.zones, fn(zone) {
    assert steps(read, zone) != [] as { zone.name <> " has steps" }
  })
  assert list.flat_map(read.zones, unmet(read, _))
    |> list.unique
    |> list.sort(int.compare)
    == list.map(unmet_steps, fn(step) { step.0 })
}

pub fn no_giver_or_receiver_of_a_zone_can_be_attacked_by_its_quests_side_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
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
/// stored twice at one point is a pair with itself; farther apart it is none, as a count of
/// one creature may stand close together.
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

/// What every test here reads.
fn needs() -> List(whole_data.Need) {
  [whole_data.client_tables(), whole_data.world_database()]
}

/// The pairs a quest's objective names both of, which stand together, and why.
const needed_pairs: List(#(#(Int, Int), String)) = [
  #(
    #(29_569, 47_671),
    "QuestObjective 10057 names both Draken Prisoners: 29569 is stored, and the server puts a 47671 at the objective's circle (WorldLocation2 22807), 3.8 from it",
  ),
  #(#(52_836, 53_001), "QuestObjective 16372 counts 5 of both"),
  #(
    #(53_477, 62_414),
    "QuestObjective 16457 names both Sous Chef Santos; the server's circles stand both",
  ),
  #(
    #(63_555, 69_694),
    "QuestObjective 18469 (Quest2 9618) names one and 18506 (Quest2 9621) the other",
  ),
  #(
    #(64_847, 69_693),
    "QuestObjective 18470 (Quest2 9618) names one and 18507 (Quest2 9621) the other",
  ),
  #(
    #(64_887, 65_056),
    "QuestObjectives 18478 and 18509 name one each, for each side's quest",
  ),
]

pub fn no_player_sees_two_units_of_one_name_at_one_place_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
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
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let read = read()
  list.each(read.zones, fn(zone) {
    assert list.filter(zone.stands, fn(row) {
        row.area_id == 0 || root_of(read.tables, row.area_id) != zone.root
      })
      == []
      as zone.name
  })
}

pub fn no_step_loses_its_units_to_a_place_file_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let read = read()
  let alone = by_creature(read.alone)
  let units = by_creature(read.units)
  assert list.filter(read.asked, fn(asked) {
      met(read, alone, asked) && !met(read, units, asked)
    })
    |> list.map(fn(asked) { asked.objective_id })
    == []
}

/// The type 32 goals of Quest2 8354 and 9016 that no creature links (TargetGroups 5385
/// to 5390 and 7907 to 7912): counted only where a creature of their reward pane has
/// a stored stand (`virtual_pane.counted`).
pub fn the_goals_a_zones_stands_open_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let read = read()
  let counted = fn(rows: List(Row)) {
    virtual_pane.counted(
      tables: read.tables,
      standing: list.map(rows, fn(row) { row.creature_id }) |> set.from_list,
      sets: creature_set.none(),
      touched: set.new(),
    )
    |> list.filter_map(fn(slot) {
      case
        list.contains([8354, 9016], slot.quest_id)
        && slot.class == virtual_pane.Counted
      {
        True -> Ok(slot.objective_id)
        False -> Error(Nil)
      }
    })
  }
  let without =
    counted(
      list.filter(read.stored, fn(row) {
        let SpawnId(id) = row.id
        !set.contains(read.of_zones, id)
      }),
    )
  let with = counted(read.stored)
  assert list.filter(with, fn(goal) { !list.contains(without, goal) })
    == [
      14_906, 14_907, 14_908, 14_909, 14_910, 14_911, 16_271, 16_273, 16_274,
      16_275,
    ]
  assert list.filter(without, fn(goal) { !list.contains(with, goal) }) == []
}

pub fn every_zone_file_was_compared_with_this_world_database_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let read = read()
  let sha =
    content_support.psql(
      database: read.database,
      sql: "select sha256 from content.content_import where file = 'spawn.tsv'",
    )
    |> string.trim
  let worlds =
    content_support.ids(
      database: read.database,
      sql: "select distinct world_id from content.spawn where source = 'world_database'",
    )
  let compared =
    list.filter(read.zones, fn(zone) {
      list.any(zone.worlds, list.contains(worlds, _))
    })
  assert compared != [] as "a zone shares a world with stored stands"
  // The portals' file is no zone's, but it stands beside the stored stands of both capitals.
  let names = ["drusera_portals", ..list.map(compared, fn(zone) { zone.name })]
  list.each(names, fn(name) {
    let assert Ok(text) = simplifile.read("priv/places/" <> name <> ".sql")
      as name
    assert string.contains(text, "\n-- compared with spawn.tsv " <> sha <> "\n")
      as { name <> " was compared with another world database" }
  })
}

pub fn every_place_loads_beside_the_world_database_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.real_ground(), ..needs()])
  let read = read()
  let pool =
    database_support.config(
      database_support.settings(),
      database: read.database,
      pool_name: process.new_name("zone_places_load_pool"),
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

pub fn the_dominions_field_holds_twenty_bodies_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  let world = collect.places_and_world_database()
  // Goal 14394 counts 14 dead Corrupted Cankertails (Creature2 39197). Areas 4223 and 2082
  // are its field; Jabbithole's page dead-corrupted-cankertail-53 sees the places.
  let assert Ok(goal) =
    quest_objective.get(tables: world.tables, id: QuestObjectiveId(14_394))
  assert goal.count == 14
  let bodies =
    list.filter(world.stored, fn(row) {
      row.creature_id == 39_197 && list.contains([2082, 4223], row.area_id)
    })
  assert list.length(bodies) == 20
  assert list.length(list.unique(list.map(bodies, fn(row) { #(row.x, row.z) })))
    == 20
}
