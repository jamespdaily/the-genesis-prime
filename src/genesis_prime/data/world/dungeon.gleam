//// The dungeons and built expeditions: which worlds keep a copy, and each built one's
//// entrances, exit, start and the places it returns a player to.
////
//// The content load puts the dungeons under its key (genesis_prime/root/content/dungeon), and
//// each reader takes them from the tables it holds.
////
//// ```
//// entrance creature ─▶ by_entrance ─▶ start          (unit/movement/portal)
//// the player's world ─▶ by_world   ─▶ exit creature, return_place (unit/player/objective)
//// pad or lift       ─▶ pad_place, of the goals done  (unit/player/objective)
//// place in the pit  ─▶ fall_landing ─▶ start         (unit/movement/movement_step)
//// ```
////
//// - **A dungeon** is a World row of the dungeon kind (genesis_prime/data/kind/world_kind),
////   or a world with a record here, as the expedition Infestation is (World type 1, which
////   179 worlds have, most of them quest worlds). Each keeps a copy for a group; which copy
////   a character enters is genesis_prime/character/residence/residence_map's.
//// - **Built:** the Ruins of Kel Voreth (World 1336), Stormtalon's Lair (382), the
////   Sanctuary of the Swordmaiden (1271), Skullcano (1263), Infestation (1232) and Fragment
////   Zero (3180), and no other. Each entrance is a portal outside
////   (genesis_prime/unit/movement/portal): walked into, but for Skullcano's boat
////   (`Creature2.32444`), Infestation's two shuttles (`Creature2.22988`) and Fragment Zero's
////   four transports (`Creature2.68961`, `Creature2.68961.click`), which are clicked.
////   Fragment Zero's exit (`Creature2.69013`) stands from the start. Each dungeon's exit
////   (Creature2 40771, 40770, 41148 and 40772) casts its activate spell 1817 for 2,000 ms and
////   holds no teleport effect (`Creature2.40771`, `Creature2.40770`); Infestation's
////   (`Creature2.22806`) casts spell 29644. The server moves the player when the cast
////   finishes.
//// - **The group finder** queues for each dungeon by its MatchingGameMap row
////   (`MatchingGameMap.dungeons`). It has no queue for Infestation: the rows of World 1232 are
////   74, 81 and 117, whose match types are 8, 15 and 11, and it queues for match type 1,
////   Dungeon, alone (genesis_prime/character/group/finder). Fragment Zero's rows, 72, 79
////   and 115, have the same three match types.
//// - **Starts:** WorldLocation2 40297, 17697, 17870, 49654 and 48725 are another server's
////   values, marked guesses. 34428 is this project's marked guess.
//// - **Return places:** WorldLocation2 24997, 12676, 32913, 45623, 16585 and 28998, beside
////   each entrance and outside it: this project's marked guesses, because no column names a
////   row's purpose. Infestation has one for each faction, beside that faction's shuttle;
////   wherever the place is asked for, it is that of the player's faction. Fragment Zero has
////   two transports for each faction, with rows 49362, 49361, 49337 and 49363, and returns
////   a player to the transport it used (`return_place`).
//// - **A clicked entrance's dialog** is taken up to 9.0 between the two bodies' edges, for
////   Enter and for the end of the visit: the range 6.0 of interaction kind 36 (`0x140c48b70`) and the
////   3.0 an interaction adds (`0x1403add00`), beyond which the client ends it
////   (`0x1403e85d0.interaction_check`). Its click is held to its spell's range, as any
////   activate cast is.
//// - **Entrance circles:** Stormtalon's Lair's is from another server's testers, the
////   Sanctuary's is this project's guess; Kel Voreth's entrance asks within its portal's
////   own hit radius.
//// - **The pads** are the client's "Teleportation Pad" objects (Creature2 42801, 42803 and
////   42804, `Creature2.42801`), one at the end of each wing of the Sanctuary. That a pad
////   moves its user to WorldLocation2 22069, outside the sanctum door, is this project's
////   guess: the client's files give no walk from the wings to the temple, and no row says
////   how a player crossed. There is no pad back.
//// - **The lift:** Skullcano's "Hauling Platform Console" (`Creature2.25368`) moves its
////   user to WorldLocation2 18120, on the upper part, once PublicEventObjective 323 (Octog)
////   is done: this project's guesses, the ride of the platform not shown. There is no way
////   down.
//// - **The pit:** the Sanctuary's temple stands in a pit whose ground is at -1156.6; its
////   lowest platform is near -858 (the client's map files). A player below -900 is moved to
////   the start, this project's guess.

import genesis_prime/data/kind/world_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type Faction2Id, type PublicEventObjectiveId, Creature2Id,
  Faction2Id, MatchingGameMapId, PublicEventObjectiveId, WorldId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/world
import genesis_prime/data/world/public_event
import genesis_prime/data/world/start_place.{type Place}
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// How an entrance is entered.
pub type Entry {
  /// Walked into: within `circle` on the ground, or within the portal's own hit radius
  /// for `None`.
  WalkedInto(circle: Option(public_event.Circle))
  /// Clicked: the finished cast of its activate spell asks. The dialog's answer is taken,
  /// and the visit goes on, within `reach` between the two bodies' edges.
  Clicked(reach: Float)
}

/// One portal outside that leads into a dungeon, with the place outside it.
pub type Entrance {
  Entrance(
    /// The Creature2 row of the portal that leads in.
    creature_id: Int,
    /// The WorldLocation2 row beside it, which a player is returned to.
    return_location_id: Int,
    /// The faction whose players are returned there, `None` for both factions.
    faction: Option(Faction2Id),
  )
}

/// One built dungeon.
pub type Dungeon {
  Dungeon(
    /// The World row of the dungeon itself.
    world_id: Int,
    /// The portals that lead in.
    entrances: List(Entrance),
    /// The Creature2 row of the portal inside that leads out.
    exit_creature_id: Int,
    /// The WorldLocation2 row a player enters the dungeon at.
    start_location_id: Int,
    /// How its entrances are entered.
    entry: Entry,
    /// The height below which a player is moved to the start, for a dungeon with a pit.
    fall_height: Option(Float),
    /// The MatchingGameMap row the group finder queues for it by, `None` for an expedition,
    /// which the finder has no queue for.
    finder_map_id: Option(Int),
  )
}

/// An object whose use moves its user to a WorldLocation2 row of the copy it is in: a
/// teleport pad or a lift. `after` is the PublicEventObjective it waits for.
pub type Pad {
  Pad(
    creature_id: Int,
    landing_location_id: Int,
    after: Option(PublicEventObjectiveId),
  )
}

/// The Sanctuary's teleport pads and Skullcano's lift (the module doc).
const built_pads = [
  Pad(42_801, 22_069, after: None),
  Pad(42_803, 22_069, after: None),
  Pad(42_804, 22_069, after: None),
  Pad(25_368, 18_120, after: Some(PublicEventObjectiveId(323))),
]

/// The built dungeons and expeditions (the module doc).
const dungeons: List(Dungeon) = [
  Dungeon(
    world_id: 1336,
    entrances: [Entrance(33_528, 24_997, faction: None)],
    exit_creature_id: 40_771,
    start_location_id: 40_297,
    entry: WalkedInto(None),
    fall_height: None,
    finder_map_id: Some(11),
  ),
  Dungeon(
    world_id: 382,
    entrances: [Entrance(23_700, 12_676, faction: None)],
    exit_creature_id: 40_770,
    start_location_id: 17_697,
    entry: WalkedInto(
      Some(public_event.Circle(x: 5592.87, z: -1783.6, radius: 2.5)),
    ),
    fall_height: None,
    finder_map_id: Some(10),
  ),
  Dungeon(
    world_id: 1271,
    entrances: [Entrance(52_411, 32_913, faction: None)],
    exit_creature_id: 41_148,
    // A guess: the row before the three wing entrances 34429 to 34431, on the ground.
    start_location_id: 34_428,
    entry: WalkedInto(
      Some(public_event.Circle(x: 549.6, z: -3801.0, radius: 4.0)),
    ),
    fall_height: Some(-900.0),
    finder_map_id: Some(12),
  ),
  Dungeon(
    world_id: 1263,
    entrances: [Entrance(32_444, 45_623, faction: None)],
    exit_creature_id: 40_772,
    start_location_id: 17_870,
    entry: Clicked(reach: 9.0),
    fall_height: None,
    finder_map_id: Some(8),
  ),
  Dungeon(
    world_id: 1232,
    entrances: [
      Entrance(22_988, 16_585, faction: Some(Faction2Id(start_place.exile))),
      Entrance(36_831, 28_998, faction: Some(Faction2Id(start_place.dominion))),
    ],
    exit_creature_id: 22_806,
    start_location_id: 49_654,
    entry: Clicked(reach: 9.0),
    fall_height: None,
    finder_map_id: None,
  ),
  Dungeon(
    world_id: 3180,
    entrances: [
      Entrance(68_961, 49_362, faction: Some(Faction2Id(start_place.dominion))),
      Entrance(69_029, 49_361, faction: Some(Faction2Id(start_place.dominion))),
      Entrance(69_012, 49_337, faction: Some(Faction2Id(start_place.exile))),
      Entrance(69_030, 49_363, faction: Some(Faction2Id(start_place.exile))),
    ],
    exit_creature_id: 69_013,
    start_location_id: 48_725,
    entry: Clicked(reach: 9.0),
    fall_height: None,
    finder_map_id: None,
  ),
]

/// The built dungeons and pads, each by what a reader knows of one: the one value the content
/// load puts (genesis_prime/root/content/dungeon), which every reader takes from the tables.
pub opaque type Dungeons {
  Dungeons(
    /// The dungeons' worlds, in the records' order.
    worlds: List(Int),
    by_world: Dict(Int, Dungeon),
    by_entrance: Dict(Int, Dungeon),
    by_finder_map: Dict(Int, Dungeon),
    pads: Dict(Int, Pad),
  )
}

/// The content table of the value.
pub const content_table = "dungeon"

/// The dungeons of these records, with these pads.
pub fn indexed(
  records records: List(Dungeon),
  pads pads: List(Pad),
) -> Dungeons {
  Dungeons(
    worlds: list.map(records, fn(dungeon) { dungeon.world_id }),
    by_world: records
      |> list.map(fn(dungeon) { #(dungeon.world_id, dungeon) })
      |> dict.from_list,
    by_entrance: records
      |> list.flat_map(fn(dungeon) {
        list.map(dungeon.entrances, fn(entrance) {
          #(entrance.creature_id, dungeon)
        })
      })
      |> dict.from_list,
    by_finder_map: records
      |> list.filter_map(fn(dungeon) {
        use map_id <- result.map(option.to_result(dungeon.finder_map_id, Nil))
        #(map_id, dungeon)
      })
      |> dict.from_list,
    pads: pads
      |> list.map(fn(pad) { #(pad.creature_id, pad) })
      |> dict.from_list,
  )
}

/// The built dungeons (the module doc), which the content load puts.
pub fn built() -> Dungeons {
  indexed(records: dungeons, pads: built_pads)
}

/// The dungeons of the load the tables are read with.
fn read(tables: table_store.Tables) -> Dungeons {
  table_store.content_of(tables:, table: content_table, id: 0)
}

/// Whether the world keeps a copy for a group: a dungeon, or a built expedition.
pub fn is_dungeon(
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> Bool {
  result.is_ok(by_world(tables:, world_id:))
  || case world.get(tables:, id: WorldId(world_id)) {
    Ok(row) -> world_kind.kind_of(row.type_) == world_kind.Dungeon
    Error(Nil) -> False
  }
}

/// The worlds of the dungeons that are built, in the records' order.
pub fn worlds(tables tables: table_store.Tables) -> List(Int) {
  read(tables).worlds
}

/// The built dungeon that is the world, or `Error(Nil)` for any other.
pub fn by_world(
  tables tables: table_store.Tables,
  world_id world_id: Int,
) -> Result(Dungeon, Nil) {
  dict.get(read(tables).by_world, world_id)
}

/// The dungeon the group finder queues for by this MatchingGameMap row.
pub fn by_finder_map(
  tables tables: table_store.Tables,
  map_id map_id: Int,
) -> Result(Dungeon, Nil) {
  dict.get(read(tables).by_finder_map, map_id)
}

/// The MatchingGameMap rows the group finder queues for, lowest first.
pub fn finder_maps(tables tables: table_store.Tables) -> List(Int) {
  dict.keys(read(tables).by_finder_map) |> list.sort(int.compare)
}

/// The dungeon the portal of this Creature2 row leads into.
pub fn by_entrance(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Result(Dungeon, Nil) {
  dict.get(read(tables).by_entrance, creature_id.value)
}

/// The place a player enters the dungeon at. `Error(Nil)` for tables without the row,
/// which `requirements` refuses at load.
pub fn start(
  tables tables: table_store.Tables,
  dungeon dungeon: Dungeon,
) -> Result(Place, Nil) {
  start_place.place_of_row(tables:, location_id: dungeon.start_location_id)
}

/// The place a player of the faction is returned to from the dungeon, which its character
/// replaces for one its match moved in (`character_rule.way_out`): the return row of the
/// transport it used, when `kept`, the place its character keeps, is at one of the faction's
/// rows, and else the row of the faction's first transport. A kept place is at a row within
/// `kept_reach` on each of x and z of its world, since the store keeps it in `real` columns
/// (both this project's marked guesses), and the player goes to the row's own place.
/// `Error(Nil)` for tables without the row, which `requirements` refuses at load.
pub fn return_place(
  tables tables: table_store.Tables,
  dungeon dungeon: Dungeon,
  faction faction: Faction2Id,
  kept kept: Option(Place),
) -> Result(Place, Nil) {
  let row = fn(entrance: Entrance) {
    start_place.place_of_row(tables:, location_id: entrance.return_location_id)
  }
  let own =
    list.filter(dungeon.entrances, fn(entrance) {
      case entrance.faction {
        Some(own) -> own == faction
        None -> True
      }
    })
  let used = fn(kept) {
    list.find_map(own, fn(entrance) {
      use place <- result.try(row(entrance))
      let near = fn(axis: fn(Place) -> Float) {
        float.absolute_value(axis(place) -. axis(kept)) <=. kept_reach
      }
      case
        start_place.world_id(place) == start_place.world_id(kept)
        && near(start_place.x)
        && near(start_place.z)
      {
        True -> Ok(place)
        False -> Error(Nil)
      }
    })
  }
  kept
  |> option.to_result(Nil)
  |> result.try(used)
  |> result.lazy_or(fn() { list.first(own) |> result.try(row) })
}

/// How far a kept place may lie from a return row, on each of x and z.
const kept_reach = 1.0

/// Where the pad or lift of this Creature2 row moves its user, when the objective it waits
/// for is among `done`. `Error(Nil)` for any other creature, and while it waits.
pub fn pad_place(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
  done done: Set(PublicEventObjectiveId),
) -> Result(Place, Nil) {
  use pad <- result.try(dict.get(read(tables).pads, creature_id.value))
  let open = case pad.after {
    Some(objective) -> set.contains(done, objective)
    None -> True
  }
  case open {
    True ->
      start_place.place_of_row(tables:, location_id: pad.landing_location_id)
    False -> Error(Nil)
  }
}

/// Whether a lift waits for the objective.
pub fn awaited(
  tables tables: table_store.Tables,
  objective objective: PublicEventObjectiveId,
) -> Bool {
  dict.values(read(tables).pads)
  |> list.any(fn(pad) { pad.after == Some(objective) })
}

/// Where a player standing at `place` is moved for having fallen, `Error(Nil)` for a place
/// above its world's fall height or in a world with none.
pub fn fall_landing(
  tables tables: table_store.Tables,
  place place: Place,
) -> Result(Place, Nil) {
  use built <- result.try(by_world(
    tables:,
    world_id: start_place.world_id(place),
  ))
  let y = start_place.y(place)
  case built.fall_height {
    Some(height) if y <. height -> start(tables:, dungeon: built)
    Some(_) | None -> Error(Nil)
  }
}

/// Each dungeon's start and return rows, the pads' landings, the objective a lift waits
/// for and the Creature2 rows of the entrances, exits and pads must be in the tables, and each
/// finder map's row must be of its dungeon's world.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "dungeons",
      column: "Creature2 id",
      to_table: "Creature2",
      missing: fn(tables) {
        list.flat_map(dungeons, fn(dungeon) {
          [
            dungeon.exit_creature_id,
            ..list.map(dungeon.entrances, fn(entrance) { entrance.creature_id })
          ]
        })
        |> list.append(list.map(built_pads, fn(pad) { pad.creature_id }))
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
          [
            dungeon.start_location_id,
            ..list.map(dungeon.entrances, fn(entrance) {
              entrance.return_location_id
            })
          ]
        })
        |> list.append(
          list.map(built_pads, fn(pad) { pad.landing_location_id }),
        )
        |> list.unique
        |> list.filter(fn(location_id) {
          start_place.place_of_row(tables:, location_id:) == Error(Nil)
        })
      },
    ),
    table_store.Requirement(
      from_table: "dungeons",
      column: "PublicEventObjective id",
      to_table: "PublicEventObjective",
      missing: fn(tables) {
        list.filter_map(built_pads, fn(pad) { option.to_result(pad.after, Nil) })
        |> list.filter(fn(id) {
          result.is_error(public_event_objective.get(tables:, id:))
        })
        |> list.map(fn(id) { id.value })
      },
    ),
    table_store.Requirement(
      from_table: "dungeons",
      column: "MatchingGameMap id",
      to_table: "MatchingGameMap",
      missing: fn(tables) {
        list.filter_map(dungeons, fn(dungeon) {
          use map_id <- result.try(option.to_result(dungeon.finder_map_id, Nil))
          case matching_game_map.get(tables:, id: MatchingGameMapId(map_id)) {
            Ok(row) if row.world_id == dungeon.world_id -> Error(Nil)
            Ok(_) | Error(Nil) -> Ok(map_id)
          }
        })
      },
    ),
  ]
}
