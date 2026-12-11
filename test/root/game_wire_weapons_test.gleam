//// The weapons toggle on the whole server: a real connection, listener and map play two
//// characters, and the second client reads what the first's toggle left. Expected values come
//// from these places.
//// - `opcode.0x177`: the client sends one bit, 1 to sheathe and 0 to draw, after applying it to
////   its own unit.
//// - `opcode.0x262` and `unit.weapon_sheathed`: the create's stat list carries stat 15 as an
////   integer, which a client that creates the unit reads as the unit's sheathed state
////   (`ApplyUnitStat` `0x1403d9a60` case 15, `SetUnitSheathed` `0x140470650`), so a player that
////   arrives after a toggle must be created with the state the toggle left.
//// - A new stay starts sheathed: the server's choice (the issue's decision of 2026-12-11), as the
////   client's own unit starts, since the server's own 0x89a never resets the stored bit and a
////   re-entry is a new unit.
//// Every wait is for bytes the server writes; the driven clock settles each read.

import bots/game_client
import genesis_prime/shared/unit/unit_fields
import gleam/list
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  type TwoEntered, TwoEntered, entry_stat, read_settled, started_on,
  two_players_enter_after,
}
import support/login_support
import tools/owned_test

/// The client's weapons toggle: the bit 0 draws.
fn draw(game game: game_client.Game) -> Nil {
  game_client.send_world(game:, message_id: 0x0177, body: <<0>>)
}

/// Two players enter, the first drawing its weapon on its entry before the second plays.
fn the_first_draws(time time: driven_time.Time) -> TwoEntered {
  two_players_enter_after(
    started: started_on(tables: character_tables.shared(), time:),
    first_class: 4,
    level: 1,
    first_acts: fn(first, have) {
      draw(game: first)
      read_settled(time:, game: first, have:)
    },
  )
}

pub fn a_viewer_that_arrives_after_the_toggle_gets_the_state_in_the_create_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, second_burst:, ..) =
    the_first_draws(time:)
  let assert Ok(seen_first) = list.last(second_burst)
    as "the second player's entry ends with the 0x262 of the first"
  assert entry_stat(entry: [seen_first], stat_id: unit_fields.sheathed_stat)
    == 0
    as "the first drew before the second arrived, so the create carries the stored state, stat 15 = 0"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

pub fn a_new_stay_starts_sheathed_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_character:,
    second_burst:,
    first_have:,
    second_have:,
    ..,
  ) = the_first_draws(time:)
  let assert Ok(seen_first) = list.last(second_burst)
    as "the second player's entry ends with the 0x262 of the first"
  assert entry_stat(entry: [seen_first], stat_id: unit_fields.sheathed_stat)
    == 0
    as "the draw reached a viewer's create, so the sheathed state below is the re-entry's, not the start's"
  let #(own_again, _) =
    game_client.camp_and_play(
      game: first,
      have: first_have,
      character_id: first_character,
    )
  assert entry_stat(entry: own_again, stat_id: unit_fields.sheathed_stat) == 1
    as "the new stay's own create carries stat 15 = 1: a draw of the old stay is not kept"
  let #(seen_again, _) = read_settled(time:, game: second, have: second_have)
  assert entry_stat(entry: seen_again, stat_id: unit_fields.sheathed_stat) == 1
    as "a viewer's create of the new stay carries stat 15 = 1"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
