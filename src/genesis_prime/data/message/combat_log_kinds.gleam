//// Stub of the first commit of the step: the codec of message 0x0249, which the
//// schema's entry and the generator replace.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0249

pub type CombatLogKinds {
  CombatLogKinds(hidden_kinds: Int)
}

pub fn encode(message: CombatLogKinds) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(
    field: "hidden_kinds",
    bits: 0,
    value: message.hidden_kinds,
  ))
}

pub fn decode(_body: BitArray) -> Result(CombatLogKinds, DecodeError) {
  Error(bit_stream.EndOfData)
}
