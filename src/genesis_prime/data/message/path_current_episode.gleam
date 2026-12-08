//// A stub: the generated codec of message 0x06BF replaces this module.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

pub const message_id = 0x06BF

pub type PathCurrentEpisode {
  PathCurrentEpisode(field_1: Int, path_episode_id: Int)
}

pub fn encode(_message: PathCurrentEpisode) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x06BF is not generated yet"
}

pub fn decode(_body: BitArray) -> Result(PathCurrentEpisode, DecodeError) {
  panic as "the codec of 0x06BF is not generated yet"
}
