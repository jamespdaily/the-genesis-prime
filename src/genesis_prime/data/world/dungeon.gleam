//// The dungeons: which worlds are one, and each built dungeon's entrance, exit,
//// start and the place its exit returns a player to.
////
//// - **A dungeon** is a World row of the dungeon kind (genesis_prime/data/kind/world_kind).
////   Which copy of it a character enters is genesis_prime/character/residence/residence_map's.
//// - **Built:** the Ruins of Kel Voreth, World 1336, and no other. Its entrance is
////   Creature2 33528, a portal in world 22 (genesis_prime/unit/movement/portal). Its exit is
////   Creature2 40771, whose activate spell 1817 casts for 2,000 ms and holds no teleport
////   effect (`Creature2.40771`), so the server moves the player when the cast finishes.
//// - **Start:** WorldLocation2 40297, another server's value and a marked guess.
//// - **Return place:** WorldLocation2 24997, on the floor of the stairs beside the entrance
////   and outside its radius: this project's marked guess, because no column names the row's
////   purpose.

import genesis_prime/data/kind/world_kind
import genesis_prime/data/table/id.{type Creature2Id, WorldId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/data/world/start_place.{type Place}
import gleam/list
import gleam/option.{type Option, None}

/// The circle on the ground, centre and radius, in which a walk-in entrance asks.
pub type Circle {
  Circle(x: Float, z: Float, radius: Float)
}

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
    /// The WorldLocation2 row the exit returns a player to.
    return_location_id: Int,
    /// Where its entrance asks, when not within the portal's own hit radius.
    entrance_circle: Option(Circle),
    /// The height below which a player is moved to the start, for a dungeon with a pit.
    fall_height: Option(Float),
  )
}

/// The built dungeons (the module doc).
const dungeons: List(Dungeon) = [
  Dungeon(
    world_id: 1336,
    entrance_creature_id: 33_528,
    exit_creature_id: 40_771,
    start_location_id: 40_297,
    return_location_id: 24_997,
    entrance_circle: None,
    fall_height: None,
  ),
]

/// Whether the world is a dungeon.
pub fn is_dungeon(
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> Bool {
  case world.get(tables:, id: WorldId(world_id)) {
    Ok(row) -> world_kind.kind_of(row.type_) == world_kind.Dungeon
    Error(Nil) -> False
  }
}

/// The worlds of the dungeons that are built.
pub fn worlds() -> List(Int) {
  list.map(dungeons, fn(dungeon) { dungeon.world_id })
}

/// The built dungeon that is the world, or `Error(Nil)` for any other.
pub fn by_world(world_id world_id: Int) -> Result(Dungeon, Nil) {
  list.find(dungeons, fn(dungeon) { dungeon.world_id == world_id })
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
  start_place.place_of_row(tables:, location_id: dungeon.start_location_id)
}

/// The place the dungeon's exit returns a player to. `Error(Nil)` for tables without the
/// row, which `requirements` refuses at load.
pub fn return_place(
  tables tables: table_store.Tables,
  dungeon dungeon: Dungeon,
) -> Result(Place, Nil) {
  start_place.place_of_row(tables:, location_id: dungeon.return_location_id)
}

/// Where the teleport pad of this Creature2 row moves its user, `Error(Nil)` for a creature
/// that is no pad.
pub fn pad_place(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Result(Place, Nil) {
  let _ = #(tables, creature_id)
  Error(Nil)
}

/// Where a player standing at `place` is moved for having fallen, `Error(Nil)` for a place
/// above its world's fall height or in a world with none.
pub fn fall_landing(
  tables tables: table_store.Tables,
  place place: Place,
) -> Result(Place, Nil) {
  let _ = #(tables, place)
  Error(Nil)
}

/// Each dungeon's start and return rows must be in the tables.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "dungeons",
      column: "WorldLocation2 id",
      to_table: "WorldLocation2",
      missing: fn(tables) {
        list.flat_map(dungeons, fn(dungeon) {
          [dungeon.start_location_id, dungeon.return_location_id]
        })
        |> list.filter(fn(location_id) {
          start_place.place_of_row(tables:, location_id:) == Error(Nil)
        })
      },
    ),
  ]
}
