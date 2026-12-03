//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0252 (good_contracts), server to client: the Good contracts of
//// the day: the quest id of the PvP one and of the PvE one, which
//// ContractsLib.GetPeriodicContracts lists first for their type and which
//// redraws the Contracts window (an id of 0 gives a contract with no quest,
//// which the window skips). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x252` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0252

/// The body of message 0x0252, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GoodContracts {
  GoodContracts(
    /// Open: What reads the first word? The client stores it at the first slot
    /// of the contract types, the slot of None, and no reader found uses it
    /// (opcode.0x252).
    /// Safe by `0x14048a2b0`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_1: Int,
    pvp_quest_id: Int,
    pve_quest_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GoodContracts) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("field_1", message.field_1, 32)
  |> bit_stream.write_unsigned("pvp_quest_id", message.pvp_quest_id, 32)
  |> bit_stream.write_unsigned("pve_quest_id", message.pve_quest_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GoodContracts, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(field_1, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(pvp_quest_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(pve_quest_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GoodContracts(field_1:, pvp_quest_id:, pve_quest_id:))
}
