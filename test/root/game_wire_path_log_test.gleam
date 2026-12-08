//// The path log at world entry on the whole server: a real connection and listener play a
//// character of path 2 (Scientist) and faction 166 (Dominion) who stands in a zone that has a
//// path episode, and the client is sent the episode in the order it reads. Expected values come
//// from these places.
//// - `opcode.0x6bf`: the client ignores a current-episode message while it has no path, so the
////   0x6BC that creates the path comes first, then the episode (0x6B5) and then 0x6BF, which
////   names the episode as current (`opcode.0x6b5` for the episode's layout).
//// - The rows: PathEpisode 227 is World 1387, WorldZone 1304, path 2, and its three missions
////   1262, 1365 and 1370 are all of faction 2, as `test/fixture/client_tables` holds them.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/path_current_episode
import genesis_prime/data/message/path_episode_progress
import genesis_prime/data/message/player_path
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/driven_time
import support/game_wire_support.{new_player, send_play}
import support/login_support
import tools/owned_test

/// The message ids of the frames, in the order they were written.
fn ids_of(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

/// The first frame of the message id.
fn frame_of(frames frames: List(Frame), message_id message_id: Int) -> Frame {
  let assert Ok(found) =
    list.find(frames, fn(frame) { frame.message_id == message_id })
    as "the entry holds the message"
  found
}

pub fn world_entry_sends_0x6bc_then_the_episode_then_0x6bf_test() -> Nil {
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
  let ids = ids_of(frames: entry)
  // 0x6BC, 0x6B5 and 0x6BF follow one another, and the entry goes on with 0x636 as before.
  let #(_, from_path) =
    list.split_while(ids, fn(id) { id != player_path.message_id })
  assert list.take(from_path, 4)
    == [
      player_path.message_id,
      path_episode_progress.message_id,
      path_current_episode.message_id,
      0x0636,
    ]
    as "opcode.0x6bf: 0x6BC creates the client's path, then the episode, then 0x6BF names it, then the entry goes on"
  assert list.count(ids, fn(id) { id == path_episode_progress.message_id }) == 1
    as "one 0x6B5: the character's path has one episode in the zone"
  assert list.count(ids, fn(id) { id == path_current_episode.message_id }) == 1
    as "one 0x6BF"
  let assert Ok(progress) =
    path_episode_progress.decode(
      frame_of(frames: entry, message_id: path_episode_progress.message_id).body,
    )
    as "0x6B5 decodes"
  assert progress.path_episode_id == 227
    as "PathEpisode 227 is the episode of path 2 at WorldZone 1304"
  assert list.map(progress.missions, fn(mission) { mission.path_mission_id })
    == [1262, 1365, 1370]
    as "the episode's three missions, all of the Dominion"
  let assert Ok(current) =
    path_current_episode.decode(
      frame_of(frames: entry, message_id: path_current_episode.message_id).body,
    )
    as "0x6BF decodes"
  assert current.path_episode_id == 227 as "0x6BF names the episode 0x6B5 sent"
  game_client.close(game:)
  login_support.stop(started)
}
