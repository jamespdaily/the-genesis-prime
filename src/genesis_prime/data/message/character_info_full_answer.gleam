//// A stub: the generated codec of message 0x0599 replaces this module.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x0599

pub type CharacterInfoFullAnswer {
  CharacterInfoFullAnswer(
    result: Int,
    realm: Int,
    character_id: Int,
    name: String,
    faction: Int,
    online: Int,
    path: Int,
    class: Int,
    level: Int,
    offline_flag: Int,
    last_online_days: Int,
  )
}

pub fn encode(
  _message: CharacterInfoFullAnswer,
) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x0599 is not generated yet"
}

pub fn decode(_body: BitArray) -> Result(CharacterInfoFullAnswer, DecodeError) {
  panic as "the codec of 0x0599 is not generated yet"
}
