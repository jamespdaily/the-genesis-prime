//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x052E (take_me_home_request), client to server: the client's
//// take-me-home request, with an empty body: HousingLib.RequestTakeMeHome
//// sends it, only when the player unit exists and has unit type 20, from the
//// Teleport Home button of the Remodel panel; the client has no case for a
//// reply and waits for none, the move is all the server's (opcode.0x52e). Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x52e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x052E

/// The body of message 0x052E, which is empty.
pub type TakeMeHomeRequest {
  TakeMeHomeRequest
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: TakeMeHomeRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TakeMeHomeRequest, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(TakeMeHomeRequest)
}
