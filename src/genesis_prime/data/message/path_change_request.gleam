//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06B2 (path_change_request), client to server: the client's
//// request to change the active path: the path and one flag that is 1 when the
//// player pays to skip the change cooldown; the client sends it only when the
//// path is unlocked, differs from the current path, and the cooldown has run
//// out or the flag is set and the player holds enough currency, and the result
//// comes back in message 0x06B3. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x6b2` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06B2

/// The body of message 0x06B2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathChangeRequest {
  PathChangeRequest(path: Int, pays_to_skip_cooldown: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathChangeRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("path", message.path, 3)
  |> bit_stream.write_unsigned(
    "pays_to_skip_cooldown",
    message.pays_to_skip_cooldown,
    1,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathChangeRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(pays_to_skip_cooldown, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathChangeRequest(path:, pays_to_skip_cooldown:))
}
