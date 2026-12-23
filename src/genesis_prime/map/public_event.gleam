//// The public events a map runs: who takes part in each and how far its objectives are.
//// A rule of the map: it takes what happened to the map's players and answers what each is
//// told.

import genesis_prime/data/gap
import genesis_prime/data/world/public_event.{type Event}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/public_event/news.{type News}
import gleam/option.{type Option, None}

/// How a player's unit left the map.
pub type Removal {
  /// Its client goes on: it goes to a camp or a Holocrypt and is told what it left.
  Camped
  /// Its client is gone.
  Ended
}

/// What happens to the map's events.
pub type Input {
  /// A player's client is ready in the map: once for each stay.
  Loaded(player: UnitAddress, place: Place)
  /// A `Loaded` player moved.
  Moved(player: UnitAddress, place: Place)
  /// A player left the map.
  Removed(player: UnitAddress, why: Removal)
  /// A player struck the killing blow on `unit`.
  Killed(by: UnitAddress, unit: target_group.Unit)
  /// A deadline passed (`next_deadline`), with where each `Loaded` player stands when
  /// `standing_wanted` asks for them.
  Due(standing: List(#(UnitAddress, Place)))
}

/// The events of one map that can run.
pub opaque type State {
  State(events: List(Event))
}

/// The state of a map whose world has these events and stores these creatures. An event that
/// cannot be run to its end never starts.
pub fn new(
  events events: List(Event),
  stored _stored: List(target_group.Unit),
) -> State {
  State(events:)
}

/// Apply one input at `now_ms`, after every deadline due by then, and answer what each player
/// is told, in the order it is told.
pub fn step(
  state state: State,
  input _input: Input,
  now_ms _now_ms: Int,
) -> #(State, List(#(UnitAddress, News))) {
  #(state, [])
}

/// The earliest time at which the state changes by itself, `None` for no such time.
pub fn next_deadline(_state: State) -> Option(Int) {
  None
}

/// Whether a `Due` at `now_ms` needs the places of the map's players: an event's rest has
/// ended and whoever stands in it has not joined yet.
pub fn standing_wanted(state _state: State, now_ms _now_ms: Int) -> Bool {
  False
}

/// The `publicEventObjectiveTypeEnum` values the rule runs.
pub fn handled_types() -> List(Int) {
  []
}

/// What the rule does not do.
pub fn gaps() -> List(gap.Entry) {
  []
}
