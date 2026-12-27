//// The dungeons: which worlds are one, and each built dungeon's entrance, exit,
//// start and the place its exit returns a player to.
////
//// ```
//// entrance creature ─▶ by_entrance ─▶ start          (unit/movement/portal)
//// exit creature     ─▶ by_exit     ─▶ return_place   (unit/player/objective)
//// pad creature      ─▶ pad_place                     (unit/player/objective)
//// place in the pit  ─▶ fall_landing ─▶ start         (unit/movement/movement_step)
//// ```
////
//// - **A dungeon** is a World row of the dungeon kind (genesis_prime/data/kind/world_kind).
////   Which copy of it a character enters is genesis_prime/character/residence/residence_map's.
//// - **Built:** the Ruins of Kel Voreth (World 1336), Stormtalon's Lair (382) and the
////   Sanctuary of the Swordmaiden (1271), and no other. Each entrance is a portal outside,
////   walked into (genesis_prime/unit/movement/portal). Each exit (Creature2 40771, 40770
////   and 41148) casts its activate spell 1817 for 2,000 ms and holds no teleport effect
////   (`Creature2.40771`, `Creature2.40770`), so the server moves the player when the cast
////   finishes.
//// - **The group finder** queues for a dungeon by its MatchingGameMap row
////   (`MatchingGameMap.kel_voreth`): Kel Voreth's alone is named, as a queue of several maps
////   and the choice of one are not built (genesis_prime/character/group/finder).
//// - **Starts:** WorldLocation2 40297 and 17697 are another server's values, marked
////   guesses. 34428 is this project's marked guess.
//// - **Return places:** WorldLocation2 24997, 12676 and 32913, beside each entrance and
////   outside it: this project's marked guesses, because no column names a row's purpose.
//// - **Entrance circles:** Stormtalon's Lair's is from another server's testers, the
////   Sanctuary's is this project's guess; Kel Voreth's entrance asks within its portal's
////   own hit radius.
//// - **The pads** are the client's "Teleportation Pad" objects (Creature2 42801, 42803 and
////   42804, `Creature2.42801`), one at the end of each wing of the Sanctuary. That a pad
////   moves its user to WorldLocation2 22069, outside the sanctum door, is this project's
////   guess: the client's files give no walk from the wings to the temple, and no row says
////   how a player crossed. There is no pad back.
//// - **The pit:** the Sanctuary's temple stands in a pit whose ground is at -1156.6; its
////   lowest platform is near -858 (the client's map files). A player below -900 is moved to
////   the start, this project's guess.

import genesis_prime/data/kind/world_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2Id, MatchingGameMapId, WorldId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/world
import genesis_prime/data/world/public_event
import genesis_prime/data/world/start_place.{type Place}
import gleam/list
import gleam/option.{type Option, None, Some}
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
    /// The WorldLocation2 row the exit returns a player to.
    return_location_id: Int,
    /// Where its entrance asks, when not within the portal's own hit radius.
    entrance_circle: Option(public_event.Circle),
    /// The height below which a player is moved to the start, for a dungeon with a pit.
    fall_height: Option(Float),
    /// The MatchingGameMap row the group finder queues for it by, of a dungeon it queues for.
    finder_map_id: Option(Int),
  )
}

/// Where a teleport pad moves its user: WorldLocation2 22069, outside the Sanctuary's sanctum
/// door (the module doc).
const pad_landing_id = 22_069

/// The Creature2 ids of the Sanctuary's teleport pads.
const pads = [42_801, 42_803, 42_804]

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
    finder_map_id: Some(11),
  ),
  Dungeon(
    world_id: 382,
    entrance_creature_id: 23_700,
    exit_creature_id: 40_770,
    start_location_id: 17_697,
    return_location_id: 12_676,
    entrance_circle: Some(
      public_event.Circle(x: 5592.87, z: -1783.6, radius: 2.5),
    ),
    fall_height: None,
    finder_map_id: None,
  ),
  Dungeon(
    world_id: 1271,
    entrance_creature_id: 52_411,
    exit_creature_id: 41_148,
    // A guess: the row before the three wing entrances 34429 to 34431, on the ground.
    start_location_id: 34_428,
    return_location_id: 32_913,
    entrance_circle: Some(
      public_event.Circle(x: 549.6, z: -3801.0, radius: 4.0),
    ),
    fall_height: Some(-900.0),
    finder_map_id: None,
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

/// The dungeon the group finder queues for by this MatchingGameMap row.
pub fn by_finder_map(map_id map_id: Int) -> Result(Dungeon, Nil) {
  list.find(dungeons, fn(dungeon) { dungeon.finder_map_id == Some(map_id) })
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
  case list.contains(pads, creature_id.value) {
    True -> start_place.place_of_row(tables:, location_id: pad_landing_id)
    False -> Error(Nil)
  }
}

/// Where a player standing at `place` is moved for having fallen, `Error(Nil)` for a place
/// above its world's fall height or in a world with none.
pub fn fall_landing(
  tables tables: table_store.Tables,
  place place: Place,
) -> Result(Place, Nil) {
  use built <- result.try(by_world(world_id: start_place.world_id(place)))
  let y = start_place.y(place)
  case built.fall_height {
    Some(height) if y <. height -> start(tables:, dungeon: built)
    Some(_) | None -> Error(Nil)
  }
}

/// Each dungeon's start and return rows, the pads' landing and the Creature2 rows of the
/// entrances, exits and pads must be in the tables, and each finder map's row must be of its
/// dungeon's world.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "dungeons",
      column: "Creature2 id",
      to_table: "Creature2",
      missing: fn(tables) {
        list.flat_map(dungeons, fn(dungeon) {
          [dungeon.entrance_creature_id, dungeon.exit_creature_id]
        })
        |> list.append(pads)
        |> list.filter(fn(id) {
          result.is_error(creature2.get(tables:, id: Creature2Id(id)))
        })
      },
    ),
    table_store.Requirement(
      from_table: "dungeons",
      column: "WorldLocation2 id",
      to_table: "WorldLocation2",
      missing: fn(tables) {
        list.flat_map(dungeons, fn(dungeon) {
          [dungeon.start_location_id, dungeon.return_location_id]
        })
        |> list.append([pad_landing_id])
        |> list.filter(fn(location_id) {
          start_place.place_of_row(tables:, location_id:) == Error(Nil)
        })
      },
    ),
    table_store.Requirement(
      from_table: "dungeons",
      column: "MatchingGameMap id",
      to_table: "MatchingGameMap",
      missing: fn(tables) {
        list.filter_map(dungeons, fn(dungeon) {
          case dungeon.finder_map_id {
            Some(map_id) ->
              case
                matching_game_map.get(tables:, id: MatchingGameMapId(map_id))
              {
                Ok(row) if row.world_id == dungeon.world_id -> Error(Nil)
                Ok(_) | Error(Nil) -> Ok(map_id)
              }
            None -> Error(Nil)
          }
        })
      },
    ),
  ]
}
