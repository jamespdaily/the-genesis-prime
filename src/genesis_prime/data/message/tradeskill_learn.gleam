//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0857 (tradeskill_learn), client to server: the client asks to
//// learn a tradeskill from the trainer's window: the id of the tradeskill to
//// learn and the id of the tradeskill it replaces, 0 when the caller gives
//// none (Lua CraftingLib.LearnTradeskill, which tests no trainer, slot count
//// or cost). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x857` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0857

/// The body of message 0x0857, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillLearn {
  TradeskillLearn(learn_id: Int, replaced_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillLearn) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("learn_id", message.learn_id, 32)
  |> bit_stream.write_unsigned("replaced_id", message.replaced_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillLearn, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(learn_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(replaced_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillLearn(learn_id:, replaced_id:))
}
