//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one entry of the account's currency list:
//// the AccountCurrencyType id (the client skips 1 to 3 and writes outside its
//// 19 totals for an id above 18, so the schema bounds it below 19) and the
//// total held. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `0x1400a0430` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type AccountCurrencyTotal {
  AccountCurrencyTotal(account_currency_type_id: Int, total: Int)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: AccountCurrencyTotal,
) -> Writer {
  writer
  |> bit_stream.write_unsigned_below(
    "account_currency_type_id",
    record.account_currency_type_id,
    5,
    19,
  )
  |> bit_stream.write_unsigned("total", record.total, 64)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(AccountCurrencyTotal, Reader), DecodeError) {
  use #(account_currency_type_id, reader) <- result.try(
    bit_stream.read_unsigned_below(reader, "account_currency_type_id", 5, 19),
  )
  use #(total, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  Ok(#(AccountCurrencyTotal(account_currency_type_id:, total:), reader))
}
