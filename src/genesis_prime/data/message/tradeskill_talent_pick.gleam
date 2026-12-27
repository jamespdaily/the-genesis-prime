//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x084E (tradeskill_talent_pick), client to server: the client asks
//// to pick a talent of a tradeskill: the tradeskill, the talent tier's index
//// from 0 and the TradeskillBonus id (Lua CraftingLib.PickTradeskillTalent,
//// which sends it only when its own checks pass; no station and no order
//// between tiers). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x84e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x084E

/// The body of message 0x084E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillTalentPick {
  TradeskillTalentPick(tradeskill_id: Int, tier_index: Int, bonus_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillTalentPick) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("tradeskill_id", message.tradeskill_id, 32)
  |> bit_stream.write_unsigned("tier_index", message.tier_index, 32)
  |> bit_stream.write_unsigned("bonus_id", message.bonus_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillTalentPick, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(tradeskill_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(tier_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bonus_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillTalentPick(tradeskill_id:, tier_index:, bonus_id:))
}
