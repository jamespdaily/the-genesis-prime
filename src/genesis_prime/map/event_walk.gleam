//// The walk a dungeon's event has one creature make.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/dungeon_event.{type Company, type Mark}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path.{type Path}
import genesis_prime/shared/creature/spawn.{type WalkLeg, Along}
import gleam/option.{type Option, None}

/// A walk under way.
pub opaque type State {
  State(at: Place)
}

/// The walk of `legs`, started at `now_ms`; `Error` for legs that do not begin with a way.
pub fn start(
  company _company: Company,
  legs legs: List(WalkLeg),
  now_ms _now_ms: Int,
) -> Result(State, Nil) {
  case legs {
    [Along(points: [from, ..]), ..] -> Ok(State(at: from))
    _ -> Error(Nil)
  }
}

pub fn path(state state: State) -> Path {
  creature_path.Standing(at: state.at)
}

pub fn next_change(state _state: State) -> Option(Int) {
  None
}

pub fn changed(state state: State, at_ms _at_ms: Int) -> State {
  state
}

pub fn cleared(
  state state: State,
  dead _dead: fn(List(Creature2Id)) -> Bool,
  now_ms _now_ms: Int,
) -> State {
  state
}

pub fn accompanied(
  state state: State,
  living _living: List(Place),
  now_ms _now_ms: Int,
) -> State {
  state
}

pub fn wants_company(state _state: State) -> Bool {
  False
}

pub fn reached(state _state: State, mark _mark: Mark) -> Bool {
  False
}

pub fn ambushed(
  state _state: State,
  creatures _creatures: List(Creature2Id),
) -> Bool {
  False
}
