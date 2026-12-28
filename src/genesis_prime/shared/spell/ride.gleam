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
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/unit/unit_id_range
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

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

/// The ride the viewers of its rider are told of: the rider's ride, with the level and faction
/// its mount takes from the rider.
pub type Ridden {
  Ridden(ride: Ride, level: Int, faction_id: Int)
}

/// The ride a viewer holds of a rider it shows: `made` is False when the viewer could not make
/// its mount, which it then does not try again.
pub type Seen {
  Seen(ride: Ride, made: Bool)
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
  State(ride: None, made: 0)
}

/// The ride that is on.
pub fn riding(state state: State) -> Option(Ride) {
  state.ride
}

/// The state after one input, and what the holder carries out.
pub fn step(state state: State, input input: Input) -> #(State, List(Effect)) {
  case input {
    Mounted(owner:, key:, mount:, alive:) ->
      mounted(state:, owner:, key:, mount:, alive:)
    LeaveAsked | OwnerDied | OwnerLeft | ServerMoved ->
      ending(state:, which: fn(_) { True })
    // Daze takes a player off its mount (Spell4 56476) though it stops nobody.
    Held(states:, stopping_mask:) -> {
      let thrown =
        list.contains(states, crowd_control_state.Daze)
        || result.is_ok(crowd_control.first_masked(
          mask: stopping_mask,
          held: states,
        ))
      ending(state:, which: fn(_) { thrown })
    }
    // One hit from a creature does not throw the rider off: a guess. This arm and its row
    // of the ride's tests are the one place that says so.
    HitTaken -> #(state, [])
    CastEnded(cast_id:) ->
      ending(state:, which: fn(ride) { ride.key.cast_id == cast_id })
    // No mount was made, so none is left: only the cast ends.
    NotMade(cast_id:) ->
      case state.ride {
        Some(ride) if ride.key.cast_id == cast_id -> #(
          State(..state, ride: None),
          [EndCast(cast_id)],
        )
        Some(_) | None -> #(state, [])
      }
  }
}

/// The caster rides the mount of this row. A dead caster gets none and its cast ends; another
/// ride ends first.
fn mounted(
  state state: State,
  owner owner: Int,
  key key: Key,
  mount mount: Mount,
  alive alive: Bool,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: !alive, return: #(state, [EndCast(key.cast_id)]))
  use <- bool.guard(
    when: option.map(state.ride, fn(ride) { ride.key }) == Some(key),
    return: #(state, []),
  )
  let #(state, ended) = ending(state:, which: fn(_) { True })
  let ride =
    Ride(
      key:,
      mount:,
      unit_id: unit_id_range.mount_unit_id(rider: owner, count: state.made),
    )
  #(
    State(ride: Some(ride), made: state.made + 1),
    list.append(ended, [Boarded(ride)]),
  )
}

/// The ride over, when there is one and `which` picks it: its mount left and its cast ended.
fn ending(
  state state: State,
  which which: fn(Ride) -> Bool,
) -> #(State, List(Effect)) {
  case state.ride {
    Some(ride) ->
      case which(ride) {
        True -> #(State(..state, ride: None), [
          Left(ride),
          EndCast(ride.key.cast_id),
        ])
        False -> #(state, [])
      }
    None -> #(state, [])
  }
}
