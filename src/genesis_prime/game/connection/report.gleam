//// The unit's side of the character's pull of its place and health on the game connection (the
//// Design of #1483, 4.4): the character asks when it saves, and the unit answers with its own,
//// which the character takes before the host takes its next input.
////
//// ```
//// ToUnit(ReportNow(request)) ─▶ taken ─▶ Reported(from: the unit, request, Report(revision, place, health))
//// ```
////
//// - **The revision is the unit's count of its reports** (`unit/state.State.report_seq`): it goes up
////   with each report, and a health change with no move is a new report, so the character can
////   tell a resend from a newer one.
//// - **The place is `movement.place` and the health `player_life.saved_health`**, read at this
////   moment: a few ms after the timer that asked, not at it
////   (genesis_prime/game/connection/state `unit_report_of`).

import genesis_prime/character/message as character_message
import genesis_prime/game/connection/state as connection_state
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// The answer to `ReportNow(request)`, from the unit of `entered`.
pub fn taken(
  entered entered: unit_state.State,
  request request: Int,
) -> #(unit_state.State, character_message.Message) {
  let #(entered, report) = connection_state.unit_report_of(entered:)
  #(
    entered,
    character_message.Reported(from: entered.address, request:, report:),
  )
}

/// The answer to `ReportNow(request)`, as the unit gives it: the unit it leaves and what it does.
pub fn pulled(
  entered entered: unit_state.State,
  request _request: Int,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}
