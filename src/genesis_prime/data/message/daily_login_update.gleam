//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x096E (daily_login_update), server to client: the daily login
//// window's state: the login days counted, a second day count, the last day
//// already rewarded, a fourth value nothing reads, the milliseconds until the
//// next login day (the client restarts its day timer with it and adds a day on
//// its own when it runs out), the days until the next premium lockbox key and
//// that key's status (5 is Disabled); the client raises DailyLoginUpdate. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x96e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x096E

/// The body of message 0x096E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type DailyLoginUpdate {
  DailyLoginUpdate(
    login_days_total: Int,
    /// Open: What does the second day count stand for beside the login days
    /// total? The client stores it, its day timer adds 1 to both, and only
    /// prerequisite type 287 reads it (0x1404a1750); the server sends the count
    /// of consecutive UTC login days as its own guess.
    /// Safe by `0x1404a1750`: the client's code gives this field no use the
    /// server needs, and that fact shows its value is safe.
    field_2: Int,
    last_rewarded_day: Int,
    /// Open: What does the fourth value mean? The client stores it and no
    /// reader was found (0x140005540.unread_fourth_value); the server sends 0.
    /// Safe by `0x140005540.unread_fourth_value`: the client's code gives this
    /// field no use the server needs, and that fact shows its value is safe.
    field_4: Int,
    ms_until_next_day: Int,
    days_until_next_key: Int,
    key_status: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: DailyLoginUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("login_days_total", message.login_days_total, 32)
  |> bit_stream.write_unsigned("field_2", message.field_2, 32)
  |> bit_stream.write_unsigned(
    "last_rewarded_day",
    message.last_rewarded_day,
    32,
  )
  |> bit_stream.write_unsigned("field_4", message.field_4, 32)
  |> bit_stream.write_unsigned(
    "ms_until_next_day",
    message.ms_until_next_day,
    32,
  )
  |> bit_stream.write_float32_bits(
    "days_until_next_key",
    message.days_until_next_key,
  )
  |> bit_stream.write_unsigned("key_status", message.key_status, 3)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(DailyLoginUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(login_days_total, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(field_2, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(last_rewarded_day, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(field_4, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(ms_until_next_day, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(days_until_next_key, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(key_status, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(DailyLoginUpdate(
    login_days_total:,
    field_2:,
    last_rewarded_day:,
    field_4:,
    ms_until_next_day:,
    days_until_next_key:,
    key_status:,
  ))
}
