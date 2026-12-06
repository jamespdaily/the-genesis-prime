//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x0967, which carries one account currency's new total.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0967

pub type AccountCurrencySet {
  AccountCurrencySet(
    account_currency_type_id: Int,
    total: Int,
    signature_bonus: Int,
    field_4: Int,
  )
}

pub fn encode(_message: AccountCurrencySet) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(AccountCurrencySet, DecodeError) {
  Error(bit_stream.EndOfData)
}
