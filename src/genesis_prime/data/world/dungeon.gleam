//// The dungeons and built expeditions: which worlds keep a copy, and each built one's
//// entrances, exit, start and the places it returns a player to.
////
//// The records are the rows of the dungeon tables (migration 0158), which hold each value's
//// evidence. The content load puts them under its key (genesis_prime/root/content/dungeon),
//// and each reader takes them from the tables it holds.
////
//// ```
//// entrance creature ─▶ by_entrance ─▶ start          (unit/movement/portal)
//// the player's world ─▶ by_world   ─▶ exit creature, return_place (unit/player/objective)
//// pad or lift       ─▶ pad_place, of the goals done  (unit/player/objective)
//// a goal that opens ─▶ landing_of                     (unit/sight/viewers)
//// an entry          ─▶ landing_now, of the goals open (unit/sight/viewers)
//// place in the pit  ─▶ fall_landing ─▶ start         (unit/movement/movement_step)
//// ```
////
//// - **A dungeon** is a World row of the dungeon kind (genesis_prime/data/kind/world_kind),
////   or a world with a dungeon row, as the expedition Infestation is (World type 1, which
////   179 worlds have, most of them quest worlds). Each keeps a copy for a group; which copy
////   a character enters is genesis_prime/character/residence/residence_map's.
//// - **Entrances** are portals outside (genesis_prime/unit/movement/portal), walked into or
////   clicked. Each dungeon's exit casts its activate spell (1817 for 2,000 ms,
////   `Creature2.40771`; Infestation's `Creature2.22806` casts 29644) and holds no teleport
////   effect (`Creature2.40770`): the server moves the player when the cast finishes.
//// - **The group finder** queues for each dungeon by its MatchingGameMap row
////   (`MatchingGameMap.dungeons`), so an expedition without one is in no queue.
//// - **A clicked entrance's dialog** is taken up to `clicked_reach` between the two bodies'
////   edges, for Enter and for the end of the visit: the range 6.0 of interaction kind 36
////   (`0x140c48b70`) and the 3.0 an interaction adds (`0x1403add00`), beyond which the client
////   ends it (`0x1403e85d0.interaction_check`). Its click is held to its spell's range, as
////   any activate cast is.
//// - **A return** is to the player's faction's place beside the transport it used
////   (`return_place`).
//// - **A landing** is where a goal that opens takes the group, for a part of a map that no
////   way leads to; which goal and which place is another server's guess, kept on the row.
////   A player that enters is behind the group when its place is nearer to the start, or to
////   an earlier landing, than to the last open one. A death comes to this, since the
////   Holocrypt's place in a dungeon is its start. That measure, that a player in a fight is
////   moved and that a dead one is not are this project's guesses.

import genesis_prime/data/kind/world_kind
import genesis_prime/data/table/id.{
  type Creature2Id, type Faction2Id, type PublicEventObjectiveId, WorldId,
}
import genesis_prime/data/table/loader/store as table_store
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

/// How far a clicked entrance's dialog is taken, between the two bodies' edges (the module
/// doc's range and reach).
pub const clicked_reach = 9.0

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
    /// Where the group is taken as its goals open, in the order the run reaches them.
    landings: List(Landing),
  )
}

/// Where the group is taken when a goal opens: the WorldLocation2 row of the copy it is in.
pub type Landing {
  Landing(goal: PublicEventObjectiveId, landing_location_id: Int)
}

/// An object whose use moves its user to a WorldLocation2 row of the copy it is in: a
/// teleport pad or a lift. `after` is the PublicEventObjective it waits for.
pub type Pad {
  Pad(
    /// The World of the dungeon it stands in: one creature may stand in several.
    world_id: Int,
    creature_id: Int,
    landing_location_id: Int,
    after: Option(PublicEventObjectiveId),
  )
}

/// The built dungeons and pads, each by what a reader knows of one: the one value the content
/// load puts (genesis_prime/root/content/dungeon), which every reader takes from the tables.
pub opaque type Dungeons {
  Dungeons(
    /// The dungeons' worlds, in the records' order.
    worlds: List(Int),
    by_world: Dict(Int, Dungeon),
    by_entrance: Dict(Int, Dungeon),
    by_finder_map: Dict(Int, Dungeon),
    /// By its World and its creature.
    pads: Dict(#(Int, Int), Pad),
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
      |> list.map(fn(pad) { #(#(pad.world_id, pad.creature_id), pad) })
      |> dict.from_list,
  )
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
/// which the content load refuses.
pub fn start(
  tables tables: table_store.Tables,
  dungeon dungeon: Dungeon,
) -> Result(Place, Nil) {
  start_place.place_of_row(tables:, location_id: dungeon.start_location_id)
}

/// The place a player of the faction is returned to from the dungeon, which its character
/// replaces for one its match moved in (`travel_step.way_out`): the return row of the
/// transport it used, when `kept`, the place its character keeps, is at one of the faction's
/// rows, and else the row of the faction's first transport. A kept place is at a row within
/// `kept_reach` on each of x and z of its world, since the store keeps it in `real` columns
/// (both this project's marked guesses), and the player goes to the row's own place.
/// `Error(Nil)` for tables without the row, which the content load refuses.
pub fn return_place(
  tables tables: table_store.Tables,
  dungeon dungeon: Dungeon,
  faction faction: Faction2Id,
  kept kept: Option(Place),
) -> Result(Place, Nil) {
  let row = fn(entrance: Entrance) {
    start_place.place_of_row(tables:, location_id: entrance.return_location_id)
  }
  let own = list.filter(dungeon.entrances, serves(_, faction))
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

/// Whether players of the faction are returned beside the entrance.
pub fn serves(entrance: Entrance, faction: Faction2Id) -> Bool {
  case entrance.faction {
    Some(own) -> own == faction
    None -> True
  }
}

/// How far a kept place may lie from a return row, on each of x and z.
const kept_reach = 1.0

/// Where the pad or lift of this Creature2 row in the World moves its user, when the objective
/// it waits for is among `done`. `Error(Nil)` for any other creature, and while it waits.
pub fn pad_place(
  tables tables: table_store.Tables,
  world_id world_id: Int,
  creature_id creature_id: Creature2Id,
  done done: Set(PublicEventObjectiveId),
) -> Result(Place, Nil) {
  use pad <- result.try(
    dict.get(read(tables).pads, #(world_id, creature_id.value)),
  )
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

/// The landing of the last of the goals `opened` that has one, in the world's dungeon.
/// `Error(Nil)` for goals with none.
pub fn landing_of(
  tables tables: table_store.Tables,
  world_id world_id: Int,
  opened opened: Set(PublicEventObjectiveId),
) -> Result(Place, Nil) {
  use built <- result.try(by_world(tables:, world_id:))
  use landing <- result.try(reached(built, opened) |> list.last)
  start_place.place_of_row(tables:, location_id: landing.landing_location_id)
}

/// Where a player that stands at `place` is taken after the group, whose goals `opened` have
/// opened: the last landing, when the player is nearer to the start or to an earlier landing
/// than to it. `Error(Nil)` for any other player.
pub fn landing_now(
  tables tables: table_store.Tables,
  opened opened: Set(PublicEventObjectiveId),
  place place: Place,
) -> Result(Place, Nil) {
  use built <- result.try(by_world(
    tables:,
    world_id: start_place.world_id(place),
  ))
  use #(last, earlier) <- result.try(case list.reverse(reached(built, opened)) {
    [last, ..earlier] -> Ok(#(last, earlier))
    [] -> Error(Nil)
  })
  let row = fn(location_id) { start_place.place_of_row(tables:, location_id:) }
  use to <- result.try(row(last.landing_location_id))
  let away = start_place.squared_distance(first: place, second: to)
  let behind =
    [
      built.start_location_id,
      ..list.map(earlier, fn(one) { one.landing_location_id })
    ]
    |> list.filter_map(row)
    |> list.any(fn(left) {
      start_place.squared_distance(first: place, second: left) <. away
    })
  case behind {
    True -> Ok(to)
    False -> Error(Nil)
  }
}

/// The dungeon's landings whose goals are among `opened`, in the run's order.
fn reached(
  built: Dungeon,
  opened: Set(PublicEventObjectiveId),
) -> List(Landing) {
  list.filter(built.landings, fn(one) { set.contains(opened, one.goal) })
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
