//// A stub: the rule of the path log at world entry replaces this module.

import genesis_prime/data/message/path_current_episode.{type PathCurrentEpisode}
import genesis_prime/data/message/path_episode_progress.{
  type PathEpisodeProgress,
}
import genesis_prime/data/message/path_mission_progress.{
  type PathMissionProgress,
}
import genesis_prime/data/table/loader/store as table_store
import gleam/option.{type Option}
import gleam/set.{type Set}

/// What the entry sends of the path log, and the episodes the client holds after it.
pub type PathLog {
  PathLog(
    episodes: List(PathEpisodeProgress),
    current: Option(PathCurrentEpisode),
    held: Set(Int),
    warnings: List(String),
  )
}

pub fn episode_for_zone(
  tables _tables: table_store.Tables,
  path _path: Int,
  world_id _world_id: Int,
  world_zone_id _world_zone_id: Int,
) -> Result(Int, Nil) {
  panic as "path_log.episode_for_zone is not written yet"
}

pub fn missions_of(
  tables _tables: table_store.Tables,
  path_episode_id _path_episode_id: Int,
  faction _faction: Int,
) -> List(PathMissionProgress) {
  panic as "path_log.missions_of is not written yet"
}

pub fn entry(
  tables _tables: table_store.Tables,
  path _path: Int,
  world_id _world_id: Int,
  world_zone_id _world_zone_id: Int,
  faction _faction: Int,
  held _held: Set(Int),
) -> PathLog {
  panic as "path_log.entry is not written yet"
}
