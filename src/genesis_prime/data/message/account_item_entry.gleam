//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one item of the account inventory: the id
//// of the held entry, which the client's take names, and the AccountItem row
//// it is, then four values the client reads and drops. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `0x1400a9c20` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AccountItemEntry {
  AccountItemEntry(
    entry_id: Int,
    account_item_id: Int,
    /// Open: What does the 5-bit number of a held account item stand for? The
    /// client reads it and keeps nothing of it (0x140006000); the server sends
    /// 0.
    /// Safe by `0x140006000`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    unread_3: Int,
    /// Open: What does the flag of a held account item stand for? The client
    /// reads it and keeps nothing of it (0x140006000); the server sends 0.
    /// Safe by `0x140006000`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    unread_4: Int,
    /// Open: Which realm does a held account item name? The client reads it and
    /// keeps nothing of it (0x140006000); the server sends 0.
    /// Safe by `0x140006000`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    realm_id: Int,
    /// Open: Which character does a held account item name? The client reads it
    /// and keeps nothing of it (0x140006000); the server sends 0.
    /// Safe by `0x140006000`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    character_id: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: AccountItemEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("entry_id", record.entry_id, 32)
  |> bit_stream.write_unsigned("account_item_id", record.account_item_id, 32)
  |> bit_stream.write_unsigned("unread_3", record.unread_3, 5)
  |> bit_stream.write_unsigned("unread_4", record.unread_4, 1)
  |> bit_stream.write_unsigned("realm_id", record.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", record.character_id, 64)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AccountItemEntry, Reader), DecodeError) {
  use #(entry_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(account_item_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(unread_3, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(unread_4, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  Ok(#(
    AccountItemEntry(
      entry_id:,
      account_item_id:,
      unread_3:,
      unread_4:,
      realm_id:,
      character_id:,
    ),
    reader,
  ))
}
