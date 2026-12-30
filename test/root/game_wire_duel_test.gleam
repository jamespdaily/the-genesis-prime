//// A challenge to a duel on the real tree, over real sockets, between three bots in one
//// place: the cipher, the 0x038C wrapper, each connection and unit and the map between
//// them. Expected values come from these places.
//// - `opcode.0xec`, `opcode.0xe9`: the client's challenge and its no, both without a body;
////   the opponent is the target its last 0x185 named (`opcode.0x185`).
//// - `0x1403ddec0`: 0x896 asks the opponent, holds the challenger waiting, and any other
////   client prints a line with both names.
//// - `0x1403de240`: 0x894 ends it, 4 for declined, for the two.
//// - `opcode.0xf2`: the client's first terrain report, from which it has a unit of its own.
//// - `opcode.0xe8`, `opcode.0x893`, `opcode.0x895`, `opcode.0xea`: the yes, the countdown of
////   GameFormula 896's 5000 ms, the start and the give-up, which 0x894 answers with 2.
//// - `opcode.0x170`, `opcode.0xfe`: the wish to ignore duel requests, 1 bit, which the client
////   reads back from bit 3 of its flags word; `enum.DuelFailure`: 0xEB with 15 tells the asker
////   the target takes no requests.
//// - `opcode.0x114`: the warning of a player who left the circle, GameFormula 953's 10000 ms,
////   after which 0x894 ends the duel with 1.

import bots/bot_frames
import bots/game_client
import bots/sitting_bot
import genesis_prime/data/message/duel_challenged.{DuelChallenged}
import genesis_prime/data/message/duel_countdown.{DuelCountdown}
import genesis_prime/data/message/duel_end_reason
import genesis_prime/data/message/duel_ended.{DuelEnded}
import genesis_prime/data/message/duel_left_area.{DuelLeftArea}
import genesis_prime/data/message/duel_started.{DuelStarted}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/list
import support/driven_time
import support/game_wire_support.{
  TwoEntered, new_player, plays, read_settled, two_players_enter, walk_to,
}
import support/login_support
import support/message_support
import tools/owned_test

/// The zone the tests' characters are saved in.
const saved_zone = 1100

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

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: third, world_zone_id: saved_zone)
  let #(_, third_have) = read_settled(time:, game: third, have: third_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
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

// Whole server: the yes and the give-up cross their routes, the map's countdown runs on the server's clock and the start and the result reach both sockets
pub fn two_players_agree_to_a_duel_and_one_gives_up_test() -> Nil {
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
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)

  game_client.send_world(game: second, message_id: 0x00E8, body: <<>>)
  let countdowns = bot_frames.decoded(
    _,
    duel_countdown.message_id,
    duel_countdown.decode,
  )
  let counting = [DuelCountdown(challenger_unit_id: one, opponent_unit_id: two)]
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert countdowns(frames) == counting
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert countdowns(frames) == counting

  driven_time.advance(time:, ms: 5000)
  let starts = bot_frames.decoded(
    _,
    duel_started.message_id,
    duel_started.decode,
  )
  let running = [DuelStarted(challenger_unit_id: one, opponent_unit_id: two)]
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert starts(frames) == running
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert starts(frames) == running

  game_client.send_world(game: first, message_id: 0x00EA, body: <<>>)
  let endings = bot_frames.decoded(_, duel_ended.message_id, duel_ended.decode)
  let gave_up = [
    DuelEnded(
      winner_unit_id: two,
      loser_unit_id: one,
      reason: duel_end_reason.Forfeit,
    ),
  ]
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert endings(frames) == gave_up
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert endings(frames) == gave_up

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

// Whole server: a client's move crosses its connection and unit to the map, whose timer runs on the server's clock, and the warning, the result and the flag's 0x262 reach the sockets
pub fn a_duellist_walks_out_of_the_circle_and_loses_test() -> Nil {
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
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  walk_to(game: first, z: 0.0, clock: 1000)
  walk_to(game: second, z: 0.0, clock: 1000)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)

  let flags = list.filter(_, fn(frame: Frame) { frame.message_id == 0x0262 })
  game_client.send_world(game: second, message_id: 0x00E8, body: <<>>)
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert list.length(flags(frames)) == 1 as "the flag stands"
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert list.length(flags(frames)) == 1
  driven_time.advance(time:, ms: 5000)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)

  walk_to(game: second, z: 60.0, clock: 7000)
  let warnings = bot_frames.decoded(
    _,
    duel_left_area.message_id,
    duel_left_area.decode,
  )
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert warnings(frames) == [DuelLeftArea] as "60 m from the flag"
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert warnings(frames) == [] as "the other hears nothing"

  driven_time.advance(time:, ms: 10_000)
  let endings = bot_frames.decoded(_, duel_ended.message_id, duel_ended.decode)
  let outside = [
    DuelEnded(
      winner_unit_id: one,
      loser_unit_id: two,
      reason: duel_end_reason.LeftArea,
    ),
  ]
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert endings(frames) == outside
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert endings(frames) == outside

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

// Whole server: the switch crosses the connection, the character, its unit and the map, which then refuses the other player's challenge
pub fn a_player_sets_ignore_and_is_not_asked_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id
  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  game_client.set_target(game: first, unit_id: two)
  let of = fn(frames: List(Frame), message_id) {
    list.filter(frames, fn(frame) { frame.message_id == message_id })
  }

  game_client.send_world(
    game: second,
    message_id: 0x0170,
    body: message_support.packed([#(1, 1)]),
  )
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert of(frames, 0x00FE)
    == [Frame(message_id: 0x00FE, body: message_support.packed([#(32, 8)]))]
    as "the client reads its wish back"

  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert of(frames, 0x00EB)
    == [Frame(message_id: 0x00EB, body: message_support.packed([#(5, 15)]))]
    as "the asker reads that the target takes no requests"
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert of(frames, duel_challenged.message_id) == [] as "and it is not asked"

  game_client.send_world(
    game: second,
    message_id: 0x0170,
    body: message_support.packed([#(1, 0)]),
  )
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, _) = read_settled(time:, game: first, have: first_have)
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert list.length(of(frames, duel_challenged.message_id)) == 1
    as "with the switch off the question is shown"

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}
