//// A stub: the generated codec of message 0x06B4 replaces this module.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x06B4

pub type PathClear {
  PathClear
}

pub fn encode(_message: PathClear) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x06B4 is not generated yet"
}

pub fn decode(_body: BitArray) -> Result(PathClear, DecodeError) {
  panic as "the codec of 0x06B4 is not generated yet"
}
