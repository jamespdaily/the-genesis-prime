//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0175 (action_set_switch_result), server to client: the answer to
//// an action set switch: the set asked for and an
//// AbilityBook.CodeEnumSpecError (0 Ok, 1 InvalidIndex, 2 NoChange, 3
//// InCombat, 4 InvalidPlayer, 5 IndexLocked, 6 PvPRestricted, 7 InVoid); with
//// Ok the client makes that set the active one and rebuilds its bar from what
//// it holds for that set, and with an error it keeps its set and shows the
//// error's text; no recording and no retail capture holds this message, so the
//// layout is the reader's and is checked by round trip only. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x175` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0175

/// The body of message 0x0175, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ActionSetSwitchResult {
  ActionSetSwitchResult(action_set_index: Int, error: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ActionSetSwitchResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("action_set_index", message.action_set_index, 3)
  |> bit_stream.write_unsigned("error", message.error, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ActionSetSwitchResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(action_set_index, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    3,
  ))
  use #(error, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ActionSetSwitchResult(action_set_index:, error:))
}
