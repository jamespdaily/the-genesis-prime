//// The goals, timer, medals, windows and doors a place's event describes, as the
//// server's dungeon rows.

import genesis_prime/data/world/dungeon_rows
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import tools/import_place/facts.{type Facts}
import tools/import_place/place_file.{type Event, type Missing, type Place}

/// A goal's row with the source of each of its values.
pub type Goal {
  Goal(
    row: dungeon_rows.GoalRow,
    source: String,
    creature_source: Option(String),
    location_source: Option(String),
    area_source: Option(String),
  )
}

pub type Timer {
  Timer(objective_id: Int, within_ms: Int, source: String)
}

pub type Medals {
  Medals(bronze: Int, silver: Int, gold: Int, source: String)
}

pub type Window {
  Window(row: dungeon_rows.WindowRow, source: String)
}

/// What keeps the event from being written.
pub type Stop {
  GoalTwice(objective_id: Int)
  TimerRows(ids: List(Int))
  NotOfEvent(objective_id: Int)
  NoHome(objective_id: Int)
}

pub type Goals {
  Goals(
    goals: List(Goal),
    timer: Timer,
    medals: Option(Medals),
    windows: List(Window),
    /// The phases that wait for a goal that is not run, with that goal.
    waiting: Dict(Int, Int),
    not_run: List(Int),
    /// The main goals with no home that no one named to leave out.
    homeless: List(Int),
    missing: List(Missing),
  )
}

/// The event's goals. `leave_out` are the goals a person takes out of the run.
pub fn goals(
  event _event: Event,
  place _place: Place,
  facts _facts: Facts,
  leave_out _leave_out: List(Int),
) -> Result(Goals, Stop) {
  todo
}
