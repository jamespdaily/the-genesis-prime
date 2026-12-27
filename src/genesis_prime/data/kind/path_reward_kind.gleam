//// What a PathReward row's objectId names, decoded once from its pathRewardTypeEnum
//// (`0x140490ae0`): a rule matches on `Kind`.

import genesis_prime/data/table/path_reward.{type PathReward}

/// What earns the row's reward.
pub type Kind {
  /// Type 0: a PathLevel row.
  LevelReached
  /// Type 1: a PathMission row.
  MissionCompleted
  /// Type 2: a PathEpisode row.
  EpisodeFinished
  /// Any other number: no row holds one.
  Unread(number: Int)
}

/// The kind of a PathReward row.
pub fn of_reward(row: PathReward) -> Kind {
  case row.path_reward_type_enum {
    0 -> LevelReached
    1 -> MissionCompleted
    2 -> EpisodeFinished
    other -> Unread(number: other)
  }
}
