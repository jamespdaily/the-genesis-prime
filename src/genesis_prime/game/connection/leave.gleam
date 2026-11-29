//// The unit's leave of its stay on the game connection (genesis_prime/unit/message `Leave`),
//// which the character's step gives when the stay ends, by a camp or a move to another place.
////
//// ```
//// ToUnit(Leave) ─▶ left ─▶ the unit's casts ended and each creature told its casts' views ended,
////                          its strikes and class resource left, its regeneration timers cancelled
//// ```
////
//// - **What is not here.** The chat groups and the character's four timers are the character's
////   (`character_rule` `left_behind`), so the unit's leave cancels no timer of the character's.
//// - **The session keeps the chat's next whisper number**, which counts for the connection's
////   life. The stay's messages are dropped while the map's leave is out
////   (`connection.unit_sent`), so no creature's news reaches the cast state again.

import genesis_prime/client_connection.{type Request}
import genesis_prime/game/cast/tick as cast_tick
import genesis_prime/game/chat
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/resource as connection_resource
import genesis_prime/game/connection/state.{type Session, Session}
import genesis_prime/game/strike
import genesis_prime/game/world_entry
import genesis_prime/shared/player_life
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, CancelTimer, OwnEffect,
}
import gleam/list

/// What the unit gives up as it leaves: its casts are ended and each creature is told, its
/// strikes and class resource are left and its life's regeneration timers cancelled. The
/// entered it returns holds the cast state of that compare.
pub fn left(
  session session: Session,
  now now: Now,
  entered entered: world_entry.Entered,
) -> #(Session, world_entry.Entered, List(Effect(ConnectionEffect(Request)))) {
  let #(left, ended) = cast_tick.left(cast: entered.cast)
  let #(compared, told) =
    connection_casting.creatures_settled(
      entered: world_entry.Entered(..entered, cast: left),
    )
  #(
    Session(
      ..session,
      next_whisper: chat.next_whisper(chat: entered.character.chat),
    ),
    world_entry.Entered(..entered, cast: compared),
    list.flatten([
      connection_casting.cast_effects(session:, now:, effects: ended).1,
      told,
      connection_casting.carry_strike(
        session:,
        now:,
        effects: strike.left(strike: entered.strike).1,
      ).1,
      connection_resource.left(session:, entered:),
      list.map(player_life.left(life: entered.life), fn(timer) {
        OwnEffect(CancelTimer(timer:))
      }),
    ]),
  )
}
