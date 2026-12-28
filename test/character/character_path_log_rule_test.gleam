//// How the character's rule sends the path log when the client reports the zone it walked
//// into (`character_rule`, `path_log`). Expected values come from these places.
//// - `opcode.0x6b5` and `opcode.0x6bf`: the episode of the zone and its missions, then which
////   episode is current.
//// - `0x14056e520`: the client deletes a held episode and raises its refresh while its map
////   still points at the deleted one, so a held episode is not sent again.
//// - PathEpisode 227 is keyed at World 1387, WorldZone 1304, for the Scientist path, and its
////   missions 1262, 1365 and 1370 are all for the Dominion.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/data/message/path_current_episode.{PathCurrentEpisode}
import genesis_prime/data/message/path_episode_progress
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts.{Facts}
import gleam/list
import gleam/option.{None}
import gleam/set
import support/character_rule_driver_support as driver
import support/facts_support
import support/path_change_support
import support/place_support
import tools/owned_test

const dominion = 166

const scientist = 2

/// The client's report that it walked into WorldZone 1304 of World 1387.
fn walked_in(player player: driver.Player) -> character_message.Message {
  report(
    player:,
    place: path_change_support.zone_of_episodes(),
    world_zone_id: 1304,
  )
}

/// The client's report that it walked into WorldZone 228 of World 1228.
fn walked_elsewhere(player player: driver.Player) -> character_message.Message {
  report(
    player:,
    place: place_support.at(
      world_id: 1228,
      world_zone_id: 228,
      x: 1.5,
      y: 2.5,
      z: 3.5,
    ),
    world_zone_id: 228,
  )
}

fn report(
  player player: driver.Player,
  place place: start_place.Place,
  world_zone_id world_zone_id: Int,
) -> character_message.Message {
  character_message.Event(
    from: player.unit.address,
    facts: Facts(..facts_support.none(), place:),
    event: character_message.ZoneChanged(world_zone_id:),
  )
}

/// A Dominion Scientist who holds a row of mission 1262 and no episode yet.
fn a_scientist() -> #(State, driver.Player, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state =
    State(
      ..player.character,
      loaded: store.Character(
        ..player.character.loaded,
        path: scientist,
        faction_id: dominion,
      ),
      path_book: path_mission.Book(
        rows: [
          store.HeldPathMission(
            path_mission_id: 1262,
            completed: False,
            objective_word: 2,
            state_word: 1,
          ),
        ],
        held: set.new(),
        current: None,
        owed: [],
      ),
    )
  #(state, player, rules)
}

/// The path log frames (0x6B5 and 0x6BF) the outs write to the client, in order.
fn path_log_frames(outs outs: List(Out)) -> List(Frame) {
  driver.all_frames(outs:)
  |> list.filter(fn(frame) {
    frame.message_id == 0x06B5 || frame.message_id == 0x06BF
  })
}

pub fn walking_into_a_zone_with_another_episode_sends_its_missions_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, player, rules) = a_scientist()
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [walked_in(player:)])
  let assert [episode_frame, current_frame] = path_log_frames(outs:)
    as "a new episode is sent: 0x6B5, then 0x6BF"
  assert episode_frame.message_id == 0x06B5
    && current_frame.message_id == 0x06BF
    as "0x6B5 comes before 0x6BF"
  let assert Ok(episode) = path_episode_progress.decode(episode_frame.body)
  assert episode.path_episode_id == 227 as "the zone's episode of the path"
  let assert [first, ..rest] = episode.missions
  assert first
    == PathMissionProgress(
      path_mission_id: 1262,
      completed: 0,
      objective_word: 2,
      state_word: 1,
    )
    as "the stored progress goes with it"
  assert list.map(rest, fn(mission) { mission.path_mission_id }) == [1365, 1370]
    as "with the episode's other missions"
  assert path_current_episode.decode(current_frame.body)
    == Ok(PathCurrentEpisode(field_1: 0, path_episode_id: 227))
    as "and it is current"
  assert state.path_book.held == set.from_list([227])
    as "the client holds the episode now"
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [walked_in(player:)])
  assert path_log_frames(outs:) == []
    as "a report that leaves the current episode as it was sends nothing"
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [walked_elsewhere(player:)])
  assert list.map(path_log_frames(outs:), fn(sent) { sent.message_id })
    == [0x06B5, 0x06BF]
    as "another zone's episode is sent and named"
  let #(_, outs) = driver.steps(state:, rules:, messages: [walked_in(player:)])
  let assert [current_frame] = path_log_frames(outs:)
    as "a held episode is not sent again"
  assert path_current_episode.decode(current_frame.body)
    == Ok(PathCurrentEpisode(field_1: 0, path_episode_id: 227))
    as "only the current one is named"
}

// A row that names no PathMission row is warned of when the character enters the world, not
// at every zone report of the stay.
pub fn a_zone_report_does_not_repeat_the_entry_s_warnings_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, player, rules) = a_scientist()
  let book =
    path_mission.Book(..state.path_book, rows: [
      store.HeldPathMission(
        path_mission_id: 9999,
        completed: False,
        objective_word: 0,
        state_word: 0,
      ),
    ])
  let #(_, outs) =
    driver.steps(state: State(..state, path_book: book), rules:, messages: [
      walked_in(player:),
    ])
  assert driver.warnings(outs:) == []
}
