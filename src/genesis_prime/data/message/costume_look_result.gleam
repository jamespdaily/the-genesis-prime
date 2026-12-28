//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0259 (costume_look_result), server to client: the result of an
//// unlock or a forget of a look: 0 adds it to the client's unlocked looks and
//// 4 takes it out. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x259` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/code_enum_costume_unlock_result.{
  type CodeEnumCostumeUnlockResult,
}
import gleam/result

/// The message's number.
pub const message_id = 0x0259

/// The body of message 0x0259, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeLookResult {
  CostumeLookResult(item2_id: Int, result: CodeEnumCostumeUnlockResult)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeLookResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item2_id", message.item2_id, 18)
  |> bit_stream.write_unsigned(
    "result",
    code_enum_costume_unlock_result.to_value(message.result),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeLookResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item2_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let result = code_enum_costume_unlock_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeLookResult(item2_id:, result:))
}
