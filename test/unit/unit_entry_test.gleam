//// The unit's entry as a rule: its start from the character's `UnitStart` and the map's answer,
//// its burst (`begin`), the writes it holds while it is `Entering` and its end before the burst
//// (genesis_prime/unit/entry; Design 4.6 "Entry in time", 4.7). Pure: no process, no session.
//// Expected values come from these places.
//// - The client's order: 0xAD first, 0x262 before 0x19B, the character's block after 0x19B, then
////   0x636, 0xF1 and 0x61 (the header of genesis_prime/character/world_entry: 0x1403b5ad0,
////   0x14057a630, 0x1403c74d0); a player saved dead has the ghost's 0x262 and 0x1B3 before its
////   0x636 (`opcode.0x1b3.before_player`, `death.enter_dead`).
//// - Design 4.6: the unit writes its own writes of the entry after the burst, in the order it
////   made them; a unit left before `Begin` writes no burst (4.7).
//// - `world_entry.rejoining` before the split: a join from inside the world keeps the moving
////   flag of the stay it leaves, so a "started moving" proc does not fire on the first move.

import character/world_entry_support
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{LogDebug, TimerId}
import genesis_prime/shared/player/character_address.{CharacterAddress}
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/leave as connection_leave
import genesis_prime/unit/stage
import genesis_prime/unit/start.{ArrivesFromPlay, ArrivesFromWorld, UnitStart}
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import tools/owned_test

/// The unit of a Dominion Spellslinger of level 1, `Entering`, with the start's saved health,
/// arrival and moving flag as given.
fn entering(
  saved_health saved_health: option.Option(Int),
  arrival arrival: start.Arrival,
  moving moving: Bool,
) -> unit_state.State {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, saved_health:, arrival:, moving:),
      placement:,
      unit_settings: world_entry_support.unit_settings(),
    )
    as "the tables hold the level's rows"
  unit
}

fn the_character() -> character_address.CharacterAddress {
  let #(start, _) = world_entry_support.start_inputs(class_id: 4, level: 1)
  start.character
}

fn ids(outs outs: List(Out)) -> List(Int) {
  list.map(out.frames(outs:), fn(frame) { frame.message_id })
}

fn marked(message_id message_id: Int, mark mark: Int) -> Frame {
  Frame(message_id:, body: <<mark>>)
}

/// The character's block of a play: 0x92C, 0x169, 0x25E, 0x35F, 0x176, an item, the loadout's
/// 0x111, 0x1A0 and 0x19D, and 0x6BC.
fn a_play_block() -> List(Frame) {
  [
    0x092C,
    0x0169,
    0x025E,
    0x035F,
    0x0176,
    0x0111,
    0x0111,
    0x01A0,
    0x019D,
    0x06BC,
  ]
  |> list.map(fn(id) { marked(message_id: id, mark: 1) })
}

/// The block of a join from inside the world: no 0x25E and no 0x35F.
fn a_join_block() -> List(Frame) {
  [0x092C, 0x0169, 0x0176, 0x06BC]
  |> list.map(fn(id) { marked(message_id: id, mark: 2) })
}

pub fn the_entry_burst_is_written_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(20_000)
  let rows = [
    // #(saved health, arrival, block, ids after the block, a timer starts, reason)
    #(
      None,
      ArrivesFromPlay,
      a_play_block(),
      [0x0636, 0x00F1, 0x0061],
      False,
      "a play at full health",
    ),
    #(
      None,
      ArrivesFromWorld,
      a_join_block(),
      [0x0636, 0x00F1, 0x0061],
      False,
      "a join from inside the world, whose block has no 0x25E and no 0x35F",
    ),
    #(
      None,
      ArrivesFromPlay,
      [],
      [0x0636, 0x00F1, 0x0061],
      False,
      "a block of no frame is nothing between 0x19B and 0x636",
    ),
    #(
      Some(100),
      ArrivesFromPlay,
      a_play_block(),
      [0x0636, 0x00F1, 0x0061],
      True,
      "below the maximum health the health timer starts and no frame is added",
    ),
    #(
      Some(0),
      ArrivesFromPlay,
      a_play_block(),
      [0x0262, 0x01B3, 0x0636, 0x00F1, 0x0061],
      False,
      "saved dead: the ghost's 0x262 and 0x1B3 before the 0x636 that names it, and no 0x88C or 0x89A",
    ),
  ]
  list.each(rows, fn(row) {
    let #(saved_health, arrival, block, after, timer, reason) = row
    let unit = entering(saved_health:, arrival:, moving: False)
    let #(begun, outs) =
      unit_entry.begin(
        state: unit,
        from: the_character(),
        block:,
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
      )
    assert ids(outs:)
      == list.flatten([
        [0x00AD, 0x0262, 0x019B],
        list.map(block, fn(frame) { frame.message_id }),
        after,
      ])
      as reason
    assert list.filter(out.frames(outs:), fn(frame) { frame.body == <<1>> })
      == list.filter(block, fn(frame) { frame.body == <<1>> })
      as "the block is written as the character built it"
    assert list.any(outs, fn(out) {
        case out {
          out.StartTimer(..) -> True
          out.Write(..)
          | out.TellMap(..)
          | out.TellMove(..)
          | out.CancelTimer(..)
          | out.Log(..)
          | out.ToCharacter(..)
          | out.End(..) -> False
        }
      })
      == timer
      as reason
    assert begun.stage == stage.Entered as "the unit is entered after its burst"
  })
}

pub fn the_unit_holds_its_own_writes_while_entering_and_writes_them_after_the_burst_test() -> Nil {
  use <- owned_test.run(20_000)
  let create = marked(message_id: 0x0262, mark: 9)
  let news = marked(message_id: 0x0932, mark: 8)
  let notice = marked(message_id: 0x0B1C, mark: 7)
  let tell =
    out.TellMap(
      request: connection_exchange.AskGame(
        exchange.TellMap(
          told: map_message.FromCharacter(map_message.Released(unit_id: 5)),
        ),
      ),
    )
  let timer = out.StartTimer(timer: TimerId(40), after_ms: 250)
  let unit =
    entering(saved_health: None, arrival: ArrivesFromPlay, moving: False)
  // Before `Begin`: each write waits, and what is not a write goes out at once.
  let #(unit, at_once) =
    unit_entry.holding(state: unit, outs: [
      out.Write(frame: create),
      tell,
      out.Write(frame: news),
      timer,
      out.Write(frame: notice),
    ])
  assert at_once == [tell, timer]
    as "a tell and a timer are not written to the client, so they are not held"
  let assert stage.Entering(held:, ..) = unit.stage
  assert held == [create, news, notice]
    as "the writes wait in the order the unit made them"
  let before_begin = unit
  let #(unit, outs) =
    unit_entry.begin(
      state: unit,
      from: the_character(),
      block: a_play_block(),
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert unit_entry.held(state: before_begin) == [create, news, notice]
    as "the held writes wait for the shell in the order the unit made them, and are sent after the burst"
  assert list.filter(ids(outs:), fn(id) { id == 0x0932 || id == 0x0B1C }) == []
    as "begin's outs hold none of the held writes: they follow the burst and the character's frames, not the burst"
  assert list.last(ids(outs:)) == Ok(0x0061) as "the burst ends with 0x61"
  // After `Begin`: a write is written at once, after what was held.
  let #(_, after) =
    unit_entry.holding(state: unit, outs: [out.Write(frame: news)])
  assert after == [out.Write(frame: news)] as "once entered a write is not held"
}

pub fn a_leave_asked_during_entering_ends_the_unit_without_a_burst_test() -> Nil {
  use <- owned_test.run(20_000)
  let held = marked(message_id: 0x0262, mark: 9)
  // The unit's `Leave` before `Begin`, as the nested host takes it (`connection/leave` `left`),
  // ends it as `ended` does. The map's `Left`, the end of its character and of its map end it
  // the same way once a rule takes them; none is taken today, so none has a row.
  let rows = ["a leave before Begin"]
  list.each(rows, fn(reason) {
    let unit =
      entering(saved_health: None, arrival: ArrivesFromPlay, moving: False)
    let #(unit, _) =
      unit_entry.holding(state: unit, outs: [out.Write(frame: held)])
    let #(unit, left) =
      connection_leave.left(
        entered: unit,
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
      )
    assert ids(outs: left) == [] as "an entering unit's leave writes no frame"
    let ended = unit_entry.ended(state: unit)
    assert ended.stage == stage.Ended as reason
    // A Begin after the end is dropped: no burst, no held write.
    let #(after, outs) =
      unit_entry.begin(
        state: ended,
        from: the_character(),
        block: a_play_block(),
        unit_settings: world_entry_support.unit_settings(),
        now: world_entry_support.now(),
      )
    assert ids(outs:) == [] as reason
    assert list.all(outs, fn(out) {
      case out {
        out.Log(level: LogDebug, ..) -> True
        out.Write(..)
        | out.TellMap(..)
        | out.TellMove(..)
        | out.StartTimer(..)
        | out.CancelTimer(..)
        | out.Log(..)
        | out.ToCharacter(..)
        | out.End(..) -> False
      }
    })
      as "a dropped Begin is a debug log and nothing else"
    assert after.stage == stage.Ended as reason
  })
  // A second Begin, and a Begin from a character that is not the attached one.
  let unit =
    entering(saved_health: None, arrival: ArrivesFromPlay, moving: False)
  let #(begun, first) =
    unit_entry.begin(
      state: unit,
      from: the_character(),
      block: [],
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert ids(outs: first) != [] as "the first Begin writes the burst"
  let #(_, second) =
    unit_entry.begin(
      state: begun,
      from: the_character(),
      block: [],
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert ids(outs: second) == [] as "a second Begin writes nothing"
  let #(still, other) =
    unit_entry.begin(
      state: unit,
      from: CharacterAddress(play: 99),
      block: [],
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert ids(outs: other) == []
    as "a Begin from a character the unit is not attached to writes nothing"
  assert still.stage == unit.stage as "and leaves the unit as it was"
}

/// A unit that is `Entered` and leaves (a camp or a move to another map: the unit is told the
/// same `Leave`) gives up its casts, strikes and timers with no burst of its own and tells the
/// character nothing, and is `Ended` after the map's answer: the camp's 0x0594 is the link's
/// (`link_message.ToSelect`) and the order of the character's messages after the unit's last
/// frames is `character_rule_test`'s leave table (Design 4.7).
pub fn a_leave_of_an_entered_unit_writes_no_burst_and_ends_the_unit_test() -> Nil {
  use <- owned_test.run(20_000)
  let unit =
    entering(saved_health: None, arrival: ArrivesFromPlay, moving: False)
  let #(entered, _) =
    unit_entry.begin(
      state: unit,
      from: the_character(),
      block: a_play_block(),
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert entered.stage == stage.Entered as "the burst began the unit"
  let #(left, outs) =
    connection_leave.left(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert list.all(outs, fn(out) {
    case out {
      out.Write(frame:) ->
        frame.message_id != 0x0594 && frame.message_id != 0xAD
      out.CancelTimer(..) -> True
      out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.Log(..)
      | out.ToCharacter(..)
      | out.End(..) -> False
    }
  })
    as "the leave cancels the unit's timers, writes no burst and no 0x0594, and tells nothing"
  let ended = unit_entry.ended(state: left)
  assert ended.stage == stage.Ended as "the map's answer ends the unit"
  let #(_, again) =
    unit_entry.begin(
      state: ended,
      from: the_character(),
      block: a_play_block(),
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
    )
  assert ids(outs: again) == [] as "a Begin after the end writes no burst"
}

pub fn a_join_from_the_world_starts_the_unit_moving_as_the_stay_it_leaves_was_test() -> Nil {
  use <- owned_test.run(20_000)
  let rows = [
    // #(moving, reason)
    #(True, "a player that rejoins while moving"),
    #(False, "a player that rejoins standing, or one that plays"),
  ]
  list.each(rows, fn(row) {
    let #(moving, reason) = row
    let #(start, _) = world_entry_support.start_inputs(class_id: 4, level: 1)
    let unit = entering(saved_health: None, arrival: ArrivesFromWorld, moving:)
    assert movement.is_moving(state: unit.movement) == moving as reason
    assert movement.place(state: unit.movement) == start.place
      as "the movement is at the place the unit enters at"
  })
}
