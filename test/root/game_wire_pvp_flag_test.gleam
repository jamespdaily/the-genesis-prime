//// The PvP flag on the real tree, over real sockets, between two bots in one place. Expected
//// values come from these places.
//// - `opcode.0x173`: the client's wish is 1 bit.
//// - `opcode.0x8bd`: the unit's flags, which everyone who sees it is told.
//// - `opcode.0x13e`: the time until the flag goes off, the server's marked guess of 300,000 ms.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/pvp_flag_timer.{PvpFlagTimer}
import support/driven_time
import support/game_wire_support.{TwoEntered, read_settled, two_players_enter}
import support/login_support
import support/message_support
import tools/owned_test

// Whole server: the wish crosses a connection, its character, its unit, the map and the other unit to two sockets, and the time's end a timer of the connection; only the real tree holds that route
pub fn a_player_turns_the_flag_on_and_another_sees_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_burst:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let wished = fn(on) {
    game_client.send_world(
      game: first,
      message_id: 0x0173,
      body: message_support.packed([#(1, on)]),
    )
  }
  let times = bot_frames.decoded(
    _,
    pvp_flag_timer.message_id,
    pvp_flag_timer.decode,
  )

  wished(1)
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert game_client.pvp_flags_in(frames) == [#(one, 1)] as "on at once"
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert game_client.pvp_flags_in(frames) == [#(one, 1)]
    as "the other player sees it"

  wished(0)
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert times(frames) == [PvpFlagTimer(time_left_ms: 300_000)]
  assert game_client.pvp_flags_in(frames) == [] as "still on"

  driven_time.advance(time:, ms: 300_000)
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert game_client.pvp_flags_in(frames) == [#(one, 0)]
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert game_client.pvp_flags_in(frames) == [#(one, 0)]

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}
