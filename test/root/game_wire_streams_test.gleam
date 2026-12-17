//// Two players on the whole server, with the map's sends to the connections held back, as
//// the tests of one unit's frames at another player's client: the map is the one sender of a
//// player's unit to its viewers, so a delay in its sends delays the unit's 0x262 and 0x355
//// and holds nothing else apart from them. Every wait is for bytes the server writes, with a
//// deadline a passing test never reaches. Expected values come from these places.
//// - The client creates a unit once, removes it once and reads no frame of it before its 0x262
////   or after its 0x355 (`opcode.0x262`, `opcode.0x355`, `opcode.0x638`).
//// - A cast of a spell with propertyFlags 0x100 keeps its buff when its caster's unit is
////   removed (`cast.target_node_end`).
//// - A player's moves are the one thing its connection tells a viewer itself, stamped with the
////   generation of the sight (`genesis_prime/shared/unit/move_stamp`): while the map's 0x262 is late
////   a viewer holds them, and writes them in order after the 0x262.

import bots/game_client
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict
import gleam/list
import gleam/option.{type Option, Some}
import shared/creature/legal_order_support
import support/client_tables
import support/driven_time
import support/game_wire_support.{
  TwoEntered, started_with_the_maps_sends_delayed,
  two_players_enter_with_late_sends, unit_of, walk_to,
}
import support/login_support
import tools/owned_test
import unitest

/// How long the map's sends are held in these tests: the delay that made the earlier race
/// happen on demand.
const delay_ms = 150

/// The opcodes of the frames that name the unit, in order: its 0x262, 0x638 and 0x355.
fn of_the_unit(frames frames: List(Frame), unit_id unit_id: Int) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case legal_order_support.unit_of(frame:) {
      Some(found) if found == unit_id -> Ok(frame.message_id)
      _ -> Error(Nil)
    }
  })
}

/// Where the client's model of other units, built from the frames in order, stands the unit:
/// its 0x262 places it, each 0x638 moves it, and its 0x355 removes it.
fn place_at_the_viewer(
  frames frames: List(Frame),
  unit_id unit_id: Int,
) -> Option(#(Float, Float, Float)) {
  list.fold(frames, dict.new(), fn(others, frame) {
    game_client.observe(others:, frame:)
  })
  |> dict.get(unit_id)
  |> option.from_result
}

/// Whether every 0x638 among the opcodes of one unit's frames lies after a 0x262 and before the
/// next 0x355: the client reads no move of a unit it does not show.
fn moves_only_while_shown(ids ids: List(Int)) -> Bool {
  list.fold(ids, #(False, True), fn(so_far, id) {
    let #(shown, all_shown) = so_far
    case id {
      0x0262 -> #(True, all_shown)
      0x0355 -> #(False, all_shown)
      0x0638 -> #(shown, all_shown && shown)
      _ -> so_far
    }
  }).1
}

// Whole server: the viewer's reads of a walking player's moves come through the map's delayed sends over a real socket, which no layer below holds
pub fn a_viewer_is_written_every_move_a_walking_player_makes_after_its_0x262_with_the_maps_sends_delayed_150_ms_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  let time = driven_time.new()
  let tables = client_tables.shared()
  let started = started_with_the_maps_sends_delayed(tables:, time:, delay_ms:)
  let TwoEntered(
    first:,
    second:,
    seen_second:,
    second_burst:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter_with_late_sends(started:, first_class: 4, level: 1)
  let walker = 1
  assert unit_of(seen_second) == 2 as "the Medic is the second unit"
  // The walker leaves the viewer's sight and comes back, and walks on while the map's sight
  // of it, and its snapshot, are held: its moves reach the viewer first and are held there.
  walk_to(game: first, z: 1040.0, clock: 1)
  let #(left, second_have) =
    game_client.read_until(game: second, have: second_have, found: fn(frames) {
      list.contains(game_client.removals_in(frames:), walker)
    })
  walk_to(game: first, z: 0.0, clock: 2)
  // The walker's connection answers a ping after what the map sent it before the ping, and the
  // map sent it the notice of the new sight right after the move: two pings take the notice
  // before the walker walks on, so its moves go to the viewer while the viewer's 0x262 is late
  // and are held there. The assertions below hold whichever order the notice and the moves
  // are taken in.
  let #(_, first_have) =
    game_client.read_until_pong(game: first, have: first_have, number: 1)
  let #(_, first_have) =
    game_client.read_until_pong(game: first, have: first_have, number: 2)
  let steps = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
  list.index_map(steps, fn(z, index) {
    walk_to(game: first, z:, clock: 3 + index)
  })
  let last_step = #(1.5, 2.5, 8.0)
  let #(back, second_have) =
    game_client.read_until(game: second, have: second_have, found: fn(frames) {
      list.count(
        of_the_unit(
          frames: list.flatten([second_burst, left, frames]),
          unit_id: walker,
        ),
        fn(id) { id == 0x0262 },
      )
      == 2
    })
  // The walker's connection took every move before its pong, but it tells the viewer through
  // the map, a second hop that the viewer's own pong does not follow: the viewer's connection
  // is read until the walker stands at its last place, held moves released.
  let #(_, _) =
    game_client.read_until_pong(game: first, have: first_have, number: 3)
  let #(after_the_pong, _) =
    game_client.read_until(game: second, have: second_have, found: fn(frames) {
      place_at_the_viewer(
        frames: list.flatten([second_burst, left, back, frames]),
        unit_id: walker,
      )
      == Some(last_step)
    })
  let back = list.append(back, after_the_pong)
  let at_the_viewer =
    of_the_unit(
      frames: list.flatten([second_burst, left, back]),
      unit_id: walker,
    )
  assert moves_only_while_shown(ids: at_the_viewer)
    as "every move the viewer is written lies between a 0x262 of the walker and its next 0x355, whatever the timing of the map's sends"
  let after_the_second_sight =
    list.drop_while(list.drop(at_the_viewer, 1), fn(id) { id != 0x0262 })
  assert list.first(after_the_second_sight) == Ok(0x0262)
    as "the second sight is written as a 0x262 of the walker after its 0x355"
  assert list.all(list.drop(after_the_second_sight, 1), fn(id) { id == 0x0638 })
    as "after the second 0x262 the viewer is written only moves of the new sight, none of the sight that ended"
  assert place_at_the_viewer(
      frames: list.flatten([second_burst, left, back]),
      unit_id: walker,
    )
    == Some(last_step)
    as "the viewer's last place of the walker is the last place the walker walked to: no move made while the sight was late is lost"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
