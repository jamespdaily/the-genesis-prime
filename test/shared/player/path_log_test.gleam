//// The path log a character is sent at world entry (genesis_prime/shared/player/path_log): the
//// path episode of the zone the character stands in, the missions of that episode the client's
//// own check lets through, and which episode is current, from the client's own rows (the shared
//// load). Expected values come from these places.
//// - `0x140491a20` (the client's chooser of an episode): the zone's WorldZone row (a zone with
////   no row gives none), then the episodes keyed at that zone whose worldId and pathTypeEnum
////   match, then the zone's parent row (a parent with no row gives none), up the chain.
//// - `0x1403d7c30` (the client's check of one mission): PathMission.pathMissionFactionEnum
////   (+0x38) 1 needs the player's faction 167 (Exile), 2 needs 166 (Dominion), 0 allows both.
//// - `opcode.0x6b5`: a mission that repeats the type and the object of an earlier one ends the
////   client's list; the rule sends the first of a pair and leaves the repeats out.
//// - `0x1406edaa0`: the client lists the current episode whether or not it has a mission.
//// - `0x14056e520`: the client deletes a held episode and raises its refresh while its map still
////   points at the deleted one, so a held episode is not sent again.
//// - The rows: PathEpisode (all 115 rows: 16 name a zone with no WorldZone row, and 6 have no
////   row in the client's PathMission), WorldZone, and the rows of PathMission's 1,064 that the
////   tests name, as `test/fixture/client_tables` holds them.
////
//// A mission goes out with the values stored for it, and one with no stored row as not
//// completed with both values 0.
////
//// Gaps stated where they are enforced: the client's own checks of a mission's path and
//// prerequisite are not applied.

import genesis_prime/data/message/path_current_episode.{PathCurrentEpisode}
import genesis_prime/data/message/path_episode_progress.{PathEpisodeProgress}
import genesis_prime/data/message/path_mission_progress.{
  type PathMissionProgress, PathMissionProgress,
}
import genesis_prime/data/table/id.{PathEpisodeId, WorldZoneId}
import genesis_prime/data/table/path_episode
import genesis_prime/data/table/world_zone
import genesis_prime/platform/store/store.{type HeldPathMission, HeldPathMission}
import genesis_prime/shared/player/path_log
import genesis_prime/shared/player/top_zone
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/fixture_tables
import tools/owned_test
import unitest

/// The faction of a Dominion character (the client's check compares 0xA6).
const dominion = 166

/// The faction of an Exile character (the client's check compares 0xA7).
const exile = 167

/// A mission as the rule sends it: not completed, both progress values 0.
fn sent(mission_id mission_id: Int) -> PathMissionProgress {
  PathMissionProgress(
    path_mission_id: mission_id,
    completed: 0,
    objective_word: 0,
    state_word: 0,
  )
}

fn sent_all(mission_ids mission_ids: List(Int)) -> List(PathMissionProgress) {
  list.map(mission_ids, fn(mission_id) { sent(mission_id:) })
}

/// The episode of the path, world and zone, by the shared tables.
fn episode(
  path path: Int,
  world_id world_id: Int,
  zone zone: Int,
) -> Result(Int, Nil) {
  path_log.episode_for_zone(
    tables: fixture_tables.shared(),
    path:,
    world_id:,
    world_zone_id: zone,
  )
}

/// The episode of each path 0 to 3 in the world and zone.
fn episodes_of_the_four_paths(
  world_id world_id: Int,
  zone zone: Int,
) -> List(Result(Int, Nil)) {
  list.map([0, 1, 2, 3], fn(path) { episode(path:, world_id:, zone:) })
}

/// The ids of the missions the rule sends for the episode to the faction.
fn mission_ids(episode_id episode_id: Int, faction faction: Int) -> List(Int) {
  path_log.missions_of(
    tables: fixture_tables.shared(),
    path_episode_id: episode_id,
    faction:,
  )
  |> list.map(fn(mission) { mission.path_mission_id })
}

/// The episode's row in the shared tables: its world, zone and path.
fn episode_row(episode_id episode_id: Int) -> #(Int, Int, Int) {
  let assert Ok(row) =
    path_episode.get(
      tables: fixture_tables.shared(),
      id: PathEpisodeId(episode_id),
    )
    as "the fixture holds the PathEpisode row"
  #(row.world_id, row.world_zone_id, row.path_type_enum)
}

/// The entry of a character of path 2 and faction Dominion that holds `held`.
fn entry_at(
  path path: Int,
  world_id world_id: Int,
  zone zone: Int,
  held held: List(Int),
) -> path_log.PathLog {
  path_log.entry(
    tables: fixture_tables.shared(),
    path:,
    world_id:,
    world_zone_id: zone,
    faction: dominion,
    held: set.from_list(held),
    stored: [],
  )
}

pub fn episode_for_zone_climbs_parent_zones_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // The zone itself: PathEpisode rows 8, 82, 28 and 9 are keyed at WorldZone 35 of World 426,
  // one for each path 0 to 3 (the Northern Wilds).
  assert top_zone.chain(tables:, world_zone_id: 35) == [35]
    as "WorldZone 35 has parent 0"
  assert episodes_of_the_four_paths(world_id: 426, zone: 35)
    == [Ok(8), Ok(82), Ok(28), Ok(9)]
    as "0x140491a20: the episodes keyed at the zone itself"
  // The parent: WorldZone 648 (the Exile Veteran start's zone) has parent 35 and no episode of
  // its own.
  assert top_zone.chain(tables:, world_zone_id: 648) == [648, 35]
    as "WorldZone 648 -> 35"
  assert episodes_of_the_four_paths(world_id: 426, zone: 648)
    == [Ok(8), Ok(82), Ok(28), Ok(9)]
    as "0x140491a20 goes to the parent row when the zone has no episode"
  // The grandparent: WorldZone 19 -> 463 -> 13, and only 13 has episodes (36, 39, 40, 41 of
  // World 51).
  assert top_zone.chain(tables:, world_zone_id: 19) == [19, 463, 13]
    as "WorldZone 19 -> 463 -> 13"
  assert list.map([36, 39, 40, 41], fn(episode_id) {
      episode_row(episode_id:).1
    })
    == [13, 13, 13, 13]
    as "episodes 36, 39, 40 and 41 are keyed at WorldZone 13"
  assert episodes_of_the_four_paths(world_id: 51, zone: 19)
    == [Ok(40), Ok(36), Ok(41), Ok(39)]
    as "0x140491a20 climbs one parent row after another"
  // None: WorldZone 6009 -> 4962 -> 4961 has no episode in World 3460 on any path, and zone 0
  // is no zone.
  assert top_zone.chain(tables:, world_zone_id: 6009) == [6009, 4962, 4961]
    as "WorldZone 6009 -> 4962 -> 4961"
  assert episodes_of_the_four_paths(world_id: 3460, zone: 6009)
    == [Error(Nil), Error(Nil), Error(Nil), Error(Nil)]
    as "no row of the chain has an episode of the world"
  assert episodes_of_the_four_paths(world_id: 3460, zone: 0)
    == [Error(Nil), Error(Nil), Error(Nil), Error(Nil)]
    as "zone 0 has no WorldZone row"
}

pub fn episode_for_zone_matches_path_and_world_test() -> Nil {
  use <- owned_test.run(10_000)
  // The four episodes of WorldZone 35 differ by pathTypeEnum only.
  assert list.map([8, 82, 28, 9], fn(episode_id) { episode_row(episode_id:) })
    == [#(426, 35, 0), #(426, 35, 1), #(426, 35, 2), #(426, 35, 3)]
    as "PathEpisode 8, 82, 28 and 9: World 426, WorldZone 35, paths 0 to 3"
  assert episode(path: 0, world_id: 426, zone: 35) == Ok(8)
    as "the path's own episode: Soldier"
  assert episode(path: 1, world_id: 426, zone: 35) == Ok(82)
    as "the path's own episode: Settler"
  assert episode(path: 2, world_id: 426, zone: 35) == Ok(28)
    as "the path's own episode: Scientist"
  assert episode(path: 3, world_id: 426, zone: 35) == Ok(9)
    as "the path's own episode: Explorer"
  // The world: no episode is keyed at zone 35 of another world, so the same zone in World 22
  // has none, and neither has its child 648.
  assert episodes_of_the_four_paths(world_id: 22, zone: 35)
    == [Error(Nil), Error(Nil), Error(Nil), Error(Nil)]
    as "0x140491a20 matches worldId: the zone's episodes are of World 426"
  assert episodes_of_the_four_paths(world_id: 22, zone: 648)
    == [Error(Nil), Error(Nil), Error(Nil), Error(Nil)]
    as "the world is matched on the parent's episodes too"
  // A path the table has no episode for is none: path 0 of World 426 has one only at zone 35,
  // and a zone of the same world with no episode on the chain has none.
  assert episode(path: 0, world_id: 426, zone: 6009) == Error(Nil)
    as "a zone outside the chain of the episode's zone"
}

pub fn episode_missions_follow_the_clients_faction_check_test() -> Nil {
  use <- owned_test.run(10_000)
  // Episode 288 (World 1068, WorldZone 2047, Settler) has three missions: 2376 for the Dominion
  // (faction 2), 2377 for the Exile (faction 1) and 2378 for both (faction 0).
  assert episode_row(episode_id: 288) == #(1068, 2047, 1)
    as "PathEpisode 288: World 1068, WorldZone 2047, path 1"
  assert mission_ids(episode_id: 288, faction: exile) == [2377, 2378]
    as "0x1403d7c30: faction 1 needs the player's faction 167, and faction 0 allows both"
  assert mission_ids(episode_id: 288, faction: dominion) == [2376, 2378]
    as "0x1403d7c30: faction 2 needs the player's faction 166, and faction 0 allows both"
  // A faction that is neither compares equal to neither 166 nor 167: only the mission for both.
  assert mission_ids(episode_id: 288, faction: 0) == [2378]
    as "a player of another faction passes faction 0 alone"
  // A mission with no stored row goes out as not completed with both values 0.
  assert path_log.missions_of(
      tables: fixture_tables.shared(),
      path_episode_id: 288,
      faction: dominion,
    )
    == sent_all(mission_ids: [2376, 2378])
    as "with no stored row: completed 0 and both values 0"
  // A Dominion-only episode gives an Exile none of its missions.
  assert mission_ids(episode_id: 227, faction: dominion) == [1262, 1365, 1370]
    as "episode 227's three missions are all faction 2"
  assert mission_ids(episode_id: 227, faction: exile) == []
    as "an Exile has none of the three Dominion missions"
}

pub fn episode_missions_skip_a_repeated_type_and_object_pair_test() -> Nil {
  use <- owned_test.run(10_000)
  // Episode 134 (World 1228, WorldZone 228, Scientist) has 14 missions. Rows 322, 695, 829 and
  // 876 are of type 2 with object 0; the first three are for the Exile and 876 is for the
  // Dominion. The client keeps one mission of a type and object and stops reading its list at
  // the next, dropping every mission after it, so the rule leaves the repeats out.
  assert episode_row(episode_id: 134) == #(1228, 228, 2)
    as "PathEpisode 134: World 1228, WorldZone 228, path 2"
  // The Exile is allowed 258, 322, 695, 715 and 829: three of them share (2, 0), so the first
  // stays and the others are skipped, and 715 after them is still sent.
  assert mission_ids(episode_id: 134, faction: exile) == [258, 322, 715]
    as "the first of the pair (322) is sent; 695 and 829 are not; 715 after them is"
  // The Dominion is allowed nine missions, among them 876 alone of the pair: it is sent.
  assert mission_ids(episode_id: 134, faction: dominion)
    == [184, 185, 186, 236, 253, 254, 876, 878, 1360]
    as "876 is the only mission of the pair for the Dominion, so it is sent"
}

pub fn episode_with_no_missions_is_sent_with_count_zero_test() -> Nil {
  use <- owned_test.run(10_000)
  // PathEpisode 70 (World 921, WorldZone 140, Settler) has no PathMission row, as 5 other
  // episodes of 115 have none. The client lists the current episode whether or not it has a
  // mission (0x1406edaa0), so the episode goes out with a count of 0 and is current.
  assert episode_row(episode_id: 70) == #(921, 140, 1)
    as "PathEpisode 70: World 921, WorldZone 140, path 1"
  assert mission_ids(episode_id: 70, faction: dominion) == []
    as "no PathMission row names episode 70"
  let log = entry_at(path: 1, world_id: 921, zone: 140, held: [])
  assert log.episodes
    == [PathEpisodeProgress(path_episode_id: 70, missions: [])]
    as "the episode is sent with no mission"
  assert log.current
    == Some(PathCurrentEpisode(field_1: 0, path_episode_id: 70))
    as "and it is current"
  assert log.held == set.from_list([70]) as "and the client holds it afterwards"
  assert log.warnings == [] as "an episode with no mission is no fault"
}

pub fn episode_whose_zone_has_no_world_zone_row_is_never_chosen_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // PathEpisode 20, 31, 43 and 46 are keyed at WorldZone 642 of World 625, which has no row.
  assert list.map([20, 31, 43, 46], fn(episode_id) { episode_row(episode_id:) })
    == [#(625, 642, 1), #(625, 642, 3), #(625, 642, 2), #(625, 642, 0)]
    as "the fixture holds the four episodes of the zone with no row"
  assert world_zone.get(tables:, id: WorldZoneId(642)) == Error(Nil)
    as "WorldZone 642 has no row"
  // The client's chooser ends at a zone with no row (0x140491a20): standing in it gives none, and
  // so does standing in its child 643, whose parent row is the one that is missing.
  assert top_zone.chain(tables:, world_zone_id: 642) == []
    as "a zone with no row has no chain"
  assert top_zone.chain(tables:, world_zone_id: 643) == [643]
    as "WorldZone 643's parent 642 has no row, so the chain stops at 643"
  assert episodes_of_the_four_paths(world_id: 625, zone: 642)
    == [Error(Nil), Error(Nil), Error(Nil), Error(Nil)]
    as "an episode of a zone with no row is never chosen"
  assert episodes_of_the_four_paths(world_id: 625, zone: 643)
    == [Error(Nil), Error(Nil), Error(Nil), Error(Nil)]
    as "nor from the child whose parent row is missing"
  let log = entry_at(path: 1, world_id: 625, zone: 643, held: [])
  assert log.episodes == [] && log.current == None as "nothing is sent for it"
}

pub fn path_above_three_gets_no_episode_and_a_warning_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client refuses an episode whose path is 4 or more (`opcode.0x6b5`, FUN_140491bd0), and
  // the table's pathTypeEnum is 0 to 3 in every row. A character whose stored path is higher
  // gets no episode, whatever zone it stands in, and the server says so in its log.
  list.each([4, 5, 7], fn(path) {
    let log = entry_at(path:, world_id: 426, zone: 35, held: [])
    assert log.episodes == []
      as { "path " <> int.to_string(path) <> " gets no 0x6B5" }
    assert log.current == None
      as { "path " <> int.to_string(path) <> " gets no 0x6BF" }
    assert log.held == set.new()
      as { "path " <> int.to_string(path) <> " holds nothing new" }
    let assert [warning] = log.warnings
      as { "path " <> int.to_string(path) <> " is warned of once" }
    assert string.contains(warning, "path " <> int.to_string(path))
      as "the warning names the path"
  })
  // The held episodes stay as they were.
  let log = entry_at(path: 4, world_id: 426, zone: 35, held: [8])
  assert log.held == set.from_list([8]) as "the client still holds episode 8"
}

pub fn a_held_episode_is_not_sent_again_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first entry of a Dominion character of path 2 in World 1387, WorldZone 1304: episode
  // 227 and its three missions, then 0x6BF for it.
  let first = entry_at(path: 2, world_id: 1387, zone: 1304, held: [])
  assert first.episodes
    == [
      PathEpisodeProgress(
        path_episode_id: 227,
        missions: sent_all(mission_ids: [1262, 1365, 1370]),
      ),
    ]
    as "a new episode is sent with its missions"
  assert first.current
    == Some(PathCurrentEpisode(field_1: 0, path_episode_id: 227))
    as "and is current"
  assert first.held == set.from_list([227])
    as "and the client holds it afterwards"
  // The same character enters again while the client still holds episode 227 (the path data is
  // process-wide in the client: the old episode is deleted when a copy arrives, and the refresh
  // it raises reads the map that still points at the deleted one, 0x14056e520).
  let again = entry_at(path: 2, world_id: 1387, zone: 1304, held: [227])
  assert again.episodes == [] as "0x14056e520: a held episode is not sent again"
  assert again.current
    == Some(PathCurrentEpisode(field_1: 0, path_episode_id: 227))
    as "0x6BF names it again: the client finds the held episode and makes it current"
  assert again.held == set.from_list([227]) as "the held set is the same"
  // Another episode held does not stop this one from being sent, and both are held after.
  let other = entry_at(path: 2, world_id: 1387, zone: 1304, held: [8])
  assert list.map(other.episodes, fn(each) { each.path_episode_id }) == [227]
    as "an episode held that is another one does not hide this one"
  assert other.held == set.from_list([8, 227]) as "both are held after"
}

pub fn zone_with_no_episode_sends_no_path_episode_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  // WorldZone 6009 of World 3460 has no episode on any path of its chain (the Novice start).
  list.each([0, 1, 2, 3], fn(path) {
    let log = entry_at(path:, world_id: 3460, zone: 6009, held: [])
    assert log.episodes == []
      as { "path " <> int.to_string(path) <> ": no 0x6B5" }
    assert log.current == None
      as { "path " <> int.to_string(path) <> ": no 0x6BF" }
    assert log.held == set.new()
      as { "path " <> int.to_string(path) <> ": nothing held" }
    assert log.warnings == []
      as {
        "path " <> int.to_string(path) <> ": a zone with no episode is no fault"
      }
  })
  // The episodes held from an earlier zone stay held.
  let log = entry_at(path: 2, world_id: 3460, zone: 6009, held: [28])
  assert log.held == set.from_list([28])
    as "the client keeps the episode it holds"
  assert log.episodes == [] && log.current == None as "and is sent nothing"
}

/// A mission's stored row.
fn held_row(
  mission mission: Int,
  completed completed: Bool,
  word word: Int,
  state state: Int,
) -> HeldPathMission {
  HeldPathMission(
    path_mission_id: mission,
    completed:,
    objective_word: word,
    state_word: state,
  )
}

pub fn the_path_log_carries_stored_progress_and_leaves_out_what_the_client_would_not_hold_test() -> Nil {
  use <- owned_test.run(10_000)
  // Episode 134 (World 1228, WorldZone 228, Scientist) lists the Dominion 184, 185, 186,
  // 236, 253, 254, 876, 878 and 1360. The stored rows: 186 of that list, 258 (an Exile
  // mission of the episode), 1262 (episode 227) and 9999 (no PathMission row).
  let log =
    path_log.entry(
      tables: fixture_tables.shared(),
      path: 2,
      world_id: 1228,
      world_zone_id: 228,
      faction: dominion,
      held: set.new(),
      stored: [
        held_row(mission: 186, completed: True, word: 3, state: 1),
        held_row(mission: 258, completed: False, word: 1, state: 0),
        held_row(mission: 1262, completed: False, word: 1, state: 0),
        held_row(mission: 9999, completed: False, word: 1, state: 0),
      ],
    )
  let listed = [184, 185, 186, 236, 253, 254, 876, 878, 1360]
  let assert [PathEpisodeProgress(path_episode_id: 134, missions:)] =
    log.episodes
    as "the zone's episode is sent"
  assert missions
    == list.map(listed, fn(mission_id) {
      case mission_id {
        186 ->
          PathMissionProgress(
            path_mission_id: 186,
            completed: 1,
            objective_word: 3,
            state_word: 1,
          )
        _ -> sent(mission_id:)
      }
    })
    as "186 goes out with its stored values, and no mission the client would not hold"
  let assert [warning] = log.warnings
    as "only the row with no PathMission row is warned of"
  assert string.contains(warning, "9999") as "the warning names the id"
}

pub fn the_path_log_gaps_are_listed_after_progress_is_stored_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let missing = list.map(path_log.gaps(), fn(entry) { entry.missing })
  assert !list.any(missing, string.contains(_, "stores none"))
    as "the server stores progress, so that gap is gone"
  assert list.any(missing, string.contains(_, "prerequisite"))
    as "the client's path and prerequisite check stays listed"
  assert list.any(missing, fn(text) {
    string.contains(text, "type 21") && string.contains(text, "type 27")
  })
    as "the keys of types 21 and 27 stay listed"
  assert list.any(missing, fn(text) {
    string.contains(text, "645")
    && string.contains(text, "835")
    && string.contains(text, "3256")
  })
    as "the missions with no beacon creature or no target are listed"
  assert list.any(missing, fn(text) {
    string.contains(text, "types 5 and 6") && string.contains(text, "beacon")
  })
    as "the activate missions whose beacon has no spawn are listed"
}
