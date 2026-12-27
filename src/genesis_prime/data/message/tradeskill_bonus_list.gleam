//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x084C (tradeskill_bonus_list), server to client: the player's
//// whole list of tradeskill bonuses, which replaces the list the client held,
//// so an empty one removes every bonus; a world session starts with none
//// (0x1405e4ba0). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x84c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/tradeskill_bonus_entry.{
  type TradeskillBonusEntry,
}
import gleam/result

/// The message's number.
pub const message_id = 0x084C

/// The body of message 0x084C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillBonusList {
  TradeskillBonusList(bonuses: List(TradeskillBonusEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillBonusList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "bonuses",
    message.bonuses,
    32,
    tradeskill_bonus_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillBonusList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(bonuses, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    tradeskill_bonus_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillBonusList(bonuses:))
}
