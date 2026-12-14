//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x096E, the daily login window's state.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x096E

pub type DailyLoginUpdate {
  DailyLoginUpdate(
    login_days_total: Int,
    field_2: Int,
    last_rewarded_day: Int,
    field_4: Int,
    ms_until_next_day: Int,
    days_until_next_key: Float,
    key_status: Int,
  )
}

pub fn encode(_message: DailyLoginUpdate) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(DailyLoginUpdate, DecodeError) {
  Error(bit_stream.EndOfData)
}
