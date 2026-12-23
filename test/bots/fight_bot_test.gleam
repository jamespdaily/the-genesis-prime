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
import genesis_prime/data/message/miss_reason
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_miss.{SpellMiss}
import genesis_prime/data/message/spell_missed.{SpellMissed}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{type SpellStarted, SpellStarted}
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

/// The unit that presses.
const caster = 0x3003

fn opened() -> Frame {
  cast_frame.opened_frame(
    spell4_id: Spell4Id(32_078),
    bag_spell: Spell4Id(32_078),
    cast_id: 5,
  )
}

fn go_on(unit_id unit_id: Int) -> Frame {
  go_of_cast(cast_id: 5, units: [unit_id])
}

/// The go (0x7f4) of the server's cast `cast_id` on the units, none for a base cast whose
/// damage is a child cast's.
fn go_of_cast(cast_id cast_id: Int, units units: List(Int)) -> Frame {
  cast_frame.went_frame(go: SpellGo(
    cast_id:,
    ignore_cooldown: 0,
    destination: SpellPosition(x: 0, y: 0, z: 0),
    targets: list.map(units, fn(unit_id) {
      SpellTargetInfo(
        unit_id:,
        index: 0,
        flags: 0,
        instance_count: 1,
        combat_result: combat_result.Hit,
        effects: [],
      )
    }),
    initial_positions: [],
    telegraph_positions: [],
    missiles: [],
    phase: 0,
  ))
}

/// A cast of Spell4 38765 that `caster` starts.
fn started(cast_id cast_id: Int, caster caster: Int) -> SpellStarted {
  SpellStarted(
    cast_id:,
    spell4_id: 38_765,
    root_spell4_id: 38_765,
    parent_spell4_id: 0,
    caster_unit_id: caster,
    caster_item_level: 0,
    primary_target_unit_id: 0,
    position: SpellPosition(x: 0, y: 0, z: 0),
    yaw: 0,
    initial_positions: [],
    telegraph_positions: [],
    own_cast: 1,
    creature_activate: 0,
  )
}

fn start_of_cast(cast_id cast_id: Int, caster caster: Int) -> Frame {
  cast_frame.started_frame(start: started(cast_id:, caster:))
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
        caster:,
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

fn refusal(cast_id cast_id: Int) -> Frame {
  message_support.encoded_frame(
    0x07FC,
    spell_cast_refused.encode(SpellCastRefused(
      client_cast_id: cast_id,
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
      reads: reads_of(at: [
        #(nth_after_the_press(later: 3), [refusal(cast_id: first_cast_id)]),
      ]),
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
  // first press and for the second, whose answer is told by its own go.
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

/// How many gos (0x7f4) among the frames name the target.
fn gos_on_the_target(frames frames: List(Frame)) -> Int {
  list.count(game_client.go_targets_in(frames:), fn(go) {
    list.contains(go.1, target)
  })
}

/// How many misses (0x7fb) among the frames name the target.
fn misses_on_the_target(frames frames: List(Frame)) -> Int {
  list.count(game_client.missed_in(frames:), fn(missed) {
    list.contains(missed.1, target)
  })
}

pub fn a_go_or_miss_read_before_a_press_was_sent_never_answers_it_under_open_or_final_silence_test() -> Nil {
  use <- owned_test.run(60_000)
  // A press is answered by what was read after it was sent. Press 1's read holds a go on the
  // target and the target's health, so press 1 is answered, its state is told and the fight
  // presses again with no state wait; press 2 is the last press, so no state wait follows it.
  // Press 1's go is read before press 2 was sent: it answers press 2 in no row. Read 1 is press
  // 1's, read 2 is press 2's, and the wait for press 2's answer makes the reads after it.
  let first = [
    go_on(unit_id: target),
    health(unit_id: target, health: 50, dead: 0),
  ]
  let second_cast_id = first_cast_id + 1
  let open = Some(open_wait_ms)
  let words =
    "a go or miss on unit "
    <> int.to_string(target)
    <> " from the press with client cast id "
    <> int.to_string(second_cast_id)
  let silent =
    Raised(socket_failure.Silent(waiting_for: words, wait_ms: open_wait_ms))
  // Open silence: press 2's own go, or its own miss, in a read after its press ends the wait
  // at that read, and the earlier press's go is among the frames beside it.
  list.each([1, 5, open_wait_ms], fn(later) {
    let read = 2 + later
    let go_row = "press 2's go in read " <> int.to_string(read)
    let run =
      fought(
        open_for: open,
        presses: 2,
        reads: reads_of(at: [#(1, first), #(read, [go_on(unit_id: target)])]),
      )
    let assert Went(seen) = run.ended
      as { go_row <> ": the fight goes on to the press's own go" }
    assert gos_on_the_target(frames: seen) == 2
      as { go_row <> ": both presses' gos are among the frames" }
    assert run.presses_sent == 2 as { go_row <> ": two presses are sent" }
    assert run.reads == read
      as { go_row <> ": the fight stops reading at the press's own go" }
    let miss_row = "press 2's miss in read " <> int.to_string(read)
    let run =
      fought(
        open_for: open,
        presses: 2,
        reads: reads_of(at: [
          #(1, first),
          #(read, [deflect(unit_id: target, cast_id: second_cast_id)]),
        ]),
      )
    let assert Went(seen) = run.ended
      as { miss_row <> ": the fight goes on to the press's own miss" }
    assert misses_on_the_target(frames: seen) == 1
      as { miss_row <> ": the miss is among the frames" }
    assert run.presses_sent == 2 as { miss_row <> ": two presses are sent" }
    assert run.reads == read
      as { miss_row <> ": the fight stops reading at the press's own miss" }
  })
  // Open silence: no answer of its own in the press's read or the wait is the timeout naming
  // press 2, whatever press 1's go said.
  list.each(
    [
      #("nothing read for press 2", []),
      #("press 2's go one read after the wait", [
        #(2 + open_wait_ms + 1, [go_on(unit_id: target)]),
      ]),
      #("press 2's read holds a go on another unit only", [
        #(2, [go_on(unit_id: other)]),
      ]),
    ],
    fn(row) {
      let run =
        fought(
          open_for: open,
          presses: 2,
          reads: reads_of(at: [#(1, first), ..row.1]),
        )
      assert run.ended == silent
        as { row.0 <> ": an earlier press's go is no answer to press 2" }
      assert run.presses_sent == 2 as { row.0 <> ": both presses are sent" }
      assert run.reads == 2 + open_wait_ms
        as { row.0 <> ": the wait made ten reads after press 2's own" }
    },
  )
  // Guard: the go of a RapidTap press's damage is the Proxy child's, a cast with an id other
  // than the one the 0x7fd files the press under. A join on the root cast would stop every
  // RapidTap killer; a go on the target read after the press answers it.
  let pressed_cast = started(cast_id: 70, caster:)
  let proxy_child = go_of_cast(cast_id: 71, units: [target])
  let guarded =
    fought(
      open_for: open,
      presses: 2,
      reads: reads_of(at: [
        #(1, first),
        #(2, [
          cast_frame.confirmed_frame(
            client_cast_id: second_cast_id,
            start: pressed_cast,
          ),
          proxy_child,
        ]),
      ]),
    )
  let assert Went(_) = guarded.ended
    as "a go of the Proxy child on the target answers the press"
  assert guarded.presses_sent == 2 && guarded.reads == 2
    as "the Proxy child's go ends the press's read: no wait"
  // Final silence: press 2's read alone answers it, and with no go or miss on the target in it
  // the fight crashes with the assert's message naming press 2.
  list.each(
    [
      #("a health read only", [health(unit_id: target, health: 40, dead: 0)]),
      #("a go on another unit only", [go_on(unit_id: other)]),
    ],
    fn(row) {
      let run =
        fought(
          open_for: None,
          presses: 2,
          reads: reads_of(at: [#(1, first), #(2, row.1)]),
        )
      let assert Crashed(message) = run.ended
        as { row.0 <> ": an earlier press's go is no answer to press 2" }
      assert string.contains(message, "strikes it or is shown missing it")
        as { row.0 <> ": the assert's own message: " <> message }
      assert string.contains(
        message,
        "client cast id " <> int.to_string(second_cast_id),
      )
        as { row.0 <> ": the message names press 2: " <> message }
      assert run.reads == 2 as { row.0 <> ": Final reads once for each press" }
    },
  )
  let own =
    fought(
      open_for: None,
      presses: 2,
      reads: reads_of(at: [
        #(1, first),
        #(2, [go_on(unit_id: target), death(unit_id: target)]),
      ]),
    )
  let assert Went(_) = own.ended as "press 2's own go is its answer under Final"
  assert own.presses_sent == 2 as "both presses are sent under Final"
  // The caster's death: a RapidTap press's base go names no unit and its damage is the go of
  // a Proxy child (Spell4Effects 177146: tickTime 0, delayTime 266) that a timer starts
  // 266 ms after it, a timer the caster's death cancels (`cast.died`, `cast_tick.left`). A
  // caster killed between the base go and that timer starts no child, so the press struck
  // nothing and no go on the target will come: the caster's death among the press's own
  // frames answers it, as a go, a miss or a refusal does. The next press of a dead caster is
  // refused (`CasterCannotBeDead`, Spell4 32078's caster conditions row 43) and the fight ends
  // with that refusal.
  let base_go = go_of_cast(cast_id: 70, units: [])
  let creature_strikes_the_caster = go_of_cast(cast_id: 80, units: [caster])
  let killed = [base_go, creature_strikes_the_caster, death(unit_id: caster)]
  let third_cast_id = first_cast_id + 2
  let died =
    fought(
      open_for: None,
      presses: 2,
      reads: reads_of(at: [#(1, first), #(2, killed)]),
    )
  let assert Went(_) = died.ended
    as "Final: a press whose caster died in it struck nothing and the fight goes on"
  assert died.presses_sent == 2 && died.reads == 2
    as "Final: both presses are sent, one read for each"
  let refused_after =
    fought(
      open_for: None,
      presses: 3,
      reads: reads_of(at: [
        #(1, first),
        #(2, killed),
        #(3, [refusal(cast_id: third_cast_id)]),
      ]),
    )
  assert refused_after.ended == Refused
    as "Final: the press after the caster's death is refused, and the fight ends with it"
  assert refused_after.presses_sent == 3 && refused_after.reads == 3
    as "Final: the third press is sent and read once"
  let died_open =
    fought(
      open_for: open,
      presses: 2,
      reads: reads_of(at: [#(1, first), #(2, killed)]),
    )
  let assert Went(_) = died_open.ended
    as "Open: the caster's death in the press's own read answers it, not the timeout"
  assert died_open.presses_sent == 2 && died_open.reads == 2
    as "Open: the death in the press's own read ends the press with no wait"
  let died_later =
    fought(
      open_for: open,
      presses: 2,
      reads: reads_of(at: [
        #(1, first),
        #(2, [base_go]),
        #(5, [creature_strikes_the_caster, death(unit_id: caster)]),
      ]),
    )
  let assert Went(_) = died_later.ended
    as "Open: the caster's death in a read of the wait answers the press"
  assert died_later.reads == 5 as "Open: the fight stops reading at the death"
  // Guards: only the caster's death, read after the press was sent, answers a press that
  // struck nothing.
  list.each(
    [
      #("a bystander's death in press 2's read", first, [
        base_go,
        death(unit_id: other),
      ]),
      #(
        "the caster's death in an earlier press's read",
        [death(unit_id: caster), ..first],
        [base_go],
      ),
    ],
    fn(row) {
      let run =
        fought(
          open_for: None,
          presses: 2,
          reads: reads_of(at: [#(1, row.1), #(2, row.2)]),
        )
      let assert Crashed(message) = run.ended
        as { row.0 <> " answers no press, so the press is a crash" }
      assert string.contains(message, "strikes it or is shown missing it")
        as { row.0 <> ": the assert's own message: " <> message }
    },
  )
}

pub fn at_zero_stops_on_the_players_own_death_and_under_final_when_nothing_more_can_arrive_test() -> Nil {
  use <- owned_test.run(20_000)
  // The first press's read holds the go on the target and the target's health at 0 with its
  // dead flag set: the 0x88c that marks the target dead is still to come, and it never does
  // when the caster itself has died, or when the server has nothing more to write.
  let at_zero = [
    go_on(unit_id: target),
    health(unit_id: target, health: 0, dead: 1),
  ]
  // Under `Open` the caster's own death, in a read of the wait, ends the wait for the
  // target's death, where it waited without end before.
  let open =
    fought(
      open_for: Some(open_wait_ms),
      presses: 2,
      reads: reads_of(at: [#(1, at_zero), #(5, [death(unit_id: caster)])]),
    )
  let assert Went(seen:) = open.ended
    as "a caster dead in a read of the wait ends the wait for the target's death"
  assert game_client.dead_in(frames: seen) == [caster]
    as "the fight's frames hold the caster's death, for the caller's death flow"
  assert open.presses_sent == 1 && open.reads == 5
    as "the dead caster presses no more, and the fight stops reading at its death"
  // Under `Open` a death that never comes is the tool's timeout, after the silence's wait.
  let open_quiet =
    fought(
      open_for: Some(open_wait_ms),
      presses: 2,
      reads: reads_of(at: [#(1, at_zero)]),
    )
  assert open_quiet.ended
    == Raised(socket_failure.Silent(
      waiting_for: "the death of unit "
        <> int.to_string(target)
        <> " after its health of 0, or of the caster, unit "
        <> int.to_string(caster),
      wait_ms: open_wait_ms,
    ))
    as "no death within the wait is the tool's timeout"
  // Under `Final` the press's own settled read holds all the server wrote, so the caster's
  // death in it ends the wait and the fight reads no more.
  let final_dead =
    fought(
      open_for: None,
      presses: 2,
      reads: reads_of(at: [#(1, list.append(at_zero, [death(unit_id: caster)]))]),
    )
  let assert Went(seen:) = final_dead.ended
    as "a Final read of the caster's death ends the wait for the target's"
  assert game_client.dead_in(frames: seen) == [caster]
  assert final_dead.presses_sent == 1 && final_dead.reads == 1
    as "no second press and no read after the press's own"
  // Under `Final` that read with no death is all the server has written: the fight ends on
  // it and waits on no socket.
  let final_quiet =
    fought(open_for: None, presses: 2, reads: reads_of(at: [#(1, at_zero)]))
  let assert Went(seen:) = final_quiet.ended
    as "a Final read of nothing more ends the wait for the target's death"
  assert game_client.dead_in(frames: seen) == []
    as "with no death among the frames"
  assert final_quiet.reads == 1 && final_quiet.presses_sent == 1
    as "after no read past the press's own and no second press"
  // The target's own death in a read of the wait ends it under `Open`.
  let target_dies =
    fought(
      open_for: Some(open_wait_ms),
      presses: 2,
      reads: reads_of(at: [#(1, at_zero), #(3, [death(unit_id: target)])]),
    )
  let assert Went(seen:) = target_dies.ended
    as "the target's death in a read of the wait ends it"
  assert game_client.dead_in(frames: seen) == [target] && target_dies.reads == 3
}

/// Paralytic Surge's target, and five units beside it (`Spell4AoeTargetConstraints` 640
/// lets an area strike 5 units).
const beside = [0x2001, 0x2002, 0x2003, 0x2004, 0x2005]

pub fn a_press_that_struck_its_full_count_of_others_is_no_failed_check_test() -> Nil {
  use <- owned_test.run(5000)
  assert fight_bot.answers_the_press(
    seen: [go_of_cast(cast_id: 5, units: beside)],
    started: [start_of_cast(cast_id: 5, caster:)],
    caster:,
    target:,
    strikes_most: 5,
  )
    as "a go that struck as many others as the area may is the press's answer"
  let assert [deflected, ..struck] = beside
  assert fight_bot.answers_the_press(
    seen: [
      go_of_cast(cast_id: 5, units: struck),
      cast_frame.missed_frame(
        missed: SpellMissed(cast_id: 5, misses: [
          SpellMiss(unit_id: deflected, reason: miss_reason.Dodge, time_ms: 0),
        ]),
      ),
    ],
    started: [start_of_cast(cast_id: 5, caster:)],
    caster:,
    target:,
    strikes_most: 5,
  )
    as "a deflected unit is one of the units the area took"
  // The server confirms the caster's own press by a 0x7fd and sends it no 0x7ff of that cast.
  assert fight_bot.answers_the_press(
    seen: [go_of_cast(cast_id: 5, units: beside)],
    started: [
      cast_frame.confirmed_frame(
        client_cast_id: 1,
        start: started(cast_id: 5, caster:),
      ),
    ],
    caster:,
    target:,
    strikes_most: 5,
  )
    as "the go of the pressed spell itself, known by its 0x7fd, is the press's answer"
}

pub fn a_full_go_of_another_caster_does_not_answer_the_press_test() -> Nil {
  use <- owned_test.run(5000)
  assert !fight_bot.answers_the_press(
    seen: [go_of_cast(cast_id: 5, units: beside)],
    started: [
      start_of_cast(cast_id: 4, caster:),
      start_of_cast(cast_id: 5, caster: other),
    ],
    caster:,
    target:,
    strikes_most: 5,
  )
    as "a creature's own area strike says nothing of the bot's press"
}

pub fn a_standing_unit_in_reach_left_out_of_the_go_still_fails_the_check_test() -> Nil {
  use <- owned_test.run(5000)
  let answered = fn(units) {
    fight_bot.answers_the_press(
      seen: [go_of_cast(cast_id: 5, units:)],
      started: [start_of_cast(cast_id: 5, caster:)],
      caster:,
      target:,
      strikes_most: 5,
    )
  }
  assert !answered([0x2001])
    as "a go on one other unit of a possible five left the target out for no count"
  assert answered([0x2001, target]) as "a go on the target answers the press"
}
