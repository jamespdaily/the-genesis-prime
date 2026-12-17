//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a guild's bank state for the player today:
//// the money withdrawn, the ten per-tab counts of items withdrawn (ten 32-bit
//// values) and the money spent on repairs, as GetBankMoneyWithdrawnToday,
//// GetBankTabItemWithdrawnToday and GetBankMoneyRepairToday return them. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `0x140090730` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type GuildBankState {
  GuildBankState(
    money_withdrawn_today: Int,
    items_withdrawn_today: BitArray,
    money_repair_today: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: GuildBankState) -> Writer {
  writer
  |> bit_stream.write_unsigned(
    "money_withdrawn_today",
    record.money_withdrawn_today,
    64,
  )
  |> bit_stream.write_raw_bytes(
    "items_withdrawn_today",
    record.items_withdrawn_today,
    40,
  )
  |> bit_stream.write_unsigned(
    "money_repair_today",
    record.money_repair_today,
    64,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(GuildBankState, Reader), DecodeError) {
  use #(money_withdrawn_today, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(items_withdrawn_today, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    40,
  ))
  use #(money_repair_today, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  Ok(#(
    GuildBankState(
      money_withdrawn_today:,
      items_withdrawn_today:,
      money_repair_today:,
    ),
    reader,
  ))
}
