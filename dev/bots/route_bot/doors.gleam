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
//// - A chain of doors counts only where the bot can get back from its end to the ground of the
////   leg it plays (`standing_in`).

import bots/game_client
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

/// A place this near a room's landing is in the room: a marked guess.
const room_metres = 150.0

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

/// The rooms, each landing read from the tables; the error is a landing's WorldLocation2 id
/// the tables hold no place for.
pub fn rooms(tables tables: table_store.Tables) -> Result(Rooms, Int) {
  list.try_map(room_landings, fn(landing) {
    let #(id, room) = landing
    world_location2.get(tables:, id: WorldLocation2Id(id))
    |> result.try(start_place.of_row)
    |> result.map(fn(place) { #(room, place) })
    |> result.replace_error(id)
  })
  |> result.map(Rooms)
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
  let near =
    list.filter_map(rooms.landings, fn(landing) {
      let #(room, place) = landing
      let apart = fn(a: Float, b: Float) { { a -. b } *. { a -. b } }
      let squared =
        apart(start_place.x(place), at.0)
        +. apart(start_place.y(place), at.1)
        +. apart(start_place.z(place), at.2)
      case
        start_place.world_id(place) == world
        && squared <=. room_metres *. room_metres
      {
        True -> Ok(#(room, squared))
        False -> Error(Nil)
      }
    })
    |> list.sort(fn(a, b) { float.compare(a.1, b.1) })
  case near {
    [#(room, _), ..] -> Area(world:, room: Some(room))
    [] -> ground(world)
  }
}

/// The area of a place.
pub fn area_at(rooms rooms: Rooms, place place: Place) -> Area {
  area_of(
    rooms:,
    world: start_place.world_id(place),
    at: game_client.point_of(place:),
  )
}

/// A world's spawn places by creature, split by the area each is in.
pub fn split(
  rooms rooms: Rooms,
  world world: Int,
  places places: Dict(Int, List(Point)),
) -> Dict(Area, Dict(Int, List(Point))) {
  use held, creature, points <- dict.fold(places, dict.new())
  use held, at <- list.fold(points, held)
  use areas <- dict.upsert(held, area_of(rooms:, world:, at:))
  let creatures = option.unwrap(areas, dict.new())
  dict.upsert(creatures, creature, fn(near) {
    list.append(option.unwrap(near, []), [at])
  })
}

/// The creatures that stand in each area, from the spawn places of each world.
pub fn stands(
  rooms rooms: Rooms,
  places places: Dict(Int, Dict(Int, List(Point))),
) -> Dict(Area, Set(Int)) {
  use held, world, places <- dict.fold(places, dict.new())
  use held, area, creatures <- dict.fold(split(rooms:, world:, places:), held)
  dict.insert(held, area, set.from_list(dict.keys(creatures)))
}

/// What the bot says of a way it does not take.
pub fn why_unused(why why: Unused) -> String {
  "not used yet: "
  <> case why {
    BetweenLegsGrounds ->
      "it moves between two legs' grounds, which the route does by its own travel"
    NoWayBack -> "no stored pad leads out of the world it lands in"
  }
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
  use <- bool.guard(
    when: set.contains(legs.start_exits, creature),
    return: StartZonesExit,
  )
  class_of_way(from:, to: area_at(rooms:, place: landing), pads:, legs:)
}

/// What a stored pad is.
pub fn class_of_pad(
  pad pad: cave_pads.PlacePad,
  pads pads: List(cave_pads.PlacePad),
  rooms rooms: Rooms,
  legs legs: Legs,
) -> Class {
  class_of_way(
    from: area_at(rooms:, place: pad.pad),
    to: area_at(rooms:, place: pad.landing),
    pads:,
    legs:,
  )
}

/// What a way from one area to another is.
fn class_of_way(
  from from: Area,
  to to: Area,
  pads pads: List(cave_pads.PlacePad),
  legs legs: Legs,
) -> Class {
  use <- bool.guard(when: from == to, return: Inside)
  let legs_ground = fn(area: Area) {
    area.room == None && set.contains(legs.worlds, area.world)
  }
  use <- bool.guard(
    when: legs_ground(from) && legs_ground(to),
    return: NotUsed(BetweenLegsGrounds),
  )
  let leads_out =
    list.any(pads, fn(pad) {
      start_place.world_id(pad.pad) == to.world
      && start_place.world_id(pad.landing) != to.world
    })
  case set.contains(legs.worlds, to.world) || leads_out {
    True -> Usable
    False -> NotUsed(NoWayBack)
  }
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
  let pads =
    list.filter(pads, fn(pad) {
      pad.side == None || pad.side == Some(Faction2Id(side))
    })
  let pressed =
    list.flat_map(exits, fn(exit) {
      let #(creature, landing) = exit
      use #(from, stand) <- list.filter_map(dict.to_list(stands))
      case
        set.contains(stand, creature),
        class_of_exit(creature:, landing:, from:, pads:, rooms:, legs:)
      {
        True, Usable -> Ok(Door(from:, way: Pressed(creature:), landing:))
        _, _ -> Error(Nil)
      }
    })
  let stepped =
    list.filter_map(pads, fn(pad) {
      case class_of_pad(pad:, pads:, rooms:, legs:) {
        Usable ->
          Ok(Door(
            from: area_at(rooms:, place: pad.pad),
            way: Stepped(pad: pad.pad),
            landing: pad.landing,
          ))
        _ -> Error(Nil)
      }
    })
  Doors(
    doors: list.append(pressed, stepped),
    stands:,
    rooms:,
    grounds: legs.worlds,
  )
}

/// The doors of a leg that plays in the world: those a chain from its open ground leads to,
/// and from whose landing a chain leads back to it, as another leg's ground is no way home.
pub fn standing_in(doors doors: Doors, world world: Int) -> Doors {
  let home = ground(world)
  let reached = chains(doors:, from: home)
  let kept =
    list.filter(doors.doors, fn(door) {
      let to = landing_area(doors:, door:)
      { door.from == home || dict.has_key(reached, door.from) }
      && { to == home || dict.has_key(chains(doors:, from: to), home) }
    })
  Doors(..doors, doors: kept)
}

/// The first door of the shortest chain from one area to another, none where they are the
/// same, where no chain leads there and where no chain leads back from there to a leg's
/// ground.
pub fn next_door(
  doors doors: Doors,
  from from: Area,
  to to: Area,
) -> Option(Door) {
  use <- bool.guard(when: from == to, return: None)
  let back =
    is_ground(doors:, area: to)
    || list.any(dict.keys(chains(doors:, from: to)), is_ground(doors, _))
  case dict.get(chains(doors:, from:), to), back {
    Ok(door), True -> Some(door)
    _, _ -> None
  }
}

/// The areas a chain of doors leads to from the area, each with the first door of a shortest
/// chain there.
fn chains(doors doors: Doors, from from: Area) -> Dict(Area, Door) {
  spread(doors:, edge: [#(from, None)], seen: set.from_list([from]), found: [])
  |> dict.from_list
}

/// One length of chain after another, from the areas `edge` reached last, each with the
/// first door of its chain.
fn spread(
  doors doors: Doors,
  edge edge: List(#(Area, Option(Door))),
  seen seen: Set(Area),
  found found: List(#(Area, Door)),
) -> List(#(Area, Door)) {
  use <- bool.guard(when: list.is_empty(edge), return: found)
  let #(next, seen, found) =
    list.fold(edge, #([], seen, found), fn(held, reached) {
      let #(area, first) = reached
      use held, door <- list.fold(doors.doors, held)
      let to = area_at(doors.rooms, door.landing)
      let #(next, seen, found) = held
      case door.from == area && !set.contains(seen, to) {
        False -> held
        True -> {
          let first = option.unwrap(first, door)
          #([#(to, Some(first)), ..next], set.insert(seen, to), [
            #(to, first),
            ..found
          ])
        }
      }
    })
  spread(doors:, edge: list.reverse(next), seen:, found:)
}

/// The rooms the doors were made with.
pub fn rooms_of(doors doors: Doors) -> Rooms {
  doors.rooms
}

/// The area a door lands in.
pub fn landing_area(doors doors: Doors, door door: Door) -> Area {
  area_at(doors.rooms, door.landing)
}

/// The zone the bot is in once a move put it in another area, none where the area is the
/// same and it keeps its zone: that of the door from its area that lands there, else of a door
/// that lands in the area. On a leg's open ground, which many doors land on, it is the leg's
/// zone where no door from its area lands there, as a Holocrypt's move.
pub fn zone_on_arrival(
  doors doors: Doors,
  from from: Area,
  to to: Area,
  leg_zone leg_zone: Int,
) -> Option(Int) {
  use <- bool.guard(when: from == to, return: None)
  let landing_there =
    list.filter(doors.doors, fn(door) { landing_area(doors:, door:) == to })
  list.find(landing_there, fn(door) { door.from == from })
  |> result.lazy_or(fn() {
    case is_ground(doors:, area: to) {
      True -> Error(Nil)
      False -> list.first(landing_there)
    }
  })
  |> result.map(fn(door) { start_place.world_zone_id(door.landing) })
  |> result.unwrap(leg_zone)
  |> Some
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

/// An area where one of the creatures stands, whether or not a door leads there.
pub fn area_with(
  doors doors: Doors,
  creatures creatures: List(Int),
) -> Result(Area, Nil) {
  dict.to_list(doors.stands)
  |> list.find(fn(held) { list.any(creatures, set.contains(held.1, _)) })
  |> result.map(fn(held) { held.0 })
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
