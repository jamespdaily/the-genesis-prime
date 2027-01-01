//// The hooks of a row's bot on a real socket (`row_env.env`): its reading, its wait, its
//// `settled` call and its silence, over a scripted poll, a recording sleep and a clock the
//// test moves, so no test here names real time. The Game value is a peer's that writes
//// nothing: no frame crosses its socket, the frames come from the scripted poll.
////
//// The quiet window and the cap on a read are this tool's own guesses (`row_env`); the
//// contract of the reading is `quest_bot.Reading`: every frame the server has written, in the
//// order read, with the bytes read beyond.

import bots/game_client.{type Game}
import bots/route_bot/bot_state
import bots/row_env
import bots/silence
import bots/socket_failure.{Closed}
import bots/socket_read
import exception
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{None}
import gleam/string
import mug
import root/ask_support
import support/already_there
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

/// What a scripted poll gives, as `game_client.poll` does.
type Gave =
  Result(#(List(Frame), BitArray), mug.Error)

/// One poll of the script: what it gives and how many milliseconds it moves the clock by.
type Step {
  Step(gives: Gave, takes_ms: Int)
}

/// The hooks over a script, with what the test looks at afterwards: the `have` and the wait
/// of each poll made, the sleeps made and the clock the hooks read.
type Rig {
  Rig(
    env: bot_state.Env,
    game: Game,
    polls: Subject(#(BitArray, Int)),
    slept: Subject(Int),
    clock: Subject(Int),
  )
}

/// The clock's reading when a rig is made, away from 0.
const clock_start_ms = 1000

/// The silence's wait, which no hook of these tests reaches.
const silence_wait_ms = 7000

fn frame(number: Int) -> Frame {
  Frame(message_id: 0x0355, body: <<number>>)
}

fn heard(
  frames frames: List(Frame),
  kept kept: BitArray,
  takes_ms takes_ms: Int,
) -> Step {
  Step(gives: Ok(#(frames, kept)), takes_ms:)
}

/// `polls` polls that each hold one frame, frame 1 in the first, and take `takes_ms` each.
fn a_frame_in_each_of(polls polls: Int, takes_ms takes_ms: Int) -> List(Step) {
  list.index_map(list.repeat(Nil, polls), fn(_, index) {
    heard([frame(index + 1)], <<>>, takes_ms)
  })
}

/// The clock's reading. The hooks run in the test's own process, so the reading the test put
/// is there.
fn clock_reads(clock: Subject(Int)) -> Int {
  let reading =
    already_there.message(
      from: clock,
      because: "the rig sent the clock's reading to this process when it was made",
    )
  process.send(clock, reading)
  reading
}

fn clock_moves(clock: Subject(Int), by ms: Int) -> Nil {
  process.send(clock, clock_reads(clock) + ms)
  let _old =
    already_there.message(
      from: clock,
      because: "the clock's earlier reading was sent to this process by clock_reads",
    )
  Nil
}

/// The hooks over a script of `steps`; a poll past the end of it finds the socket closed, as
/// a poll of a closed socket does.
fn rig_over(steps steps: List(Step)) -> Rig {
  let script = process.new_subject()
  let polls = process.new_subject()
  let slept = process.new_subject()
  let clock = process.new_subject()
  list.each(steps, process.send(script, _))
  process.send(clock, clock_start_ms)
  let game = tutorial_bot_support.peer_game(limit: socket_read.Open)
  let env =
    row_env.env(
      poll: fn(_game, have, wait_ms) {
        process.send(polls, #(have, wait_ms))
        case
          already_there.look(
            from: script,
            because: "the rig sent the steps to this process when it was made",
          )
        {
          Ok(Step(gives:, takes_ms:)) -> {
            clock_moves(clock, by: takes_ms)
            gives
          }
          Error(Nil) -> Error(mug.Closed)
        }
      },
      sleep: process.send(slept, _),
      now: fn() { clock_reads(clock) },
      silence_wait_ms:,
      rows: tutorial_bot_support.fight_rows(),
      sources: quest_plan_support.sources(),
      spawns: None,
      places: dict.new(),
      heard: fn(_, _) { Nil },
    )
  Rig(env:, game:, polls:, slept:, clock:)
}

fn finished(rig: Rig) -> Nil {
  game_client.close(game: rig.game)
}

/// One case of the reading's table: the script, the `have` the read starts with, what the read
/// returns, and the `have` each poll was given.
type ReadCase {
  ReadCase(
    name: String,
    have: BitArray,
    steps: List(Step),
    frames: List(Frame),
    kept: BitArray,
    given: List(BitArray),
  )
}

fn the_read_cases() -> List(ReadCase) {
  let over_the_cap = row_env.read_cap_ms / 3 + 1
  [
    ReadCase(
      name: "frames in several polls, then an empty poll",
      have: <<>>,
      steps: [
        heard([frame(1)], <<>>, 10),
        heard([frame(2), frame(3)], <<>>, 10),
        heard([], <<>>, 10),
      ],
      frames: [frame(1), frame(2), frame(3)],
      kept: <<>>,
      given: [<<>>, <<>>, <<>>],
    ),
    ReadCase(
      name: "an empty first poll",
      have: <<>>,
      steps: [heard([], <<>>, 10), heard([frame(1)], <<>>, 10)],
      frames: [],
      kept: <<>>,
      given: [<<>>],
    ),
    ReadCase(
      name: "several frames in one poll",
      have: <<>>,
      steps: [
        heard([frame(1), frame(2), frame(3)], <<>>, 10),
        heard([], <<>>, 10),
      ],
      frames: [frame(1), frame(2), frame(3)],
      kept: <<>>,
      given: [<<>>, <<>>],
    ),
    ReadCase(
      name: "frames in every poll, each poll a third of the cap and a millisecond",
      have: <<>>,
      steps: a_frame_in_each_of(polls: 6, takes_ms: over_the_cap),
      frames: [frame(1), frame(2), frame(3)],
      kept: <<>>,
      given: [<<>>, <<>>, <<>>],
    ),
    ReadCase(
      name: "frames in every poll, the first poll taking the whole cap",
      have: <<>>,
      steps: a_frame_in_each_of(polls: 3, takes_ms: row_env.read_cap_ms),
      frames: [frame(1)],
      kept: <<>>,
      given: [<<>>],
    ),
    ReadCase(
      name: "partial bytes after a poll, then a poll that brings more of them and no whole frame",
      have: <<1>>,
      steps: [
        heard([frame(1)], <<2>>, 10),
        heard([frame(2)], <<3>>, 10),
        heard([], <<4>>, 10),
        heard([frame(3)], <<5>>, 10),
        heard([], <<5>>, 10),
      ],
      frames: [frame(1), frame(2), frame(3)],
      kept: <<5>>,
      given: [<<1>>, <<2>>, <<3>>, <<4>>, <<5>>],
    ),
    ReadCase(
      name: "an empty poll that keeps the bytes it was given",
      have: <<1>>,
      steps: [
        heard([frame(1)], <<2>>, 10),
        heard([], <<2>>, 10),
        heard([frame(2)], <<2>>, 10),
      ],
      frames: [frame(1)],
      kept: <<2>>,
      given: [<<1>>, <<2>>],
    ),
    ReadCase(
      name: "new partial bytes in every poll, each poll a third of the cap and a millisecond",
      have: <<>>,
      steps: [
        heard([], <<1>>, over_the_cap),
        heard([], <<1, 2>>, over_the_cap),
        heard([], <<1, 2, 3>>, over_the_cap),
        heard([], <<1, 2, 3, 4>>, over_the_cap),
      ],
      frames: [],
      kept: <<1, 2, 3>>,
      given: [<<>>, <<1>>, <<1, 2>>],
    ),
    ReadCase(
      name: "frames, then new partial bytes in the poll that takes the whole cap",
      have: <<>>,
      steps: [
        heard([frame(1)], <<>>, 10),
        heard([], <<9>>, row_env.read_cap_ms),
        heard([frame(2)], <<9>>, 10),
      ],
      frames: [frame(1)],
      kept: <<9>>,
      given: [<<>>, <<>>],
    ),
  ]
}

pub fn the_real_reading_gives_every_frame_before_the_quiet_window_in_order_and_keeps_partial_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(the_read_cases(), fn(row) {
    let rig = rig_over(steps: row.steps)
    let #(frames, kept) = rig.env.reading(rig.game, row.have)
    assert frames == row.frames
      as { row.name <> ": the frames read, in the order of the polls" }
    assert kept == row.kept
      as { row.name <> ": the bytes beyond the last poll's frames" }
    let polls =
      already_there.drained(
        from: rig.polls,
        because: "the poll sent each call to this process, the hooks run in it",
      )
    assert list.map(polls, fn(poll) { poll.0 }) == row.given
      as { row.name <> ": each poll is given the bytes the one before kept" }
    assert list.all(polls, fn(poll) { poll.1 == row_env.quiet_window_ms })
      as { row.name <> ": each poll waits the quiet window" }
    finished(rig)
  })
}

/// How a read ended: its frames and bytes, or the failure its socket raised, or any other
/// exception.
type Ended {
  Read(frames: List(Frame), kept: BitArray)
  Raised(socket_failure.Failure)
  Crashed(String)
}

fn read_ending(rig: Rig, have have: BitArray) -> Ended {
  case socket_failure.rescued(fn() { rig.env.reading(rig.game, have) }) {
    Ok(#(frames, kept)) -> Read(frames:, kept:)
    Error(Ok(failure)) -> Raised(failure)
    Error(Error(exception.Errored(raised))) ->
      Crashed(ask_support.panic_message(raised))
    Error(Error(exception.Thrown(_))) -> Crashed("a throw")
    Error(Error(exception.Exited(_))) -> Crashed("an exit")
  }
}

/// What the failure of a closed read says it was awaiting, and why it ended.
fn closed_while_reading() -> socket_failure.Failure {
  Closed(
    during: "the game server's messages, read until a quiet window",
    reason: mug.describe_error(mug.Closed),
  )
}

pub fn a_close_while_reading_raises_closed_and_loses_no_frame_read_before_it_test() -> Nil {
  use <- owned_test.run(5000)
  // A close after frames in the same read: the frames come back, and the next read, which
  // keeps nothing of the first, finds the socket still closed.
  let after_frames = rig_over(steps: [heard([frame(1), frame(2)], <<9>>, 10)])
  assert read_ending(after_frames, have: <<>>)
    == Read(frames: [frame(1), frame(2)], kept: <<9>>)
    as "a close after frames in the same read loses none of them"
  assert read_ending(after_frames, have: <<9>>)
    == Raised(closed_while_reading())
    as "the next read raises Closed, naming the messages it awaited"
  finished(after_frames)
  // A close with no frame read before it.
  let no_frames = rig_over(steps: [])
  assert read_ending(no_frames, have: <<>>) == Raised(closed_while_reading())
    as "a close with no frame raises Closed, naming the messages it awaited"
  finished(no_frames)
  // A close after bytes that make no whole frame: no frame was read, so it raises at once.
  let only_partial_bytes = rig_over(steps: [heard([], <<9>>, 10)])
  assert read_ending(only_partial_bytes, have: <<>>)
    == Raised(closed_while_reading())
    as "a close after bytes with no whole frame raises Closed, naming the messages it awaited"
  finished(only_partial_bytes)
  // Any other error ends the connection for its own reason, which a later read may not give
  // again, so it raises at once, after frames too.
  list.each([mug.Econnreset, mug.Etimedout], fn(error) {
    let after_frames_then =
      rig_over(steps: [
        heard([frame(1)], <<9>>, 10),
        Step(gives: Error(error), takes_ms: 10),
      ])
    assert read_ending(after_frames_then, have: <<>>)
      == Raised(Closed(
        during: "the game server's messages, read until a quiet window",
        reason: mug.describe_error(error),
      ))
      as {
        "an error other than a close after frames raises with its own reason: "
        <> mug.describe_error(error)
      }
    finished(after_frames_then)
  })
}

pub fn the_real_advance_sleeps_the_given_time_through_the_injected_sleep_and_never_a_negative_time_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(250, [250], "a wait above 0 is one sleep of that time"),
      #(1, [1], "a wait of 1 ms is one sleep of 1 ms"),
      #(0, [], "a wait of 0 is no sleep"),
      #(-1, [], "a wait below 0 is no sleep of a negative time"),
      #(-250, [], "a wait far below 0 is no sleep of a negative time"),
    ],
    fn(row) {
      let #(ms, sleeps, reason) = row
      let rig = rig_over(steps: [])
      rig.env.advance(ms)
      assert already_there.drained(
          from: rig.slept,
          because: "the sleep sent its time to this process, the hooks run in it",
        )
        == sleeps
        as reason
      finished(rig)
    },
  )
}

pub fn a_settled_call_on_a_real_clock_ends_the_worker_with_a_named_crash_test() -> Nil {
  use <- owned_test.run(5000)
  let rig = rig_over(steps: [])
  case socket_failure.rescued(fn() { rig.env.settled(7) }) {
    Error(Error(exception.Errored(raised))) -> {
      assert string.contains(ask_support.panic_message(raised), "turret flow")
        as "the crash names the turret flow that ran on a real clock"
    }
    Error(Ok(_)) ->
      panic as "a settled call is a bug of the run, not a socket failure the tool reports"
    Ok(Nil) -> panic as "a settled call on a real clock returned"
    Error(Error(_)) -> panic as "a settled call ends in a panic"
  }
  finished(rig)
}

pub fn the_silence_the_real_env_carries_is_open_and_reads_only_the_clock_it_is_given_test() -> Nil {
  use <- owned_test.run(5000)
  let rig = rig_over(steps: [])
  let assert silence.Open(wait_ms:, now:) = rig.env.silence
    as "a real socket's silence is Open"
  assert wait_ms == silence_wait_ms as "the silence waits the time it was given"
  assert now() == clock_start_ms as "the silence reads the clock it was given"
  clock_moves(rig.clock, by: 3000)
  assert now() == clock_start_ms + 3000
    as "the silence reads the given clock's next reading, and no other"
  assert silence.clock(rig.env.silence) == clock_start_ms + 3000
    as "the silence's own clock call reads the same clock"
  finished(rig)
}
