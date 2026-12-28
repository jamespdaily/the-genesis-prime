//// One bezgelor place file and its public event, read into typed rows.
////
//// Every key of a file is read, known to hold nothing a server needs (prose and
//// bookkeeping), or listed in `missing`, so a key that is new to this reader is
//// never dropped in silence. A value of the wrong type refuses the file.

import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// The `provenance` of a value.
pub type Mark {
  Derived
  Reference
  Guess
}

pub type Point {
  Point(x: Float, y: Float, z: Float)
}

pub type Circle {
  Circle(at: Point, radius: Float, mark: Mark)
}

/// A creature the file stands somewhere. `creature_id` is the Normal one, `None`
/// for a creature given for Veteran alone. `yaw` is in degrees, `phase` 0 for none,
/// `prop` the claimed ActivePropId, 0 for none.
pub type Stand {
  Stand(
    id: String,
    creature_id: Option(Int),
    name: String,
    at: Point,
    yaw: Float,
    mark: Mark,
    phase: Int,
    keep_height: Bool,
    prop: Int,
    open: Bool,
  )
}

pub type EntranceKind {
  Start
  OpenWorldPortal
  ExitPortal
  Outpost
}

pub type Entrance {
  Entrance(
    kind: EntranceKind,
    world_id: Int,
    creature_id: Option(Int),
    location_id: Option(Int),
    at: Point,
    faction_id: Option(Int),
    triggers: List(Circle),
    mark: Mark,
  )
}

pub type Door {
  Door(
    creature_id: Int,
    name: String,
    opens_on: Option(Int),
    at: Point,
    yaw: Float,
    mark: Mark,
    prop: Int,
  )
}

/// One entry of a boss's timetable.
pub type Ability {
  Ability(name: String, spell4_id: Option(Int), first_ms: Int, every_ms: Int)
}

/// An entry of `encounters` or `trash`: its auto-attack spells (none where the file
/// says `true`) and its timetable.
pub type Encounter {
  Encounter(
    id: String,
    objective_id: Option(Int),
    creature_id: Option(Int),
    mark: Mark,
    autos: List(Int),
    abilities: List(Ability),
  )
}

/// A thing the file holds that the server has no home for.
pub type Missing {
  Missing(key: String, what: String)
}

pub type Place {
  Place(
    slug: String,
    world_id: Int,
    event_ids: List(Int),
    finder_map_ids: List(Int),
    timer_bonus_minutes: Option(Int),
    entrances: List(Entrance),
    doors: List(Door),
    stands: List(Stand),
    encounters: List(Encounter),
    teleports: List(Int),
    missing: List(Missing),
  )
}

/// What a goal's `credit` names.
pub type Credit {
  Kill(List(Int))
  Activate(List(Int))
  Interact(List(Int))
}

/// What a phase of the event waits for.
pub type Trigger {
  Active(objective_id: Int)
  Succeeded(objective_id: Int)
}

pub type Thresholds {
  Thresholds(bronze: Int, silver: Int, gold: Int)
}

pub type Event {
  Event(
    id: Int,
    mark: Mark,
    sequence: List(List(Int)),
    bonus: List(Int),
    credit: Dict(Int, Credit),
    counts: Dict(Int, Int),
    enter: List(Int),
    enter_zones: Dict(Int, Int),
    locations: Dict(Int, Int),
    centers: Dict(Int, Point),
    radii: Dict(Int, Float),
    phases: List(#(Int, Trigger)),
    early_kills: List(Int),
    thresholds: Option(Thresholds),
    missing: List(Missing),
  )
}

pub type Refusal {
  Refusal(file: String, field: String, why: String)
}

/// The place of the file's text.
pub fn place(file _file: String, text _text: String) -> Result(Place, Refusal) {
  todo
}

/// The first event of `event_ids` in the events file's text.
pub fn event(
  file _file: String,
  text _text: String,
  event_ids _event_ids: List(Int),
) -> Result(Event, Refusal) {
  todo
}
