//// What a client message the server refuses is, in the words every feature that decodes a
//// client message shares: a body the client's own reader would refuse (`Undecoded`) and a
//// value of a field the client's own code never writes (`Unwritten`), each with the sentence
//// it is logged with.

import genesis_prime/data/message/bit_stream
import genesis_prime/platform/socket/frame
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// A body the client's own reader would refuse, as the message it was read for
/// and why it was refused: the refusal every feature that decodes a client
/// message has.
pub type Undecoded {
  Undecoded(message_id: Int, error: bit_stream.DecodeError)
}

/// A decode that failed, as the refusal for the message it was read for.
pub fn decoded(
  result result: Result(message, bit_stream.DecodeError),
  message_id message_id: Int,
) -> Result(message, Undecoded) {
  result.map_error(result, fn(error) { Undecoded(message_id:, error:) })
}

/// The sentence a body the client's own reader would refuse is logged with.
pub fn describe_undecoded(undecoded undecoded: Undecoded) -> String {
  frame.message_text(message_id: undecoded.message_id)
  <> " does not decode: "
  <> bit_stream.describe_decode(error: undecoded.error)
}

/// A value of a message the client's own code never writes, in a field it does
/// write: the refusal every feature that limits a field to the values its
/// senders write has. `field` names the field in the words of the log line.
pub type Unwritten {
  Unwritten(message_id: Int, field: String, value: Int)
}

/// Whether `value` of `field` of message `message_id` is one the client writes,
/// among `only`, or the refusal that says it is not.
pub fn written(
  message_id message_id: Int,
  field field: String,
  value value: Int,
  only only: List(Int),
) -> Result(Nil, Unwritten) {
  use <- bool.guard(when: list.contains(only, value), return: Ok(Nil))
  Error(Unwritten(message_id:, field:, value:))
}

/// The sentence a value the client never writes is logged with.
pub fn describe_unwritten(unwritten unwritten: Unwritten) -> String {
  frame.message_text(message_id: unwritten.message_id)
  <> " holds "
  <> unwritten.field
  <> " "
  <> int.to_string(unwritten.value)
  <> " (0x"
  <> int.to_base16(unwritten.value)
  <> "), which the client never writes"
}
