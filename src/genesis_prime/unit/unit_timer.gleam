//// The unit's timers: which family owns a timer's id, and what the unit does when the timers
//// of its core fire.
////
//// ```
//// TimerId ─ of ─▶ CastTimer | StrikeTimer | ResourceTimer | RegenerationTimer | DeparturesTimer | ControlTimer | GroupReportTimer | SummonTimer | ThrowTimer
////                  │             │              │                  │                  │              │                 │                 │              │
////                  ▼             ▼              ▼                  ▼                  ▼              ▼                 ▼                 ▼              ▼
////               cast_due     strike_due     resource.timer_fired   regeneration_due   departures.due   control_due   group_report.timer_fired  (the step)  step_on.due
//// ```
////
//// - **One owner per id**, in this order: the cast rule (`cast_state.owns`), the strike rule
////   (`strike.owns`), the class resource (`class_resource.owns`), the player's life
////   (`player_life.owns`), the departures terminal's move (`departures.owns`), a state a
////   creature's strike holds on the player (`player_control.owns`), the values that wait for
////   the group (`group_report.owns`), a summoned unit of the player that moves (`summoned_unit.owns`),
////   the throw that runs (`step_on.owns`).
//// - **A timer no family owns is not the unit's**: it is the connection's (the link's claim).
//// - **Each family's timer is taken where it is decided**: the cast rule's, the strike's and the
////   resource's in the core, the life's (genesis_prime/unit/life/life `regeneration_due`)
////   the departures' (genesis_prime/unit/movement/departures `due`) and the control's
////   (genesis_prime/unit/life/life `control_due`). The group's ends the wait; the report
////   itself follows every input (genesis_prime/unit/take `settled`).

import genesis_prime/platform/step/step.{type Now, type TimerId}
import genesis_prime/shared/player/departures
import genesis_prime/shared/spell/class_resource
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/input.{type Timer}
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_control
import genesis_prime/unit/life/player_life
import genesis_prime/unit/life/resource as connection_resource
import genesis_prime/unit/movement/departures as connection_departures
import genesis_prime/unit/movement/step_on
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/group_report
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/strike
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/summoned_unit
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list

/// The family that owns `timer`, or `Error(Nil)` when no family of the unit does.
pub fn of(timer timer: TimerId) -> Result(Timer, Nil) {
  case
    cast_state.owns(timer),
    strike.owns(timer),
    class_resource.owns(timer:),
    player_life.owns(timer:),
    departures.owns(timer:),
    player_control.owns(timer:),
    group_report.owns(timer:),
    summoned_unit.owns(timer:)
  {
    True, _, _, _, _, _, _, _ -> Ok(input.CastTimer(timer:))
    False, True, _, _, _, _, _, _ -> Ok(input.StrikeTimer)
    False, False, True, _, _, _, _, _ -> Ok(input.ResourceTimer(timer:))
    False, False, False, True, _, _, _, _ -> Ok(input.RegenerationTimer(timer:))
    False, False, False, False, True, _, _, _ -> Ok(input.DeparturesTimer)
    False, False, False, False, False, True, _, _ ->
      Ok(input.ControlTimer(timer:))
    False, False, False, False, False, False, True, _ ->
      Ok(input.GroupReportTimer)
    False, False, False, False, False, False, False, True ->
      Ok(input.SummonTimer)
    False, False, False, False, False, False, False, False ->
      case step_on.owns(timer:) {
        True -> Ok(input.ThrowTimer(timer:))
        False -> Error(Nil)
      }
  }
}

/// What the unit does when its timer `timer` fires (the taker's timer arm): a cast's go, child cast or held press, the
/// closing of the strike rounds past their deadline, or the class resource's refill, each
/// followed by the procs it raised; the life's next regeneration tick; the departures
/// terminal's leave; the end of a state a creature's strike holds on the player; the end of
/// the group report's wait; the end of a throw's changes.
pub fn fired(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  timer timer: Timer,
) -> #(unit_state.State, List(Out)) {
  case timer {
    input.CastTimer(timer:) ->
      connection_casting.cast_due(entered:, unit_settings:, now:, timer:)
    input.StrikeTimer ->
      connection_casting.strike_due(entered:, unit_settings:, now:)
    input.ResourceTimer(timer:) -> {
      let #(entered, written) =
        connection_resource.timer_fired(entered:, timer:)
      let #(entered, fired) =
        connection_casting.raised(entered:, unit_settings:, now:)
      #(entered, list.append(written, fired))
    }
    input.RegenerationTimer(timer:) ->
      connection_life.regeneration_due(entered:, unit_settings:, now:, timer:)
    input.DeparturesTimer -> connection_departures.due(entered:)
    input.ControlTimer(timer:) ->
      connection_life.control_due(entered:, now:, timer:)
    input.GroupReportTimer -> #(
      unit_state.State(
        ..entered,
        group_report: group_report.timer_fired(entered.group_report),
      ),
      [],
    )
    input.ThrowTimer(timer:) ->
      step_on.due(entered:, unit_settings:, now:, timer:)
    // The bot steps in the step that follows every input.
    input.SummonTimer -> #(entered, [])
  }
}
