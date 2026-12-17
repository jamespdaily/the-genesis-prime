//// A stub of message 0x071B (random_roll_request) that compiles and reads and writes nothing.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x071B

pub type RandomRollRequest {
  RandomRollRequest(
    realm: Int,
    character_id: Int,
    min: Int,
    max: Int,
    result: Int,
  )
}

pub fn encode(_message: RandomRollRequest) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit(field: "stub", bits: 0, value: 0))
}

pub fn decode(_body: BitArray) -> Result(RandomRollRequest, DecodeError) {
  Error(bit_stream.EndOfData)
}
