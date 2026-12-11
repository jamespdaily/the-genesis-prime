//// Stub of the first commit of the step: the codec of message 0x0248, which the
//// schema's entry and the generator replace.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0248

pub type CombatLogFlag {
  CombatLogFlag(hides_other_players: Int)
}

pub fn encode(message: CombatLogFlag) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(
    field: "hides_other_players",
    bits: 0,
    value: message.hides_other_players,
  ))
}

pub fn decode(_body: BitArray) -> Result(CombatLogFlag, DecodeError) {
  Error(bit_stream.EndOfData)
}
