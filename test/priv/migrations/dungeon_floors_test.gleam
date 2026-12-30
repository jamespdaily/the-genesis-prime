//// The stored creatures, use object and exit of Fragment Zero (World 3180), and the units of the
//// optional goals of Stormtalon's Lair (382), Skullcano (1263), the Sanctuary of the
//// Swordmaiden (1271) and the Ruins of Kel Voreth (1336), against the floors of the client's
//// files. Expected values come from these places.
//// - `test/fixture/stored_floors.tsv`: each one's ground and floor, and whether a walk
////   from the world's arrival place reaches it, with the airlocks' iris doors open
////   (`scripts/data/stored_floors.py`, over the client's area, layout, structure and model
////   files). A structure triangle is solid when its flags have bit 0x2
////   (`structure_file.collision_flags`). For a unit of a dungeon's goal the walk starts at the
////   dungeon's start and at the places its pads carry a player to, with the stored doors open,
////   and then at each stored creature of no goal's kind that it has not reached, as Kel
////   Voreth's way in is shut to it, so "reached" there does not show a way from its start. A
////   floor as near as the unit's use reaches (`Creature2.activateSpellMaxRange`) counts as
////   reached, and one within 4 of a creature that is fought, a marked guess.
//// - A stored creature within 2 of the ground starts on it (`spawn_ground.started_place`);
////   the wings lie 50 to 220 under the ground, so a creature there keeps its stored height.
//// - An object starts at its stored height (`spawn_ground.grounded`).

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/spawn_ground
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/content_support
import support/database_support
import support/place_support
import support/route_world_data
import tools/owned_test

/// A creature's row of the list: the ground and the floor at its place, and whether the
/// walk reaches the floor.
type Floor {
  Floor(ground: Result(Float, Nil), height: Float, reached: Bool)
}

/// The list's rows by spawn. Each creature has a floor: a 'none' floor fails the reading.
fn floors() -> Dict(Int, Floor) {
  let assert Ok(text) = simplifile.read("test/fixture/stored_floors.tsv")
    as "the list is committed"
  let assert [_header, ..lines] = string.split(string.trim_end(text), "\n")
  list.map(lines, fn(line) {
    let assert [_world, spawn, _x, _z, ground, height, _model, reached] =
      string.split(line, "\t")
      as line
    let ground = case ground {
      "none" -> Error(Nil)
      read -> Ok(route_world_data.number(read))
    }
    #(
      route_world_data.whole(spawn),
      Floor(ground, route_world_data.number(height), reached == "yes"),
    )
  })
  |> dict.from_list
}

fn place_of(row: spawn.Row) -> Place {
  place_support.at(
    world_id: row.world_id,
    world_zone_id: row.area_id,
    x: row.x,
    y: row.y,
    z: row.z,
  )
}

pub fn each_stored_creature_of_fragment_zero_stands_on_a_floor_a_walk_reaches_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let rows =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.world_id == 3180 })
  // Entity type 4 is a door, which stands at its prop's place.
  let standing = list.filter(rows, fn(row) { row.entity_type != 4 })
  assert list.map(standing, fn(row) { row.entity_type })
    |> list.unique
    |> list.sort(int.compare)
    == [0, 8, 10, 14]
    as "the world stores creatures, the cargo crates a player collects, use objects and an exit"
  let floors = floors()
  let units = spawn_ground.units(places: list.map(rows, place_of))
  list.each(standing, fn(row) {
    let SpawnId(number) = row.id
    let why =
      "spawn "
      <> int.to_string(number)
      <> " of Creature2 "
      <> int.to_string(row.creature_id)
    let assert Ok(floor) = dict.get(floors, number) as why
    assert floor.reached as why
    let started = case row.entity_type {
      // Entity type 0 is a creature.
      0 ->
        spawn_ground.started_place(
          height: fn(_, _) {
            case floor.ground {
              Ok(ground) -> Ok(ground)
              Error(Nil) -> Error(terrain.NoFile)
            }
          },
          units:,
          place: place_of(row),
          world_object_id: row.world_object_id,
        )
      _ -> place_of(row)
    }
    assert float.loosely_equals(
      start_place.y(started),
      floor.height,
      tolerating: 0.05,
    )
      as why
  })
}

/// The creatures whose units finish the optional goals that uses and these deaths finish, by
/// World, among them the Pell, Spirits and Slave stored before.
const goal_creatures = [
  #(382, [17_191, 24_307, 24_314, 34_697, 36_758, 36_796, 36_862]),
  #(1263, [24_675, 24_679, 24_680, 25_230]),
  #(1271, [28_774, 29_198, 29_222, 29_254, 29_266, 29_303, 43_171, 43_173]),
  #(1336, [32_621, 33_155, 33_302, 33_334]),
]

pub fn each_unit_of_a_dungeons_goal_stands_on_a_floor_a_walk_reaches_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let rows =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) {
      case list.key_find(goal_creatures, row.world_id) {
        Ok(creatures) -> list.contains(creatures, row.creature_id)
        Error(Nil) -> False
      }
    })
  // 185 units of the goals and the 17 of these creatures stored before.
  assert list.length(rows) == 202
  let floors = floors()
  list.each(rows, fn(row) {
    let SpawnId(number) = row.id
    let why =
      "spawn "
      <> int.to_string(number)
      <> " of Creature2 "
      <> int.to_string(row.creature_id)
    let assert Ok(floor) = dict.get(floors, number) as why
    assert floor.reached as why
    assert float.loosely_equals(row.y, floor.height, tolerating: 2.0) as why
  })
}
