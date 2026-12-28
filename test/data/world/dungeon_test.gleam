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
//// - Infestation (World 1232, World type 1): `Creature2.22988` and `36831`, the shuttles
////   of InstancePortals 7 and 31, one in World 51 (Exile) and one in World 22 (Dominion);
////   the exit 22806 (InstancePortal 8). WorldLocation2 49654 (another server's), the start;
////   33170, the exit's place, and 16585 and 28998, the return places (this project's
////   guesses).
//// - Fragment Zero (World 3180, World type 1): the transports 68961 and 69029 (InstancePortals
////   183 and 186, in World 22, Dominion) and 69012 and 69030 (184 and 187, in World 51,
////   Exile), and the transport back 69013 (185). WorldLocation2 48725 (bezgelor's, from
////   NexusForever's world data), the start; 49362, 49361, 49337 and 49363, the return rows,
////   each beside its transport. The exit stands at a retail record's place, on the client's
////   floor there. A faction's first transport is Deradune's or Algoroc's, a guess.
//// - `Faction2` 167 is the Exiles', 166 the Dominion's.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, WorldId, WorldLocation2Id,
}
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/dungeon_copy
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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

/// One entrance: its creature, portal and world, the row of its return place, and the one
/// faction it is for, `None` for a dungeon's one entrance of both.
type Way {
  Way(
    creature: Int,
    portal: Int,
    world_id: Int,
    return_location_id: Int,
    faction: Option(Int),
  )
}

/// One dungeon's line: its world, its entrances, the ones a faction's players are returned
/// to first before its others, its exit with its portal and place, and the
/// row of its start.
type Line {
  Line(
    world_id: Int,
    entrances: List(Way),
    exit: #(Int, Int, Stands),
    start_location_id: Int,
  )
}

const exile = 167

const dominion = 166

fn lines() -> List(Line) {
  [
    Line(
      1336,
      [Way(33_528, 26, 22, 24_997, None)],
      #(40_771, 42, At(-15.03, -733.58, 1009.12)),
      40_297,
    ),
    Line(
      382,
      [Way(23_700, 13, 51, 12_676, None)],
      #(40_770, 41, AtRow(51_099)),
      17_697,
    ),
    Line(
      1271,
      [Way(52_411, 52, 22, 32_913, None)],
      #(41_148, 53, AtRow(51_100)),
      34_428,
    ),
    Line(
      1263,
      [Way(32_444, 28, 51, 45_623, None)],
      #(40_772, 43, AtRow(51_101)),
      17_870,
    ),
    Line(
      1232,
      [
        Way(22_988, 7, 51, 16_585, Some(exile)),
        Way(36_831, 31, 22, 28_998, Some(dominion)),
      ],
      #(22_806, 8, AtRow(33_170)),
      49_654,
    ),
    Line(
      3180,
      [
        Way(68_961, 183, 22, 49_362, Some(dominion)),
        Way(69_029, 186, 22, 49_361, Some(dominion)),
        Way(69_012, 184, 51, 49_337, Some(exile)),
        Way(69_030, 187, 51, 49_363, Some(exile)),
      ],
      #(69_013, 185, At(9861.0, -760.32, -5810.0)),
      48_725,
    ),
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
  assert list.sort(dungeon.worlds(tables), int.compare)
    == list.sort(list.map(lines, fn(line) { line.world_id }), int.compare)
    as "these are the built dungeons"
  list.each(lines, fn(line) {
    let why = "World " <> int.to_string(line.world_id)
    let assert Ok(built) = dungeon.by_world(tables:, world_id: line.world_id)
      as why
    let #(exit, exit_portal, stands) = line.exit
    assert #(built.exit_creature_id, built.start_location_id)
      == #(exit, line.start_location_id)
      as why
    assert built.entrances
      == list.map(line.entrances, fn(way) {
        dungeon.Entrance(
          creature_id: way.creature,
          return_location_id: way.return_location_id,
          faction: option.map(way.faction, Faction2Id),
        )
      })
      as why
    list.each(
      [
        #(exit, exit_portal),
        ..list.map(line.entrances, fn(way) { #(way.creature, way.portal) })
      ],
      fn(portal) {
        let assert Ok(row) = creature2.get(tables:, id: Creature2Id(portal.0))
          as why
        assert creature2.instance_portal_id(row).value == portal.1 as why
        assert dungeon.by_entrance(tables:, creature_id: Creature2Id(portal.0))
          == Ok(built)
          || portal.0 == exit
          as why
      },
    )
    let assert Ok(start) = dungeon.start(tables:, dungeon: built) as why
    assert start_place.world_id(start) == line.world_id as why
    // With no place kept, each faction goes back beside the first of its own entrances.
    list.each([exile, dominion], fn(faction) {
      let assert [way, ..] =
        list.filter(line.entrances, fn(way) {
          way.faction == None || way.faction == Some(faction)
        })
        as why
      let assert Ok(back) =
        dungeon.return_place(
          tables:,
          dungeon: built,
          faction: Faction2Id(faction),
          kept: None,
        )
        as why
      assert start_place.world_id(back) == way.world_id as why
      assert Ok(back)
        == start_place.place_of_row(
          tables:,
          location_id: way.return_location_id,
        )
        as why
    })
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

pub fn a_built_expedition_keeps_a_copy_and_no_other_world_of_its_type_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Infestation's World row has the type of a quest world, which 178 other worlds have too.
  let assert Ok(infestation) = world.get(tables:, id: WorldId(1232))
    as "Infestation's World row"
  assert infestation.type_ == 1
  let remembers = fn(world_id) {
    dungeon_copy.new(tables:, world_id:)
    |> dungeon_copy.killed(SpawnId(1))
    |> dungeon_copy.stays_dead(SpawnId(1))
  }
  let keeping =
    list.filter(world.all(tables), fn(row) {
      row.type_ == infestation.type_ && remembers(row.id)
    })
    |> list.map(fn(row) { row.id })
  // Fragment Zero (3180) is the second built expedition of this type.
  assert keeping == [1232, 3180]
    as "of its type only the built expeditions keep a copy"
  assert dungeon.is_dungeon(tables:, world_id: 1232)
}
