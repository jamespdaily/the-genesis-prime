//// The doors the route bot goes through. A **door** is a stored exit or teleporter pad that
//// leads from a leg's world to a world no leg plays in, and that has a stored way back:
////
//// ```
//// a leg's world ──door (a press of a creature, or a step on a pad)──▶ a world no leg plays in
////               ◀──way back (a step on a pad)───────────────────────
//// ```
////
//// A way back is a pad alone: an exit's row names no world it stands in. A start zone's exit
//// is the route's own change of leg, and a place with no way back is
//// not entered.

import genesis_prime/data/table/id.{Faction2Id}
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place.{type Place}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// One way through: a creature that is pressed, or a teleporter pad that is stepped on.
pub type Door {
  Pressed(creature: Int, landing: Place)
  Stepped(pad: Place, landing: Place)
}

/// What one stored row is to the bot.
pub type Class {
  /// An exit the route leaves a start zone by.
  StartZonesExit
  /// A door.
  Into
  /// A door's way back.
  Back
  /// A pad that moves within one world.
  Inside
  /// A way into a world no stored pad leads out of.
  NoWayBack
  /// A way into a world a leg plays in, which the route reaches by its own travel.
  IntoALegsWorld
  /// Between two worlds no leg plays in: no stored row is one, and the bot takes none.
  Unclassed
}

/// The doors of a run, and who stands in each world they lead to.
pub opaque type Doors {
  Doors(into: List(Door), back: List(Door), stands: Dict(Int, Set(Int)))
}

/// What the classes read of the route: the worlds its legs play in and the exits its start
/// zones' legs leave by (`route_bot.door_legs`).
pub type Legs {
  Legs(worlds: Set(Int), start_exits: Set(Int))
}

/// Whether a stored pad leads from the world to a leg's.
fn has_way_back(
  from from: Int,
  pads pads: List(cave_pads.PlacePad),
  legs legs: Legs,
) -> Bool {
  list.any(pads, fn(pad) {
    start_place.world_id(pad.pad) == from
    && set.contains(legs.worlds, start_place.world_id(pad.landing))
  })
}

/// What a stored exit (its creature and where it lands) is, with the stored pads.
pub fn class_of_exit(
  creature creature: Int,
  landing landing: Place,
  pads pads: List(cave_pads.PlacePad),
  legs legs: Legs,
) -> Class {
  let to = start_place.world_id(landing)
  use <- bool.guard(
    when: set.contains(legs.start_exits, creature),
    return: StartZonesExit,
  )
  use <- bool.guard(when: set.contains(legs.worlds, to), return: IntoALegsWorld)
  case has_way_back(from: to, pads:, legs:) {
    True -> Into
    False -> NoWayBack
  }
}

/// What a stored pad is, with the stored pads.
pub fn class_of_pad(
  pad pad: cave_pads.PlacePad,
  pads pads: List(cave_pads.PlacePad),
  legs legs: Legs,
) -> Class {
  let from = start_place.world_id(pad.pad)
  let to = start_place.world_id(pad.landing)
  use <- bool.guard(when: from == to, return: Inside)
  case set.contains(legs.worlds, from), set.contains(legs.worlds, to) {
    True, True -> IntoALegsWorld
    True, False ->
      case has_way_back(from: to, pads:, legs:) {
        True -> Into
        False -> NoWayBack
      }
    False, True -> Back
    False, False -> Unclassed
  }
}

/// No door.
pub fn none() -> Doors {
  Doors(into: [], back: [], stands: dict.new())
}

/// The doors the stored exits and the pads that carry the player's side make, with the
/// creatures that stand in each world.
pub fn of(
  side side: Int,
  exits exits: List(#(Int, Place)),
  pads pads: List(cave_pads.PlacePad),
  stands stands: Dict(Int, Set(Int)),
  legs legs: Legs,
) -> Doors {
  let pads =
    list.filter(pads, fn(pad) {
      pad.side == None || pad.side == Some(Faction2Id(side))
    })
  let pressed =
    list.filter_map(exits, fn(exit) {
      case class_of_exit(creature: exit.0, landing: exit.1, pads:, legs:) {
        Into -> Ok(Pressed(creature: exit.0, landing: exit.1))
        _ -> Error(Nil)
      }
    })
  let classed =
    list.map(pads, fn(pad) {
      #(
        class_of_pad(pad:, pads:, legs:),
        Stepped(pad: pad.pad, landing: pad.landing),
      )
    })
  Doors(
    into: list.append(pressed, list.key_filter(classed, Into)),
    back: list.key_filter(classed, Back),
    stands:,
  )
}

/// The doors that stand in the leg's world: a story world has one portal in each side's
/// capital, and the bot presses what stands where it plays.
pub fn standing_in(doors doors: Doors, world world: Int) -> Doors {
  let here = stands_in(doors:, world:)
  let into =
    list.filter(doors.into, fn(door) {
      case door {
        Pressed(creature:, ..) -> set.contains(here, creature)
        Stepped(pad:, ..) -> start_place.world_id(pad) == world
      }
    })
  Doors(..doors, into:)
}

/// Whether there is no door.
pub fn is_empty(doors doors: Doors) -> Bool {
  list.is_empty(doors.into) && list.is_empty(doors.back)
}

/// The doors that lead out of a leg's world.
pub fn into(doors doors: Doors) -> List(Door) {
  doors.into
}

/// The door that leads to the world.
pub fn to(doors doors: Doors, world world: Int) -> Option(Door) {
  list.find(doors.into, fn(door) { start_place.world_id(door.landing) == world })
  |> option.from_result
}

/// The way back from the world to a leg's.
pub fn back(doors doors: Doors, from from: Int) -> Option(Door) {
  list.find(doors.back, fn(door) {
    case door {
      Stepped(pad:, ..) -> start_place.world_id(pad) == from
      Pressed(..) -> False
    }
  })
  |> option.from_result
}

/// The doors without those pressed at a creature `open` says no of. A pad asks nothing.
pub fn keeping(doors doors: Doors, open open: fn(Int) -> Bool) -> Doors {
  let into =
    list.filter(doors.into, fn(door) {
      case door {
        Pressed(creature:, ..) -> open(creature)
        Stepped(..) -> True
      }
    })
  Doors(..doors, into:)
}

/// The creatures that stand in the world.
pub fn stands_in(doors doors: Doors, world world: Int) -> Set(Int) {
  dict.get(doors.stands, world) |> result.unwrap(set.new())
}

/// The creatures that stand behind a door.
pub fn behind(doors doors: Doors) -> Set(Int) {
  list.fold(doors.into, set.new(), fn(held, door) {
    set.union(
      held,
      stands_in(doors:, world: start_place.world_id(door.landing)),
    )
  })
}

/// The worlds the doors lead to.
pub fn worlds(doors doors: Doors) -> List(Int) {
  list.map(doors.into, fn(door) { start_place.world_id(door.landing) })
}

/// The door in words, as a quest set aside names it.
pub fn name(door door: Door) -> String {
  case door {
    Pressed(creature:, ..) -> "Creature2 " <> int.to_string(creature)
    Stepped(landing:, ..) ->
      "the pad to World " <> int.to_string(start_place.world_id(landing))
  }
}
