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

/// Who takes a message of the client.
pub type Owner {
  /// The link's own: the hello's reply, character select, the request to play,
  /// the carrier of the world's messages and the reports taken and dropped.
  Link
  /// The player's unit: what moves, camps, casts, dashes and chooses.
  Unit
  /// The player's character: chat, quests, items and the vendor.
  Character
  /// Read by the connection's wire before any intent: no intent module takes it.
  Wire
}

/// Why a body is not a message its owner takes.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A message the owner does not take: another owner's, or none the client
  /// sends.
  NotTheOwners(owner: Owner, message_id: Int)
}

/// The owner of a message, in the one list of every message the client sends.
pub fn owner_of(message _message: ClientMessage) -> Owner {
  panic as "the shared list of owners is not built"
}

/// The message the body holds when this owner takes it.
pub fn read_by(
  owner _owner: Owner,
  message_id _message_id: Int,
  body _body: BitArray,
) -> Result(ClientMessage, Refusal) {
  panic as "the shared reader of an owner is not built"
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal _refusal: Refusal) -> String {
  panic as "the shared sentence is not built"
}
