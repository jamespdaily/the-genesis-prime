//// A recall from the Stuck window on the whole server: a player who has bound at a Transmat
//// Terminal presses the bind recall, waits out the cast and is put back beside the terminal.
//// Expected values come from these places.
//// - `opcode.0x831`: the client sends the action (1 for the bind) and its own cast id, and
////   waits for the server's 0x07FD under that id.
//// - Spell4 49881 (GameFormula 971's dataint0): castTime 10000 ms. Nothing moves before the
////   cast has run, and its end is the Teleport's go.
//// - The place is the terminal's spawn row (World 51, the planted world data's spawn 25841)
////   moved three units in front of where it faces and 1.5 up, a marked server guess: the
////   client's tables give no place for a Teleport effect whose data is 0.
//// - The move is the map's leave and join of any move to a place (`character_rule`
////   `map_change_taken`), so the client is sent the entry burst again, and the 0x0262 of its
////   own unit places it.
//// - The Recall frame's button (`0x1405c9900`): it casts the first Spell4Base 7575 item of the
////   ability bag, found from index 0, as a 0x04DB of that bag index under the default
////   hold-to-continue setting, as a 0x009A with a cast id of its own otherwise. Spell4 8568
////   (GameFormula 777, tier 1 of Spell4Base 7575) has castTime 10000 ms, and the cast ends
////   in the same Teleport as the Stuck window's.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/recall_action.{RecallBind}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/list
import gleam/string
import gleam_community/maths
import root/game_wire_bind_support.{terminal, terminal_yaw}
import support/driven_time
import support/game_wire_support.{await_settled, read_settled}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

/// The client's id of its recall cast, after the bind's 1.
const recall_cast_id = 2

/// Spell4 49881's castTime, and Spell4 8568's: the recall's cast is 10 s on either.
const cast_ms = 10_000

/// The Recall Ability item's Spell4Base.
const recall_item_base = 7575

/// The client's id of its cast of the Recall frame's button under the hold-off setting.
const frame_cast_id = 2

/// The two forms the client's press of an ability takes.
type Wire {
  /// 0x04DB: the key goes down and comes up (the default hold-to-continue setting).
  KeyDownThenUp
  /// 0x009A: one press with a cast id of the client's own (hold-to-continue off).
  OnePress
}

/// The places the 0x262s among the frames create a player at.
fn players_placed(frames frames: List(Frame)) -> List(#(Float, Float, Float)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == 0x0262 {
      False -> Error(Nil)
      True ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.PlayerCreated(unit:)) ->
            Ok(game_client.placed_at(unit:))
          _ -> Error(Nil)
        }
    }
  })
}

/// Whether two places are within a centimetre of each other on each axis.
fn is_near(a: #(Float, Float, Float), b: #(Float, Float, Float)) -> Bool {
  float.absolute_value(a.0 -. b.0) <. 0.01
  && float.absolute_value(a.1 -. b.1) <. 0.01
  && float.absolute_value(a.2 -. b.2) <. 0.01
}

/// What the player does once the press has started the cast: the player stays until the
/// cast's 10000 ms have run, and then leaves the map and joins in front of the terminal.
fn lands_at_the_terminal(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  started started: List(Frame),
) -> Nil {
  // The place the recall lands at: three units in front of the terminal's facing, 1.5 up.
  let landing = #(
    terminal.0 -. 3.0 *. maths.sin(terminal_yaw),
    terminal.1 +. 1.5,
    terminal.2 -. 3.0 *. maths.cos(terminal_yaw),
  )
  assert players_placed(frames: started) == []
    as "the press moves nobody: the teleport is the end of the cast"
  // One millisecond short of the cast's 10000 ms nothing has moved.
  driven_time.advance(time:, ms: cast_ms - 1)
  let #(early, have) = read_settled(time:, game:, have:)
  assert players_placed(frames: early) == []
    as "Spell4 49881's castTime is 10000: nothing moves before it has run"
  // At the end of the cast the player leaves the map and joins at the bind place.
  driven_time.advance(time:, ms: 1)
  let #(moved, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at the bind place",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  let assert [placed] = players_placed(frames: moved)
    as "the join writes the player's own 0x0262 once"
  assert is_near(placed, landing)
    as "the player is placed three units in front of the terminal, 1.5 up"
  assert !is_near(placed, #(terminal.0 +. 3.0, terminal.1, terminal.2))
    as "and so not where it stood when it pressed"
}

pub fn a_recall_from_the_stuck_window_lands_at_the_terminal_test() -> Nil {
  use <- owned_test.run(120_000)
  let time = driven_time.new()
  let bound = game_wire_bind_support.bind_at_the_terminal(time:)
  let game = bound.game
  // The client's press of the bind recall.
  let assert Ok(press) =
    stuck_recall.encode(StuckRecall(
      action: RecallBind,
      client_cast_id: recall_cast_id,
    ))
    as "the 0x0831 encodes"
  game_client.send_world(
    game:,
    message_id: stuck_recall.message_id,
    body: press,
  )
  let #(started, have) =
    await_settled(
      time:,
      game:,
      have: bound.have,
      what: "the recall cast's 0x07FD",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x07FD })
      },
    )
  let assert [confirmed] =
    bot_frames.decoded(started, 0x07FD, spell_cast_confirmed.decode)
    as "opcode.0x831: one 0x07FD answers the press"
  assert confirmed.client_cast_id == recall_cast_id
    as "opcode.0x831: it answers under the client's own cast id"
  lands_at_the_terminal(time:, game:, have:, started:)
  game_client.close(game:)
  login_support.stop(bound.started)
}

pub fn a_recall_from_the_recall_frame_lands_at_the_terminal_test() -> Nil {
  use <- owned_test.run(240_000)
  list.each([KeyDownThenUp, OnePress], fn(wire) {
    let time = driven_time.new()
    let bound = game_wire_bind_support.bind_at_the_terminal(time:)
    let game = bound.game
    // The client walks the bag from index 0 for the first item of Spell4Base 7575; the
    // frame's button is that item's bag index.
    let assert [#(bag_index, _), ..] =
      list.filter(
        game_client.loadout_in(frames: bound.entered).abilities,
        fn(slot) { slot.1 == recall_item_base },
      )
      as "the entry's bag holds the Recall Ability item, so the frame's button has an item to press"
    case wire {
      KeyDownThenUp -> {
        game_client.hold_ability(game:, bag_index:, target: 0, held: 1)
        game_client.hold_ability(game:, bag_index:, target: 0, held: 0)
      }
      OnePress ->
        game_client.press_ability(
          game:,
          client_cast_id: frame_cast_id,
          bag_index:,
          target: 0,
        )
    }
    let #(started, have) =
      await_settled(
        time:,
        game:,
        have: bound.have,
        what: "the recall cast's answer",
        found: fn(frames) { cast_support.cast_lines(frames:) != [] },
      )
    case wire {
      // A held key is answered by the server's own cast id and the cast's 0x07FF, with no
      // 0x07FD (`cast.hold_answer`), and the 0x07FF names the spell the press cast.
      KeyDownThenUp -> {
        assert list.any(cast_support.cast_lines(frames: started), fn(line) {
          string.starts_with(line, "started k1 8568 root 8568 parent 0")
        })
          as "opcode.0x4db: the press casts Spell4 8568, the Recall Ability item's tier 1 spell"
      }
      // A 0x009A is answered by one 0x07FD under the client's own cast id; the spell is not
      // in it, so this branch shows that the press casts a recall that lands the player at the
      // bind point after 10000 ms. Which spell it is shows in the held-key branch above, whose
      // 0x07FF names Spell4 8568, and in cast_recall_test.
      OnePress -> {
        let assert [confirmed] =
          bot_frames.decoded(started, 0x07FD, spell_cast_confirmed.decode)
          as "opcode.0x9a: one 0x07FD answers the press"
        assert confirmed.client_cast_id == frame_cast_id
          as "opcode.0x9a: it answers under the client's own cast id"
      }
    }
    lands_at_the_terminal(time:, game:, have:, started:)
    game_client.close(game:)
    login_support.stop(bound.started)
  })
}
