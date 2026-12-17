//// The path log at world entry on the whole server: a real connection and listener play a
//// character of path 2 (Scientist) and faction 166 (Dominion) who stands in a zone that has a
//// path episode, and the client is sent the episode in the order it reads. Expected values come
//// from these places.
//// - `opcode.0x6bf`: the client ignores a current-episode message while it has no path, so the
////   0x6BC that creates the path comes first, then the episode (0x6B5) and then 0x6BF, which
////   names the episode as current (`opcode.0x6b5` for the episode's layout).
//// - `opcode.0x6b4`: the client ignores the clear until it has a path, and then drops every
////   episode it holds, so it follows 0x6BC and comes before 0x6B5. `opcode.0x6bc`: the 0x6BC of a
////   second entry on the connection keeps the episodes the client already holds, so only the
////   clear makes the second 0x6B5 the first copy again.
//// - The rows: PathEpisode 227 is World 1387, WorldZone 1304, path 2, and its three missions
////   1262, 1365 and 1370 are all of faction 2, as `test/fixture/client_tables` holds them.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/challenge_records
import genesis_prime/data/message/path_clear
import genesis_prime/data/message/path_current_episode
import genesis_prime/data/message/path_episode_progress
import genesis_prime/data/message/player_path
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/list
import pog
import support/character_support
import support/driven_time
import support/game_wire_support.{new_player, send_play}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

/// The first `count` ids from the 0x6BC on, in the order the client is sent them.
fn ids_from_the_path(
  frames frames: List(Frame),
  count count: Int,
) -> List(Int) {
  let #(_, from_path) =
    list.split_while(cast_support.ids(frames:), fn(id) {
      id != player_path.message_id
    })
  list.take(from_path, count)
}

// Whole server: the path log is written straight after the 0x6BC at an entry, a new message order across the connection, the unit and the character; no layer below holds two entries of one connection
pub fn world_entry_sends_0x6bc_0x6b4_the_episode_then_0x6bf_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1387,
    world_zone_id: 1304,
    position: #(1.5, 2.5, 3.5),
  )
  send_play(game:, character_id: character)
  let entry = game_client.read_entry(game:)
  let ids = cast_support.ids(frames: entry)
  // 0x6BC, 0x6B4, 0x6B5 and 0x6BF follow one another, and the entry goes on with the Challenge log's 0xC7.
  assert ids_from_the_path(frames: entry, count: 5)
    == [
      player_path.message_id,
      path_clear.message_id,
      path_episode_progress.message_id,
      path_current_episode.message_id,
      challenge_records.message_id,
    ]
    as "opcode.0x6b4: 0x6BC creates the client's path, the clear that needs it follows, then the episode, then 0x6BF names it, then the entry goes on"
  assert list.count(ids, fn(id) { id == path_clear.message_id }) == 1
    as "one 0x6B4"
  assert list.count(ids, fn(id) { id == path_episode_progress.message_id }) == 1
    as "one 0x6B5: the character's path has one episode in the zone"
  assert list.count(ids, fn(id) { id == path_current_episode.message_id }) == 1
    as "one 0x6BF"
  let assert Ok(progress) =
    path_episode_progress.decode(
      world_entry_support.only_frame(
        frames: entry,
        message_id: path_episode_progress.message_id,
      ).body,
    )
    as "0x6B5 decodes"
  assert progress.path_episode_id == 227
    as "PathEpisode 227 is the episode of path 2 at WorldZone 1304"
  assert list.map(progress.missions, fn(mission) { mission.path_mission_id })
    == [1262, 1365, 1370]
    as "the episode's three missions, all of the Dominion"
  let assert Ok(current) =
    path_current_episode.decode(
      world_entry_support.only_frame(
        frames: entry,
        message_id: path_current_episode.message_id,
      ).body,
    )
    as "0x6BF decodes"
  assert current.path_episode_id == 227 as "0x6BF names the episode 0x6B5 sent"
  game_client.close(game:)
  login_support.stop(started)
}

// Whole server: the path log is written straight after the 0x6BC at an entry, a new message order across the connection, the unit and the character; no layer below holds two entries of one connection
pub fn a_second_world_entry_clears_the_held_episodes_and_sends_the_episode_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1387,
    world_zone_id: 1304,
    position: #(1.5, 2.5, 3.5),
  )
  send_play(game:, character_id: character)
  let first = game_client.read_entry(game:)
  let log = [
    player_path.message_id,
    path_clear.message_id,
    path_episode_progress.message_id,
    path_current_episode.message_id,
  ]
  assert ids_from_the_path(frames: first, count: 4) == log
    as "the first entry gives the path log after the clear"
  // The client camps back to character select on the same connection and plays again.
  game_client.send_world(game:, message_id: 0x00BF, body: <<1>>)
  let assert [Frame(message_id: 0x0092, ..)] = game_client.read(game:, count: 1)
    as "opcode.0xbf: the server answers a camp start with its countdown"
  game_client.send_world(game:, message_id: 0x00C0, body: <<>>)
  let assert [Frame(message_id: 0x0594, ..)] = game_client.read(game:, count: 1)
    as "opcode.0xc0: the server answers the end of the countdown with 0x594"
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let _select = game_client.read(game:, count: 5)
  send_play(game:, character_id: character)
  let second = game_client.read_entry(game:)
  assert ids_from_the_path(frames: second, count: 4) == log
    as "opcode.0x6bc keeps the episodes the client holds, so the second entry drops them with 0x6B4 before 0x6B5 gives the episode again"
  let assert Ok(again) =
    path_episode_progress.decode(
      world_entry_support.only_frame(
        frames: second,
        message_id: path_episode_progress.message_id,
      ).body,
    )
    as "the second 0x6B5 decodes"
  assert again.path_episode_id == 227
    as "the same episode of the same zone, sent again"
  assert list.map(again.missions, fn(mission) { mission.path_mission_id })
    == [1262, 1365, 1370]
    as "with its three missions again"
  game_client.close(game:)
  login_support.stop(started)
}
