//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x08A5 (loot_taken), server to client: a unit took a loot: the
//// owner unit id, the looter's unit id and the loot item as the 0x07F2 list
//// holds it; the client destroys the pickup unit of the loot id, raises the UI
//// event of the take and takes the loot out of its loot manager
//// (opcode.0x8a5). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x8a5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/loot_item.{type LootItem}
import gleam/result

/// The message's number.
pub const message_id = 0x08A5

/// The body of message 0x08A5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type LootTaken {
  LootTaken(owner_unit_id: Int, looter_unit_id: Int, item: LootItem)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: LootTaken) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.write_unsigned("looter_unit_id", message.looter_unit_id, 32)
  |> loot_item.write(message.item)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(LootTaken, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(looter_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(item, reader) <- result.try(loot_item.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(LootTaken(owner_unit_id:, looter_unit_id:, item:))
}
