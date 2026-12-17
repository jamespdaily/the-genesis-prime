//// The weapons toggle on the whole server: a real connection, listener and map play two
//// characters, and the second client reads what the first's toggle left. Expected values come
//// from these places.
//// - `opcode.0x177`: the client sends one bit, 1 to sheathe and 0 to draw, after applying it to
////   its own unit.
//// - `opcode.0x262` and `unit.weapon_sheathed`: the create's stat list carries stat 15 as an
////   integer, which a client that creates the unit reads as the unit's sheathed state
////   (`ApplyUnitStat` `0x1403d9a60` case 15, `SetUnitSheathed` `0x140470650`), so a player that
////   arrives after a toggle must be created with the state the toggle left.
//// - A new stay starts sheathed: the server's own create sends stat 15 = 1
////   (`unit_fields.sheathed`), and in the recording the last 0x177 body 0 follows a re-entry, so
////   the client's press after entering draws. The server's own 0x89a never resets the stored bit
////   and a re-entry is a new unit.
//// Every wait is for bytes the server writes; the driven clock settles each read.

import bots/game_client
import genesis_prime/shared/unit/unit_fields
import gleam/list
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  type TwoEntered, TwoEntered, entry_stat, read_settled, started_on,
  two_players_enter_after, unit_of,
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

// Whole server: the weapons toggle seen by a viewer and a new stay need the unit's stored state, the camp, the leave, the new unit's create and the viewer's creates together under a listener
pub fn a_new_stay_starts_sheathed_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_character:,
    first_burst:,
    second_burst:,
    first_have:,
    second_have:,
    ..,
  ) = the_first_draws(time:)
  let assert Ok(seen_first) = list.last(second_burst)
    as "the second player's entry ends with the 0x262 of the first"
  assert unit_of(seen_first)
    == game_client.unit_create_player_in(frames: first_burst).unit_id
    as "the create the second player reads is the first player's"
  assert entry_stat(entry: [seen_first], stat_id: unit_fields.sheathed_stat)
    == 0
    as "the first drew before the second arrived, so a viewer's create carries the stored state, stat 15 = 0, and the sheathed state below is the re-entry's, not the start's"
  let #(own_again, _) =
    game_client.camp_and_play(
      game: first,
      have: first_have,
      character_id: first_character,
    )
  assert entry_stat(entry: own_again, stat_id: unit_fields.sheathed_stat) == 1
    as "the new stay's own create carries stat 15 = 1: a draw of the old stay is not kept"
  let new_unit = game_client.unit_create_player_in(frames: own_again).unit_id
  let #(seen_again, _) = read_settled(time:, game: second, have: second_have)
  let creates_of_new_unit =
    list.filter(seen_again, fn(frame) {
      frame.message_id == 0x0262 && unit_of(frame) == new_unit
    })
  assert entry_stat(
      entry: creates_of_new_unit,
      stat_id: unit_fields.sheathed_stat,
    )
    == 1
    as "a viewer's create of the new stay's unit carries stat 15 = 1"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
