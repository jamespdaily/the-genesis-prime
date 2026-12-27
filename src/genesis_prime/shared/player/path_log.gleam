//// The path log a character is sent: the path episode of the zone it stands in, the missions
//// of that episode with their progress, and which episode is current. A pure rule over the
//// client's own tables (the shared load) and the character's stored rows; the shell sends the
//// messages.
////
//// ```
//// path, world, zone ─▶ episode_for_zone ─▶ the episode's id, or none
////                                              │
//// faction ───────────▶ missions_of ◀───────────┘
////                          │
//// held episodes ─────▶ entry ─▶ 0x6B5 for an episode not held, then 0x6BF, and the held set
//// stored rows ────────▶    │
////                          ├─▶ frames ─▶ 0x6B4, then the 0x6B5s, then the 0x6BF
////                          └─▶ zone_frames ─▶ the 0x6B5s, then the 0x6BF
//// ```
////
//// - **The episode** is the client's own choice (`0x140491a20`): the zone's WorldZone row,
////   then the PathEpisode rows keyed at that zone whose worldId is the world and whose
////   pathTypeEnum is the path, then the parent zone's row, up the chain
////   (`top_zone.chain`). A zone with no WorldZone row gives none, and so does a parent with
////   none: an episode keyed at a zone with no row is never chosen. A path above 3 gives none
////   (the client refuses it, `opcode.0x6b5`). A world of 0 lets the client's game object
////   decide; the server always has a world.
//// - **The missions** are the PathMission rows of the episode in id order, as the client lists
////   them (`opcode.0x6b5`, `0x14056da50`): the faction check (`0x1403d7c30`: faction column 1
////   needs the player's faction 167, 2 needs 166, 0 allows both, and any other value passes),
////   then each later mission that repeats the type and object of an earlier one is skipped.
//// - **The current episode** is the one chosen: the client lists the current episode whether
////   or not it has a mission (`0x1406edaa0`), so an episode with no mission is sent with a
////   count of 0.
//// - **A held episode** is not sent again, but 0x6BF still names it. The client deletes the old
////   copy of an episode when a new one arrives and raises its refresh while its map still
////   points at the deleted one (`0x14056e520`), so a caller whose client holds an episode
////   passes it in, and a zone report sends 0x6BF only when the current episode changes. World entry sends 0x6B4 first, which drops every episode the client holds
////   (`opcode.0x6b4`), and so passes none. A zone report (0x63a, 0xf2) passes the episodes
////   held, and is sent no 0x6B4.
//// - **Progress** is the character's stored row of a mission (`path_mission`), and not
////   completed with both values 0 for a mission with none. A later change is told by 0x6BB.
////
//// Gaps, each stated where the client's rule is not applied:
//// - Missions 645 and 835 name no beacon creature, so their kills count with no start, and
////   mission 3256 names no target, so nothing counts for it (`path_mission_target`).
//// - The client's own check of a mission also tests the mission type's path against the
////   player's path or the unlocked paths, and the prerequisite column (`0x1403d7c30`); neither
////   is applied here, so the server sends missions of the episode's path that the client may
////   list differently.
//// - The key of a repeated mission is the raw objectId. The client maps it through
////   PathSettlerInfrastructure for type 21 and PathExplorerArea for type 27
////   (`0x14056da50`), tables the server does not load.

import genesis_prime/data/gap
import genesis_prime/data/kind/path_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_clear.{PathClear}
import genesis_prime/data/message/path_current_episode.{
  type PathCurrentEpisode, PathCurrentEpisode,
}
import genesis_prime/data/message/path_episode_progress.{
  type PathEpisodeProgress, PathEpisodeProgress,
}
import genesis_prime/data/message/path_mission_progress.{
  type PathMissionProgress, PathMissionProgress,
}
import genesis_prime/data/message/path_mission_update.{PathMissionUpdate}
import genesis_prime/data/table/id.{PathMissionId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_episode
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldPathMission}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// What the entry sends of the path log, and the episodes the client holds after it.
pub type PathLog {
  PathLog(
    /// The 0x6B5 messages to send, in order: the episode the zone chose, unless it is held.
    episodes: List(PathEpisodeProgress),
    /// The 0x6BF message to send, naming the episode the zone chose.
    current: Option(PathCurrentEpisode),
    /// The episodes the client holds once the messages are sent.
    held: Set(Int),
    /// Faults to log: a path the client refuses.
    warnings: List(String),
  )
}

/// The episode the log names as current.
pub fn current_episode(paths paths: PathLog) -> Option(Int) {
  option.map(paths.current, fn(current) { current.path_episode_id })
}

/// The episode of the path at the world and zone, by the client's own choice (`0x140491a20`),
/// or `Error(Nil)` when no zone of the chain has one or the path is one the client refuses.
pub fn episode_for_zone(
  tables tables: table_store.Tables,
  path path: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
) -> Result(Int, Nil) {
  let wanted = path_kind.kind_of(number: path)
  use <- bool.guard(when: !path_kind.is_read(wanted), return: Error(Nil))
  let episodes =
    path_episode.all(tables)
    |> list.filter(fn(row) {
      row.world_id == world_id && path_kind.of_episode(row) == wanted
    })
  top_zone.chain(tables:, world_zone_id:)
  |> list.find_map(fn(zone) {
    list.find(episodes, fn(row) { row.world_zone_id == zone })
    |> result.map(fn(row) { row.id })
  })
}

/// The missions the client lists for the episode and the player's faction, in id order.
pub fn listed(
  tables tables: table_store.Tables,
  path_episode_id path_episode_id: Int,
  faction faction: Int,
) -> List(PathMission) {
  listed_in(
    tables:,
    path_episode_ids: set.from_list([path_episode_id]),
    faction:,
  )
}

/// The missions `listed` gives for each of the episodes, all in id order.
pub fn listed_in(
  tables tables: table_store.Tables,
  path_episode_ids path_episode_ids: Set(Int),
  faction faction: Int,
) -> List(PathMission) {
  path_mission.all(tables)
  |> list.filter(fn(row) {
    set.contains(path_episode_ids, row.path_episode_id)
    && faction_passes(row:, faction:)
  })
  |> first_of_each_type_and_object
}

/// The missions listed for the episode, each as a mission with no stored row goes out: not
/// completed, both progress values 0.
pub fn missions_of(
  tables tables: table_store.Tables,
  path_episode_id path_episode_id: Int,
  faction faction: Int,
) -> List(PathMissionProgress) {
  listed(tables:, path_episode_id:, faction:)
  |> list.map(fn(mission) {
    PathMissionProgress(
      path_mission_id: mission.id,
      completed: 0,
      objective_word: 0,
      state_word: 0,
    )
  })
}

/// The client's check of a mission's faction column (`0x1403d7c30`): 1 needs the Exile faction,
/// 2 needs the Dominion faction, and 0 or any other value passes.
fn faction_passes(row row: PathMission, faction faction: Int) -> Bool {
  case row.path_mission_faction_enum {
    1 -> faction == faction_level.exile_faction
    2 -> faction == faction_level.dominion_faction
    _ -> True
  }
}

/// The missions with each later one that repeats the type and object of an earlier one of
/// its episode left out. The client (`0x14056da50`) stops reading its list at the first repeat and drops every
/// mission after it, so a repeat sent would also cost the distinct missions that follow it.
fn first_of_each_type_and_object(rows: List(PathMission)) -> List(PathMission) {
  let #(kept, _) =
    list.fold(rows, #([], set.new()), fn(state, row) {
      let #(kept, seen) = state
      let key = #(
        row.path_episode_id,
        row.path_mission_type_enum,
        row.object_id,
      )
      case set.contains(seen, key) {
        True -> state
        False -> #([row, ..kept], set.insert(seen, key))
      }
    })
  list.reverse(kept)
}

/// The path log of a character of the path and faction at the world and zone, which holds the
/// episodes `held` in its client, with the progress rows `stored`. A path above 3 gets nothing
/// and a warning; a zone with no episode gets nothing; an episode already held is not sent
/// again but is still current. A stored row with no PathMission row is warned of and goes
/// nowhere.
pub fn entry(
  tables tables: table_store.Tables,
  path path: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  faction faction: Int,
  held held: Set(Int),
  stored stored: List(HeldPathMission),
) -> PathLog {
  use <- bool.guard(
    when: !path_kind.is_read(path_kind.kind_of(number: path)),
    return: PathLog(episodes: [], current: None, held:, warnings: [
      "a character of path "
      <> int.to_string(path)
      <> " gets no path episode: the client refuses one for a path of 4 or more",
    ]),
  )
  let warnings =
    list.filter_map(stored, fn(row) {
      case path_mission.get(tables:, id: PathMissionId(row.path_mission_id)) {
        Ok(_) -> Error(Nil)
        Error(Nil) ->
          Ok(
            "stored progress of path mission "
            <> int.to_string(row.path_mission_id)
            <> " is not sent: no PathMission row has that id",
          )
      }
    })
  case episode_for_zone(tables:, path:, world_id:, world_zone_id:) {
    Error(Nil) -> PathLog(episodes: [], current: None, held:, warnings:)
    Ok(path_episode_id) ->
      PathLog(
        episodes: case set.contains(held, path_episode_id) {
          True -> []
          False -> [
            PathEpisodeProgress(
              path_episode_id:,
              missions: with_progress(
                missions: missions_of(tables:, path_episode_id:, faction:),
                stored:,
              ),
            ),
          ]
        },
        current: Some(PathCurrentEpisode(field_1: 0, path_episode_id:)),
        held: set.insert(held, path_episode_id),
        warnings:,
      )
  }
}

/// The missions with each stored row's progress in the place of its mission's.
fn with_progress(
  missions missions: List(PathMissionProgress),
  stored stored: List(HeldPathMission),
) -> List(PathMissionProgress) {
  list.map(missions, fn(mission) {
    case
      list.find(stored, fn(row) {
        row.path_mission_id == mission.path_mission_id
      })
    {
      Ok(row) -> progress_of(row:)
      Error(Nil) -> mission
    }
  })
}

/// The frames that replace the client's path log: 0x6B4, which drops every episode the client
/// holds, then the `zone_frames` (`opcode.0x6b4`). The 0x6B4 comes first, so the log is built
/// with no episode held.
pub fn frames(paths paths: PathLog) -> List(Frame) {
  [
    Frame(
      message_id: path_clear.message_id,
      body: bit_stream.must(PathClear, path_clear.encode),
    ),
    ..zone_frames(paths:)
  ]
}

/// The 0x6B5 for each episode the log sends, then the 0x6BF for the current one
/// (`opcode.0x6b5`, `opcode.0x6bf`).
pub fn zone_frames(paths paths: PathLog) -> List(Frame) {
  list.append(
    list.map(paths.episodes, fn(episode) {
      Frame(
        message_id: path_episode_progress.message_id,
        body: bit_stream.must(episode, path_episode_progress.encode),
      )
    }),
    case paths.current {
      Some(current) -> [
        Frame(
          message_id: path_current_episode.message_id,
          body: bit_stream.must(current, path_current_episode.encode),
        ),
      ]
      None -> []
    },
  )
}

/// The progress of a held row as the client's messages carry it.
pub fn progress_of(row row: HeldPathMission) -> PathMissionProgress {
  PathMissionProgress(
    path_mission_id: row.path_mission_id,
    completed: case row.completed {
      True -> 1
      False -> 0
    },
    objective_word: row.objective_word,
    state_word: row.state_word,
  )
}

/// The 0x6BB that tells the client one mission's progress (`opcode.0x6bb`).
pub fn update_frame(progress progress: PathMissionProgress) -> Frame {
  Frame(
    message_id: path_mission_update.message_id,
    body: bit_stream.must(
      PathMissionUpdate(mission: progress),
      path_mission_update.encode,
    ),
  )
}

/// What the path log tells that differs from the client's.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Path mission progress",
      missing: "a start for missions 645 and 835, whose kills count with none because they name no beacon creature, and any progress for mission 3256, which names no target",
    ),
    gap.Entry(
      area: "Path mission progress",
      missing: "17 of the Soldier's activate missions (types 5 and 6) have a beacon creature that no spawn of this server's world is, 3 of them with their targets standing: the client offers a target only once a beacon use has set the mission's state word to 1 (0x140570990), so none of the 17 is offered or advanced",
    ),
    gap.Entry(
      area: "Path log at entry",
      missing: "the client's path and prerequisite checks of a mission (0x1403d7c30): the rule applies the faction column only, so it can send a mission that the client's own check leaves out for the player's path or an unmet prerequisite",
    ),
    gap.Entry(
      area: "Path log at entry",
      missing: "the object key of a repeated mission (0x14056da50): the rule compares the raw objectId, where the client maps it through PathSettlerInfrastructure for type 21, which the server does not load, and PathExplorerArea for type 27, which the rule does not read",
    ),
  ]
}
