//// A stub: the generated codec of message 0x0598 replaces this module.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0598

pub type CharacterInfoShortAnswer {
  CharacterInfoShortAnswer(
    result: Int,
    realm: Int,
    character_id: Int,
    name: String,
    faction: Int,
  )
}

pub fn encode(
  _message: CharacterInfoShortAnswer,
) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x0598 is not generated yet"
}

pub fn decode(
  _body: BitArray,
) -> Result(CharacterInfoShortAnswer, DecodeError) {
  panic as "the codec of 0x0598 is not generated yet"
}
