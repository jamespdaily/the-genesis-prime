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
import gleam/result

/// The message's number.
pub const message_id = 0x0860

/// The body of message 0x0860, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TradeskillUpdate {
  TradeskillUpdate(
    tradeskill_id: Int,
    experience: Int,
    active: Int,
    /// Open: What is the record's fourth 32-bit word for in the client (a
    /// talent screen, a tier display)? The reader 0x1400a3850 reads it and
    /// 0x1405e52f0 stores it with the entry; no use of it was traced, and
    /// whether a 0 hides or refuses a learned entry is not known. The server
    /// writes 0.
    field_4: Int,
    /// Open: What is the record's fifth 32-bit word for in the client? Read and
    /// stored with the fourth (see field_4); no use of it was traced. The
    /// server writes 0.
    field_5: Int,
    /// Open: What are the record's last 40 bytes (ten 32-bit words) for in the
    /// client? The reader takes them raw and 0x1405e52f0 stores them after the
    /// fifth word; no use of them was traced. The server writes 0 in every
    /// byte.
    field_6: BitArray,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TradeskillUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("tradeskill_id", message.tradeskill_id, 32)
  |> bit_stream.write_unsigned("experience", message.experience, 32)
  |> bit_stream.write_unsigned("active", message.active, 32)
  |> bit_stream.write_unsigned("field_4", message.field_4, 32)
  |> bit_stream.write_unsigned("field_5", message.field_5, 32)
  |> bit_stream.write_raw_bytes("field_6", message.field_6, 40)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeskillUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(tradeskill_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(experience, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(active, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_5, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_6, reader) <- result.try(bit_stream.read_raw_bytes(reader, 40))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TradeskillUpdate(
    tradeskill_id:,
    experience:,
    active:,
    field_4:,
    field_5:,
    field_6:,
  ))
}
