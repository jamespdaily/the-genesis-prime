//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x017B (spell_update), server to client: one ability of the ability
//// book is activated or deactivated in an action set: the Spell4Base id, the
//// tier, the action set index and the activated flag; it changes only a base
//// the book already holds, and always makes the client raise its
//// AbilityBookChange event, which the Recall frame answers by showing or
//// hiding its button. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x17b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x017B

/// The body of message 0x017B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SpellUpdate {
  SpellUpdate(
    spell4_base_id: Int,
    tier: Int,
    action_set_index: Int,
    activated: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SpellUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("spell4_base_id", message.spell4_base_id, 18)
  |> bit_stream.write_unsigned("tier", message.tier, 4)
  |> bit_stream.write_unsigned("action_set_index", message.action_set_index, 3)
  |> bit_stream.write_unsigned("activated", message.activated, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SpellUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(spell4_base_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use #(tier, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(action_set_index, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    3,
  ))
  use #(activated, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SpellUpdate(spell4_base_id:, tier:, action_set_index:, activated:))
}
