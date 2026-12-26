//// The wire replay (dev/tools/wire_replay): a recorded session replayed
//// against a listener, with the recorded seed and times, comparing the bytes
//// the server writes with the bytes recorded. The sessions here are written by
//// hand and run against test rules, so each byte is known; the committed
//// session runs against the real tree in `wire_session_test`. Expected values
//// come from these places.
//// - The replay's contract in the doc comments of `tools/wire_replay`
////   and `genesis_prime/platform/socket/script`: each connection is given its
////   recording's script in the order of the accept ordinals, the replay client
////   waits for the shell to have taken each input before the next it causes,
////   compares the stream of bytes the server writes (never how the socket cut
////   them into writes), and every wait is bounded by the replay's `wait_ms`.
//// - The test rules' own records (`replay_rule`, `script_rule`, `asking_rule`):
////   the bytes a session written by hand holds are the records those rules
////   write for the commands it sends.
//// - Line numbers count from the header, which is line 0; the offset of a
////   difference counts the bytes the connection has written.
//// The six tests that end in a wait bound give their replay a bound of 5 s of
//// real time (`wire_replay_support.give_up_wait_ms`), which they prove; every
//// other replay's waits cannot end within a test.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/content/manifest.{type Manifest, Manifest}
import genesis_prime/data/message/character_list.{CharacterList}
import genesis_prime/data/message/chat_channel_joined.{ChatChannelJoined}
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/message/held_item.{HeldItem}
import genesis_prime/data/message/item_added.{ItemAdded}
import genesis_prime/data/message/server_hello.{ServerHello}
import genesis_prime/data/message/server_message
import genesis_prime/data/message/shared_item.{SharedItem}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/message/unit_stat.{type UnitStat, UnitStat}
import genesis_prime/data/message/unit_stat_integer.{UnitStatInteger}
import genesis_prime/data/message/unit_stat_value
import genesis_prime/data/table/class
import genesis_prime/data/table/localized_text
import genesis_prime/platform/recording/wire_recording.{
  Accepted, Answered, Client, NoAnswerInTime, PeerClosed, Read, Server,
  TimerFired, WatchEnded, Woken,
}
import genesis_prime/platform/seed.{type Seed}
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/frame
import genesis_prime/platform/socket/script
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/sight/frames as sight_frames
import gleam/bit_array
import gleam/bool
import gleam/dict
import gleam/erlang/process
import gleam/erlang/reference
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gleam/string
import root/ask_support
import simplifile
import support/already_there
import support/asking_rule
import support/driven_time
import support/event_wait
import support/planted_table.{Integer}
import support/recording_support
import support/replay_rule
import support/script_rule
import support/supervisor_children
import tools/lingering_rule
import tools/open_wait
import tools/owned_test
import tools/replay_rule_planted
import tools/stand_in_shell
import tools/wire_replay.{
  type Difference, AwaitEnd, AwaitTaken, Changed, CloseClientSocket, Connect,
  Difference, Differs, EndedEarly, Expect, Fire, FixtureFailed, Message,
  NeverTaken, NotConnected, Refused, Send, Silent, StillOpen, TableLost,
  TimerNeverStarted, TookOutOfOrder, TookUnrecordedInput, Typed, Undecoded,
  Unexpected,
}
import tools/wire_replay/table as replay_table
import tools/wire_replay_support as support

fn command(
  letter letter: Int,
  n n: Int,
  milliseconds milliseconds: Int,
) -> BitArray {
  <<letter, n, milliseconds:16>>
}

fn record(letter: Int, n: Int) -> BitArray {
  <<letter, n:64>>
}

/// A client that sends one echo and closes: the server writes the record of
/// the echo.
fn echo_session() -> List(support.Step) {
  [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 7)),
    support.In(0, support.now_at(3), PeerClosed),
    support.Closed(0, Client),
  ]
}

fn replayed(
  folder folder: String,
  connections connections: List(support.Planted),
  steps steps: List(support.Step),
) -> Result(Nil, wire_replay.Failure) {
  support.write(folder:, connections:, steps:)
  support.run(folder:, rule: replay_rule.rule())
}

/// As `replayed`, for a session the replay gives up on after
/// `wire_replay_support.give_up_wait_ms`.
fn giving_up(
  folder folder: String,
  connections connections: List(support.Planted),
  steps steps: List(support.Step),
) -> Result(Nil, wire_replay.Failure) {
  support.write(folder:, connections:, steps:)
  support.run_giving_up(folder:, rule: replay_rule.rule())
}

// ---- the bytes the server writes ----

// Whole server: the replay client's sends and reads of a recorded echo session meet a started listener's connection, so what is compared is the bytes the server's own shell writes
pub fn a_session_whose_bytes_the_server_writes_again_replays_to_its_end_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  assert replayed(
      folder:,
      connections: support.one_connection(),
      steps: echo_session(),
    )
    == Ok(Nil)
    as "the replay client sent the echo and the server wrote its record"
  // The server writes a pong, then an envelope; the recording holds the
  // envelope, then the pong: the same two sequences.
  let read = <<
    command(letter: replay_rule.frame_command, n: 16, milliseconds: pong_id):bits,
    command(letter: replay_rule.frame_command, n: 1, milliseconds: envelope_id):bits,
  >>
  assert replayed(
      folder: folder <> "/pong",
      connections: support.one_connection(),
      steps: [
        support.In(0, support.now_at(1), Accepted),
        support.In(0, support.now_at(2), Read(read)),
        support.Out(0, envelope(1)),
        support.Out(0, pong(16)),
        support.In(0, support.now_at(3), PeerClosed),
        support.Closed(0, Client),
      ],
    )
    == Ok(Nil)
    as "a pong written elsewhere among the game frames replays to its end"
}

// Whole server: the first differing byte of a stream is found only by comparing the recording with what a listener's connection wrote over a real socket
pub fn a_changed_byte_the_server_writes_fails_naming_the_connection_the_line_and_the_first_differing_byte_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let changed = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 8)),
    support.In(0, support.now_at(3), PeerClosed),
    support.Closed(0, Client),
  ]
  assert replayed(
      folder:,
      connections: support.one_connection(),
      steps: changed,
    )
    == Error(Differs(
      connection: support.rule_recording_file(),
      line: 3,
      difference: Difference(
        offset: 8,
        recorded: Undecoded(record(replay_rule.echoed, 8)),
        written: Undecoded(record(replay_rule.echoed, 7)),
      ),
    ))
    as "the third line holds a record whose last byte is 8 where the server wrote 7: the ninth byte of its stream, with the bytes of both"
}

// Whole server: a connection the server's reader ends for a refused client byte is a real connection under a listener, where the recording goes on
pub fn a_client_byte_the_servers_reader_refuses_fails_the_replay_with_the_servers_refusal_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The rule refuses command 3 with a warning and stops; the recording goes on
  // as if it had answered.
  let refused = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.refuse_command, n: 3, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 1)),
    support.In(0, support.now_at(3), PeerClosed),
    support.Closed(0, Client),
  ]
  let assert Error(EndedEarly(connection:, line:, logged:, ..)) =
    replayed(folder:, connections: support.one_connection(), steps: refused)
    as "the server ended the connection where the recording goes on"
  assert connection == support.rule_recording_file() && line == 3
  assert list.contains(logged, replay_rule.refusal(3))
    as "the failure carries the line the connection wrote when it refused"
}

// Whole server: a recorded read in two lines and in one give the same bytes only through a real connection's shell and socket, which buffers commands
pub fn a_recorded_read_in_two_lines_gives_the_same_bytes_as_in_one_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let both = <<
    command(letter: replay_rule.echo_command, n: 1, milliseconds: 0):bits,
    command(letter: replay_rule.echo_command, n: 2, milliseconds: 0):bits,
  >>
  let whole = [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(both)),
    support.Out(0, record(replay_rule.echoed, 1)),
    support.Out(0, record(replay_rule.echoed, 2)),
    support.In(0, support.now_at(3), PeerClosed),
    support.Closed(0, Client),
  ]
  let split = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.echo_command, n: 1, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 1)),
    support.In(
      0,
      support.now_at(3),
      Read(command(letter: replay_rule.echo_command, n: 2, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 2)),
    support.In(0, support.now_at(4), PeerClosed),
    support.Closed(0, Client),
  ]
  assert replayed(
      folder: folder <> "/whole",
      connections: support.one_connection(),
      steps: whole,
    )
    == Ok(Nil)
  assert replayed(
      folder: folder <> "/split",
      connections: support.one_connection(),
      steps: split,
    )
    == Ok(Nil)
    as "the rule buffers commands, so one read or two give the same records"
}

// Whole server: the client's two sends reach a real shell as the one recorded read, shown only over a real socket by the shell's own count of the read's bytes
pub fn a_read_the_client_sends_in_two_parts_is_reassembled_by_the_shell_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // One read of two commands: the first watches a process nothing runs, so a
  // shell that took the first command alone would take the watch's end as its
  // next input before the second command, and write its record before the
  // second command's. Taken as the one read the recording holds, the second
  // command's record comes first and the watch's end after the step.
  let watch = command(letter: replay_rule.watch_command, n: 1, milliseconds: 0)
  let echoed_seven =
    command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(<<watch:bits, echoed_seven:bits>>)),
    support.Out(0, record(replay_rule.echoed, 7)),
    support.In(0, support.now_at(3), WatchEnded),
    support.Out(0, record(replay_rule.watch_ended, 1)),
    support.In(0, support.now_at(4), PeerClosed),
    support.Closed(0, Client),
  ])
  // The client sends the read in two sends. Timer 99 is no timer of the rule:
  // the shell's script starts it when the shell asks how many bytes the read
  // holds, which it does when the first part has reached it, and the client's
  // wait for it is what holds the second send back until then.
  let actions = [
    Connect(support.rule_recording_file()),
    AwaitTaken(support.rule_recording_file(), 1, 1, Accepted),
    AwaitTaken(
      support.rule_recording_file(),
      2,
      1,
      Read(<<watch:bits, echoed_seven:bits>>),
    ),
    Send(support.rule_recording_file(), 2, watch),
    Fire(support.rule_recording_file(), 2, 99),
    Send(support.rule_recording_file(), 2, echoed_seven),
    Expect(support.rule_recording_file(), 3, record(replay_rule.echoed, 7)),
    AwaitTaken(support.rule_recording_file(), 4, 3, WatchEnded),
    Expect(support.rule_recording_file(), 5, record(replay_rule.watch_ended, 1)),
    AwaitTaken(support.rule_recording_file(), 6, 3, PeerClosed),
    CloseClientSocket(support.rule_recording_file(), 6),
    AwaitEnd(support.rule_recording_file(), 7, Client),
  ]
  let #(result, _logged) =
    support.run_scripted(
      folder:,
      rule: replay_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) { builder },
      actions: fn(_session) { actions },
      scripts: fn(replay) {
        let table = process.named_subject(replay.table.name)
        fn() {
          use issued <- result.map(replay.scripts())
          script.Issued(
            ..issued,
            script: script.Script(..issued.script, next_read: fn() {
              replay_table.timer_started(
                table:,
                connection: support.rule_recording_file(),
                timer: 99,
                started: replay_table.Started(
                  subject: process.new_subject(),
                  reference: reference.new(),
                ),
              )
              issued.script.next_read()
            }),
          )
        }
      },
      after_start: fn(_server, _replay) { Nil },
    )
  assert result == Ok(Nil)
    as "the shell held the first part and took the two parts as the one recorded read"
}

// Whole server: a record the recording holds in two writes and the server writes in one are compared on the stream of a real socket
pub fn the_servers_writes_cut_differently_give_the_same_bytes_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let cut = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.Out(0, <<replay_rule.echoed, 0, 0, 0>>),
    support.Out(0, <<0, 0, 0, 0, 7>>),
    support.In(0, support.now_at(3), PeerClosed),
    support.Closed(0, Client),
  ]
  assert replayed(folder:, connections: support.one_connection(), steps: cut)
    == Ok(Nil)
    as "what is compared is the stream, so a record the recording holds in two writes is the one the server writes in one"
}

// Whole server: the order a real connection shell takes its inputs (a read, then a watch's end) is compared with the recording's, which only a running shell gives
pub fn an_input_taken_out_of_the_recorded_order_fails_the_replay_as_an_ordering_failure_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // Command W watches a process Sessions that nothing runs, so the shell takes
  // the watch's end as the next input after the read's step. The recording
  // holds it after another read.
  let reordered = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.watch_command, n: 1, milliseconds: 0)),
    ),
    support.In(
      0,
      support.now_at(3),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.In(0, support.now_at(4), WatchEnded),
    support.Out(0, record(replay_rule.watch_ended, 1)),
    support.Out(0, record(replay_rule.echoed, 7)),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ]
  assert replayed(
      folder:,
      connections: support.one_connection(),
      steps: reordered,
    )
    == Error(TookOutOfOrder(
      connection: support.rule_recording_file(),
      line: 3,
      expected: Read(command(
        letter: replay_rule.echo_command,
        n: 7,
        milliseconds: 0,
      )),
      taken: WatchEnded,
    ))
    as "the recording's next input is the read of line 3, and the shell took a watch's end"
}

// Whole server: a watch's end that a real shell takes and the recording holds no line for shows only in a running connection under a listener
pub fn a_shell_that_takes_an_input_the_recording_does_not_hold_fails_naming_the_line_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let unrecorded = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.watch_command, n: 1, milliseconds: 0)),
    ),
    support.Closed(0, Server),
  ]
  let assert Error(TookUnrecordedInput(connection:, ..)) =
    replayed(folder:, connections: support.one_connection(), steps: unrecorded)
    as "the watch's end is an input the recording holds no line for"
  assert connection == support.rule_recording_file()
}

// ---- timers and the client's close ----

// Whole server: a recorded timer fires at its line and not on real time, shown only by a real shell whose timer has 1 ms to run
pub fn a_recorded_timer_fires_at_its_line_and_not_before_and_a_recorded_close_is_a_close_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // Timer 1 has 1 ms to run: a timer that fired on real time would fire before
  // the echo is read, and the shell would take it out of the recorded order.
  let timed = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.timer_command, n: 1, milliseconds: 1)),
    ),
    support.In(
      0,
      support.now_at(3),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 7)),
    support.In(0, support.now_at(4), TimerFired(timer: 1)),
    support.Out(0, record(replay_rule.timer_fired, 1)),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ]
  assert replayed(folder:, connections: support.one_connection(), steps: timed)
    == Ok(Nil)
    as "the timer fired when the client reached its line, then the client closed and the shell took the close"
}

// Whole server: the replay's 5 s wait for a timer that no step of a real shell started
pub fn a_timer_the_shell_never_started_fails_naming_it_after_5_s_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let never = [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), TimerFired(timer: 9)),
  ]
  assert giving_up(
      folder:,
      connections: support.one_connection(),
      steps: list.append(never, [support.Closed(0, Client)]),
    )
    == Error(TimerNeverStarted(
      connection: support.rule_recording_file(),
      line: 2,
      timer: 9,
    ))
    as "no step of the rule started timer 9"
}

// ---- the waits are bounded ----

// Whole server: the replay's 5 s wait on a real shell that never takes the recording's third input
pub fn a_shell_that_never_takes_its_next_input_fails_within_5_s_naming_the_input_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let never = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.echo_command, n: 1, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 1)),
    support.In(0, support.now_at(3), Woken),
    support.Closed(0, Client),
  ]
  assert giving_up(folder:, connections: support.one_connection(), steps: never)
    == Error(NeverTaken(
      connection: support.rule_recording_file(),
      line: 4,
      input: Woken,
      taken: 2,
    ))
    as "nothing delivers the message the recording holds, so the shell took 2 inputs and never the third"
}

// Whole server: the replay's 5 s wait on a real socket the server writes nothing more to
pub fn a_server_that_writes_nothing_fails_within_5_s_naming_the_message_it_waited_for_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let silent = [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.echo_command, n: 1, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 1)),
    support.Out(0, record(replay_rule.echoed, 9)),
    support.Closed(0, Client),
  ]
  assert giving_up(
      folder:,
      connections: support.one_connection(),
      steps: silent,
    )
    == Error(Silent(
      connection: support.rule_recording_file(),
      line: 4,
      expected: Undecoded(record(replay_rule.echoed, 9)),
    ))
    as "the second record is never written"
}

// Whole server: a real connection that the rule never ends, still open 5 s after the line where the recording says the server closed it
pub fn a_server_that_does_not_close_where_the_recording_says_it_did_fails_after_5_s_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let open = [
    support.In(0, support.now_at(1), Accepted),
    support.Closed(0, Server),
  ]
  assert giving_up(folder:, connections: support.one_connection(), steps: open)
    == Error(StillOpen(connection: support.rule_recording_file(), line: 2))
    as "the rule never stops, and the recording says the server closed"
}

// ---- the script of each connection ----

fn script_rule_session() -> #(List(support.Planted), List(support.Step)) {
  let first = support.seed(0xA1)
  let second = support.seed(0xB2)
  // Connection 0 is accepted second: its ordinal is 2 whatever its file is
  // called.
  #(
    [
      support.Planted(rule: "script_rule", seed: first, ordinal: 2),
      support.Planted(rule: "script_rule", seed: second, ordinal: 1),
    ],
    [
      support.In(1, support.now_at(10), Accepted),
      support.Out(1, accepted_record(second, support.now_at(10))),
      support.In(0, support.now_at(20), Accepted),
      support.Out(0, accepted_record(first, support.now_at(20))),
      support.In(1, support.now_at(30), Read(<<1>>)),
      support.Out(1, script_rule.read_record_bytes(support.now_at(30))),
      support.In(0, support.now_at(40), Read(<<2>>)),
      support.Out(0, script_rule.read_record_bytes(support.now_at(40))),
      support.In(0, support.now_at(50), PeerClosed),
      support.Closed(0, Client),
      support.In(1, support.now_at(60), PeerClosed),
      support.Closed(1, Client),
    ],
  )
}

fn accepted_record(seed: Seed, now: Now) -> BitArray {
  <<
    script_rule.accepted,
    seed.bytes(seed):bits,
    now.monotonic_ms:64,
    now.filetime:64,
  >>
}

// Whole server: each connection of a listener takes the seed and times of its own accept ordinal, which only a listener that accepts two connections shows
pub fn a_listener_that_accepts_two_connections_gives_each_its_own_recorded_seed_and_times_by_accept_ordinal_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(connections, steps) = script_rule_session()
  support.write(folder:, connections:, steps:)
  assert support.run(folder:, rule: script_rule.rule()) == Ok(Nil)
    as "each connection wrote the seed and the times of its own recording"
}

// Whole server: the seed and times a connection writes come from the recording of its accept ordinal, so a swapped one shows only in the bytes a real connection writes
pub fn a_seed_or_a_time_taken_from_another_recording_shows_in_the_bytes_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(connections, steps) = script_rule_session()
  // The second connection's header holds the first one's seed.
  let swapped =
    list.map(connections, fn(planted) {
      case planted.ordinal {
        1 -> support.Planted(..planted, seed: support.seed(0xA1))
        _ -> planted
      }
    })
  support.write(folder: folder <> "/seed", connections: swapped, steps:)
  let assert Error(Differs(connection:, line: 2, difference:)) =
    support.run(folder: folder <> "/seed", rule: script_rule.rule())
    as "the connection of ordinal 1 wrote the seed its header holds"
  assert connection == "script_rule-1.jsonl"
  assert difference.offset == 1
    as "the first byte after the record's letter is the seed's"
  // One input's time differs from the time its write holds.
  let retimed =
    list.map(steps, fn(step) {
      case step {
        support.In(1, _, Accepted) ->
          support.In(1, support.now_at(11), Accepted)
        support.In(..)
        | support.InBy(..)
        | support.Out(..)
        | support.Closed(..) -> step
      }
    })
  support.write(folder: folder <> "/time", connections:, steps: retimed)
  let assert Error(Differs(connection:, line: 2, difference:)) =
    support.run(folder: folder <> "/time", rule: script_rule.rule())
    as "the clock gave the time the line holds"
  assert connection == "script_rule-1.jsonl"
  assert difference.offset == 40
    as "the last byte of the 64-bit monotonic time, where 10 and 11 differ, after the letter and the 32-byte seed"
}

pub fn the_scripts_are_handed_out_once_each_in_the_order_of_the_accept_ordinals_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(connections, steps) = script_rule_session()
  support.write(folder:, connections:, steps:)
  let session = support.load(folder)
  let replay = support.start_replay(session)
  let assert Ok(first) = replay.scripts() as "the first script"
  let assert Ok(second) = replay.scripts() as "the second script"
  assert first.ordinal == 1 && second.ordinal == 2
    as "the connection of ordinal 1 comes first, whatever its file's name"
  assert first.script.seed == support.seed(0xB2)
    && second.script.seed == support.seed(0xA1)
    as "each with the seed of its own recording"
  assert replay.scripts() == Error(Nil)
    as "no script is handed out again, however often a listener asks"
  let _lines = wire_replay.finish(replay)
  Nil
}

pub fn a_replays_clock_gives_the_recorded_time_of_each_kind_of_input_and_counts_those_taken_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(<<1, 2, 3, 4, 5, 6, 7, 8>>)),
    support.In(0, support.now_at(3), Read(<<9, 9>>)),
    support.In(
      0,
      support.now_at(4),
      wire_recording.Answered(outcome: NoAnswerInTime),
    ),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ])
  let replay = support.start_replay(support.load(folder))
  let assert Ok(issued) = replay.scripts() as "the script"
  let assert Ok(progress) =
    dict.get(replay.progress, support.rule_recording_file())
    as "its progress"
  let clock = issued.script.clock
  assert wire_replay.taken(progress) == 0
  assert clock(Accepted) == support.now_at(1)
  assert wire_replay.taken(progress) == 1
  assert issued.script.next_read() == Some(8)
    as "the next recorded read holds 8 bytes"
  // The first read of the socket holds part of line 2: it takes line 2's time,
  // and the line counts as taken once its last byte has been.
  assert clock(Read(<<1, 2, 3>>)) == support.now_at(2)
  assert wire_replay.taken(progress) == 1
  assert issued.script.next_read() == Some(8)
  assert clock(Read(<<4, 5, 6, 7, 8>>)) == support.now_at(2)
  assert wire_replay.taken(progress) == 2
  assert issued.script.next_read() == Some(2)
  assert clock(Read(<<9, 9>>)) == support.now_at(3)
  assert issued.script.next_read() == None as "no recorded read is left"
  assert clock(Answered(outcome: wire_recording.Answer)) == support.now_at(4)
    as "an answer takes the time of the next recorded input of its kind, whatever its outcome"
  assert clock(PeerClosed) == support.now_at(5)
  assert wire_replay.taken(progress) == 5
  let _lines = wire_replay.finish(replay)
  Nil
}

// ---- the frames the server writes: bare network frames and game frames ----
//
// The client's network layer takes a ping, a pong and a close notice before it
// passes any message on, and the cipher advances only on the enveloped frames
// (opcode.0x1, HandleNetworkPong 0x140333790; the root-cause comment on the
// part 10c issue, section (a)). So the replay compares the bare frames as one
// sequence and the other frames as another, each in order.

/// The id of a pong, a bare network frame, and of an envelope.
const pong_id = 0x0001

const envelope_id = 0x03DC

fn pong(n: Int) -> BitArray {
  replay_rule.framed(id: pong_id, n:)
}

fn envelope(n: Int) -> BitArray {
  replay_rule.framed(id: envelope_id, n:)
}

pub fn the_two_sequences_of_frames_are_compared_each_in_order_test() -> Nil {
  use <- owned_test.run(30_000)
  let pong_size = bit_array.byte_size(pong(16))
  // (recorded, written, the first difference, why)
  let rows = [
    #(
      bit_array.concat([envelope(1), pong(16)]),
      bit_array.concat([pong(16), envelope(1)]),
      Ok([]),
      "a pong elsewhere among the game frames passes",
    ),
    #(
      bit_array.concat([pong(16), envelope(1), envelope(2)]),
      bit_array.concat([envelope(1), pong(16), envelope(2)]),
      Ok([]),
      "a pong between two game frames where the recording holds it first passes",
    ),
    #(
      bit_array.concat([envelope(1), pong(16)]),
      envelope(1),
      Error(Difference(
        offset: pong_size,
        recorded: wire_replay.decode(pong(16)),
        written: Undecoded(<<>>),
      )),
      "a pong the recording holds and the server does not write fails, at the end of what was written",
    ),
    #(
      envelope(1),
      bit_array.concat([pong(16), envelope(1)]),
      Error(Difference(
        offset: 0,
        recorded: Undecoded(<<>>),
        written: wire_replay.decode(pong(16)),
      )),
      "a pong the server writes and the recording does not hold fails, at its offset",
    ),
    #(
      bit_array.concat([envelope(1), pong(17)]),
      bit_array.concat([pong(16), envelope(1)]),
      Error(Difference(
        offset: 13,
        recorded: wire_replay.decode(pong(17)),
        written: wire_replay.decode(pong(16)),
      )),
      "a pong with another number fails at its last byte",
    ),
    #(
      bit_array.concat([envelope(1), envelope(2)]),
      bit_array.concat([envelope(2), envelope(1)]),
      Error(Difference(
        offset: 13,
        recorded: wire_replay.decode(envelope(1)),
        written: wire_replay.decode(envelope(2)),
      )),
      "two game frames in the other order fail",
    ),
    #(
      bit_array.concat([envelope(1), pong(16), envelope(2)]),
      bit_array.concat([envelope(1), envelope(2)]),
      Error(Difference(
        offset: bit_array.byte_size(
          bit_array.concat([envelope(1), envelope(2)]),
        ),
        recorded: wire_replay.decode(pong(16)),
        written: Undecoded(<<>>),
      )),
      "a missing pong fails though every game frame is as recorded",
    ),
  ]
  list.each(rows, fn(row) {
    let #(recorded, written, expected, reason) = row
    assert wire_replay.compare_frames(recorded:, written:, reader: None)
      == expected
      as reason
  })
}

// ---- comparing what the client's reader requires ----

// The frames here are the committed session's own (the game connection's
// writes, opened under the key the replay reads them under) and the same frames
// with a message re-encoded by the test, compared as `compare_frames` does under
// a `Reader`: a frame equals another when the fields the client reads are equal,
// whatever its other fields hold (`named_fields.required`).

/// The frames the committed session's game connection wrote after the client's
/// 0x058F, whole and in order, with how the replay reads them (under the session
/// key).
fn entry() -> #(List(BitArray), wire_replay.Reader) {
  let rule = game_connection.rule_name
  let hello = support.committed_hello_line()
  let frames =
    support.committed_written(rule)
    |> list.filter(fn(written) { written.0 > hello })
    |> list.map(fn(written) { written.1 })
  #(frames, support.committed_readers(rule:)(hello + 1))
}

/// The places of the frames of kind `kind` among `frames`.
fn places_of(
  frames: List(BitArray),
  kind: String,
  reader: wire_replay.Reader,
) -> List(Int) {
  list.index_map(frames, fn(frame, place) {
    #(place, support.kind_of(frame, reader))
  })
  |> list.filter_map(fn(found) {
    case found.1 == kind {
      True -> Ok(found.0)
      False -> Error(Nil)
    }
  })
}

fn first_place(
  frames: List(BitArray),
  kind: String,
  reader: wire_replay.Reader,
) -> Int {
  let assert [place, ..] = places_of(frames, kind, reader)
    as { "the committed session's game connection wrote a " <> kind }
  place
}

fn last_place(
  frames: List(BitArray),
  kind: String,
  reader: wire_replay.Reader,
) -> Int {
  let assert [place, ..] = list.reverse(places_of(frames, kind, reader))
    as { "the committed session's game connection wrote a " <> kind }
  place
}

/// `frames` with the frame at `place` replaced by what `change` makes of it.
fn with_frame_at(
  frames: List(BitArray),
  place: Int,
  change: fn(BitArray) -> List(BitArray),
) -> List(BitArray) {
  list.index_map(frames, fn(frame, at) {
    case at == place {
      True -> change(frame)
      False -> [frame]
    }
  })
  |> list.flatten
}

fn without(frames: List(BitArray), place: Int) -> List(BitArray) {
  with_frame_at(frames, place, fn(_) { [] })
}

fn compared(
  recorded recorded: List(BitArray),
  written written: List(BitArray),
  reader reader: wire_replay.Reader,
) -> Result(List(wire_replay.Decoded), wire_replay.Difference) {
  wire_replay.compare_frames(
    recorded: bit_array.concat(recorded),
    written: bit_array.concat(written),
    reader: Some(reader),
  )
}

fn size_of(frames: List(BitArray)) -> Int {
  bit_array.byte_size(bit_array.concat(frames))
}

/// The message re-encoded with `change` made to it.
fn edited(
  body body: BitArray,
  decode decode: fn(BitArray) -> Result(message, error),
  change change: fn(message) -> message,
  encode encode: fn(message) -> Result(BitArray, encoding),
) -> BitArray {
  let assert Ok(message) = decode(body) as "the body reads as its message"
  let assert Ok(changed) = encode(change(message))
    as "the changed message encodes"
  changed
}

/// A frame of a server message the committed session lacks, built as the server
/// builds it (`unit/cast/frame`, `unit/sight/frames`), under the key of `reader`.
fn spell_started_frame(reader: wire_replay.Reader) -> BitArray {
  let started =
    cast_frame.started_frame(start: SpellStarted(
      cast_id: 1,
      spell4_id: 1000,
      root_spell4_id: 1000,
      parent_spell4_id: 0,
      caster_unit_id: 1,
      caster_item_level: 0,
      primary_target_unit_id: 0,
      position: SpellPosition(x: 0, y: 0, z: 0),
      yaw: 0,
      initial_positions: [],
      telegraph_positions: [],
      own_cast: 1,
      creature_activate: 0,
    ))
  support.server_frame(
    id: started.message_id,
    body: started.body,
    cipher: reader.cipher,
  )
}

fn spell_go_frame(reader: wire_replay.Reader) -> BitArray {
  let went =
    cast_frame.went_frame(go: SpellGo(
      cast_id: 1,
      ignore_cooldown: 0,
      destination: SpellPosition(x: 0, y: 0, z: 0),
      targets: [],
      initial_positions: [],
      telegraph_positions: [],
      missiles: [],
      phase: 0,
    ))
  support.server_frame(
    id: went.message_id,
    body: went.body,
    cipher: reader.cipher,
  )
}

fn properties_frame(reader: wire_replay.Reader) -> BitArray {
  let changed =
    sight_frames.properties_changed_frame(unit_id: 1, properties: [
      UnitProperty(property_id: 1, base: 0, value: 0),
    ])
  support.server_frame(
    id: changed.message_id,
    body: changed.body,
    cipher: reader.cipher,
  )
}

/// The message ids of what `compare_frames` listed as tolerated.
fn ids_of(listed: List(wire_replay.Decoded)) -> List(Int) {
  list.map(listed, fn(decoded) {
    case decoded {
      Typed(message_id:, ..) -> message_id
      Changed(..) | Message(..) | Undecoded(..) -> -1
    }
  })
}

pub fn a_frame_the_recording_lacks_that_decodes_as_a_server_message_leaves_the_compare_green_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  // The three frames the sprint step added after the 0x00F1 at world entry.
  let after_interval =
    first_place(recorded, "movement_send_interval", reader) + 1
  let added = [
    spell_started_frame(reader),
    spell_go_frame(reader),
    properties_frame(reader),
  ]
  let written =
    list.flatten([
      list.take(recorded, after_interval),
      added,
      list.drop(recorded, after_interval),
    ])
  let assert Ok(listed) = compared(recorded:, written:, reader:)
    as "frames the recording lacks that decode as server messages are tolerated"
  assert ids_of(listed) == [0x07FF, 0x07F4, 0x093A]
    as "each of the three is listed, in the order written, for a review to see"
}

pub fn a_frame_the_recording_lacks_that_decodes_as_no_server_message_fails_naming_its_id_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  let unknown = 0x0FFF
  assert server_message.decode(unknown, <<1, 2>>)
    == Error(server_message.UnknownMessage(unknown))
    as "no message the server sends has this id"
  let extra =
    support.server_frame(id: unknown, body: <<1, 2>>, cipher: reader.cipher)
  let written =
    list.flatten([list.take(recorded, 3), [extra], list.drop(recorded, 3)])
  assert compared(recorded:, written:, reader:)
    == Error(Difference(
      offset: size_of(list.take(recorded, 3)),
      recorded: Undecoded(<<>>),
      written: Message(
        message_id: unknown,
        name: frame.message_text(message_id: unknown),
        text: "0102",
      ),
    ))
    as "the frame is no message the client reads, so it fails at its offset, naming its id"
}

pub fn a_recorded_frame_the_server_no_longer_writes_fails_naming_its_kind_and_line_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  // (the kind, of which the last frame is dropped: an earlier frame of the kind
  // cannot stand for it, as they are all matched first)
  list.each(["daily_login_update", "chat_zone_named", "item_added"], fn(kind) {
    let written = without(recorded, last_place(recorded, kind, reader))
    let assert Error(Difference(offset:, recorded: missing, written: ended)) =
      compared(recorded:, written:, reader:)
      as { "the server no longer writes a " <> kind <> " the recording holds" }
    assert offset == size_of(written)
      as { kind <> ": the frame is wanted where the written frames end" }
    assert ended == Undecoded(<<>>)
    let assert Typed(kind: named, ..) = missing
    assert named == kind
      as "the failure names the kind of the frame the recording holds"
  })
}

pub fn a_required_field_that_changed_fails_naming_the_message_and_the_field_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  // (the kind, how its first frame changes in one field the client reads, the
  // field the failure names)
  let rows = [
    #(
      "character_list",
      fn(body) {
        edited(
          body:,
          decode: character_list.decode,
          change: fn(message) {
            CharacterList(..message, server_time: message.server_time + 1)
          },
          encode: character_list.encode,
        )
      },
      "server_time",
    ),
    #(
      "enter_world",
      fn(body) {
        edited(
          body:,
          decode: enter_world.decode,
          change: fn(message) {
            EnterWorld(..message, world_id: message.world_id + 1)
          },
          encode: enter_world.encode,
        )
      },
      "world_id",
    ),
    #(
      "unit_create_player",
      fn(body) {
        edited(
          body:,
          decode: unit_create_player.decode,
          change: fn(message) {
            UnitCreatePlayer(
              ..message,
              tail: UnitCreateTail(
                ..message.tail,
                stats: bump_first_stat(message.tail.stats),
              ),
            )
          },
          encode: unit_create_player.encode,
        )
      },
      "tail.value",
    ),
    #(
      "item_added",
      fn(body) {
        edited(
          body:,
          decode: item_added.decode,
          change: fn(message) {
            ItemAdded(
              held_item: HeldItem(
                ..message.held_item,
                item: SharedItem(
                  ..message.held_item.item,
                  durability: message.held_item.item.durability + 1,
                ),
              ),
            )
          },
          encode: item_added.encode,
        )
      },
      "held_item.durability",
    ),
  ]
  list.each(rows, fn(row) {
    let #(kind, change, field) = row
    let place = first_place(recorded, kind, reader)
    let written =
      with_frame_at(recorded, place, fn(frame) {
        [support.re_encoded(written: frame, cipher: reader.cipher, change:)]
      })
    let assert Error(Difference(recorded: said, written: held, ..)) =
      compared(recorded:, written:, reader:)
      as { kind <> ": a field the client reads changed" }
    let assert Changed(
      message_id: _,
      kind: said_kind,
      field: said_field,
      value: was,
    ) = said
    let assert Changed(
      message_id: _,
      kind: held_kind,
      field: held_field,
      value: is,
    ) = held
    assert #(said_kind, said_field, held_kind, held_field)
      == #(kind, field, kind, field)
      as { kind <> ": the failure names the message and the field" }
    assert was != is as { kind <> ": and the two values it holds there" }
  })
}

fn bump_first_stat(stats: List(UnitStat)) -> List(UnitStat) {
  case stats {
    [
      UnitStat(
        stat_id:,
        value: unit_stat_value.Integer(UnitStatInteger(value:)),
      ),
      ..rest
    ] -> [
      UnitStat(
        stat_id:,
        value: unit_stat_value.Integer(UnitStatInteger(value: value + 1)),
      ),
      ..rest
    ]
    [other, ..rest] -> [other, ..bump_first_stat(rest)]
    [] -> panic as "the player's create message holds an integer stat"
  }
}

pub fn a_field_the_client_reads_and_discards_may_change_test() -> Nil {
  use <- owned_test.run(30_000)
  let rule = game_connection.rule_name
  let readers = support.committed_readers(rule:)
  let frames = support.committed_written(rule)
  // (the kind, how its first frame changes in a field the client reads and
  // discards: opcode.0x3.unread_fields, 0x14002167a (the character list's own unread_11),
  // and opcode.0x1bc.unread_values)
  let rows = [
    #("server_hello", fn(body) {
      edited(
        body:,
        decode: server_hello.decode,
        change: fn(message) {
          ServerHello(..message, unread_3: message.unread_3 + 1)
        },
        encode: server_hello.encode,
      )
    }),
    #("character_list", fn(body) {
      edited(
        body:,
        decode: character_list.decode,
        change: fn(message) {
          CharacterList(..message, unread_11: message.unread_11 + 1)
        },
        encode: character_list.encode,
      )
    }),
    #("enter_world", fn(body) {
      edited(
        body:,
        decode: enter_world.decode,
        change: fn(message) {
          EnterWorld(..message, unread_5: message.unread_5 + 1)
        },
        encode: enter_world.encode,
      )
    }),
    #("chat_channel_joined", fn(body) {
      edited(
        body:,
        decode: chat_channel_joined.decode,
        change: fn(message) {
          ChatChannelJoined(..message, unread_4: message.unread_4 + 1)
        },
        encode: chat_channel_joined.encode,
      )
    }),
  ]
  list.each(rows, fn(row) {
    let #(kind, change) = row
    let assert Ok(#(line, frame)) =
      list.find(frames, fn(written) {
        support.kind_of(written.1, readers(written.0)) == kind
      })
      as { "the committed session wrote a " <> kind }
    let reader = readers(line)
    let changed =
      support.re_encoded(written: frame, cipher: reader.cipher, change:)
    assert changed != frame as { kind <> ": the bytes differ" }
    assert compared(recorded: [frame], written: [changed], reader:) == Ok([])
      as { kind <> ": a field the client reads and discards is not compared" }
  })
}

pub fn the_recorded_frames_are_matched_in_their_recorded_order_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  let first = first_place(recorded, "unit_is_player", reader)
  assert support.kind_of(
      list.drop(recorded, first + 1) |> list.first |> result.unwrap(<<>>),
      reader,
    )
    == "reward_properties"
    as "the two frames are neighbours in the recording"
  let written =
    list.flatten(
      list.index_map(recorded, fn(frame, place) {
        case place == first {
          True -> []
          False if place == first + 1 -> [
            frame,
            list.drop(recorded, first) |> list.first |> result.unwrap(<<>>),
          ]
          False -> [frame]
        }
      }),
    )
  let assert Error(Difference(recorded: missing, written: ended, ..)) =
    compared(recorded:, written:, reader:)
    as "the same frames in another order are red"
  let assert Typed(kind:, ..) = missing
  assert kind == "reward_properties"
    as "the frame wanted second is not found after the one wanted first"
  assert ended == Undecoded(<<>>)
}

pub fn a_changed_frame_beside_an_added_frame_names_the_changed_field_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  let place = first_place(recorded, "character_list", reader)
  let change = fn(body) {
    edited(
      body:,
      decode: character_list.decode,
      change: fn(message) {
        CharacterList(..message, server_time: message.server_time + 1)
      },
      encode: character_list.encode,
    )
  }
  let written =
    with_frame_at(recorded, place, fn(frame) {
      [
        support.re_encoded(written: frame, cipher: reader.cipher, change:),
        spell_started_frame(reader),
      ]
    })
  let assert Error(Difference(recorded: said, ..)) =
    compared(recorded:, written:, reader:)
    as "a changed frame is red, though a frame is added beside it"
  let assert Changed(kind:, field:, ..) = said
  assert #(kind, field) == #("character_list", "server_time")
    as "it reads as a change of the field, not as a missing frame"
}

/// What the live wait makes of the frames written after each read of the socket:
/// the frames of `reads`, each list being the frames one read brought, are
/// matched against `wanted` as `settle_frames` matches them, the frames of all
/// the reads so far being held.
fn after_each_read(
  wanted wanted: List(BitArray),
  reads reads: List(List(BitArray)),
  reader reader: wire_replay.Reader,
) -> List(Result(List(BitArray), Difference)) {
  let #(_, _, verdicts) =
    list.fold(reads, #([], 0, []), fn(state, read) {
      let #(held, offset, verdicts) = state
      let written =
        list.map(read, fn(bytes) { wire_replay.Written(offset:, bytes:) })
      let held = list.append(held, written)
      let verdict =
        wire_replay.match_frames(wanted:, written: held, reader: Some(reader))
        |> result.map(fn(matched) { matched.wanted })
      #(held, offset + size_of(read), list.append(verdicts, [verdict]))
    })
  verdicts
}

/// What a verdict of the live wait is, as far as these tests tell.
type Verdict {
  /// The wait ends naming the kind and the field of a changed frame.
  NamesChange(kind: String, field: String)
  /// The wait ends at a difference that is no changed field.
  OtherDifference
  /// The wait goes on for this many frames.
  StillWaiting(frames: Int)
}

fn verdict_of(verdict: Result(List(BitArray), Difference)) -> Verdict {
  case verdict {
    Error(Difference(recorded: Changed(kind:, field:, ..), ..)) ->
      NamesChange(kind:, field:)
    Error(Difference(..)) -> OtherDifference
    Ok(still_wanted) -> StillWaiting(frames: list.length(still_wanted))
  }
}

pub fn the_same_written_frames_give_the_same_verdict_however_the_reads_cut_them_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  let place = first_place(recorded, "character_list", reader)
  let assert Ok(wanted) = list.drop(recorded, place) |> list.first
  let changed_copy =
    support.re_encoded(written: wanted, cipher: reader.cipher, change: fn(body) {
      edited(
        body:,
        decode: character_list.decode,
        change: fn(message) {
          CharacterList(..message, server_time: message.server_time + 1)
        },
        encode: character_list.encode,
      )
    })
  let named = NamesChange(kind: "character_list", field: "server_time")
  // The server writes a character_list that differs in a required field, then
  // the recorded one: in two reads, or in one.
  assert list.map(
      after_each_read(
        wanted: [wanted],
        reads: [[changed_copy], [wanted]],
        reader:,
      ),
      verdict_of,
    )
    == [named, named]
    as "each read names the change, so the first read does not differ from the whole"
  assert list.map(
      after_each_read(
        wanted: [wanted],
        reads: [[changed_copy, wanted]],
        reader:,
      ),
      verdict_of,
    )
    == [named]
    as "the two frames in one read give the verdict the two reads give"
}

pub fn a_live_wait_for_a_kind_the_recording_repeats_ends_naming_the_changed_field_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  let assert [first, second, ..] = places_of(recorded, "item_added", reader)
  let assert Ok(first_frame) = list.drop(recorded, first) |> list.first
  let assert Ok(second_frame) = list.drop(recorded, second) |> list.first
  let changed_first =
    support.re_encoded(
      written: first_frame,
      cipher: reader.cipher,
      change: fn(body) {
        edited(
          body:,
          decode: item_added.decode,
          change: fn(message) {
            ItemAdded(
              held_item: HeldItem(
                ..message.held_item,
                item: SharedItem(
                  ..message.held_item.item,
                  durability: message.held_item.item.durability + 1,
                ),
              ),
            )
          },
          encode: item_added.encode,
        )
      },
    )
  assert list.map(
      after_each_read(
        wanted: [first_frame, second_frame],
        reads: [[changed_first]],
        reader:,
      ),
      verdict_of,
    )
    == [NamesChange(kind: "item_added", field: "held_item.durability")]
    as "a wait for a recorded frame whose kind is wanted again ends at the changed frame, not at the wait's bound"
}

pub fn a_frame_after_the_session_key_read_is_decoded_under_the_session_key_test() -> Nil {
  use <- owned_test.run(60_000)
  let rule = game_connection.rule_name
  let hello = support.committed_hello_line()
  let readers = support.committed_readers(rule:)
  let frames = support.committed_written(rule)
  let read =
    list.map(frames, fn(written) {
      #(written.0, wire_replay.frame_read(written.1, readers(written.0)))
    })
  let enveloped =
    list.filter(read, fn(frame) {
      case frame.1 {
        Message(message_id: 0x0001, ..) -> False
        _ -> True
      }
    })
  assert list.length(enveloped) == 68
    as "the game connection wrote 68 enveloped frames"
  assert list.filter(enveloped, fn(frame) {
      case frame.1 {
        Typed(..) -> False
        _ -> True
      }
    })
    == []
    as "each decodes as a server message, none is undecodable"
  assert list.any(enveloped, fn(frame) { frame.0 < hello })
    && list.any(enveloped, fn(frame) { frame.0 > hello })
    as "frames on both sides of the client's 0x058F are among them"
  let assert Ok(#(line, after)) =
    list.find(frames, fn(written) { written.0 > hello })
    as "a frame comes after the client's 0x058F"
  assert support.kind_of(after, readers(hello - 1))
    != support.kind_of(after, readers(line))
    as "read under the base key it is not what it is under the session key"
}

pub fn bare_frames_are_still_compared_byte_for_byte_in_their_order_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(recorded, reader) = entry()
  let pongs = places_of(recorded, "0x0001", reader)
  assert list.length(pongs) > 3 as "the session holds pongs after the 0x058F"
  let assert [first, second, ..] = pongs
  let at = fn(place) {
    let assert [frame, ..] = list.drop(recorded, place)
    frame
  }
  // The pongs are compared as bytes while the frames between them are compared
  // by what the client reads: a field it discards, changed in one of those
  // frames, leaves the stream green with every pong as recorded.
  let joined = first_place(recorded, "chat_channel_joined", reader)
  let with_a_discarded_field_changed =
    with_frame_at(recorded, joined, fn(frame) {
      [
        support.re_encoded(
          written: frame,
          cipher: reader.cipher,
          change: fn(body) {
            edited(
              body:,
              decode: chat_channel_joined.decode,
              change: fn(message) {
                ChatChannelJoined(..message, unread_4: message.unread_4 + 1)
              },
              encode: chat_channel_joined.encode,
            )
          },
        ),
      ]
    })
  assert compared(recorded:, written: with_a_discarded_field_changed, reader:)
    == Ok([])
    as "the pongs are as recorded, and a discarded field is not compared"
  let assert Ok(head) =
    bit_array.slice(at(second), 0, bit_array.byte_size(at(second)) - 1)
  let changed_pong = <<head:bits, 0xFF>>
  let written = with_frame_at(recorded, second, fn(_) { [changed_pong] })
  let assert Error(Difference(
    recorded: Message(message_id: 1, text: was, ..),
    written: Message(message_id: 1, text: is, ..),
    ..,
  )) = compared(recorded:, written:, reader:)
    as "a pong with another number is red, as its bytes are compared"
  assert was != is
  let swapped =
    with_frame_at(
      with_frame_at(recorded, first, fn(_) { [at(second)] }),
      second,
      fn(_) { [at(first)] },
    )
  assert result.is_error(compared(recorded:, written: swapped, reader:))
    as "two pongs in the other order are red"
}

// ---- the plan ----

pub fn the_plan_of_a_session_connects_waits_sends_expects_and_closes_in_sequence_order_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let read = command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)
  assert wire_replay.plan(support.load(folder))
    == [
      Connect(support.rule_recording_file()),
      AwaitTaken(support.rule_recording_file(), 1, 1, Accepted),
      AwaitTaken(support.rule_recording_file(), 2, 1, Read(read)),
      Send(support.rule_recording_file(), 2, read),
      Expect(support.rule_recording_file(), 3, record(replay_rule.echoed, 7)),
      AwaitTaken(support.rule_recording_file(), 4, 2, PeerClosed),
      CloseClientSocket(support.rule_recording_file(), 4),
      AwaitEnd(support.rule_recording_file(), 5, Client),
    ]
    as "a connect before the accepted line; a read waits for the inputs before it, then sends; a write is expected; the client's close waits, then closes; the end is awaited"
}

pub fn a_connect_comes_before_its_accepted_line_and_connects_stay_in_accept_order_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The connection of ordinal 1 (file 1) has its accepted line after the one of
  // ordinal 2 (file 0): both connects come before the first accepted line, the
  // connect of ordinal 1 first.
  support.write(
    folder:,
    connections: [
      support.Planted(rule: "replay_rule", seed: support.seed(1), ordinal: 2),
      support.Planted(rule: "replay_rule", seed: support.seed(2), ordinal: 1),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(1, support.now_at(2), Accepted),
      support.In(0, support.now_at(3), PeerClosed),
      support.Closed(0, Client),
      support.In(1, support.now_at(4), PeerClosed),
      support.Closed(1, Client),
    ],
  )
  let zero = "replay_rule-0.jsonl"
  let one = "replay_rule-1.jsonl"
  let assert [first, second, third, ..] = wire_replay.plan(support.load(folder))
    as "a plan"
  assert first == Connect(one) && second == Connect(zero)
    as "the connect of ordinal 1 first"
  assert third == AwaitTaken(zero, 1, 1, Accepted)
    as "then the first accepted line in sequence order"
}

// ---- comparing and reading bytes ----

pub fn two_streams_that_differ_say_where_and_what_each_holds_there_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(recorded) = frame.encode(0x0117, <<1, 2, 3>>)
  let assert Ok(written) = frame.encode(0x0117, <<1, 9, 3>>)
  assert wire_replay.compare(recorded, recorded) == Ok(Nil)
  assert wire_replay.compare(recorded, written)
    == Error(Difference(
      offset: 7,
      recorded: Message(message_id: 0x0117, name: "0x0117", text: "010203"),
      written: Message(message_id: 0x0117, name: "0x0117", text: "010903"),
    ))
    as "the frame is 4 bytes of length and 2 of id, so the second body byte is at offset 7; each side's frame is read with the codec: its id and its body in hex"
}

pub fn a_stream_that_ends_before_the_other_has_no_message_where_it_stopped_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(recorded) = frame.encode(0x0117, <<1, 2, 3>>)
  let assert <<cut:bytes-size(8), _:bytes>> = recorded
  assert wire_replay.compare(recorded, cut)
    == Error(Difference(
      offset: 8,
      recorded: Message(message_id: 0x0117, name: "0x0117", text: "010203"),
      written: Undecoded(<<>>),
    ))
    as "the written stream ends at offset 8"
}

pub fn bytes_that_are_no_whole_frame_stay_bytes_test() -> Nil {
  use <- owned_test.run(30_000)
  assert wire_replay.decode(<<1, 2, 3>>) == Undecoded(<<1, 2, 3>>)
    as "no whole frame, so no message is read"
}

// ---- refusals ----

fn two_connections_with_a_gap(
  gap_ms: Int,
) -> #(List(support.Planted), List(support.Step)) {
  #(
    [
      support.Planted(rule: "replay_rule", seed: support.seed(1), ordinal: 1),
      support.Planted(rule: "replay_rule", seed: support.seed(2), ordinal: 2),
    ],
    [
      support.In(0, support.now_at(1000), Accepted),
      support.In(
        0,
        support.now_at(2000),
        Read(command(letter: replay_rule.echo_command, n: 1, milliseconds: 0)),
      ),
      support.Out(0, record(replay_rule.echoed, 1)),
      support.In(1, support.now_at(2000 + gap_ms), Accepted),
      support.In(0, support.now_at(2001 + gap_ms), PeerClosed),
      support.Closed(0, Client),
      support.In(1, support.now_at(2002 + gap_ms), PeerClosed),
      support.Closed(1, Client),
    ],
  )
}

pub fn a_recording_whose_client_build_or_tables_differ_is_refused_with_its_reason_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let session = support.load(folder)
  assert wire_replay.refuse_stale(session, 16_042, None) == Ok(Nil)
    as "the build the recording was made on"
  assert wire_replay.refuse_stale(session, 16_043, None)
    == Error(wire_replay.ClientBuildDiffers(
      connection: support.rule_recording_file(),
      recorded: 16_042,
      current: 16_043,
    ))
  assert wire_replay.refuse_stale(session, 16_042, Some("C3D4")) == Ok(Nil)
    as "a header with no digest is of a rule that reads no table, so the tables do not matter to it"
  let reading_tables = recorded_with_tables_digest(session, "A1B2")
  assert wire_replay.refuse_stale(reading_tables, 16_042, Some("A1B2"))
    == Ok(Nil)
    as "the tables the recording was made on"
  assert wire_replay.refuse_stale(reading_tables, 16_042, Some("C3D4"))
    == Error(wire_replay.TablesDiffer(
      connection: support.rule_recording_file(),
      recorded: Some("A1B2"),
      current: Some("C3D4"),
    ))
}

/// The session with every connection's header changed by `change`.
fn recorded_with_header(
  session: wire_replay.Session,
  change: fn(wire_recording.Header) -> wire_recording.Header,
) -> wire_replay.Session {
  wire_replay.Session(
    ..session,
    connections: list.map(session.connections, fn(connection) {
      let recording = connection.recording
      wire_replay.Connection(
        ..connection,
        recording: wire_recording.Recording(
          ..recording,
          header: change(recording.header),
        ),
      )
    }),
  )
}

/// The session with the digest of the game table files in each connection's
/// header.
fn recorded_with_tables_digest(
  session: wire_replay.Session,
  digest: String,
) -> wire_replay.Session {
  recorded_with_header(session, fn(header) {
    wire_recording.Header(..header, tables_digest: Some(digest))
  })
}

/// The digest of a read of the localized text table alone from a folder that
/// holds it and a Class table with this id.
fn digest_with_a_class_table_of(class_id: Int) -> String {
  planted_table.digest_of_read(
    [
      planted_table.file(schema: localized_text.schema, rows: [
        planted_table.row(localized_text.schema, [#("ID", Integer(1))]),
      ]),
      planted_table.file(schema: class.schema, rows: [
        planted_table.row(class.schema, [#("ID", Integer(class_id))]),
      ]),
    ],
    [localized_text.entry()],
  )
}

pub fn a_changed_byte_in_a_table_file_the_server_does_not_load_refuses_the_replay_as_tables_differ_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let recorded_on = digest_with_a_class_table_of(9)
  let session = recorded_with_tables_digest(support.load(folder), recorded_on)
  assert wire_replay.refuse_stale(session, 16_042, Some(recorded_on)) == Ok(Nil)
    as "the same client files"
  let now = digest_with_a_class_table_of(10)
  assert wire_replay.refuse_stale(session, 16_042, Some(now))
    == Error(wire_replay.TablesDiffer(
      connection: support.rule_recording_file(),
      recorded: Some(recorded_on),
      current: Some(now),
    ))
    as "the read names only LocalizedText, and the Class file beside it differs in one byte: the replay is of other client files, so it is told to record again"
}

const recorded_sha =
  "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

const other_sha =
  "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"

fn recorded_manifest() -> Manifest {
  Manifest(
    spawn_sha256: recorded_sha,
    spawn_rows: 77_794,
    rows_sha256: recorded_sha,
    routes_sha256: recorded_sha,
    ground_sha256: recorded_sha,
  )
}

/// The session with `manifest` in each connection's header.
fn recorded_with_content(
  session: wire_replay.Session,
  manifest: Manifest,
) -> wire_replay.Session {
  recorded_with_header(session, fn(header) {
    wire_recording.Header(..header, content: Some(manifest))
  })
}

fn written_session(folder: String) -> wire_replay.Session {
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  support.load(folder)
}

pub fn a_manifest_session_is_refused_when_the_world_data_folder_is_not_set_naming_the_variable_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session =
    recorded_with_content(written_session(folder), recorded_manifest())
  assert wire_replay.refuse_unset_content(
      session,
      world_data: None,
      terrain: Some("/ground"),
    )
    == Error(wire_replay.ContentFolderNotSet(variable: "GENESIS_WORLD_DATA"))
    as "the replay loads the world database from the folder the variable names"
  assert wire_replay.refuse_unset_content(
      session,
      world_data: Some("/world"),
      terrain: Some("/ground"),
    )
    == Ok(Nil)
    as "both folders named"
}

pub fn a_manifest_session_is_refused_when_the_ground_folder_is_not_set_naming_the_variable_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session =
    recorded_with_content(written_session(folder), recorded_manifest())
  assert wire_replay.refuse_unset_content(
      session,
      world_data: Some("/world"),
      terrain: None,
    )
    == Error(wire_replay.ContentFolderNotSet(variable: "GENESIS_TERRAIN_DIR"))
    as "the replay's load reads the ground from the folder the variable names"
}

pub fn a_manifest_session_is_refused_when_the_spawn_file_digest_differs_from_the_headers_naming_both_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session =
    recorded_with_content(written_session(folder), recorded_manifest())
  assert wire_replay.refuse_other_content(
      session,
      loaded: Manifest(..recorded_manifest(), spawn_sha256: other_sha),
    )
    == Error(wire_replay.ContentDiffers(
      connection: support.rule_recording_file(),
      part: wire_replay.SpawnFileDigest,
      recorded: recorded_sha,
      current: other_sha,
    ))
    as "the world database the replay imports is another file than the sitting ran over"
  assert wire_replay.refuse_other_content(
      session,
      loaded: Manifest(..recorded_manifest(), rows_sha256: other_sha),
    )
    == Error(wire_replay.ContentDiffers(
      connection: support.rule_recording_file(),
      part: wire_replay.SpawnRowsDigest,
      recorded: recorded_sha,
      current: other_sha,
    ))
    as "the spawn rows the replay's load read are not the rows the sitting's did"
  assert wire_replay.refuse_other_content(
      session,
      loaded: Manifest(..recorded_manifest(), routes_sha256: other_sha),
    )
    == Error(wire_replay.ContentDiffers(
      connection: support.rule_recording_file(),
      part: wire_replay.RouteRowsDigest,
      recorded: recorded_sha,
      current: other_sha,
    ))
    as "the route rows the replay's load read are not the routes the sitting's creatures walked"
}

pub fn a_manifest_session_is_refused_when_the_spawn_row_count_differs_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session =
    recorded_with_content(written_session(folder), recorded_manifest())
  assert wire_replay.refuse_other_content(
      session,
      loaded: Manifest(..recorded_manifest(), spawn_rows: 77_795),
    )
    == Error(wire_replay.ContentDiffers(
      connection: support.rule_recording_file(),
      part: wire_replay.SpawnRowCount,
      recorded: "77794",
      current: "77795",
    ))
}

pub fn a_manifest_session_is_refused_when_the_ground_digest_differs_naming_both_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session =
    recorded_with_content(written_session(folder), recorded_manifest())
  assert wire_replay.refuse_other_content(
      session,
      loaded: Manifest(..recorded_manifest(), ground_sha256: other_sha),
    )
    == Error(wire_replay.ContentDiffers(
      connection: support.rule_recording_file(),
      part: wire_replay.GroundDigest,
      recorded: recorded_sha,
      current: other_sha,
    ))
    as "the ground files the replay's load read are not the files the sitting's did"
}

pub fn a_session_without_a_manifest_is_not_refused_for_content_and_replays_as_before_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session = written_session(folder)
  assert wire_replay.recorded_content(session) == None
    as "a header with no manifest holds none"
  assert wire_replay.refuse_unset_content(
      session,
      world_data: None,
      terrain: None,
    )
    == Ok(Nil)
    as "no folder is needed to replay a session recorded before the manifest"
  assert wire_replay.refuse_other_content(session, loaded: recorded_manifest())
    == Ok(Nil)
    as "and no content is compared"
  let with_manifest = recorded_with_content(session, recorded_manifest())
  assert wire_replay.refuse_unset_content(
      with_manifest,
      world_data: None,
      terrain: None,
    )
    != Ok(Nil)
    as "the same call refuses a session that holds a manifest, so the legacy session's pass is the rule's, not a call that never refuses"
}

pub fn a_manifest_the_replay_loaded_equal_to_the_headers_is_accepted_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let session =
    recorded_with_content(written_session(folder), recorded_manifest())
  assert wire_replay.recorded_content(session) == Some(recorded_manifest())
  assert wire_replay.refuse_other_content(session, loaded: recorded_manifest())
    == Ok(Nil)
    as "the content the sitting ran over, loaded again"
}

pub fn a_recording_without_its_closing_line_is_reported_as_cut_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
  ])
  assert wire_replay.load(folder)
    == Error(wire_replay.Unreadable(
      connection: support.rule_recording_file(),
      failure: wire_recording.Cut(lines: 2),
    ))
    as "the header and the accepted line are whole, and no closing line follows"
}

pub fn a_folder_with_no_fixture_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let assert Ok(Nil) = simplifile.delete(folder <> "/fixture.sql")
    as "the fixture was removed"
  assert wire_replay.load(folder)
    == Error(wire_replay.NoFixture(path: folder <> "/fixture.sql"))
}

pub fn a_recording_holding_an_ask_that_timed_out_is_refused_saying_which_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Answered(outcome: NoAnswerInTime)),
    support.Closed(0, Client),
  ])
  assert wire_replay.refuse_unreproducible(support.load(folder), 60_000)
    == Error(wire_replay.AskTimedOut(
      connection: support.rule_recording_file(),
      line: 2,
    ))
    as "whether the asked process would have answered in time is a matter of time, which a replay cannot bring about"
}

pub fn a_hand_off_key_that_outlived_its_lifetime_between_two_connections_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(connections, steps) = two_connections_with_a_gap(61_000)
  support.write(folder: folder <> "/long", connections:, steps:)
  assert wire_replay.refuse_unreproducible(
      support.load(folder <> "/long"),
      60_000,
    )
    == Error(wire_replay.HandOffKeyExpired(
      earlier: "replay_rule-0.jsonl",
      later: "replay_rule-1.jsonl",
      gap_ms: 61_000,
      lifetime_ms: 60_000,
    ))
    as "the second connection came 61 s after the first one's last read, and a key lives 60 s"
  let #(connections, steps) = two_connections_with_a_gap(59_000)
  support.write(folder: folder <> "/short", connections:, steps:)
  assert wire_replay.refuse_unreproducible(
      support.load(folder <> "/short"),
      60_000,
    )
    == Ok(Nil)
    as "59 s is within the lifetime"
}

// ---- the tree under replay ----

// Whole server: an ask's own deadline runs on a real connection's shell beside a gate process that ignores it
pub fn an_ask_nobody_answers_ends_at_its_own_deadline_and_the_replay_fails_where_the_recording_had_an_answer_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let gate = process.new_name("replay_gate")
  // The ask waits 200 ms for a gate that ignores it. The recording holds an
  // answer, the echo of 0 (code 0): the replay's outcome is NoAnswerInTime
  // (code 2), whose record differs at its code byte.
  let ignoring = <<0x49, 1, 200:16>>
  support.write(
    folder:,
    connections: [
      support.Planted(rule: "asking_rule", seed: support.seed(1), ordinal: 1),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(ignoring)),
      support.Out(0, <<asking_rule.asked, 1, 0, 0, 202:64>>),
      support.In(0, support.now_at(3), Answered(outcome: wire_recording.Answer)),
      support.Out(0, <<
        asking_rule.outcome,
        1,
        asking_rule.code_echoed,
        0,
        3:64,
      >>),
      support.In(0, support.now_at(4), PeerClosed),
      support.Closed(0, Client),
    ],
  )
  let assert Error(Differs(line: 5, difference:, ..)) =
    support.run_with(
      folder:,
      rule: asking_rule.rule(),
      directory: ask_support.directory(
        gate:,
        store: None,
        sent: ask_support.unreported,
      ),
      with: fn(builder) {
        supervisor.add(
          builder,
          ask_support.gate(
            name: gate,
            shutdown_ms: 1000,
            time: driven_time.new(),
          ),
        )
      },
    )
    as "the replay fails where the recording had an answer"
  assert difference.offset == 14
    as "the 12 bytes of the ask's record, then the letter and the ask's number: the code is the third byte of the record"
}

// Whole server: a gate process that crashes on the first ask and the one its supervisor starts for the second are real processes beside a real connection's shell
pub fn a_service_that_crashes_is_restarted_as_live_and_the_replay_fails_only_if_the_bytes_differ_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let gate = process.new_name("replay_gate")
  // The gate crashes on the first ask (code 3, the target ended before it
  // answered). Its supervisor starts another, which answers the second ask (code
  // 0, the echo of 5): a gate that was never restarted would give code 1, no
  // process running.
  support.write(
    folder:,
    connections: [
      support.Planted(rule: "asking_rule", seed: support.seed(1), ordinal: 1),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(<<0x43, 1, 500:16>>)),
      support.Out(0, <<asking_rule.asked, 1, 0, 0, 502:64>>),
      support.In(
        0,
        support.now_at(3),
        Answered(outcome: wire_recording.EndedBeforeAnswer),
      ),
      support.Out(0, <<
        asking_rule.outcome,
        1,
        asking_rule.code_ended_before_answer,
        0,
        3:64,
      >>),
      support.In(0, support.now_at(4), Read(<<0x45, 5, 500:16>>)),
      support.Out(0, <<asking_rule.asked, 2, 0, 0, 504:64>>),
      support.In(0, support.now_at(5), Answered(outcome: wire_recording.Answer)),
      support.Out(0, <<
        asking_rule.outcome,
        2,
        asking_rule.code_echoed,
        5,
        5:64,
      >>),
      support.In(0, support.now_at(6), PeerClosed),
      support.Closed(0, Client),
    ],
  )
  let before = process.named(gate)
  assert before == Error(Nil)
  let reached = process.new_subject()
  // The second ask is sent once the test has seen another process hold the gate's
  // name: timer 99 is no timer of the rule, and the client's wait for it holds
  // the second read back.
  let held_back = fn(session) {
    list.flat_map(wire_replay.plan(session), fn(action) {
      case action {
        Send(connection:, line: 6, ..) -> [Fire(connection, 6, 99), action]
        Send(..)
        | Connect(..)
        | AwaitTaken(..)
        | Fire(..)
        | CloseClientSocket(..)
        | Expect(..)
        | AwaitEnd(..) -> [action]
      }
    })
  }
  let #(result, _logged) =
    support.run_scripted(
      folder:,
      rule: asking_rule.rule(),
      directory: ask_support.directory(gate:, store: None, sent: fn(sent) {
        process.send(reached, sent)
      }),
      with: fn(builder) {
        supervisor.add(
          builder,
          ask_support.gate(
            name: gate,
            shutdown_ms: 1000,
            time: driven_time.new(),
          ),
        )
      },
      actions: held_back,
      scripts: fn(replay) { replay.scripts },
      after_start: fn(_server, replay) {
        let assert Ok(crashing) = process.named(gate) as "the gate is running"
        let table = process.named_subject(replay.table.name)
        let _releaser =
          process.spawn(fn() {
            let _restarted =
              ask_support.await_new_pid(name: gate, not: crashing)
            replay_table.timer_started(
              table:,
              connection: "asking_rule-0.jsonl",
              timer: 99,
              started: replay_table.Started(
                subject: process.new_subject(),
                reference: reference.new(),
              ),
            )
          })
        Nil
      },
    )
  assert result == Ok(Nil)
    as "the crash is the outcome the recording holds, and the second ask is answered as it was"
  let assert service.ToService(first) =
    open_wait.received(from: reached, what: "the first ask to reach the gate")
    as "the first ask reached the gate"
  let assert service.ToService(second) =
    open_wait.received(from: reached, what: "the second ask to reach a gate")
    as "the second ask reached a gate"
  assert first != second
    as "a process other than the one that crashed answered the second ask"
}

// Whole server: two replays at once each hold their own scripts, timers, listener and database, which only started listeners show
pub fn two_replays_at_once_share_no_state_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder: folder <> "/a",
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let #(connections, steps) = script_rule_session()
  support.write(folder: folder <> "/b", connections:, steps:)
  let results = process.new_subject()
  let _runner =
    process.spawn(fn() {
      process.send(results, #(
        "a",
        support.run(folder: folder <> "/a", rule: replay_rule.rule()),
      ))
    })
  let _runner =
    process.spawn(fn() {
      process.send(results, #(
        "b",
        support.run(folder: folder <> "/b", rule: script_rule.rule()),
      ))
    })
  let first = open_wait.received(from: results, what: "a replay to end")
  let second =
    open_wait.received(from: results, what: "the other replay to end")
  assert list.sort([first, second], fn(x, y) { string.compare(x.0, y.0) })
    == [#("a", Ok(Nil)), #("b", Ok(Nil))]
    as "each replay had its own scripts, timers, listener and database"
}

// Whole server: a recording replays through a started listener against a rule whose state type gained a variant
pub fn a_session_replays_against_a_rule_whose_internal_types_changed_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  assert support.run(folder:, rule: replay_rule.rule()) == Ok(Nil)
    as "the rule as it stands"
  assert support.run(folder:, rule: replay_rule_planted.rule()) == Ok(Nil)
    as "the same rule with a new variant in its state type, and its recording as it was written"
}

// ---- what the replay client keeps and bounds ----

// Whole server: the order in which a real socket holds the server's two records and the client's next send is the replay's, so it shows only over a real socket
pub fn a_write_that_arrives_before_the_read_it_follows_is_kept_for_its_own_expect_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let echoes = <<
    command(letter: replay_rule.echo_command, n: 1, milliseconds: 0):bits,
    command(letter: replay_rule.echo_command, n: 2, milliseconds: 0):bits,
  >>
  let first = command(letter: replay_rule.cancel_command, n: 1, milliseconds: 0)
  let second =
    command(letter: replay_rule.cancel_command, n: 2, milliseconds: 0)
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(echoes)),
    support.Out(0, record(replay_rule.echoed, 1)),
    support.Out(0, record(replay_rule.echoed, 2)),
    support.In(0, support.now_at(3), Read(first)),
    support.In(0, support.now_at(4), Read(second)),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ])
  // The client sends the first cancel after the shell has taken the echoes, and
  // waits for the shell to take it: the step that wrote both records is over, so
  // both are in the client's socket when `Expect` reads, and the second record
  // is kept for the `Expect` after the next send.
  let actions = [
    Connect(support.rule_recording_file()),
    AwaitTaken(support.rule_recording_file(), 1, 1, Accepted),
    AwaitTaken(support.rule_recording_file(), 2, 1, Read(echoes)),
    Send(support.rule_recording_file(), 2, echoes),
    AwaitTaken(support.rule_recording_file(), 5, 2, Read(first)),
    Send(support.rule_recording_file(), 5, first),
    AwaitTaken(support.rule_recording_file(), 6, 3, Read(second)),
    Expect(support.rule_recording_file(), 3, record(replay_rule.echoed, 1)),
    Send(support.rule_recording_file(), 6, second),
    Expect(support.rule_recording_file(), 4, record(replay_rule.echoed, 2)),
    AwaitTaken(support.rule_recording_file(), 7, 4, PeerClosed),
    CloseClientSocket(support.rule_recording_file(), 7),
    AwaitEnd(support.rule_recording_file(), 8, Client),
  ]
  assert support.run_actions(
      folder:,
      rule: replay_rule.rule(),
      actions: fn(_session) { actions },
    ).0
    == Ok(Nil)
    as "a record the server wrote before the client's next send is the next expected write, not an unexpected one"
}

pub fn a_recording_of_a_shutdown_is_refused_before_it_is_played_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder: folder <> "/stopping",
    connections: support.one_connection(),
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), wire_recording.Stopping),
      support.Closed(0, Server),
    ],
  )
  assert result.is_error(wire_replay.refuse_unreproducible(
    support.load(folder <> "/stopping"),
    60_000,
  ))
    as "a replay cannot make the tree send the exit that is a connection's Stopping"
  support.write(
    folder: folder <> "/ask",
    connections: support.one_connection(),
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(
        0,
        support.now_at(2),
        Answered(outcome: wire_recording.StoppedWaiting),
      ),
      support.Closed(0, Server),
    ],
  )
  assert result.is_error(wire_replay.refuse_unreproducible(
    support.load(folder <> "/ask"),
    60_000,
  ))
    as "nor stop the tree while an ask waits"
}

// Whole server: a real shell that took the client's close and then waits on a process that never answers stays open, shown by the replay's 5 s wait
pub fn a_shell_that_takes_the_clients_close_and_stays_open_fails_the_replay_after_5_s_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: [
      support.Planted(rule: "lingering_rule", seed: support.seed(1), ordinal: 1),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), PeerClosed),
      support.Closed(0, Client),
    ],
  )
  // The rule asks when the client closes, and the process asked never answers:
  // the shell has taken the close, and does not end.
  let silent = process.spawn_unlinked(process.sleep_forever)
  assert support.run_giving_up_with(
      folder:,
      rule: lingering_rule.rule(),
      directory: fn(_request, _deadline, _reply) {
        Ok(service.ToService(silent))
      },
      with: fn(builder) { builder },
    )
    != Ok(Nil)
    as "the recording says the connection ended, and its shell never did"
}

// Whole server: a started listener's end ends its real connections, and the restarted listener must be handed no script again, which only a listener killed under a replay shows
pub fn a_listener_killed_under_replay_ends_its_connections_and_the_replay_fails_naming_the_connection_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let replays = process.new_subject()
  // The client waits for timer 99, which is no timer of the rule, before it
  // sends the echo: the killer starts it once the listener is gone.
  let held_back = fn(session) {
    list.flat_map(wire_replay.plan(session), fn(action) {
      case action {
        Send(connection:, line: 2, ..) -> [Fire(connection, 2, 99), action]
        Send(..)
        | Connect(..)
        | AwaitTaken(..)
        | Fire(..)
        | CloseClientSocket(..)
        | Expect(..)
        | AwaitEnd(..) -> [action]
      }
    })
  }
  let #(result, _logged) =
    support.run_scripted(
      folder:,
      rule: replay_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) { builder },
      actions: held_back,
      scripts: fn(replay) { replay.scripts },
      after_start: fn(server, replay) {
        process.send(replays, replay)
        let assert [listener] =
          supervisor_children.in_start_order(server.supervisor)
          as "the tree holds the listener"
        let assert Ok(progress) =
          dict.get(replay.progress, support.rule_recording_file())
          as "the session's one connection has a progress"
        let table = process.named_subject(replay.table.name)
        let _killer =
          process.spawn(fn() {
            event_wait.until("the shell took the accept", fn() {
              wire_replay.taken(progress) >= 1
            })
            let assert [shell] = ask_support.connections(server)
              as "the connection is open"
            process.kill(listener)
            let _ended =
              ask_support.ended(
                watched: process.monitor(shell),
                what: "the connection's shell ended",
              )
            replay_table.timer_started(
              table:,
              connection: support.rule_recording_file(),
              timer: 99,
              started: replay_table.Started(
                subject: process.new_subject(),
                reference: reference.new(),
              ),
            )
          })
        Nil
      },
    )
  case result {
    Error(EndedEarly(connection:, ..))
    | Error(TookOutOfOrder(connection:, ..)) -> {
      assert connection == support.rule_recording_file()
        as "the failure names the connection the listener's end cut off"
    }
    Ok(Nil) -> panic as "the connection ended where the recording goes on"
    Error(Refused(..))
    | Error(FixtureFailed(..))
    | Error(NotConnected(..))
    | Error(Differs(..))
    | Error(Silent(..))
    | Error(Unexpected(..))
    | Error(NeverTaken(..))
    | Error(TimerNeverStarted(..))
    | Error(TookUnrecordedInput(..))
    | Error(StillOpen(..))
    | Error(wire_replay.TookAmbiguousInput(..))
    | Error(wire_replay.TimerIdShared(..))
    | Error(wire_replay.TookAnotherShellsLine(..))
    | Error(wire_replay.WorkNeverEnded(..))
    | Error(TableLost) ->
      panic as "the replay failed some other way than by the connection ending"
  }
  let replay =
    already_there.message(
      replays,
      because: "after_start sends it in the test process, before the replay plays",
    )
  assert replay.scripts() == Error(Nil)
    as "the restarted listener is handed no script again: each recorded connection had its one"
}

pub fn the_message_at_a_difference_is_the_one_that_holds_its_offset_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(first) = frame.encode(0x0117, <<1, 2, 3>>)
  let assert Ok(second) = frame.encode(0x0118, <<4, 5, 6>>)
  let assert Ok(changed) = frame.encode(0x0118, <<4, 9, 6>>)
  assert wire_replay.compare(<<first:bits, second:bits>>, <<
      first:bits,
      changed:bits,
    >>)
    == Error(Difference(
      offset: 16,
      recorded: Message(message_id: 0x0118, name: "0x0118", text: "040506"),
      written: Message(message_id: 0x0118, name: "0x0118", text: "040906"),
    ))
    as "the first message is 9 bytes, so the second body's second byte is at offset 9 + 7: each side shows the second message, not the first"
}

// ---- a player of several shells ----

/// The ask command of `replay_rule`, whose directory is the stand-in's.
fn ask_command() -> BitArray {
  command(letter: replay_rule.ask_command, n: 1, milliseconds: 1000)
}

fn answer() -> wire_recording.Input {
  Answered(outcome: wire_recording.Answer)
}

/// Replays the session in `folder` with the link's rule asking the stand-in
/// (`stand_in_shell.directory`), the stand-in given the replay's players and the
/// link's script, and `releasing` run on the link's progress from its own
/// process.
fn replayed_with_a_stand_in(
  folder folder: String,
  stand_in stand_in: stand_in_shell.StandIn,
  releasing releasing: fn(wire_replay.Progress) -> Nil,
) -> Result(Nil, wire_replay.Failure) {
  support.run_scripted(
    folder:,
    rule: replay_rule.rule(),
    directory: stand_in_shell.directory(stand_in),
    with: fn(builder) { builder },
    actions: wire_replay.plan,
    scripts: fn(replay) { stand_in_shell.link_script(stand_in, replay.scripts) },
    after_start: after_attaching(stand_in:, releasing:),
  ).0
}

/// The replay's start hook that gives the stand-in the replay's players and
/// runs `releasing` on the link's progress from its own process.
fn after_attaching(
  stand_in stand_in: stand_in_shell.StandIn,
  releasing releasing: fn(wire_replay.Progress) -> Nil,
) -> fn(ask_support.Server, wire_replay.Replay) -> Nil {
  fn(_server: ask_support.Server, replay: wire_replay.Replay) {
    stand_in_shell.attach(stand_in, replay.players)
    let assert Ok(progress) =
      dict.get(replay.progress, support.rule_recording_file())
      as "the session's one connection has a progress"
    let _releaser = process.spawn(fn() { releasing(progress) })
    Nil
  }
}

/// Releases the stand-in once the link has taken `inputs` recorded inputs.
fn release_after(
  stand_in stand_in: stand_in_shell.StandIn,
  inputs inputs: Int,
) -> fn(wire_replay.Progress) -> Nil {
  fn(progress) {
    event_wait.until("the link took the recorded inputs", fn() {
      wire_replay.taken(progress) >= inputs
    })
    stand_in_shell.release(stand_in)
  }
}

pub fn a_second_shell_takes_its_players_script_by_ordinal_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: support.one_connection(),
    steps: echo_session(),
  )
  let replay = support.start_replay(support.load(folder))
  assert replay.players(1) == Error(Nil)
    as "no script of the connection of ordinal 1 is handed out yet"
  let assert Ok(link) = replay.scripts() as "the connection's own script"
  let assert Ok(second) = replay.players(1)
    as "the connection of ordinal 1 has its script handed out"
  assert second.seed == support.seed(1) && second.seed == link.script.seed
    as "the second shell has the player's seed"
  assert second.next_read() == None
    as "the second shell has no recorded read of its own"
  assert replay.players(2) == Error(Nil) as "no connection has the ordinal 2"
  let _lines = wire_replay.finish(replay)
  Nil
}

// Whole server: a stand-in's work and the link's recorded answer are taken by real processes in an order the test cannot fix, so the work's time from its cause shows only in them
pub fn a_units_work_keeps_its_causes_time_when_the_link_takes_later_inputs_first_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The link's ask (line 2) caused the stand-in's work; the link takes its own
  // recorded answer (line 3) before the stand-in takes the work. The client
  // sends the echo (line 4) only once the work is done.
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(ask_command())),
    support.In(0, support.now_at(3), answer()),
    support.In(
      0,
      support.now_at(4),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 7)),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ])
  let times = process.new_subject()
  let stand_in =
    stand_in_shell.start(
      ordinal: 1,
      stamps: [support.now_at(2)],
      initial: Nil,
      work: fn(work, state) {
        stand_in_shell.send(work)
        work.wait()
        process.send(times, work.script().caused(work.stamp))
        work.script().finished()
        state
      },
      fired: fn(_script, _elapsed, state) { state },
    )
  assert replayed_with_a_stand_in(
      folder:,
      stand_in:,
      releasing: release_after(stand_in:, inputs: 3),
    )
    == Ok(Nil)
    as "the stand-in took its work after the link took the answer, and the client waited for it before it sent the echo"
  assert open_wait.received(from: times, what: "the work's time")
    == support.now_at(2)
    as "the work has the time of the read that caused it, not the later answer's"
}

// Whole server: the stand-in's work and the link's autonomous recorded answer are real processes, so the time of the work after the answer shows only in them
pub fn a_recorded_answer_taken_before_the_work_read_k_caused_does_not_change_that_works_time_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The answer (line 3) is autonomous: the client sends nothing for it. The
  // stand-in takes its work after the link took the answer, then sends the
  // link a message stamped with the same time.
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(ask_command())),
    support.In(0, support.now_at(3), answer()),
    support.In(0, support.now_at(4), PeerClosed),
    support.Closed(0, Client),
  ])
  let times = process.new_subject()
  let stand_in =
    stand_in_shell.start(
      ordinal: 1,
      stamps: [support.now_at(2)],
      initial: Nil,
      work: fn(work, state) {
        stand_in_shell.send(work)
        work.wait()
        let own = work.script().caused(work.stamp)
        work.script().dispatched()
        let chained = work.link.caused(work.stamp)
        // The link's step that took the message ends, as the real link's shell ends it.
        work.link.finished()
        process.send(times, #(own, chained))
        work.script().finished()
        state
      },
      fired: fn(_script, _elapsed, state) { state },
    )
  assert replayed_with_a_stand_in(
      folder:,
      stand_in:,
      releasing: release_after(stand_in:, inputs: 3),
    )
    == Ok(Nil)
    as "the client closed only once the stand-in's work was done"
  assert open_wait.received(from: times, what: "the work's times")
    == #(support.now_at(2), support.now_at(2))
    as "the work and the message it sent the link carry the time of the read that caused them, not the answer's (now_at(3))"
}

/// Where the stand-in's work is held for the test: before it answers the
/// link's ask (the link is mid-step), after the answer and before the stand-in
/// takes the work, or in the middle of its step.
type Hold {
  BeforeSending
  BeforeTaking
  MidStep
  /// The first piece of work is held before it answers, as if the stand-in had
  /// started late.
  Late
}

/// What the stand-in keeps of its timers: the reference of its second start of
/// timer 5 and the cancel of the first.
type Timers {
  Timers(second: Option(reference.Reference), cancel_first: fn() -> Nil)
}

fn held_at(hold: Hold, at: Hold, work: stand_in_shell.Work) -> Nil {
  use <- bool.guard(when: hold != at, return: Nil)
  work.wait()
}

// Whole server: four holds at different points of a real stand-in's step show that the client fires a recorded timer only when no work is in flight
pub fn the_client_fires_a_timer_only_when_no_work_is_in_flight_test() -> Nil {
  use <- owned_test.run(60_000)
  // Lines: 1 accepted, 2 first ask (work 0 starts timer 5, reference A),
  // 3 answer, 4 second ask (work 1 cancels A and starts timer 5 again,
  // reference B), 5 answer, 6 the timer fires, 7 close.
  list.each([BeforeSending, BeforeTaking, MidStep, Late], fn(hold) {
    use folder <- recording_support.in_folder
    support.write(folder:, connections: support.one_connection(), steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(ask_command())),
      support.In(0, support.now_at(3), answer()),
      support.In(0, support.now_at(4), Read(ask_command())),
      support.In(0, support.now_at(5), answer()),
      support.In(0, support.now_at(6), TimerFired(5)),
      support.In(0, support.now_at(7), PeerClosed),
      support.Closed(0, Client),
    ])
    let fired = process.new_subject()
    let stand_in =
      stand_in_shell.start(
        ordinal: 1,
        stamps: [support.now_at(2), support.now_at(4)],
        initial: Timers(second: None, cancel_first: fn() { Nil }),
        work: fn(work, timers) {
          case work.number {
            0 -> {
              held_at(hold, Late, work)
              stand_in_shell.send(work)
              let _time = work.script().caused(work.stamp)
              let cancel =
                work.script().schedule(
                  work.elapsed,
                  step.TimerId(5),
                  reference.new(),
                  1000,
                )
              work.script().finished()
              Timers(..timers, cancel_first: cancel)
            }
            _ -> {
              held_at(hold, BeforeSending, work)
              stand_in_shell.send(work)
              held_at(hold, BeforeTaking, work)
              let _time = work.script().caused(work.stamp)
              held_at(hold, MidStep, work)
              timers.cancel_first()
              let second = reference.new()
              let _cancel =
                work.script().schedule(
                  work.elapsed,
                  step.TimerId(5),
                  second,
                  1000,
                )
              work.script().finished()
              Timers(..timers, second: Some(second))
            }
          }
        },
        fired: fn(script, elapsed, timers) {
          process.send(fired, #(
            Some(elapsed.reference) == timers.second,
            script.clock(TimerFired(5)),
          ))
          script.finished()
          timers
        },
      )
    // The hold is released when the client has taken what leads to it: the
    // link took the read of the ask held, or the answer after it.
    let inputs = case hold {
      Late -> 2
      BeforeSending -> 4
      BeforeTaking | MidStep -> 5
    }
    assert replayed_with_a_stand_in(
        folder:,
        stand_in:,
        releasing: release_after(stand_in:, inputs:),
      )
      == Ok(Nil)
      as "the replay reached the timer's line and the stand-in took the firing"
    assert open_wait.received(from: fired, what: "the timer's firing")
      == #(True, support.now_at(6))
      as "the client fired the timer the stand-in started last (B), not the one it cancelled (A), at the recorded line's time"
  })
}

/// When the stand-in is let go from the place its work waits (`Work.wait`).
type Release {
  /// After the replay has returned its result, so the wait before the client's
  /// action can end only by the work ending.
  AfterTheResult
  /// When the link has taken this many recorded inputs.
  AfterTaking(inputs: Int)
  /// The work never waits.
  Never
}

/// One way the client's replay of a second shell's work fails: the lines the
/// recording holds after line 3, what the stand-in's work does, when it is let
/// go, whether its step ends, and the failure the replay returns.
type Failing {
  Failing(
    name: String,
    steps: List(support.Step),
    work: fn(stand_in_shell.Work) -> Nil,
    release: Release,
    ends: Bool,
    expected: wire_replay.Failure,
  )
}

fn echo_line() -> support.Step {
  support.In(
    0,
    support.now_at(4),
    Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
  )
}

/// The work of the stand-in that answers the link's ask and starts a step that
/// outlasts the replay's wait, and starts timer 5 first when `timer` says so.
fn held_work(timer timer: Bool) -> fn(stand_in_shell.Work) -> Nil {
  fn(work) {
    stand_in_shell.send(work)
    let _time = work.script().caused(work.stamp)
    case timer {
      True -> {
        let _cancel =
          work.script().schedule(
            work.elapsed,
            step.TimerId(5),
            reference.new(),
            1000,
          )
        Nil
      }
      False -> Nil
    }
    work.wait()
    work.script().finished()
  }
}

// Whole server: each row holds a real stand-in's step open, so the replay's wait for work in flight fails naming the connection and the line, which only running processes show
pub fn a_wait_for_work_in_flight_that_never_ends_fails_naming_the_connection_and_the_line_test() -> Nil {
  use <- owned_test.run(60_000)
  // Lines: 1 accepted, 2 the ask, 3 the answer, then each row's lines from 4.
  // The first three rows hold the stand-in's step open until the replay has
  // returned, one for each action of the client that waits for work in flight;
  // the others end a wait the work cannot end.
  let rows = [
    Failing(
      name: "send",
      // The read right after the answer is sent without a wait; the one after its echo waits.
      steps: [
        echo_line(),
        support.Out(0, record(replay_rule.echoed, 7)),
        echo_line(),
        support.Out(0, record(replay_rule.echoed, 7)),
        support.In(0, support.now_at(5), PeerClosed),
        support.Closed(0, Client),
      ],
      work: held_work(timer: False),
      release: AfterTheResult,
      ends: True,
      expected: wire_replay.WorkNeverEnded(
        connection: support.rule_recording_file(),
        line: 6,
      ),
    ),
    Failing(
      name: "fire",
      steps: [
        support.In(0, support.now_at(4), TimerFired(5)),
        support.In(0, support.now_at(5), PeerClosed),
        support.Closed(0, Client),
      ],
      work: held_work(timer: True),
      release: AfterTheResult,
      ends: True,
      expected: wire_replay.WorkNeverEnded(
        connection: support.rule_recording_file(),
        line: 4,
      ),
    ),
    Failing(
      name: "close",
      steps: [
        support.In(0, support.now_at(4), PeerClosed),
        support.Closed(0, Client),
      ],
      work: held_work(timer: False),
      release: AfterTheResult,
      ends: True,
      expected: wire_replay.WorkNeverEnded(
        connection: support.rule_recording_file(),
        line: 4,
      ),
    ),
    // The stand-in's shell takes an input that is out of order while the
    // client waits for its work: the replay fails at once naming the mismatch.
    Failing(
      name: "mismatch",
      steps: [
        echo_line(),
        support.Out(0, record(replay_rule.echoed, 7)),
        echo_line(),
        support.Out(0, record(replay_rule.echoed, 7)),
        support.In(0, support.now_at(5), PeerClosed),
        support.Closed(0, Client),
      ],
      work: fn(work) {
        stand_in_shell.send(work)
        work.wait()
        let script = work.script()
        // The shell takes its input in a process of its own, which ends with
        // the mismatch.
        let _shell =
          process.spawn_unlinked(fn() {
            let _time = script.clock(PeerClosed)
            Nil
          })
        Nil
      },
      release: AfterTaking(inputs: 4),
      ends: False,
      expected: TookOutOfOrder(
        connection: support.rule_recording_file(),
        line: 6,
        expected: Read(command(
          letter: replay_rule.echo_command,
          n: 7,
          milliseconds: 0,
        )),
        taken: PeerClosed,
      ),
    ),
    // Both shells start timer 5 and the recording's line fires it, which does
    // not say which.
    Failing(
      name: "shared",
      steps: [
        support.In(0, support.now_at(4), TimerFired(5)),
        support.In(0, support.now_at(5), PeerClosed),
        support.Closed(0, Client),
      ],
      work: fn(work) {
        stand_in_shell.send(work)
        let _time = work.script().caused(work.stamp)
        let _own =
          work.script().schedule(
            work.elapsed,
            step.TimerId(5),
            reference.new(),
            1000,
          )
        let _links =
          work.link.schedule(
            work.elapsed,
            step.TimerId(5),
            reference.new(),
            1000,
          )
        work.script().finished()
      },
      release: Never,
      ends: True,
      expected: wire_replay.TimerIdShared(
        connection: support.rule_recording_file(),
        timer: 5,
      ),
    ),
  ]
  list.each(rows, fn(row) {
    use folder <- recording_support.in_folder
    support.write(
      folder: folder <> "/" <> row.name,
      connections: support.one_connection(),
      steps: list.append(
        [
          support.In(0, support.now_at(1), Accepted),
          support.In(0, support.now_at(2), Read(ask_command())),
          support.In(0, support.now_at(3), answer()),
        ],
        row.steps,
      ),
    )
    let ended = process.new_subject()
    let stand_in =
      stand_in_shell.start(
        ordinal: 1,
        stamps: [support.now_at(2)],
        initial: Nil,
        work: fn(work, state) {
          row.work(work)
          process.send(ended, Nil)
          state
        },
        fired: fn(_script, _elapsed, state) { state },
      )
    let #(result, _logged) =
      support.run_scripted_giving_up(
        folder: folder <> "/" <> row.name,
        rule: replay_rule.rule(),
        directory: stand_in_shell.directory(stand_in),
        scripts: fn(replay) {
          stand_in_shell.link_script(stand_in, replay.scripts)
        },
        after_start: after_attaching(stand_in:, releasing: case row.release {
          AfterTaking(inputs:) -> release_after(stand_in:, inputs:)
          AfterTheResult | Never -> fn(_progress) { Nil }
        }),
      )
    assert result == Error(row.expected)
      as { "row " <> row.name <> ": the replay's failure" }
    case row.release {
      AfterTheResult -> stand_in_shell.release(stand_in)
      AfterTaking(..) | Never -> Nil
    }
    case row.ends {
      True -> {
        assert open_wait.received(
            from: ended,
            what: "the stand-in's step to end",
          )
          == Nil
          as {
            "row " <> row.name <> ": the stand-in was not suspended or stopped"
          }
      }
      False -> Nil
    }
  })
}

// Whole server: a real shell that waits in an ask outside any step keeps taking its recorded answer while the client sends, which only a running shell shows
pub fn the_replay_never_suspends_a_shell_that_is_asking_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The stand-in's step ends (line 2's work) and it waits for its own answer,
  // recorded at line 5; the client sends the echo (line 4) while it waits.
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(ask_command())),
    support.In(0, support.now_at(3), answer()),
    support.In(
      0,
      support.now_at(4),
      Read(command(letter: replay_rule.echo_command, n: 7, milliseconds: 0)),
    ),
    support.Out(0, record(replay_rule.echoed, 7)),
    support.In(0, support.now_at(5), answer()),
    support.In(0, support.now_at(6), PeerClosed),
    support.Closed(0, Client),
  ])
  let answered = process.new_subject()
  let stand_in =
    stand_in_shell.start(
      ordinal: 1,
      stamps: [support.now_at(2)],
      initial: Nil,
      work: fn(work, state) {
        stand_in_shell.send(work)
        let _time = work.script().caused(work.stamp)
        work.script().finished()
        // The stand-in now waits in an ask, outside any step.
        work.wait()
        process.send(answered, work.script().clock(answer()))
        work.script().finished()
        state
      },
      fired: fn(_script, _elapsed, state) { state },
    )
  assert replayed_with_a_stand_in(
      folder:,
      stand_in:,
      releasing: release_after(stand_in:, inputs: 4),
    )
    == Ok(Nil)
    as "the client sent the echo while the stand-in waited in its ask, and the stand-in took its answer"
  assert open_wait.received(
      from: answered,
      what: "the stand-in's answer's time",
    )
    == support.now_at(5)
    as "the stand-in's answer is the recorded one of line 5"
}

// Whole server: a timer that a real stand-in shell starts is fired by the client at its recorded line and taken as a timer
pub fn a_timer_a_shell_starts_fires_at_its_recorded_line_and_is_taken_as_that_kind_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(ask_command())),
    support.In(0, support.now_at(3), answer()),
    support.In(0, support.now_at(4), TimerFired(9)),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ])
  let fired = process.new_subject()
  let stand_in =
    stand_in_shell.start(
      ordinal: 1,
      stamps: [support.now_at(2)],
      initial: Nil,
      work: fn(work, state) {
        stand_in_shell.send(work)
        let _time = work.script().caused(work.stamp)
        let _cancel =
          work.script().schedule(
            work.elapsed,
            step.TimerId(9),
            reference.new(),
            1000,
          )
        work.script().finished()
        state
      },
      fired: fn(script, elapsed, state) {
        process.send(fired, #(elapsed.timer, script.clock(TimerFired(9))))
        script.finished()
        state
      },
    )
  assert replayed_with_a_stand_in(folder:, stand_in:, releasing: fn(_progress) {
      Nil
    })
    == Ok(Nil)
    as "the client fired timer 9 at line 4, the stand-in took the firing as a timer, and the close of line 5 waited for it to be counted"
  assert open_wait.received(from: fired, what: "the timer's firing")
    == #(step.TimerId(9), support.now_at(4))
    as "the firing reached the stand-in, which took the time of line 4"
}

/// The replay's scripts, with the link's read of `first` telling a unit of the player something
/// that writes no line, which the unit settles with a message to the link; the link then takes the
/// answer to the ask that message let it make. The unit and the link's last two steps run in one
/// process of their own, by the calls their shells would make.
fn settling_after(
  replay replay: wire_replay.Replay,
  first first: BitArray,
) -> script.Scripts {
  fn() {
    use issued <- result.map(replay.scripts())
    let link = issued.script
    let settle = fn(stamp) {
      let assert Ok(unit) = replay.players(1)
        as "the connection of ordinal 1 has its script handed out"
      let _now = unit.caused(stamp)
      unit.dispatched()
      let _now = link.caused(stamp)
      link.finished()
      let _now = link.clock(answer())
      link.finished()
      unit.finished()
    }
    script.Issued(
      ..issued,
      script: script.Script(..link, clock: fn(input) {
        let now = link.clock(input)
        case input == Read(first) {
          True -> {
            link.dispatched()
            let _unit = process.spawn_unlinked(fn() { settle(now) })
            Nil
          }
          False -> Nil
        }
        now
      }),
    )
  }
}

// Whole server: the order of the link's reads and its unit's message is one between real processes
pub fn a_read_recorded_right_after_a_read_is_taken_before_what_the_first_ones_work_sends_the_link_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // Live, line 3 came while the unit still worked on line 2, so the ask the unit's message let the
  // link make was answered (line 4) after both reads.
  let first = command(letter: replay_rule.cancel_command, n: 1, milliseconds: 0)
  let second =
    command(letter: replay_rule.cancel_command, n: 2, milliseconds: 0)
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(first)),
    support.In(0, support.now_at(3), Read(second)),
    support.In(0, support.now_at(4), answer()),
    support.In(0, support.now_at(5), PeerClosed),
    support.Closed(0, Client),
  ])
  assert support.run_scripted(
      folder:,
      rule: replay_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) { builder },
      actions: wire_replay.plan,
      scripts: settling_after(_, first:),
      after_start: fn(_server, _replay) { Nil },
    ).0
    == Ok(Nil)
    as "the client sent line 3 without waiting for the unit, and the unit's message came after it"
}

/// The replay's scripts, with the link's `schedule` also asking the table, once the timer is
/// started and before the step ends, whether the client's wait for quiet would end, and
/// telling `seen` the table's answer.
fn asking_quiet_in_the_step(
  replay replay: wire_replay.Replay,
  seen seen: process.Subject(
    Result(Result(Nil, replay_table.Mismatch), replay_table.Unanswered),
  ),
) -> script.Scripts {
  fn() {
    use issued <- result.map(replay.scripts())
    script.Issued(
      ..issued,
      script: script.Script(
        ..issued.script,
        schedule: fn(subject, timer, reference, after_ms) {
          let cancel =
            issued.script.schedule(subject, timer, reference, after_ms)
          process.send(
            seen,
            replay_table.await_quiet(
              table: process.named_subject(replay.table.name),
              connection: support.rule_recording_file(),
              within_ms: 100,
            ),
          )
          cancel
        },
      ),
    )
  }
}

// Whole server: the replay's wait while the link is between its clock call and its dispatch needs a listener's connection
pub fn the_client_does_not_fire_a_timer_while_the_link_is_between_its_clock_call_and_its_dispatch_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The link starts timer 5 in the step of line 2; the client's next action is to fire it
  // (line 3), which it does only once the work between the player's shells has ended. The
  // link is in its step (its clock was called for line 2, its step has not ended) when it
  // starts the timer, so the table must not say quiet.
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(
      0,
      support.now_at(2),
      Read(command(letter: replay_rule.timer_command, n: 5, milliseconds: 1000)),
    ),
    support.In(0, support.now_at(3), TimerFired(timer: 5)),
    support.Out(0, record(replay_rule.timer_fired, 5)),
    support.In(0, support.now_at(4), PeerClosed),
    support.Closed(0, Client),
  ])
  let seen = process.new_subject()
  assert support.run_scripted(
      folder:,
      rule: replay_rule.rule(),
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      with: fn(builder) { builder },
      actions: wire_replay.plan,
      scripts: asking_quiet_in_the_step(_, seen:),
      after_start: fn(_server, _replay) { Nil },
    ).0
    == Ok(Nil)
    as "the client fired the timer once the link's step had ended, and the session replayed"
  assert open_wait.received(from: seen, what: "the table's answer to the wait")
    == Error(replay_table.NotInTime)
    as "while the link was in its step, the client's wait for quiet did not end"
}

// Whole server: the replay of a session recorded with a unit's timer and the map's news goes through the listener and the shell, which no layer below holds
pub fn a_recorded_session_with_a_unit_timer_and_map_news_replays_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The link takes a message of its own (line 4) and the unit, a shell of the same player, takes
  // map news (line 5) and fires a timer (line 6): the lines of the two shells are of one kind
  // each, and the recording says which shell took each by the unit's name. Without it the first
  // shell to take a message would own the kind and the other's take would fail the replay.
  let unit = "genesis_prime/unit/process"
  support.write(folder:, connections: support.one_connection(), steps: [
    support.In(0, support.now_at(1), Accepted),
    support.In(0, support.now_at(2), Read(ask_command())),
    support.In(0, support.now_at(3), answer()),
    support.In(0, support.now_at(4), Woken),
    support.InBy(0, unit, support.now_at(5), Woken),
    support.InBy(0, unit, support.now_at(6), TimerFired(9)),
    support.In(0, support.now_at(7), PeerClosed),
    support.Closed(0, Client),
  ])
  let times = process.new_subject()
  let stand_in =
    stand_in_shell.start(
      ordinal: 1,
      stamps: [support.now_at(2)],
      initial: Nil,
      work: fn(work, state) {
        stand_in_shell.send(work)
        work.wait()
        process.send(times, #("link's message", work.link.clock(Woken)))
        work.link.finished()
        let _time = work.script().caused(work.stamp)
        work.script().finished()
        process.send(times, #("map news", work.script().clock(Woken)))
        let _cancel =
          work.script().schedule(
            work.elapsed,
            step.TimerId(9),
            reference.new(),
            1000,
          )
        work.script().finished()
        state
      },
      fired: fn(script, _elapsed, state) {
        process.send(times, #("timer", script.clock(TimerFired(9))))
        script.finished()
        state
      },
    )
  assert replayed_with_a_stand_in(
      folder:,
      stand_in:,
      releasing: release_after(stand_in:, inputs: 3),
    )
    == Ok(Nil)
    as "each shell took the lines recorded for it, so the replay ran to the client's close"
  assert [
      open_wait.received(from: times, what: "the link's message"),
      open_wait.received(from: times, what: "the unit's map news"),
      open_wait.received(from: times, what: "the unit's timer"),
    ]
    == [
      #("link's message", support.now_at(4)),
      #("map news", support.now_at(5)),
      #("timer", support.now_at(6)),
    ]
    as "and each took the time of its own line"
}
