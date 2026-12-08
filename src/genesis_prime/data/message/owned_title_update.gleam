//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x018A (owned_title_update), server to client: one owned title: the
//// client adds the entry to its owned-title set, or updates it, sets the
//// entry's revoked word when the revoked bit is 1 and raises the Lua event
//// PlayerTitleUpdate; what the 'already owned' bit changes is not traced
//// (opcode.0x18a). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x18a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x018A

/// The body of message 0x018A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type OwnedTitleUpdate {
  OwnedTitleUpdate(
    title_id: Int,
    /// Open: What does the client change when the already-owned bit is 1? The
    /// reader reads it and the handler's use of it was not traced
    /// (opcode.0x18a).
    already_owned: Int,
    revoked: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: OwnedTitleUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("title_id", message.title_id, 14)
  |> bit_stream.write_unsigned("already_owned", message.already_owned, 1)
  |> bit_stream.write_unsigned("revoked", message.revoked, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(OwnedTitleUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(title_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(already_owned, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(revoked, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(OwnedTitleUpdate(title_id:, already_owned:, revoked:))
}
