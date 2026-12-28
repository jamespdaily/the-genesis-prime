//// Everything one place writes and says, from its files and the facts.

import genesis_prime/data/world/dungeon_rows
import gleam/option.{type Option}
import tools/import_place/facts.{type Facts}
import tools/import_place/goals
import tools/import_place/grade
import tools/import_place/kit
import tools/import_place/place_file.{
  type Door, type Event, type Missing, type Place,
}

/// What a person settles on the command line.
pub type Options {
  Options(leave_out: List(Int), exit: Option(Int), entrance: Option(Int))
}

/// What ends the run.
pub type Failure {
  NoRow(what: String)
  NoProp(prop: Int, name: String)
  Event(goals.Stop)
}

/// What a dry run names and goes on past, and a written run does not.
pub type Stop {
  NoExit
  NoEntrance
  NoHome(objective_id: Int)
}

/// A creature and the goal it counts for that a faction cannot attack.
pub type Unattackable {
  Unattackable(creature_id: Int, objective_id: Int, faction_id: Int)
}

/// A goal that needs more units than stand.
pub type Short {
  Short(objective_id: Int, needed: Int, stands: Int)
}

pub type Plan {
  Plan(
    /// The dungeon rows with no pads or walks.
    rows: dungeon_rows.Rows,
    goals: goals.Goals,
    /// The sources of the dungeon, of its event and of each door.
    dungeon_source: String,
    circle_source: Option(String),
    event_source: String,
    door_sources: List(#(dungeon_rows.DoorRow, String)),
    spawns: grade.Graded,
    doors: grade.Graded,
    kit: kit.Kit,
    short: List(Short),
    unattackable: List(Unattackable),
    missing: List(Missing),
    stops: List(Stop),
  )
}

/// A claimed door of the file as a stand.
pub fn door_stand(door _door: Door) -> place_file.Stand {
  todo
}

pub fn plan(
  place _place: Place,
  event _event: Event,
  facts _facts: Facts,
  options _options: Options,
) -> Result(Plan, Failure) {
  todo
}
