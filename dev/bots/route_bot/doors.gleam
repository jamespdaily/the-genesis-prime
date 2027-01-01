//// The doors the route bot goes through: a stored exit or pad that leads from a leg's world
//// to a world no leg plays in, with a stored way back.

import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place.{type Place}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}
import gleam/set.{type Set}

/// One way through: a creature that is pressed, or a teleporter pad that is stepped on.
pub type Door {
  Pressed(creature: Int, landing: Place)
  Stepped(pad: Place, landing: Place)
}

/// What one stored row is to the bot.
pub type Class {
  StartZonesExit
  Into
  Back
  Inside
  NoWayBack
  IntoALegsWorld
  Unclassed
}

/// The doors of a run, and who stands in each world they lead to.
pub opaque type Doors {
  Doors(into: List(Door), back: List(Door), stands: Dict(Int, Set(Int)))
}

/// What a stored exit (its creature and where it lands) is, with the stored pads.
pub fn class_of_exit(
  creature _creature: Int,
  landing _landing: Place,
  pads _pads: List(cave_pads.PlacePad),
) -> Class {
  Unclassed
}

/// What a stored pad is, with the stored pads.
pub fn class_of_pad(
  pad _pad: cave_pads.PlacePad,
  pads _pads: List(cave_pads.PlacePad),
) -> Class {
  Unclassed
}

/// No door.
pub fn none() -> Doors {
  Doors(into: [], back: [], stands: dict.new())
}

/// The doors the stored exits and pads make, with the creatures that stand in each world.
pub fn of(
  exits _exits: List(#(Int, Place)),
  pads _pads: List(cave_pads.PlacePad),
  stands _stands: Dict(Int, Set(Int)),
) -> Doors {
  none()
}

/// The doors that lead out of a leg's world.
pub fn into(doors doors: Doors) -> List(Door) {
  doors.into
}

/// The door that leads to the world.
pub fn to(doors _doors: Doors, world _world: Int) -> Option(Door) {
  None
}

/// The way back from the world to a leg's.
pub fn back(doors _doors: Doors, from _from: Int) -> Option(Door) {
  None
}
