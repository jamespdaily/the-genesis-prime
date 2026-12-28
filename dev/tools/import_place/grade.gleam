//// Where each creature of a place stands and how much its place is worth.

import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}
import tools/import_place/facts.{type Creature, type Facts, type Sighting}
import tools/import_place/place_file.{type Point, type Stand}
import tools/jabbithole_location

/// The `source` of a stored spawn.
pub type Source {
  Client
  Bezgelor
  BezgelorGuess
  RetailRecord(sighting: Sighting)
}

/// A stand that is written. `rotation` is `rotation_x` in radians.
pub type Placed {
  Placed(
    stand: Stand,
    creature: Creature,
    source: Source,
    at: Point,
    rotation: Float,
    facing_guess: Bool,
    area_id: Int,
  )
}

pub type Reason {
  NoNormalCreature
  WaitsFor(objective_id: Int)
  NoFloor(nearest: Option(Float))
}

pub type LeftOut {
  LeftOut(stand: Stand, reason: Reason)
}

pub type Graded {
  Graded(placed: List(Placed), left_out: List(LeftOut))
}

/// Each stand graded or left out. `waiting` are the phases that wait for a goal
/// that is not run. `Error` is a Creature2 the client has no row of.
pub fn stands(
  stands _stands: List(Stand),
  waiting _waiting: Dict(Int, Int),
  facts _facts: Facts,
) -> Result(Graded, Int) {
  todo
}

/// The plain lower-case name a creature and a page are matched by.
pub fn key(name _name: String) -> String {
  todo
}

/// The places of the pages' locations on the maps of one world, by name.
pub fn sightings_by_name(
  pages _pages: List(jabbithole_location.Page),
  maps _maps: Set(String),
) -> Dict(String, List(Sighting)) {
  todo
}
