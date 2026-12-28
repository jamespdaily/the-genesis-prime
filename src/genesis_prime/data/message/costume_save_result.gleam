//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0257 (costume_save_result), server to client: the result of a
//// costume save. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x257` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/code_enum_costume_save_result.{
  type CodeEnumCostumeSaveResult,
}
import gleam/result

/// The message's number.
pub const message_id = 0x0257

/// The body of message 0x0257, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeSaveResult {
  CostumeSaveResult(index: Int, kind: Int, result: CodeEnumCostumeSaveResult)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeSaveResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("index", message.index, 32)
  |> bit_stream.write_unsigned("kind", message.kind, 2)
  |> bit_stream.write_unsigned(
    "result",
    code_enum_costume_save_result.to_value(message.result),
    4,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeSaveResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  let result = code_enum_costume_save_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeSaveResult(index:, kind:, result:))
}
