//// The reports and requests the game connection takes and drops
//// (genesis_prime/game/dropped): the rule's feature checks the values, and the
//// connection goes on with no log line and nothing written. A refusal ends the
//// connection with the sentence the feature gives.

import genesis_prime/client_connection.{Continue}
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/dropped
import genesis_prime/step.{type Now}
import genesis_prime/store
import gleam/option.{type Option, None, Some}

/// What a dropped message does, taken from inside 0x038C or, for 0x0241, on its
/// own: the connection goes on unchanged, and a body or value the client never
/// sends ends it.
pub fn dropped_message(
  session session: Session,
  now now: Now,
  report report: dropped.Report,
) -> client_connection.Handled(Session) {
  case
    dropped.take(
      report:,
      tables: session.settings.tables,
      character_id: own_character_id(session:),
    )
  {
    Ok(Nil) -> Continue(session, [])
    Error(refusal) ->
      connection_state.end_for(session:, now:, text: dropped.describe(refusal:))
  }
}

/// The id of the character the connection plays: none until it is in the world.
fn own_character_id(session session: Session) -> Option(Int) {
  case connection_state.standing(session) {
    connection_state.Present(entered:, ..) -> {
      let character_id =
        store.character_id_number(entered.character.character_id)
      Some(character_id)
    }
    connection_state.NoPlayer
    | connection_state.Busy(..)
    | connection_state.Paused(..) -> None
  }
}
