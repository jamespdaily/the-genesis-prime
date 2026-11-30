//// The unit's side of the character's pull of its place and health on the game connection (the
//// Design of #1483, 4.4): the character asks when it saves, and the unit answers with its own,
//// which the character takes before the host takes its next input.
////
//// ```
//// ToUnit(ReportNow(request)) ─▶ pulled ─▶ ToCharacter(Reported(from: the unit, request, Report(revision, place, health)))
//// ```
////
//// - **The revision is the unit's count of its reports** (`unit/state.State.report_seq`): it goes up
////   with each report, and a health change with no move is a new report, so the character can
////   tell a resend from a newer one.
//// - **The place is `movement.place` and the health `player_life.saved_health`**, read at this
////   moment: a few ms after the timer that asked, not at it
////   (`unit/state.reported`).

import genesis_prime/character/message as character_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// The unit's map ended (the watch on the map's run ended): the unit's last report, which the
/// character saves before the connection ends.
pub fn map_ended(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  let #(entered, report) = unit_state.reported(entered:)
  #(entered, [
    out.ToCharacter(character_message.MapEnded(from: entered.address, report:)),
  ])
}

/// The answer to `ReportNow(request)`, from the unit of `entered`: the unit with its report
/// counter raised, and the report for the character.
pub fn pulled(
  entered entered: unit_state.State,
  request request: Int,
) -> #(unit_state.State, List(Out)) {
  let #(entered, report) = unit_state.reported(entered:)
  #(entered, [
    out.ToCharacter(character_message.Reported(
      from: entered.address,
      request:,
      report:,
    )),
  ])
}
