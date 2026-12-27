//// The built dungeons' records (`genesis_prime/data/world/dungeon`) against the client's
//// rows and the stored spawns. Expected values come from these places.
//// - `Creature2.instancePortalId` with the InstancePortal table: Kel Voreth's entrance
////   33528 and exit 40771 (portals 26 and 42), Stormtalon's Lair's 23700 and 40770 (13 and
////   41), the Sanctuary of the Swordmaiden's 52411 and 41148 (52 and 53), and Skullcano's
////   boat 32444 and exit 40772 (28 and 43).
//// - WorldLocation2 40297 (another server's), 17697 and 34428 (this project's guess): the
////   starts. 24997, 12676 and 32913: the places beside the entrances, in the world each
////   entrance stands in, World 22 or 51 (this project's guesses).
//// - WorldLocation2 51099 and 51100: the places of Stormtalon's Lair's and the Sanctuary's
////   exits, this project's guess. Kel Voreth's exit stands at a retail tester's place.
//// - WorldLocation2 17870, 51101 and 45623: Skullcano's start and exit (bezgelor's choice of
////   rows) and the place beside its boat (this project's guess).

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, WorldLocation2Id}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place
import gleam/float
import gleam/int
import gleam/list
import support/client_tables
import support/content_support
import support/database_support
import tools/owned_test
import unitest

/// Where a dungeon's exit stands.
type Stands {
  AtRow(location_id: Int)
  At(x: Float, y: Float, z: Float)
}

/// One dungeon's line: its world, its entrance with its portal and world, its exit with its
/// portal and place, and the rows of its start and of the return.
type Line {
  Line(
    world_id: Int,
    entrance: #(Int, Int, Int),
    exit: #(Int, Int, Stands),
    start_location_id: Int,
    return_location_id: Int,
  )
}

fn lines() -> List(Line) {
  [
    Line(
      1336,
      #(33_528, 26, 22),
      #(40_771, 42, At(-15.03, -733.58, 1009.12)),
      40_297,
      24_997,
    ),
    Line(382, #(23_700, 13, 51), #(40_770, 41, AtRow(51_099)), 17_697, 12_676),
    Line(1271, #(52_411, 52, 22), #(41_148, 53, AtRow(51_100)), 34_428, 32_913),
    Line(1263, #(32_444, 28, 51), #(40_772, 43, AtRow(51_101)), 17_870, 45_623),
  ]
}

/// Whether two coordinates are within 0.01 of each other.
fn near(a: Float, b: Float) -> Bool {
  float.loosely_equals(a, b, tolerating: 0.01)
}

pub fn each_built_dungeon_names_its_entrance_exit_start_and_return_place_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let database = database_support.new_database(on: database_support.shared())
  let stored = content_support.stored_spawns(database:)
  let lines = lines()
  assert list.sort(dungeon.worlds(), int.compare)
    == list.sort(list.map(lines, fn(line) { line.world_id }), int.compare)
    as "these are the built dungeons"
  list.each(lines, fn(line) {
    let why = "World " <> int.to_string(line.world_id)
    let assert Ok(built) = dungeon.by_world(world_id: line.world_id) as why
    let #(entrance, entrance_portal, entrance_world) = line.entrance
    let #(exit, exit_portal, stands) = line.exit
    assert #(
        built.entrance_creature_id,
        built.exit_creature_id,
        built.start_location_id,
        built.return_location_id,
      )
      == #(entrance, exit, line.start_location_id, line.return_location_id)
      as why
    list.each([#(entrance, entrance_portal), #(exit, exit_portal)], fn(portal) {
      let assert Ok(row) = creature2.get(tables:, id: Creature2Id(portal.0))
        as why
      assert creature2.instance_portal_id(row).value == portal.1 as why
    })
    let assert Ok(start) = dungeon.start(tables:, dungeon: built) as why
    assert start_place.world_id(start) == line.world_id as why
    let assert Ok(back) = dungeon.return_place(tables:, dungeon: built) as why
    assert start_place.world_id(back) == entrance_world as why
    let assert [placed] =
      list.filter(stored, fn(row) { row.creature_id == exit })
      as "the dungeon's exit is stored once"
    assert placed.world_id == line.world_id as why
    let #(x, y, z) = case stands {
      At(x:, y:, z:) -> #(x, y, z)
      AtRow(location_id:) -> {
        let assert Ok(row) =
          world_location2.get(tables:, id: WorldLocation2Id(location_id))
          as why
        assert row.world_id == line.world_id as why
        #(row.position0, row.position1, row.position2)
      }
    }
    assert near(placed.x, x) && near(placed.y, y) && near(placed.z, z) as why
  })
}
