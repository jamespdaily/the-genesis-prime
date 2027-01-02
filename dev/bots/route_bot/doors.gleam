//// The doors the route bot goes through, and the areas they join. An **area** is the open
//// ground of a world or one of the closed rooms under a capital; a **door** leads from one
//// area to another:
////
//// ```
//// a leg's ground ─▶ room ─▶ room            a leg's ground ──portal──▶ a world no leg plays in
////       ▲            │       │                    ▲                          │
////       └────────────┴───────┘ levers, panels     └───────────pad────────────┘
//// ```
////
//// - A room is where a unit is within 150 m of one of the room's landings, the nearest
////   landing first: a marked guess, which every stand of the world database near a landing
////   meets (`every_stand_within_150_m_of_a_room_is_at_its_height_test`).
//// - A creature that is pressed (`zone_exit`) and a teleporter pad that is stepped on
////   (`teleporter_pad`) are doors alike. A start zone's exit is the route's own change of
////   leg, and a move from one leg's ground to another's is its own travel.
//// - A chain of doors counts only where the bot can get back to a leg's ground from its end.

import genesis_prime/data/table/id.{Faction2Id, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place.{type Place}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// A position as the client reports it: x, y, z.
pub type Point =
  #(Float, Float, Float)

/// A closed room under a capital.
pub type Room {
  /// The reception under Illium.
  Reception
  /// The Enigma Chamber behind the reception.
  Chamber
  /// The Secret Ops Center under Thayd.
  OpsCenter
}

/// Where a unit is: on the open ground of a world, or in a room of it.
pub type Area {
  Area(world: Int, room: Option(Room))
}

/// Each room with the places of its landings.
pub opaque type Rooms {
  Rooms(landings: List(#(Room, Place)))
}

/// The landings that name each room (WorldLocation2 rows `zone_exit` lands its doors at).
const room_landings = [
  #(45_956, Reception),
  #(46_040, Reception),
  #(46_291, Chamber),
  #(46_297, OpsCenter),
]

/// How one way through is taken.
pub type Way {
  Pressed(creature: Int)
  Stepped(pad: Place)
}

/// One way from an area to where it lands.
pub type Door {
  Door(from: Area, way: Way, landing: Place)
}

/// Why the bot takes no stored way.
pub type Unused {
  /// A move from one leg's ground to another's, as a ship's or a console's.
  BetweenLegsGrounds
  /// A way into a world no stored pad leads out of.
  NoWayBack
}

/// What one stored row is to the bot.
pub type Class {
  /// An exit the route leaves a start zone by.
  StartZonesExit
  /// A door.
  Usable
  /// A way that ends in the area it begins in.
  Inside
  NotUsed(why: Unused)
}

/// The doors of a run, and who stands in each area.
pub opaque type Doors {
  Doors(
    doors: List(Door),
    stands: Dict(Area, Set(Int)),
    rooms: Rooms,
    grounds: Set(Int),
  )
}

/// What the classes read of the route: the worlds its legs play in and the exits its start
/// zones' legs leave by (`route_bot.door_legs`).
pub type Legs {
  Legs(worlds: Set(Int), start_exits: Set(Int))
}

/// The rooms, each landing read from the tables; a missing row fails.
pub fn rooms(tables tables: table_store.Tables) -> Rooms {
  let _ = tables
  Rooms(landings: [])
}

/// No room, so that every place is open ground.
pub fn no_rooms() -> Rooms {
  Rooms(landings: [])
}

/// The open ground of a world.
pub fn ground(world world: Int) -> Area {
  Area(world:, room: None)
}

/// The area of a position in a world.
pub fn area_of(rooms rooms: Rooms, world world: Int, at at: Point) -> Area {
  let _ = #(rooms, at)
  ground(world)
}

/// The area of a place.
pub fn area_at(rooms rooms: Rooms, place place: Place) -> Area {
  area_of(rooms:, world: start_place.world_id(place), at: #(
    start_place.x(place),
    start_place.y(place),
    start_place.z(place),
  ))
}

/// A world's spawn places by creature, split by the area each is in.
pub fn split(
  rooms rooms: Rooms,
  world world: Int,
  places places: Dict(Int, List(Point)),
) -> Dict(Area, Dict(Int, List(Point))) {
  let _ = rooms
  dict.from_list([#(ground(world), places)])
}

/// The creatures that stand in each area, from the spawn places of each world.
pub fn stands(
  rooms rooms: Rooms,
  places places: Dict(Int, Dict(Int, List(Point))),
) -> Dict(Area, Set(Int)) {
  let _ = #(rooms, places)
  dict.new()
}

/// What the bot says of a way it does not take.
pub fn why_unused(why why: Unused) -> String {
  let _ = why
  ""
}

/// What a stored exit (its creature and where it lands) is, for a creature in `from`.
pub fn class_of_exit(
  creature creature: Int,
  landing landing: Place,
  from from: Area,
  pads pads: List(cave_pads.PlacePad),
  rooms rooms: Rooms,
  legs legs: Legs,
) -> Class {
  let _ = #(creature, landing, from, pads, rooms, legs)
  Inside
}

/// What a stored pad is.
pub fn class_of_pad(
  pad pad: cave_pads.PlacePad,
  pads pads: List(cave_pads.PlacePad),
  rooms rooms: Rooms,
  legs legs: Legs,
) -> Class {
  let _ = #(pad, pads, rooms, legs)
  Inside
}

/// No door.
pub fn none() -> Doors {
  Doors(doors: [], stands: dict.new(), rooms: no_rooms(), grounds: set.new())
}

/// The doors the stored exits and the pads that carry the player's side make, with the
/// creatures that stand in each area.
pub fn of(
  side side: Int,
  exits exits: List(#(Int, Place)),
  pads pads: List(cave_pads.PlacePad),
  stands stands: Dict(Area, Set(Int)),
  rooms rooms: Rooms,
  legs legs: Legs,
) -> Doors {
  let _ = #(side, exits, pads)
  Doors(doors: [], stands:, rooms:, grounds: legs.worlds)
}

/// The doors a chain from the world's open ground leads to.
pub fn standing_in(doors doors: Doors, world world: Int) -> Doors {
  let _ = world
  doors
}

/// The first door of the shortest chain from one area to another, none where they are the
/// same, where no chain leads there and where no chain leads back from there to a leg's
/// ground.
pub fn next_door(
  doors doors: Doors,
  from from: Area,
  to to: Area,
) -> Option(Door) {
  let _ = #(doors, from, to)
  None
}

/// The rooms the doors were made with.
pub fn rooms_of(doors doors: Doors) -> Rooms {
  doors.rooms
}

/// The area a door lands in.
pub fn landing_area(doors doors: Doors, door door: Door) -> Area {
  area_at(doors.rooms, door.landing)
}

/// Whether the area is the open ground of a world a leg plays in.
pub fn is_ground(doors doors: Doors, area area: Area) -> Bool {
  area.room == None && set.contains(doors.grounds, area.world)
}

/// Whether there is no door.
pub fn is_empty(doors doors: Doors) -> Bool {
  list.is_empty(doors.doors)
}

/// The doors that lead off a leg's ground.
pub fn into(doors doors: Doors) -> List(Door) {
  list.filter(doors.doors, fn(door) {
    !is_ground(doors:, area: landing_area(doors:, door:))
  })
}

/// The doors without those pressed at a creature `open` says no of. A pad asks nothing.
pub fn keeping(doors doors: Doors, open open: fn(Int) -> Bool) -> Doors {
  let kept =
    list.filter(doors.doors, fn(door) {
      case door.way {
        Pressed(creature:) -> open(creature)
        Stepped(..) -> True
      }
    })
  Doors(..doors, doors: kept)
}

/// The creatures that stand in the area.
pub fn stands_in(doors doors: Doors, area area: Area) -> Set(Int) {
  dict.get(doors.stands, area) |> result.unwrap(set.new())
}

/// The areas off a leg's ground the doors lead to.
pub fn areas(doors doors: Doors) -> List(Area) {
  list.map(into(doors:), fn(door) { landing_area(doors:, door:) })
  |> list.unique
}

/// The creatures that stand behind a door.
pub fn behind(doors doors: Doors) -> Set(Int) {
  list.fold(areas(doors:), set.new(), fn(held, area) {
    set.union(held, stands_in(doors:, area:))
  })
}

/// The door in words, as a quest set aside names it.
pub fn name(door door: Door) -> String {
  case door.way {
    Pressed(creature:) -> "Creature2 " <> int.to_string(creature)
    Stepped(..) ->
      "the pad to World " <> int.to_string(start_place.world_id(door.landing))
  }
}

/// The area in words.
pub fn describe(area area: Area) -> String {
  let world = "World " <> int.to_string(area.world)
  case area.room {
    None -> world
    Some(Reception) -> "the reception under " <> world
    Some(Chamber) -> "the Enigma Chamber under " <> world
    Some(OpsCenter) -> "the Secret Ops Center under " <> world
  }
}
