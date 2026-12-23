//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0973 (account_entitlement_changed), server to client: one account
//// entitlement changed: the client stores the count as sent in its account
//// list. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x973` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0973

/// The body of message 0x0973, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountEntitlementChanged {
  AccountEntitlementChanged(entitlement_id: Int, count: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountEntitlementChanged,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("entitlement_id", message.entitlement_id, 32)
  |> bit_stream.write_unsigned("count", message.count, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(AccountEntitlementChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entitlement_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountEntitlementChanged(entitlement_id:, count:))
}
