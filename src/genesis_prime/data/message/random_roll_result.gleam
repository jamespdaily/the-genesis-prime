//// A stub of message 0x071C (random_roll_result) that compiles and reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x071C

pub type RandomRollResult {
  RandomRollResult(
    realm: Int,
    character_id: Int,
    min: Int,
    max: Int,
    result: Int,
  )
}

pub fn encode(_message: RandomRollResult) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(RandomRollResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
