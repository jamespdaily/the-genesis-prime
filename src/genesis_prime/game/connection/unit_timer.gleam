//// The unit's timers: which family owns a timer's id, and what the unit does when the timers
//// of its core fire.
////
//// ```
//// TimerId ─ of ─▶ CastTimer | StrikeTimer | ResourceTimer | RegenerationTimer | DeparturesTimer
////                  │             │              │                  │                  │
////                  ▼             ▼              ▼                  ▼                  ▼
////               cast_due     strike_due     resource.timer_fired   regeneration_due   departures.due
//// ```
////
//// - **One owner per id**, in this order: the cast rule (`cast_state.owns`), the strike rule
////   (`strike.owns`), the class resource (`class_resource.owns`), the player's life
////   (`player_life.owns`), the departures terminal's move (`departures.owns`).
//// - **A timer no family owns is not the unit's**: it is the connection's (the link's claim).
//// - **Each family's timer is taken where it is decided**: the cast rule's, the strike's and the
////   resource's in the core, the life's (genesis_prime/game/connection/life `regeneration_due`)
////   and the departures' (genesis_prime/game/connection/departures `due`).

import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/departures as connection_departures
import genesis_prime/game/connection/life as connection_life
import genesis_prime/game/connection/resource as connection_resource
import genesis_prime/game/player_life
import genesis_prime/game/strike
import genesis_prime/shared/class_resource
import genesis_prime/shared/departures
import genesis_prime/step.{type Now, type TimerId}
import genesis_prime/unit/message.{type Timer}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/state as unit_state
import gleam/list

/// The family that owns `timer`, or `Error(Nil)` when no family of the unit does.
pub fn of(timer timer: TimerId) -> Result(Timer, Nil) {
  case
    cast_state.owns(timer),
    strike.owns(timer),
    class_resource.owns(timer:),
    player_life.owns(timer:),
    departures.owns(timer:)
  {
    True, _, _, _, _ -> Ok(message.CastTimer(timer:))
    False, True, _, _, _ -> Ok(message.StrikeTimer)
    False, False, True, _, _ -> Ok(message.ResourceTimer(timer:))
    False, False, False, True, _ -> Ok(message.RegenerationTimer(timer:))
    False, False, False, False, True -> Ok(message.DeparturesTimer)
    False, False, False, False, False -> Error(Nil)
  }
}

/// What the unit does when its timer `timer` fires (the taker's timer arm): a cast's go, child cast or held press, the
/// closing of the strike rounds past their deadline, or the class resource's refill, each
/// followed by the procs it raised; the life's next regeneration tick; the departures
/// terminal's leave, which waits while the character is `paused`.
pub fn fired(
  entered entered: unit_state.State,
  rules rules: UnitRules,
  now now: Now,
  timer timer: Timer,
  paused paused: Bool,
) -> #(unit_state.State, List(Out)) {
  case timer {
    message.CastTimer(timer:) ->
      connection_casting.cast_due(entered:, rules:, now:, timer:)
    message.StrikeTimer -> connection_casting.strike_due(entered:, rules:, now:)
    message.ResourceTimer(timer:) -> {
      let #(entered, written) =
        connection_resource.timer_fired(entered:, timer:)
      let #(entered, fired) = connection_casting.raised(entered:, rules:, now:)
      #(entered, list.append(written, fired))
    }
    message.RegenerationTimer(timer:) ->
      connection_life.regeneration_due(entered:, rules:, now:, timer:)
    message.DeparturesTimer -> connection_departures.due(entered:, paused:)
  }
}
