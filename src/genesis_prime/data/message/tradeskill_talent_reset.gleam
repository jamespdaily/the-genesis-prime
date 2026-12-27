//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0858 (tradeskill_talent_reset), client to server: the client asks
//// to reset the talents picked in a tradeskill (Lua
//// CraftingLib.ResetTradeskillTalents, sent when the tradeskill is active and
//// holds a pick; the sender checks no price). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x858` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0858

/// The body of message 0x0858, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillTalentReset {
  TradeskillTalentReset(tradeskill_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillTalentReset) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("tradeskill_id", message.tradeskill_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillTalentReset, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(tradeskill_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillTalentReset(tradeskill_id:))
}
