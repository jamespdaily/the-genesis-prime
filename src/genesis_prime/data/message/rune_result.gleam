//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x085D (rune_result), server to client: the result of a rune slot
//// request, which the client only prints in its chat log. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x85d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult,
}
import gleam/result

/// The message's number.
pub const message_id = 0x085D

/// The body of message 0x085D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RuneResult {
  RuneResult(result: CodeEnumTradeskillResult)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RuneResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "result",
    code_enum_tradeskill_result.to_value(message.result),
    5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RuneResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let result = code_enum_tradeskill_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RuneResult(result:))
}
