//// The unit's leave of its stay on the game connection (genesis_prime/unit/message `Leave`),
//// which the character's step gives when the stay ends, by a camp or a move to another place.
////
//// ```
//// ToUnit(Leave) ─▶ left ─▶ the unit's casts ended and each creature told its casts' views ended,
////                          its strikes and class resource left, its regeneration timers cancelled,
////                          the timers of the states creatures' strikes hold on it cancelled,
////                          the dialog of a dungeon's entrance it stands in hidden
//// ```
////
//// - **What is not here.** The chat groups and the character's four timers are the character's
////   (`character_rule` `left_behind`), so the unit's leave cancels no timer of the character's.
//// - **The session keeps the chat's next whisper number**, which counts for the connection's
////   life. The stay's messages are dropped while the map's leave is out
////   (`connection.unit_sent`), so no creature's news reaches the cast state again.

import genesis_prime/platform/step/step.{type Now}
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/life/player_control
import genesis_prime/unit/life/player_life
import genesis_prime/unit/life/resource as connection_resource
import genesis_prime/unit/movement/portal
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/strike
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list

/// What the unit gives up as it leaves: its casts are ended and each creature is told, its
/// strikes and class resource are left and its life's regeneration timers cancelled. The
/// unit it returns holds the cast state of that compare; what the ended casts and strikes
/// would have changed beyond it is dropped with the stay.
pub fn left(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  // Each bot ends first, with its limiter.
  let #(entered, unsummoned) =
    connection_casting.owner_left(entered:, unit_settings:, now:)
  let #(left, ended) = cast_tick.left(cast: entered.cast)
  let #(compared, told) =
    connection_casting.creatures_settled(
      entered: unit_state.State(..entered, cast: left),
    )
  #(
    unit_state.State(..entered, cast: compared),
    list.flatten([
      unsummoned,
      connection_casting.cast_effects(
        entered:,
        unit_settings:,
        now:,
        effects: ended,
      ).1,
      told,
      connection_casting.carry_strike(
        entered:,
        unit_settings:,
        now:,
        effects: strike.left(strike: entered.strike).1,
      ).1,
      connection_resource.left(entered:),
      list.map(player_life.left(life: entered.life), fn(timer) {
        out.CancelTimer(timer:)
      }),
      list.map(player_control.left(state: entered.controls), fn(timer) {
        out.CancelTimer(timer:)
      }),
      portal.left(entered:, tables: unit_settings.tables),
    ]),
  )
}
