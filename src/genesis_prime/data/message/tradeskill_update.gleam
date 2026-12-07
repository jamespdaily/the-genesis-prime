//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0860 (tradeskill_update), server to client: one tradeskill's
//// state for the character: the client finds its entry for the tradeskill id
//// (or makes one at 0 experience, not active) and overwrites the id, the
//// experience, the active flag (bit 0 of the word) and the twelve words after
//// them; it measures the tier itself from the experience (0x1405e52f0), writes
//// the chat line "Profession learned" or "Profession dropped" when the active
//// flag changes, and does nothing and raises no event for an id with no
//// Tradeskill row; after login this is the only message that sets a
//// tradeskill's experience or active flag. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x860` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0860

/// The body of message 0x0860, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillUpdate {
  TradeskillUpdate(entry: ProfessionEntry)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> profession_entry.write(message.entry)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry, reader) <- result.try(profession_entry.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillUpdate(entry:))
}
