//// The rule of the mount a unit rides: none or one ride, and what each input does to it. A pure
//// module; the rider's unit process carries its effects out
//// (genesis_prime/unit/ride/ride_step).
////
//// ```
//// cast rule's go ─▶ Mounted(key, mount) ──────────▶ rule ─▶ Boarded(ride) ─▶ mount made, seat, control
//// 0x01AF, a server move, a stopping state ────────▶      ─▶ Left(ride)    ─▶ rider back, seat left, mount gone
//// death, map leave ───────────────────────────────▶      ─▶ EndCast(id)   ─▶ the cast rule ends the ride's cast
//// the cast no longer holds the mount row ─────────▶
//// ```
////
//// - **A ride's key** is (cast id, Spell4Effects row id).
//// - **The end** of a ride is one way, whatever caused it: it is forgotten, its cast is ended
////   and its mount is taken away. A later input that names it changes nothing.

import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/table/id.{type Creature2Id, type Spell4EffectsId}
import gleam/option.{type Option}

/// Which ride: the cast and the SummonMount row of it.
pub type Key {
  Key(cast_id: Int, effect_id: Spell4EffectsId)
}

/// What a mount row puts under its caster: the creature, its UnitVehicle and the ItemDisplay
/// of a hoverboard's board, 0 for none.
pub type Mount {
  Mount(creature_id: Creature2Id, vehicle_id: Int, board_display_id: Int)
}

/// The ride that is on: its key, its mount and the mount's unit id.
pub type Ride {
  Ride(key: Key, mount: Mount, unit_id: Int)
}

/// The ride, if any, and how many mount ids the rider has taken.
pub opaque type State {
  State(ride: Option(Ride), made: Int)
}

/// What the holder tells the rule.
pub type Input {
  /// A go of the unit `owner` applied a mount row. `alive` is False when the caster is dead at
  /// the go.
  Mounted(owner: Int, key: Key, mount: Mount, alive: Bool)
  /// The client asked to get off (0x01AF).
  LeaveAsked
  /// The rider died.
  OwnerDied
  /// The rider leaves the map.
  OwnerLeft
  /// The server moves the rider to another place.
  ServerMoved
  /// The crowd-control states the rider holds now, and the mask of those that stop a unit.
  Held(states: List(CrowdControlState), stopping_mask: Int)
  /// A creature's blow landed on the rider.
  HitTaken
  /// The cast `cast_id` no longer holds its mount row.
  CastEnded(cast_id: Int)
  /// The holder could not make the mount of the cast `cast_id`.
  NotMade(cast_id: Int)
}

/// What the holder carries out, in order.
pub type Effect {
  /// The ride is on: its mount is made and the rider seated on it.
  Boarded(ride: Ride)
  /// The ride is over: the rider is put back and the mount taken away.
  Left(ride: Ride)
  /// The cast `cast_id` ends.
  EndCast(cast_id: Int)
}

/// No ride.
pub fn new() -> State {
  State(ride: option.None, made: 0)
}

/// The ride that is on.
pub fn riding(state state: State) -> Option(Ride) {
  state.ride
}

/// The state after one input, and what the holder carries out.
pub fn step(state state: State, input _input: Input) -> #(State, List(Effect)) {
  #(state, [])
}
