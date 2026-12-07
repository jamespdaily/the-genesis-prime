//// A stub: the generated codec of message 0x0597 replaces this module.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0597

pub type CharacterInfoRequest {
  CharacterInfoRequest(kind: Int, realm: Int, character_id: Int)
}

pub fn encode(_message: CharacterInfoRequest) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x0597 is not generated yet"
}

pub fn decode(_body: BitArray) -> Result(CharacterInfoRequest, DecodeError) {
  panic as "the codec of 0x0597 is not generated yet"
}
