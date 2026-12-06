//// STUB: replaced by the module `tools/generate_messages` writes from the schema's
//// message 0x0966, which carries every total the account holds.

import genesis_prime/data/message/account_currency_total.{
  type AccountCurrencyTotal,
}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0966

pub type AccountCurrencyList {
  AccountCurrencyList(entries: List(AccountCurrencyTotal))
}

pub fn encode(_message: AccountCurrencyList) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(AccountCurrencyList, DecodeError) {
  Error(bit_stream.EndOfData)
}
