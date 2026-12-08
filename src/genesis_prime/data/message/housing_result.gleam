//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0536 (housing_result), server to client: a housing result: the
//// realm and a 64-bit id, which the handler does not read, a name and the
//// result (7 bits, 0 to 127); the codes 12, 13 and 44 raise
//// HousingNeighborInviteDeclined with the name, 16 raises
//// HousingNeighborInviteAccepted, 50, 53 and 55 to 60 post a text on chat
//// channel 2, 61 raises GenericError 174, 20 raises GenericError 103 and, with
//// 21, 22, 24, 25, 28 to 31, 42 and 54, refreshes the residence, and every
//// other code raises HousingResult with the name and the code (opcode.0x536).
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x536` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0536

/// The body of message 0x0536, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingResult {
  HousingResult(
    /// Open: What is the realm for? The handler does not read it
    /// (opcode.0x536).
    realm: Int,
    /// Open: What is the 64-bit id for? The handler does not read it
    /// (opcode.0x536).
    field_2: Int,
    /// Open: What does the name mean for each result code? It feeds the
    /// neighbour events and HousingAlerts' complex strings, and its meaning per
    /// code is open (opcode.0x536).
    name: String,
    result: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm", message.realm, 14)
  |> bit_stream.write_unsigned("field_2", message.field_2, 64)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned("result", message.result, 7)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(field_2, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 7))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingResult(realm:, field_2:, name:, result:))
}
