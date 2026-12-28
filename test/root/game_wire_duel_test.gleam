//// A challenge to a duel on the real tree, over real sockets, between three bots in one
//// place: the cipher, the 0x038C wrapper, each connection and unit and the map between
//// them. Expected values come from these places.
//// - `opcode.0xec`, `opcode.0xe9`: the client's challenge and its no, both without a body;
////   the opponent is the target its last 0x185 named (`opcode.0x185`).
//// - `0x1403ddec0`: 0x896 asks the opponent, holds the challenger waiting, and any other
////   client prints a line with both names.
//// - `0x1403de240`: 0x894 ends it, 4 for declined, for the two.
//// - `opcode.0xf2`: the client's first terrain report, from which it has a unit of its own.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/duel_challenged.{DuelChallenged}
import genesis_prime/data/message/duel_end_reason
import genesis_prime/data/message/duel_ended.{DuelEnded}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import support/driven_time
import support/game_wire_support.{
  TwoEntered, new_player, plays, read_settled, two_players_enter,
}
import support/login_support
import tools/owned_test

/// The zone the tests' characters are saved in.
const saved_zone = 1100

fn terrain_loaded(game: Game) -> Nil {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: saved_zone))
  game_client.send_world(game:, message_id: terrain_loaded.message_id, body:)
}

// Whole server: the challenge crosses a connection, its unit, the map and two other units to three sockets, which holds the routing of 0xEC and 0xE9 and the frames together as no layer below does
pub fn a_player_asks_and_another_declines_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_burst:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let #(third, third_id) =
    new_player(started:, number: 3, character_name: "Cy Lo")
  let third_have = plays(game: third, character_id: third_id)
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  terrain_loaded(second)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  terrain_loaded(third)
  let #(_, third_have) = read_settled(time:, game: third, have: third_have)
  terrain_loaded(first)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)

  let challenges = bot_frames.decoded(
    _,
    duel_challenged.message_id,
    duel_challenged.decode,
  )
  let line = [DuelChallenged(challenger_unit_id: one, opponent_unit_id: two)]
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert challenges(frames) == line as "the challenger waits"
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert challenges(frames) == line as "the opponent is asked"
  let #(frames, third_have) = read_settled(time:, game: third, have: third_have)
  assert challenges(frames) == line as "a third player reads the line"

  game_client.send_world(game: second, message_id: 0x00E9, body: <<>>)
  let endings = bot_frames.decoded(_, duel_ended.message_id, duel_ended.decode)
  let declined = [
    DuelEnded(
      winner_unit_id: one,
      loser_unit_id: two,
      reason: duel_end_reason.Declined,
    ),
  ]
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert endings(frames) == declined
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert endings(frames) == declined
  let #(frames, _) = read_settled(time:, game: third, have: third_have)
  assert endings(frames) == [] as "the result is the two players' alone"

  game_client.close(game: third)
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}
