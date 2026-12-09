//// What a fight's press must show (`fight_bot.struck_or_missed`). A press that struck
//// nothing is a crash, a RapidTap ability's first tap included: its base proxies a Damage 1
//// spell, so the first tap strikes (Spell4Effects 177146 to Spell4 70033 and 83776 to 38767,
//// both type 26 over a damage row). Under an open silence setting a go, a miss or a health
//// read that is late is awaited, and one that never comes is the tool's timeout.

import bots/fight_bot
import bots/game_client
import bots/silence
import bots/socket_failure
import bots/socket_read
import exception
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_target_info.{SpellTargetInfo}
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_health.{UnitHealth}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import root/ask_support
import support/already_there
import support/message_support
import support/tutorial_bot_support
import tools/owned_test

const target = 0x1001

const other = 0x2002

fn opened() -> Frame {
  cast_frame.opened_frame(
    spell4_id: Spell4Id(32_078),
    bag_spell: Spell4Id(32_078),
    cast_id: 5,
  )
}

fn go_on(unit_id unit_id: Int) -> Frame {
  cast_frame.went_frame(go: SpellGo(
    cast_id: 5,
    ignore_cooldown: 0,
    destination: SpellPosition(x: 0, y: 0, z: 0),
    targets: [
      SpellTargetInfo(
        unit_id:,
        index: 0,
        flags: 0,
        instance_count: 1,
        combat_result: combat_result.Hit,
        effects: [],
      ),
    ],
    initial_positions: [],
    telegraph_positions: [],
    missiles: [],
    phase: 0,
  ))
}

pub fn a_press_that_opened_a_threshold_and_struck_nothing_is_not_struck_test() -> Nil {
  use <- owned_test.run(5000)
  assert !fight_bot.struck_or_missed(
    seen: [opened(), go_on(unit_id: other)],
    target:,
  )
    as "a 0x816 with no go on the target is a press that struck nothing"
  assert fight_bot.struck_or_missed(
    seen: [opened(), go_on(unit_id: target)],
    target:,
  )
    as "a go on the target is a strike"
}

/// The wait of the `Open` rows in milliseconds, over a clock that moves 1 ms at each read the
/// fight makes through its reading: the press's own read comes first, and the wait makes ten
/// more.
const open_wait_ms = 10

/// The client cast id of the first press of a fight.
const first_cast_id = 5

/// What a fight over a scripted peer came to: the frames it read when it ended on its own,
/// the press the server refused, the socket failure it raised, or any other crash.
type Ended {
  Went(seen: List(Frame))
  Refused
  Raised(socket_failure.Failure)
  Crashed(String)
}

/// A fight over a scripted peer: how it ended, the presses (0x9a) it sent and the reads it made
/// through its reading.
type Fought {
  Fought(ended: Ended, presses_sent: Int, reads: Int)
}

/// How many times the fight has read, in the run's process.
fn count(of counter: process.Subject(Nil)) -> Int {
  let bumped =
    already_there.drained(
      from: counter,
      because: "the test's reading counted itself, in this process",
    )
  list.each(bumped, process.send(counter, _))
  list.length(bumped)
}

/// The pongs the fight's reads of its own pings take: 1 after a press, 3 between two.
fn pongs(presses presses: Int) -> List(Frame) {
  list.flatten(list.repeat(
    [
      Frame(message_id: 0x0001, body: <<1>>),
      Frame(message_id: 0x0001, body: <<3>>),
    ],
    presses,
  ))
}

/// The fight of at most `presses` presses at the target, where the reading's `nth` read gives
/// `reads(nth)` (read 1 is the one that follows the first press) and the silence is `Final`
/// for `None`, else `Open` for that many milliseconds.
fn fought(
  open_for open_for: Option(Int),
  presses presses: Int,
  reads reads: fn(Int) -> List(Frame),
) -> Fought {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let read = process.new_subject()
  let ended = case
    socket_failure.rescued(fn() {
      fight_bot.presses_at_most(
        ability: fight_bot.paralytic_surge,
        aim: fn(_) { Nil },
        reading: fn(_, have) {
          process.send(read, Nil)
          #(reads(count(of: read)), have)
        },
        advance: fn(_) { Nil },
        recharge_ms: 0,
        game: peer.game,
        have: tutorial_bot_support.wrapped(frames: pongs(presses:)),
        target:,
        cast_id: first_cast_id,
        seen: [],
        presses:,
        silence: case open_for {
          None -> silence.Final
          Some(wait_ms) -> silence.Open(wait_ms:, now: fn() { count(of: read) })
        },
      )
    })
  {
    Ok(Ok(#(seen, _))) -> Went(seen:)
    Ok(Error(_)) -> Refused
    Error(Ok(failure)) -> Raised(failure)
    Error(Error(exception.Errored(raised))) ->
      Crashed(ask_support.panic_message(raised))
    Error(Error(exception.Thrown(_))) -> Crashed("a throw")
    Error(Error(exception.Exited(_))) -> Crashed("an exit")
  }
  Fought(
    ended:,
    presses_sent: list.length(
      list.filter(tutorial_bot_support.all_sent(peer), fn(frame) {
        frame.message_id == 0x009A
      }),
    ),
    reads: count(of: read),
  )
}

/// The frames of the `nth` read, where `at` says what a read holds: the frames of the read
/// numbered by the first of the pairs it matches, and nothing in the others.
fn reads_of(at at: List(#(Int, List(Frame)))) -> fn(Int) -> List(Frame) {
  fn(nth) {
    case list.key_find(at, nth) {
      Ok(frames) -> frames
      Error(Nil) -> []
    }
  }
}

fn health(unit_id unit_id: Int, health health: Int, dead dead: Int) -> Frame {
  message_support.encoded_frame(
    0x0937,
    unit_health.encode(UnitHealth(unit_id:, health:, dead:)),
  )
}

fn death(unit_id unit_id: Int) -> Frame {
  message_support.encoded_frame(
    0x088C,
    unit_death_state.encode(UnitDeathState(
      unit_id:,
      dead: 1,
      unread_3: 0,
      health: 0,
    )),
  )
}

/// The 0x7fb the server writes for a strike that was deflected: a miss on the unit and no health
/// read (`cast_frame.missed_message`; its go holds no target info for the unit,
/// `cast_strike_test`).
fn deflect(unit_id unit_id: Int, cast_id cast_id: Int) -> Frame {
  let assert Some(missed) =
    cast_frame.missed_message(cast_id:, struck: [cast_state.Deflected(unit_id:)])
    as "a deflected unit is a miss"
  cast_frame.missed_frame(missed:)
}

fn refusal() -> Frame {
  message_support.encoded_frame(
    0x07FC,
    spell_cast_refused.encode(SpellCastRefused(
      client_cast_id: first_cast_id,
      spell4_id: 42_352,
      result: cast_result.SpellUnknown,
    )),
  )
}

/// The reads that make the run `later` reads after the press's own: the first of the reads
/// that follow it is read 2.
fn nth_after_the_press(later later: Int) -> Int {
  1 + later
}

pub fn a_press_whose_go_comes_in_a_later_read_is_awaited_and_none_raises_silent_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // Under `Open` a press whose own read holds no go or miss on the target is pending for the
  // wait, by a clock that moves 1 ms at each read: the go in any of the ten reads that follow
  // is brought (evidence is judged before time), and the fight ends at the read that brings
  // it. With none the fight raises `Silent` naming the press, never the `assert` of
  // `struck_or_missed`; a refusal in the wait ends the press with it.
  let open = Some(open_wait_ms)
  let words =
    "a go or miss on unit "
    <> int.to_string(target)
    <> " from the press with client cast id "
    <> int.to_string(first_cast_id)
  list.each([1, 2, 5, open_wait_ms], fn(later) {
    let row = "the go in read " <> int.to_string(later) <> " after the press's"
    let run =
      fought(
        open_for: open,
        presses: 1,
        reads: reads_of(at: [
          #(nth_after_the_press(later:), [go_on(unit_id: target)]),
        ]),
      )
    let assert Went(seen) = run.ended
      as { row <> ": a go within the wait is brought" }
    assert fight_bot.struck_or_missed(seen:, target:)
      as { row <> ": the go is among the frames" }
    assert run.presses_sent == 1 as { row <> ": the press is sent once" }
    assert run.reads == nth_after_the_press(later:)
      as { row <> ": the fight stops reading at the go" }
  })
  list.each(
    [
      #("a go one read after the wait", [
        #(nth_after_the_press(later: open_wait_ms + 1), [go_on(unit_id: target)]),
      ]),
      #("a go on another unit only", [
        #(nth_after_the_press(later: 2), [go_on(unit_id: other)]),
      ]),
      #("no go", []),
    ],
    fn(row) {
      let run = fought(open_for: open, presses: 1, reads: reads_of(at: row.1))
      assert run.ended
        == Raised(socket_failure.Silent(
          waiting_for: words,
          wait_ms: open_wait_ms,
        ))
        as { row.0 <> ": a go that does not come is the tool's timeout" }
      assert run.presses_sent == 1 as { row.0 <> ": no press is sent again" }
      assert run.reads == nth_after_the_press(later: open_wait_ms)
        as { row.0 <> ": the wait made ten reads and no more" }
    },
  )
  let refused =
    fought(
      open_for: open,
      presses: 1,
      reads: reads_of(at: [#(nth_after_the_press(later: 3), [refusal()])]),
    )
  assert refused.ended == Refused
    as "a refusal in the wait ends the press with the refusal, not the timeout"
  // Under `Final` the same absences are today's: a press with no go on the target in its read
  // is the `assert`, whatever a later read holds, and a go in its read is a strike.
  let unstruck =
    fought(
      open_for: None,
      presses: 1,
      reads: reads_of(at: [
        #(nth_after_the_press(later: 1), [go_on(unit_id: target)]),
      ]),
    )
  let assert Crashed(message) = unstruck.ended
    as "a press with no go in its read crashes under Final"
  assert string.contains(message, "strikes it or is shown missing it")
    as { "the assert's own message: " <> message }
  assert unstruck.reads == 1 as "Final reads nothing more for a go"
  let struck =
    fought(
      open_for: None,
      presses: 1,
      reads: reads_of(at: [#(1, [go_on(unit_id: target)])]),
    )
  let assert Went(seen) = struck.ended
    as "a go in the press's own read is a strike under Final"
  assert fight_bot.struck_or_missed(seen:, target:)
  assert struck.reads == 1
}

pub fn a_target_whose_death_comes_in_a_later_read_is_not_pressed_again_under_open_silence_and_a_target_still_alive_is_test() -> Nil {
  use <- owned_test.run(60_000)
  // A press that struck and left no death and no health read is not a target still alive: under
  // `Open` the fight reads on, for the wait, and presses again only on a health read above 0,
  // so a death that is late is not met by a second press. With neither it raises `Silent`;
  // under `Final` the same read is the press again that it is today.
  let open = Some(open_wait_ms)
  let words =
    "a health read or death of unit "
    <> int.to_string(target)
    <> " after the press with client cast id "
    <> int.to_string(first_cast_id)
  let struck = [go_on(unit_id: target)]
  let silent =
    Raised(socket_failure.Silent(waiting_for: words, wait_ms: open_wait_ms))
  // The target dies in a later read: one press, and the fight ends at that read.
  list.each([1, 2, open_wait_ms], fn(later) {
    let row =
      "the death in read " <> int.to_string(later) <> " after the press's"
    let run =
      fought(
        open_for: open,
        presses: 2,
        reads: reads_of(at: [
          #(1, struck),
          #(nth_after_the_press(later:), [death(unit_id: target)]),
        ]),
      )
    let assert Went(seen) = run.ended as { row <> ": the death is brought" }
    assert list.contains(game_client.deaths_in(frames: seen), #(target, True))
      as { row <> ": the death is among the frames" }
    assert run.presses_sent == 1
      as { row <> ": the target is not pressed again" }
    assert run.reads == nth_after_the_press(later:)
      as { row <> ": the fight stops reading at the death" }
  })
  // The target's health is read above 0, in the press's read or in a later one: it is alive and
  // pressed again (the second press kills it).
  list.each([0, 1, 2, open_wait_ms], fn(later) {
    let row =
      "the health in read " <> int.to_string(later) <> " after the press's"
    let second = nth_after_the_press(later:) + 1
    let run =
      fought(
        open_for: open,
        presses: 2,
        reads: reads_of(at: case later {
          0 -> [
            #(1, [
              go_on(unit_id: target),
              health(unit_id: target, health: 50, dead: 0),
            ]),
            #(second, [go_on(unit_id: target), death(unit_id: target)]),
          ]
          _ -> [
            #(1, struck),
            #(nth_after_the_press(later:), [
              health(unit_id: target, health: 50, dead: 0),
            ]),
            #(second, [go_on(unit_id: target), death(unit_id: target)]),
          ]
        }),
      )
    let assert Went(_) = run.ended
      as { row <> ": a target alive is pressed again until it dies" }
    assert run.presses_sent == 2 as { row <> ": the target is pressed again" }
    assert run.reads == second
      as { row <> ": the second press's read ends the fight" }
  })
  // No health and no death within the wait, or only a health of 0 that is no death: the
  // timeout, with the first press sent and no second.
  list.each(
    [
      #("nothing", [#(1, struck)]),
      #("a health one read after the wait", [
        #(1, struck),
        #(nth_after_the_press(later: open_wait_ms + 1), [
          health(unit_id: target, health: 50, dead: 0),
        ]),
      ]),
      #("a health of 0 that marks no death", [
        #(1, struck),
        #(nth_after_the_press(later: 2), [
          health(unit_id: target, health: 0, dead: 0),
        ]),
      ]),
      #("the health of another unit", [
        #(1, struck),
        #(nth_after_the_press(later: 2), [
          health(unit_id: other, health: 50, dead: 0),
        ]),
      ]),
    ],
    fn(row) {
      let run = fought(open_for: open, presses: 2, reads: reads_of(at: row.1))
      assert run.ended == silent
        as { row.0 <> ": the target's state is not told" }
      assert run.presses_sent == 1 as { row.0 <> ": no second press" }
      assert run.reads == nth_after_the_press(later: open_wait_ms)
        as { row.0 <> ": the wait made ten reads and no more" }
    },
  )
  // At the last press no state is awaited: nothing follows it.
  let last =
    fought(open_for: open, presses: 1, reads: reads_of(at: [#(1, struck)]))
  assert last.presses_sent == 1 && last.reads == 1
    as "the last press waits for no health read"
  let assert Went(_) = last.ended as "and ends the fight as it does under Final"
  // Under `Final` a press that struck and left nothing is pressed again, as it is today, and
  // so is a target whose health reads above 0.
  list.each(
    [
      #("no health", [
        #(1, struck),
        #(2, [go_on(unit_id: target), death(unit_id: target)]),
      ]),
      #("a health above 0", [
        #(1, [
          go_on(unit_id: target),
          health(unit_id: target, health: 50, dead: 0),
        ]),
        #(2, [go_on(unit_id: target), death(unit_id: target)]),
      ]),
    ],
    fn(row) {
      let run = fought(open_for: None, presses: 2, reads: reads_of(at: row.1))
      let assert Went(_) = run.ended as { row.0 <> ": the fight goes on" }
      assert run.presses_sent == 2
        as { row.0 <> ": the target is pressed again" }
      assert run.reads == 2 as { row.0 <> ": Final reads once for each press" }
    },
  )
}

pub fn a_deflected_press_leaves_its_target_alive_and_is_pressed_again_under_open_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server answers a deflected strike with a 0x7fb miss on the unit and no health read, so
  // the miss tells that the target is unchanged and lives: under `Open` the fight presses
  // again at once, whichever press was deflected and whichever read holds the miss. A strike
  // that left no health read and no miss is still pending until the wait ends.
  let open = Some(open_wait_ms)
  let kill = [go_on(unit_id: target), death(unit_id: target)]
  let alive = health(unit_id: target, health: 50, dead: 0)
  let words =
    "a health read or death of unit "
    <> int.to_string(target)
    <> " after the press with client cast id "
  let second_cast_id = first_cast_id + 1
  list.each(
    [
      #("the first press deflected", 2, 2, [
        #(1, [deflect(unit_id: target, cast_id: first_cast_id)]),
        #(2, kill),
      ]),
      #("the second press deflected", 3, 3, [
        #(1, [go_on(unit_id: target), alive]),
        #(2, [deflect(unit_id: target, cast_id: second_cast_id)]),
        #(3, kill),
      ]),
      #("the first press deflected and the second too", 3, 3, [
        #(1, [deflect(unit_id: target, cast_id: first_cast_id)]),
        #(2, [deflect(unit_id: target, cast_id: second_cast_id)]),
        #(3, kill),
      ]),
    ],
    fn(row) {
      let #(name, presses, sent, reads) = row
      let run = fought(open_for: open, presses:, reads: reads_of(at: reads))
      let assert Went(seen) = run.ended
        as { name <> ": a deflect does not stop the fight" }
      assert list.contains(game_client.deaths_in(frames: seen), #(target, True))
        as { name <> ": the fight goes on to the death" }
      assert run.presses_sent == sent
        as { name <> ": the target is pressed again after each deflect" }
      assert run.reads == sent
        as { name <> ": the deflect is no wait: one read for each press" }
    },
  )
  // The miss comes in a later read than the press's go: the fight reads on to it, for the
  // first press and for the second, whose answer is already told by the first press's go.
  list.each([1, 2, open_wait_ms], fn(later) {
    let row = "the miss in read " <> int.to_string(later) <> " after the go"
    let first =
      fought(
        open_for: open,
        presses: 2,
        reads: reads_of(at: [
          #(1, [go_on(unit_id: target)]),
          #(nth_after_the_press(later:), [
            deflect(unit_id: target, cast_id: first_cast_id),
          ]),
          #(nth_after_the_press(later:) + 1, kill),
        ]),
      )
    let assert Went(_) = first.ended
      as { row <> " of the first press: the fight goes on" }
    assert first.presses_sent == 2
      as { row <> " of the first press: the target is pressed again" }
    assert first.reads == nth_after_the_press(later:) + 1
      as { row <> " of the first press: the miss ends the wait" }
    let second =
      fought(
        open_for: open,
        presses: 3,
        reads: reads_of(at: [
          #(1, [go_on(unit_id: target), alive]),
          #(2, [go_on(unit_id: target)]),
          #(2 + later, [deflect(unit_id: target, cast_id: second_cast_id)]),
          #(2 + later + 1, kill),
        ]),
      )
    let assert Went(_) = second.ended
      as { row <> " of the second press: the fight goes on" }
    assert second.presses_sent == 3
      as { row <> " of the second press: the target is pressed again" }
    assert second.reads == 2 + later + 1
      as { row <> " of the second press: the miss ends the wait" }
  })
  // A miss that does not come by the wait, or one on another unit, is no answer.
  list.each(
    [
      #("a miss one read after the wait", [
        #(1, [go_on(unit_id: target)]),
        #(nth_after_the_press(later: open_wait_ms + 1), [
          deflect(unit_id: target, cast_id: first_cast_id),
        ]),
      ]),
      #("a miss on another unit only", [
        #(1, [go_on(unit_id: target)]),
        #(nth_after_the_press(later: 2), [
          deflect(unit_id: other, cast_id: first_cast_id),
        ]),
      ]),
    ],
    fn(row) {
      let run = fought(open_for: open, presses: 2, reads: reads_of(at: row.1))
      assert run.ended
        == Raised(socket_failure.Silent(
          waiting_for: words <> int.to_string(first_cast_id),
          wait_ms: open_wait_ms,
        ))
        as { row.0 <> ": the target's state is not told" }
      assert run.presses_sent == 1 as { row.0 <> ": no second press" }
    },
  )
  // Under `Final` a deflected press is pressed again with no read made for it.
  let final =
    fought(
      open_for: None,
      presses: 2,
      reads: reads_of(at: [
        #(1, [deflect(unit_id: target, cast_id: first_cast_id)]),
        #(2, kill),
      ]),
    )
  let assert Went(_) = final.ended as "a deflect under Final goes on"
  assert final.presses_sent == 2 && final.reads == 2
    as "Final presses again after a deflect, one read for each press"
}
