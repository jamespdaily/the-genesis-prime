//// The unit's side of a save on the game connection (the Design of #1483, 4.4): the character asks
//// for the place and health when it saves, and the unit answers with its own, which the character
//// takes before the host takes its next input.
////
//// ```
//// ToUnit(ReportNow(request)) ─▶ taken ─▶ Reported(from: the unit, request, Report(revision, place, health))
//// ```
////
//// - **The revision is the unit's count of its reports** (`Session.report_seq`): it goes up
////   with each report, and a health change with no move is a new report, so the character can
////   tell a resend from a newer one.
//// - **The place is `movement.place` and the health `player_life.saved_health`**, read at this
////   moment: a few ms after the timer that asked, not at it.

import genesis_prime/character/message as character_message
import genesis_prime/game/connection/state.{type Session}
import genesis_prime/game/world_entry
import genesis_prime/shared/unit_report.{type Report}

/// The session with the report counter raised, and the report of the unit of `entered` now.
fn of(
  session _session: Session,
  entered _entered: world_entry.Entered,
) -> #(Session, Report) {
  panic as "part 7a2, phase 2"
}

/// The answer to `ReportNow(request)`, from the unit of `entered`.
pub fn taken(
  session session: Session,
  entered entered: world_entry.Entered,
  request request: Int,
) -> #(Session, character_message.Message) {
  let #(session, report) = of(session:, entered:)
  #(
    session,
    character_message.Reported(from: entered.address, request:, report:),
  )
}
