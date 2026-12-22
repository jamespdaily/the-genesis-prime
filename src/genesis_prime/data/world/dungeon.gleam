//// The dungeons: which worlds are one, and each built dungeon's entrance, exit,
//// start and the place its exit returns a player to.
////
//// - **A dungeon** is a World row of type 11, and each character has its own copy of it
////   (genesis_prime/character/residence/residence_map). Reading type 11 as a dungeon is this
////   project's marked guess.
//// - **Built:** the Ruins of Kel Voreth, World 1336, and no other. Its entrance is
////   Creature2 33528, a portal in world 22 (genesis_prime/unit/movement/portal). Its exit is
////   Creature2 40771, whose activate spell 1817 casts for 2,000 ms and holds no teleport
////   effect (`Creature2.40771`), so the server moves the player when the cast finishes.
//// - **Start:** WorldLocation2 40297, another server's value and a marked guess.
//// - **Return place:** 6 m in front of the stored entrance, outside its radius: this
////   project's marked guess. The terrain files lie about 30 m below the entrance, so
////   no file says a floor is there.

import genesis_prime/data/table/id.{type Creature2Id, WorldId, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place, Facing}
import gleam/list
import gleam/result

/// One built dungeon.
pub type Dungeon {
  Dungeon(
    /// The World row of the dungeon itself.
    world_id: Int,
    /// The Creature2 row of the portal that leads in.
    entrance_creature_id: Int,
    /// The Creature2 row of the portal inside that leads out.
    exit_creature_id: Int,
    /// The WorldLocation2 row a player enters the dungeon at.
    start_location_id: Int,
    /// The world, zone, position and yaw the exit returns a player to.
    return_world_id: Int,
    return_zone_id: Int,
    return_x: Float,
    return_y: Float,
    return_z: Float,
    return_yaw: Float,
  )
}

/// The built dungeons (the module doc).
const dungeons: List(Dungeon) = [
  Dungeon(
    world_id: 1336,
    entrance_creature_id: 33_528,
    exit_creature_id: 40_771,
    start_location_id: 40_297,
    return_world_id: 22,
    return_zone_id: 1551,
    return_x: -761.77,
    return_y: -794.9814,
    return_z: -438.79,
    return_yaw: 1.021368,
  ),
]

/// The World type of a dungeon.
const dungeon_world_type = 11

/// Whether the world is a dungeon.
pub fn is_dungeon(
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> Bool {
  case world.get(tables:, id: WorldId(world_id)) {
    Ok(row) -> row.type_ == dungeon_world_type
    Error(Nil) -> False
  }
}

/// The dungeon the portal of this Creature2 row leads into.
pub fn by_entrance(
  creature_id creature_id: Creature2Id,
) -> Result(Dungeon, Nil) {
  list.find(dungeons, fn(dungeon) {
    dungeon.entrance_creature_id == creature_id.value
  })
}

/// The dungeon the portal of this Creature2 row leads out of.
pub fn by_exit(creature_id creature_id: Creature2Id) -> Result(Dungeon, Nil) {
  list.find(dungeons, fn(dungeon) {
    dungeon.exit_creature_id == creature_id.value
  })
}

/// The place a player enters the dungeon at. `Error(Nil)` for tables without the row,
/// which `requirements` refuses at load.
pub fn start(
  tables tables: table_store.Tables,
  dungeon dungeon: Dungeon,
) -> Result(Place, Nil) {
  use row <- result.try(world_location2.get(
    tables:,
    id: WorldLocation2Id(dungeon.start_location_id),
  ))
  start_place.of_row(row:)
}

/// The place the dungeon's exit returns a player to.
pub fn return_place(dungeon dungeon: Dungeon) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: dungeon.return_world_id,
      world_zone_id: dungeon.return_zone_id,
      x: dungeon.return_x,
      y: dungeon.return_y,
      z: dungeon.return_z,
      facing: Facing(yaw: dungeon.return_yaw, pitch: 0.0, roll: 0.0),
    )
    as "a dungeon's return place is in a world"
  place
}

/// Each dungeon's start row must be in the tables.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "dungeons",
      column: "WorldLocation2 id",
      to_table: "WorldLocation2",
      missing: fn(tables) {
        list.filter_map(dungeons, fn(dungeon) {
          case start(tables:, dungeon:) {
            Ok(_) -> Error(Nil)
            Error(Nil) -> Ok(dungeon.start_location_id)
          }
        })
      },
    ),
  ]
}
