//// A stub: the generated codec of message 0x06B5 replaces this module.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/path_mission_progress.{
  type PathMissionProgress,
}

pub const message_id = 0x06B5

pub type PathEpisodeProgress {
  PathEpisodeProgress(path_episode_id: Int, missions: List(PathMissionProgress))
}

pub fn encode(_message: PathEpisodeProgress) -> Result(BitArray, EncodeError) {
  panic as "the codec of 0x06B5 is not generated yet"
}

pub fn decode(_body: BitArray) -> Result(PathEpisodeProgress, DecodeError) {
  panic as "the codec of 0x06B5 is not generated yet"
}
