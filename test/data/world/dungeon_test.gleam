//// What every stored dungeon (`genesis_prime/data/world/dungeon`) holds against the client's
//// rows and the stored spawns. Each is a property of a dungeon, so a new place edits none:
//// a portal is a Creature2 row with an InstancePortal (`Creature2.instancePortalId`), a
//// player enters in the dungeon's own world and is returned outside it, and `Faction2` 167
//// is the Exiles', 166 the Dominion's.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, WorldId}
import genesis_prime/data/table/world
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/map/dungeon_copy
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/client_tables
import support/content_support
import support/database_support
import tools/owned_test
import unitest

pub fn every_stored_dungeon_has_its_entrances_exit_start_and_return_places_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: client_tables.shared(),
    )
  let stored = content_support.stored_spawns(database:)
  assert dungeon.worlds(tables) != [] as "a dungeon is stored"
  list.each(dungeon.worlds(tables), fn(world_id) {
    let why = "World " <> int.to_string(world_id)
    let assert Ok(built) = dungeon.by_world(tables:, world_id:) as why
    let entrances =
      list.map(built.entrances, fn(entrance) { entrance.creature_id })
    list.each([built.exit_creature_id, ..entrances], fn(portal) {
      let assert Ok(row) = creature2.get(tables:, id: Creature2Id(portal))
        as why
      assert creature2.instance_portal_id(row).value != 0 as why
    })
    list.each(entrances, fn(portal) {
      assert dungeon.by_entrance(tables:, creature_id: Creature2Id(portal))
        == Ok(built)
        as why
    })
    let assert Ok(start) = dungeon.start(tables:, dungeon: built) as why
    assert start_place.world_id(start) == world_id as why
    // With no place kept, each faction goes back beside the first of its own entrances.
    list.each([start_place.exile, start_place.dominion], fn(faction) {
      let assert [first, ..] =
        list.filter(built.entrances, fn(entrance) {
          entrance.faction == None
          || entrance.faction == Some(Faction2Id(faction))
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
      assert start_place.world_id(back) != world_id as why
      assert Ok(back)
        == start_place.place_of_row(
          tables:,
          location_id: first.return_location_id,
        )
        as why
    })
    let assert [placed] =
      list.filter(stored, fn(row) {
        row.creature_id == built.exit_creature_id && row.world_id == world_id
      })
      as why
    assert placed.world_id == world_id as why
  })
}

/// The World type of the quest worlds, which the expeditions Infestation and Fragment Zero
/// have too.
const quest_world_type = 1

pub fn a_built_expedition_keeps_a_copy_and_no_other_world_of_its_type_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let tables =
    content_support.with_stored_dungeons(
      database:,
      tables: client_tables.shared(),
    )
  let remembers = fn(world_id) {
    dungeon_copy.new(tables:, world_id:)
    |> dungeon_copy.killed(SpawnId(1))
    |> dungeon_copy.stays_dead(SpawnId(1))
  }
  let of_type = fn(world_id) {
    let assert Ok(row) = world.get(tables:, id: WorldId(world_id))
      as int.to_string(world_id)
    row.type_ == quest_world_type
  }
  let keeping =
    list.filter(world.all(tables), fn(row) {
      row.type_ == quest_world_type && remembers(row.id)
    })
    |> list.map(fn(row) { row.id })
  let built = list.filter(dungeon.worlds(tables), of_type)
  assert built != [] as "an expedition of this type is stored"
  assert list.sort(keeping, int.compare) == list.sort(built, int.compare)
    as "of the quest worlds only those with a stored dungeon keep a copy"
}
