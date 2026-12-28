//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one invite of the 0x039F list: its id, its
//// type, the inviter's display name and note, the days until it expires and
//// whether it was seen. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x39f` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AccountFriendInvite {
  AccountFriendInvite(
    invite_id: Int,
    /// Open: What do the values of the invite type (Lua strInviteType) mean?
    /// The client hands the number to the UI and no .lua file of the client
    /// holds the text InviteType; the server sends 0.
    invite_type: Int,
    inviter_name: String,
    note: String,
    days_until_expiry: Int,
    seen: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AccountFriendInvite,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("invite_id", record.invite_id, 64)
  |> bit_stream.write_unsigned("invite_type", record.invite_type, 2)
  |> bit_stream.write_wide_text("inviter_name", record.inviter_name)
  |> bit_stream.write_wide_text("note", record.note)
  |> bit_stream.write_float32_bits(
    "days_until_expiry",
    record.days_until_expiry,
  )
  |> bit_stream.write_unsigned("seen", record.seen, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AccountFriendInvite, Reader), DecodeError) {
  use #(invite_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(invite_type, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(inviter_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(days_until_expiry, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(seen, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    AccountFriendInvite(
      invite_id:,
      invite_type:,
      inviter_name:,
      note:,
      days_until_expiry:,
      seen:,
    ),
    reader,
  ))
}
