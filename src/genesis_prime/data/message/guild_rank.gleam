//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one rank of a guild: its name, its
//// permission bits (bit 0 means the rank is not valid, bit n is
//// GuildPermission row n; the client's GetRanks hands Lua the value xor 1),
//// the bank tab flags (6 bits per tab, bit 3 of a tab's 6 bits is bVisible),
//// and the bank withdraw and repair limits (0x7fffffffffffffff means all). Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `0x1400901b0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildRank {
  GuildRank(
    name: String,
    permissions: Int,
    bank_tab_flags: Int,
    bank_withdraw_limit: Int,
    bank_repair_limit: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildRank) -> Writer {
  writer
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_unsigned("permissions", record.permissions, 32)
  |> bit_stream.write_unsigned("bank_tab_flags", record.bank_tab_flags, 64)
  |> bit_stream.write_unsigned(
    "bank_withdraw_limit",
    record.bank_withdraw_limit,
    64,
  )
  |> bit_stream.write_unsigned(
    "bank_repair_limit",
    record.bank_repair_limit,
    64,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildRank, Reader), DecodeError) {
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(permissions, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bank_tab_flags, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(bank_withdraw_limit, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(bank_repair_limit, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  Ok(#(
    GuildRank(
      name:,
      permissions:,
      bank_tab_flags:,
      bank_withdraw_limit:,
      bank_repair_limit:,
    ),
    reader,
  ))
}
