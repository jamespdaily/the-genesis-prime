//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0966 (account_currency_list), server to client: every account
//// currency total the account holds: the client stores each as the held amount
//// and raises no loot event, so a later 0x0967 shows a gain as its new total
//// minus the held one; the client zeroes its totals on login accepted, so the
//// server sends this on each character-list reply; the server sends at most
//// one entry for each id. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x966` names the message.

import genesis_prime/data/message/account_currency_total.{
  type AccountCurrencyTotal,
}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0966

/// The body of message 0x0966, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountCurrencyList {
  AccountCurrencyList(entries: List(AccountCurrencyTotal))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountCurrencyList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    account_currency_total.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountCurrencyList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    account_currency_total.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountCurrencyList(entries:))
}
