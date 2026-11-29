//// The one reader of a client message's bytes for the intent modules of the
//// link, the unit and the character (`genesis_prime/game/intent/link`, `unit`,
//// `character`): the message its id names, read by that message's own reader
//// (`client_message.decode`). Each module maps the message to its intent and
//// gives the refusals in its own words.

import genesis_prime/client_connection.{type Undecoded, Undecoded}
import genesis_prime/message/client_message.{type ClientMessage}

/// The message the body holds, or the refusal the owner makes of a body the
/// client's reader refuses (`undecoded`) or of an id no message of the client
/// has (`unknown`).
pub fn read(
  message_id message_id: Int,
  body body: BitArray,
  undecoded undecoded: fn(Undecoded) -> refusal,
  unknown unknown: fn(Int) -> refusal,
) -> Result(ClientMessage, refusal) {
  case client_message.decode(message_id:, body:) {
    Error(client_message.UnknownMessage(message_id:)) ->
      Error(unknown(message_id))
    Error(client_message.Malformed(message_id:, error:)) ->
      Error(undecoded(Undecoded(message_id:, error:)))
    Ok(message) -> Ok(message)
  }
}
