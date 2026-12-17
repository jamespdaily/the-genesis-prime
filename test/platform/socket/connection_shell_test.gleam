//// The connection shell and its listener, proven on the hello rule. Expected values come from these places.
//// - The hello's bytes: `vector.opcode.0x3.body`, the client's own 47 bytes
////   for the values below, in a frame of 53 bytes (length 35 00 00 00, id
////   03 00; record `0x1403355e0`, WriteMessageFrame).
//// - A ping and its pong: `opcode.0x0` and `opcode.0x1`, 07 00 00 00 00 00 then
////   the number, and 07 00 00 00 01 00 then the same number.
//// - The frame size limit, 131,070 bytes (MessageSizeLimit `0x140335ec0`).
//// - The shell's contract in the doc comment of `genesis_prime/connection/
////   shell`, as approved on the shell card.
//// - FILETIME: 100-nanosecond intervals since 1601, 116,444,736,000,000,000 of
////   them at the Unix epoch (opcode.0x117 carries the server's time so).
//// Every wait is for an event, with a deadline a passing test never reaches.

import genesis_prime/data/message/server_hello.{ServerHello}
import genesis_prime/platform/socket/script.{Elapsed, Issued, Script}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionInput, type ConnectionRule,
  type ConnectionStep, Accepted, ConnectionId, Effects, Input, Log, Now,
  OwnEffect, OwnEvent, Peer, PeerClosed, Read, ReadFailed, Rule, StartTimer,
  Stop, Stopping, TimerFired, TimerId, Write, WriteFailed,
}
import gleam/bit_array
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{None}
import gleam/string
import mug
import platform/socket/hello_rule
import root/ask_support
import support/already_there
import support/driven_time
import support/event_wait
import support/mailbox_support
import support/replay_rule
import support/watched_end_support
import tools/open_wait
import tools/owned_test

// ---- the hello rule, pure ----

pub fn on_accept_the_rule_writes_the_server_hello_frame_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, step) = accept()
  assert step == Effects([OwnEffect(Write(hello_frame()))])
    as "vector.opcode.0x3.body in its 53-byte frame"
}

pub fn a_ping_split_across_two_reads_gets_one_pong_with_its_number_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = accept()
  let #(state, first) = take(state, OwnEvent(Read(<<7, 0, 0, 0, 0, 0>>)))
  assert first == Effects([]) as "half a ping is not answered yet"
  let #(_, second) = take(state, OwnEvent(Read(<<13>>)))
  assert second == Effects([OwnEffect(Write(<<7, 0, 0, 0, 1, 0, 13>>))])
    as "opcode.0x1: the pong carries the ping's number"
}

pub fn two_pings_in_one_read_get_two_pongs_in_order_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = accept()
  let #(_, step) =
    take(state, OwnEvent(Read(<<7, 0, 0, 0, 0, 0, 1, 7, 0, 0, 0, 0, 0, 2>>)))
  assert step
    == Effects([
      OwnEffect(Write(<<7, 0, 0, 0, 1, 0, 1>>)),
      OwnEffect(Write(<<7, 0, 0, 0, 1, 0, 2>>)),
    ])
    as "one pong for each ping, in the order they came"
}

pub fn a_peer_close_stops_and_a_read_failure_logs_and_stops_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = accept()
  assert take(state, OwnEvent(PeerClosed)).1 == Effects([Stop])
    as "the client closed, so the rule stops"
  let assert Effects([Log(_), Stop]) =
    take(state, OwnEvent(ReadFailed(step.Reset))).1
    as "a read failure is logged, then the rule stops"
  Nil
}

pub fn a_frame_over_the_size_limit_logs_and_stops_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = accept()
  // 131,071 is one byte over the limit, little-endian: ff ff 01 00.
  let assert Effects([Log(_), Stop]) =
    take(state, OwnEvent(Read(<<0xFF, 0xFF, 0x01, 0x00, 0, 0>>))).1
    as "0x140335ec0: no frame is over 131,070 bytes"
  Nil
}

// ---- the shell, on a real socket ----

// Whole server: a real connection's shell writes the hello first and a pong for a ping that arrives in two halves
pub fn a_client_gets_the_hello_and_a_pong_for_its_ping_test() -> Nil {
  use <- owned_test.run(30_000)
  use server <- serving(hello_rule_as_rule(), ask_support.beyond_the_test_ms)
  let client = ask_support.connect(server)
  assert ask_support.read_bytes(client, 53) == hello_frame()
    as "the hello comes first"
  assert mug.send(client, <<7, 0, 0, 0>>) == Ok(Nil) as "first half sent"
  assert mug.send(client, <<0, 0, 9>>) == Ok(Nil) as "second half sent"
  assert ask_support.read_bytes(client, 7) == <<7, 0, 0, 0, 1, 0, 9>>
    as "the pong for 9"
}

// Whole server: a client's close ends the connection process Ranch lists with a normal end, as the one input after Accepted
pub fn a_clients_close_ends_the_process_normally_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(rule, taken) = recording(hello_rule_as_rule())
  use server <- serving(rule, ask_support.beyond_the_test_ms)
  let client = ask_support.connect(server)
  let connection = accepted_shell(taken)
  let watched = process.monitor(connection)
  let _hello = ask_support.read_bytes(client, 53)
  assert ask_support.connections(server) == [connection]
    as "Ranch lists the one connection process"
  let _taken = mailbox_support.settled(connection)
  assert already_there.drained(
      taken,
      because: "settled shows the shell took its mailbox, and its taken hook sends in the rule's step before the effects",
    )
    == []
    as "nothing but Accepted reached the rule before the client closed"
  assert mug.shutdown(client) == Ok(Nil) as "the client closed"
  assert ask_support.ended(
      watched: watched,
      what: "the shell to end after the client closed",
    )
    == process.Normal
    as "a normal end"
  assert events(already_there.drained(
      taken,
      because: "the shell sent every taken before it ended, and its own DOWN was taken",
    ))
    == [OwnEvent(PeerClosed)]
    as "the client's close was the one input after Accepted"
}

// Whole server: a write that fails on a socket whose queue holds 64 MiB reaches the rule as WriteFailed, and the later Stop is not carried out, which only a real socket gives
pub fn a_failed_write_reaches_the_rule_and_the_steps_later_effects_are_not_carried_out_test() -> Nil {
  use <- owned_test.run(60_000)
  // The rule writes 64 MiB to a client that never reads, then 1 KiB, then
  // stops. The BEAM queues the first write whole; the second waits for the
  // queue and cannot finish within a send deadline of 0, which fails a write
  // that cannot complete at once, with no time passing. Had the shell carried
  // out the Stop after the failed write, no WriteFailed input would follow it.
  let #(rule, taken) = recording(big_write_rule())
  use server <- serving(rule, 0)
  let client = ask_support.connect(server)
  let connection = accepted_shell(taken)
  let watched = process.monitor(connection)
  // The first byte shows the connection's process has started.
  let _first_byte = ask_support.read_bytes(client, 1)
  assert ask_support.connections(server) == [connection]
    as "Ranch lists the one connection process"
  assert ask_support.ended(
      watched: watched,
      what: "the shell to stop after the failed write",
    )
    == process.Normal
    as "the rule stopped after the failed write"
  let _still_open = client
  assert events(already_there.drained(
      taken,
      because: "the shell sent every taken before it ended, and its own DOWN was taken",
    ))
    == [OwnEvent(WriteFailed(step.SendTimedOut))]
    as "the failed write came back as the next input after Accepted, before anything else"
}

// Whole server: a rule that crashes ends only its own connection process, and the listener still accepts and greets
pub fn a_rule_that_crashes_ends_only_its_connection_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(rule, taken) = recording(crash_on_0xee_rule())
  use server <- serving(rule, ask_support.beyond_the_test_ms)
  let first = ask_support.connect(server)
  let connection = accepted_shell(taken)
  let watched = process.monitor(connection)
  let _hello = ask_support.read_bytes(first, 53)
  assert ask_support.connections(server) == [connection]
    as "Ranch lists the one connection process"
  assert mug.send(first, <<0xEE>>) == Ok(Nil) as "the byte that crashes it"
  crashed_by_the_plant(watched)
  let second = ask_support.connect(server)
  assert ask_support.read_bytes(second, 53) == hello_frame()
    as "the listener still accepts and greets"
}

// Whole server: a connection that crashes leaves a second open connection process answering its ping
pub fn a_connection_that_crashes_leaves_another_open_connection_running_unchanged_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(rule, taken) = recording(crash_on_0xee_rule())
  use server <- serving(rule, ask_support.beyond_the_test_ms)
  let crashing = ask_support.connect(server)
  let crashing_process = accepted_shell(taken)
  let watched = process.monitor(crashing_process)
  let _hello = ask_support.read_bytes(crashing, 53)
  let staying = ask_support.connect(server)
  let staying_process = accepted_shell(taken)
  let _hello = ask_support.read_bytes(staying, 53)
  assert list.filter(ask_support.connections(server), fn(connection) {
      connection != crashing_process
    })
    == [staying_process]
    as "a second connection process, open beside the first"
  assert mug.send(crashing, <<0xEE>>) == Ok(Nil) as "the byte that crashes it"
  crashed_by_the_plant(watched)
  assert mug.send(staying, <<7, 0, 0, 0, 0, 0, 9>>) == Ok(Nil)
    as "a ping on the connection that stayed"
  assert ask_support.read_bytes(staying, 7) == <<7, 0, 0, 0, 1, 0, 9>>
    as "opcode.0x1: the connection that stayed answers its ping after the other crashed"
  event_wait.until(
    "Ranch lists only the connection that stayed, the same process it was before: the BEAM isolates a crash to its process",
    fn() { ask_support.connections(server) == [staying_process] },
  )
}

// ---- helpers ----

fn hello() -> server_hello.ServerHello {
  ServerHello(
    build: 16_042,
    realm_id: 0x11223344,
    unread_3: 0x55667788,
    unread_4: 0x99AABBCC,
    unread_5: 0x0102030405060708,
    unread_6: 0xBEEF,
    unread_7: 0x1F,
    message_table_checksum: 0x097998A0,
    unread_9: 0xCAFEBABE,
    unread_10: 0x1112131415161718,
    unread_11: 0x21222324,
  )
}

fn hello_frame() -> BitArray {
  let assert Ok(body) =
    bit_array.base16_decode(
      "AA3E00004433221188776655CCBBAA990807060504030201EFBE1F14332FC157D75F19E3C2A2826242228264442404",
    )
    as "vector.opcode.0x3.body is hex"
  <<0x35, 0, 0, 0, 0x03, 0, body:bits>>
}

/// The hello rule as its shell runs it.
type HelloRule =
  ConnectionRule(hello_rule.Settings, hello_rule.State, Nil, Nil, Nil)

fn hello_rule_as_rule() -> HelloRule {
  Rule(
    name: "hello_rule",
    settings: hello_rule.Settings(hello: hello()),
    new: hello_rule.new,
    step: hello_rule.step,
  )
}

/// An input the shell handed its rule, and the shell's process that took it.
type Taken {
  Taken(shell: Pid, event: step.Event(ConnectionEvent(Nil, Nil)))
}

/// The rule, and the subject that receives each input as the shell's process
/// takes it, before the rule's step runs. A test watches the shell from its
/// first input, so a shell that ended early is told from one that never
/// started: a process listed by Ranch and watched only afterwards says
/// `noproc` however it ended.
fn recording(rule: HelloRule) -> #(HelloRule, Subject(Taken)) {
  let taken = process.new_subject()
  #(
    Rule(..rule, step: fn(state, input: ConnectionInput(Nil, Nil)) {
      process.send(taken, Taken(shell: process.self(), event: input.event))
      rule.step(state, input)
    }),
    taken,
  )
}

/// The shell's process, from the Accepted input every connection takes first.
fn accepted_shell(taken: Subject(Taken)) -> Pid {
  let assert Taken(shell:, event: OwnEvent(Accepted(..))) =
    open_wait.received(
      from: taken,
      what: "the connection to take Accepted first",
    )
  shell
}

fn events(inputs: List(Taken)) -> List(step.Event(ConnectionEvent(Nil, Nil))) {
  list.map(inputs, fn(input) { input.event })
}

/// Waits for the watched shell to end and says it ended by the rule's planted
/// crash: any other end, `noproc` included, fails with its reason.
fn crashed_by_the_plant(watched: process.Monitor) -> Nil {
  let reason =
    ask_support.ended(
      watched: watched,
      what: "the shell to end by the rule's planted crash",
    )
  let assert process.Abnormal(abnormal) = reason
    as { "the connection crashed, not " <> string.inspect(reason) }
  assert decode.run(abnormal, ask_support.crash_message())
    == Ok("the planted crash")
    as { "the crash was the rule's: " <> string.inspect(abnormal) }
}

/// The hello rule, except that a read starting with 0xEE crashes it.
fn crash_on_0xee_rule() -> HelloRule {
  Rule(
    ..hello_rule_as_rule(),
    step: fn(state, input: ConnectionInput(Nil, Nil)) {
      case input.event {
        OwnEvent(Read(<<0xEE, _:bits>>)) -> panic as "the planted crash"
        OwnEvent(..) | Stopping(..) | step.WatchEnded(..) ->
          hello_rule.step(state, input)
      }
    },
  )
}

/// On accept, writes 64 MiB, then 1 KiB, then stops; on a failed write, stops.
fn big_write_rule() -> HelloRule {
  Rule(
    ..hello_rule_as_rule(),
    step: fn(state, input: ConnectionInput(Nil, Nil)) {
      case input.event {
        OwnEvent(Accepted(..)) -> #(
          state,
          Effects([
            OwnEffect(Write(<<0:size(536_870_912)>>)),
            OwnEffect(Write(<<0:size(8192)>>)),
            Stop,
          ]),
        )
        OwnEvent(WriteFailed(..)) -> #(state, Effects([Stop]))
        OwnEvent(..) | Stopping(..) | step.WatchEnded(..) ->
          hello_rule.step(state, input)
      }
    },
  )
}

fn accept() -> #(hello_rule.State, ConnectionStep(Nil)) {
  take(
    hello_rule.new(hello_rule.Settings(hello: hello())),
    OwnEvent(Accepted(
      ConnectionId(1),
      Peer(address: "127.0.0.1", port: 1),
      <<
        0:size(256),
      >>,
      1,
    )),
  )
}

fn take(
  state: hello_rule.State,
  event: step.Event(ConnectionEvent(Nil, Nil)),
) -> #(hello_rule.State, ConnectionStep(Nil)) {
  hello_rule.step(state, Input(now: Now(monotonic_ms: 0, filetime: 0), event:))
}

/// Starts a listener whose connections run `rule` and ask no one.
fn start(
  rule rule: ConnectionRule(settings, state, Nil, Nil, Nil),
  send_deadline_ms send_deadline_ms: Int,
) -> ask_support.Server {
  ask_support.start_driven_sending(
    rule:,
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    wire_recorder: None,
    scripts: ask_support.driven_scripts(driven_time.new()),
    send_deadline_ms:,
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

fn serving(
  rule: ConnectionRule(settings, state, Nil, Nil, Nil),
  send_deadline_ms: Int,
  body: fn(ask_support.Server) -> a,
) -> a {
  let server = start(rule:, send_deadline_ms:)
  let result = body(server)
  ask_support.stop(server)
  result
}

// ---- a close that arrives between the shell's write and its next read ----

/// What the stalled scheduler tells the test when timer 2 starts: the shell's
/// process, and the subject that lets the shell go on.
type Stalled {
  Stalled(shell: Pid, release: Subject(Nil))
}

// Whole server: the client's close arrives while a real shell is held between its write for a timer and its next read, and reaches the rule as a close
pub fn a_close_between_the_shells_write_for_a_timer_and_its_next_read_reaches_the_rule_as_a_close_test() -> Nil {
  use <- owned_test.run(30_000)
  // The replay rule answers timer 1 with a record; this rule also starts timer
  // 2 after that write, and the scheduler holds the shell there, between the
  // write and the next read. The socket is armed from the read before, so the
  // client's close reaches it while the shell is held.
  let inputs = process.new_subject()
  let stalled = process.new_subject()
  let answering = replay_rule.rule()
  let rule =
    Rule(..answering, step: fn(state, input: ConnectionInput(Nil, Nil)) {
      process.send(inputs, input.event)
      let assert #(state, Effects(effects)) = answering.step(state, input)
      let effects = case
        input.event == OwnEvent(TimerFired(timer: TimerId(1)))
      {
        True -> list.append(effects, [OwnEffect(StartTimer(TimerId(2), 1))])
        False -> effects
      }
      #(state, Effects(effects))
    })
  let time = driven_time.new()
  let scripts = fn() {
    let assert Ok(issued) = ask_support.driven_scripts(time)()
    Ok(
      Issued(
        ..issued,
        script: Script(
          ..issued.script,
          schedule: fn(subject, timer, reference, _after_ms) {
            case timer == TimerId(1) {
              True -> process.send(subject, Elapsed(timer:, reference:))
              False -> {
                let release = process.new_subject()
                process.send(stalled, Stalled(shell: process.self(), release:))
                let Nil =
                  open_wait.received(
                    from: release,
                    what: "the test to let the shell go on",
                  )
                Nil
              }
            }
            fn() { Nil }
          },
        ),
      ),
    )
  }
  let server =
    ask_support.start_driven(
      rule:,
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: None,
      scripts:,
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client:,
    letter: replay_rule.timer_command,
    n: 1,
    wait_ms: 0,
  )
  let Stalled(shell:, release:) =
    open_wait.received(
      from: stalled,
      what: "the shell's write for timer 1 and start of timer 2",
    )
  assert ask_support.read_bytes(client, 9) == <<replay_rule.timer_fired, 1:64>>
    as "the record the rule wrote for timer 1"
  assert mug.shutdown(client) == Ok(Nil) as "the client closed"
  event_wait.until("the close reached the shell's mailbox", fn() {
    mailbox_support.tagged(shell, atom.create("tcp_closed")) == 1
  })
  process.send(release, Nil)
  let assert OwnEvent(Accepted(..)) =
    open_wait.received(from: inputs, what: "the connection's accept event")
  assert after_reads(inputs) == OwnEvent(TimerFired(timer: TimerId(1)))
    as "the command's reads, however the socket split its bytes, then timer 1"
  assert after_reads(inputs) == OwnEvent(PeerClosed)
    as "the client closed its socket: the rule takes a close, as the shell's contract says"
  ask_support.stop(server)
}

/// The next input the rule took that is not a read of the command's bytes.
fn after_reads(
  inputs: Subject(step.Event(ConnectionEvent(Nil, Nil))),
) -> step.Event(ConnectionEvent(Nil, Nil)) {
  let event = open_wait.received(from: inputs, what: "the rule's next input")
  case event {
    OwnEvent(Read(..)) -> after_reads(inputs)
    OwnEvent(Accepted(..))
    | OwnEvent(PeerClosed)
    | OwnEvent(ReadFailed(..))
    | OwnEvent(WriteFailed(..))
    | OwnEvent(step.Woken(..))
    | OwnEvent(TimerFired(..))
    | OwnEvent(step.Answered(..))
    | step.WatchEnded(..)
    | Stopping(..) -> event
  }
}

// ---- the shell's timers ----

/// The scripts of a listener whose timers go to `scheduler`: the driven script of
/// each connection with its scheduler replaced.
fn scripts_scheduling(scheduler scheduler: script.Scheduler) -> script.Scripts {
  let time = driven_time.new()
  fn() {
    let assert Ok(issued) = ask_support.driven_scripts(time)()
    Ok(Issued(..issued, script: Script(..issued.script, schedule: scheduler)))
  }
}

/// A listener whose connections run `rule` and take their timers from `scheduler`.
fn serving_scheduled(
  rule rule: ConnectionRule(settings, state, Nil, Nil, Nil),
  scheduler scheduler: script.Scheduler,
  body body: fn(ask_support.Server) -> a,
) -> a {
  let server =
    ask_support.start_driven(
      rule:,
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: None,
      scripts: scripts_scheduling(scheduler:),
      registry: None,
      locate: fn(_address) { Error(Nil) },
      with: fn(builder) { builder },
    )
  let result = body(server)
  ask_support.stop(server)
  result
}

/// The hello rule that, on accept, starts timer 1 for 1 ms and cancels it in the same
/// step, before its hello; a firing of the timer is taken and does nothing.
fn start_then_cancel_rule() -> HelloRule {
  Rule(
    ..hello_rule_as_rule(),
    step: fn(state, input: ConnectionInput(Nil, Nil)) {
      case input.event {
        OwnEvent(Accepted(..)) -> {
          let #(state, hello) = hello_rule.step(state, input)
          let assert Effects(hello_effects) = hello
            as "the hello rule answers an accept with effects"
          #(
            state,
            Effects([
              OwnEffect(StartTimer(TimerId(1), 1)),
              OwnEffect(step.CancelTimer(TimerId(1))),
              ..hello_effects
            ]),
          )
        }
        OwnEvent(TimerFired(..)) -> #(state, Effects([]))
        OwnEvent(..) | Stopping(..) | step.WatchEnded(..) ->
          hello_rule.step(state, input)
      }
    },
  )
}

// Whole server: a timer cancelled in the step that started it is dropped by a real shell though its firing is already in the mailbox
pub fn a_timer_the_shell_cancelled_never_reaches_the_rule_test() -> Nil {
  use <- owned_test.run(30_000)
  // The scheduler fires every timer at once, as a timer already due when its cancel
  // runs: the firing is in the shell's mailbox before the client's first byte.
  let #(rule, taken) = recording(start_then_cancel_rule())
  let scheduler = fn(subject, timer, reference, _after_ms) {
    process.send(subject, Elapsed(timer:, reference:))
    fn() { Nil }
  }
  use server <- serving_scheduled(rule, scheduler)
  let client = ask_support.connect(server)
  assert ask_support.read_bytes(client, 53) == hello_frame()
    as "the hello, written after the start and the cancel of timer 1"
  assert mug.send(client, <<7, 0, 0, 0, 0, 0, 9>>) == Ok(Nil) as "a ping sent"
  assert ask_support.read_bytes(client, 7) == <<7, 0, 0, 0, 1, 0, 9>>
    as "the pong: the shell took the firing and the ping, in the order they came"
  let assert [connection] = ask_support.connections(server)
    as "Ranch lists the one connection process"
  let _taken = mailbox_support.settled(connection)
  assert list.any(
      events(already_there.drained(
        taken,
        because: "settled shows the shell took its mailbox, and its taken hook sends in the rule's step before the effects",
      )),
      fn(event) {
        case event {
          OwnEvent(TimerFired(..)) -> True
          OwnEvent(..) | Stopping(..) | step.WatchEnded(..) -> False
        }
      },
    )
    == False
    as "a timer cancelled in the step it started in is forgotten, so its firing is dropped and no TimerFired reaches the rule"
}

/// The hello rule that starts timer 1 for 1 ms on accept and for 2 ms each time it
/// fires.
fn restarting_rule() -> HelloRule {
  Rule(
    ..hello_rule_as_rule(),
    step: fn(state, input: ConnectionInput(Nil, Nil)) {
      case input.event {
        OwnEvent(Accepted(..)) -> #(
          state,
          Effects([OwnEffect(StartTimer(TimerId(1), 1))]),
        )
        OwnEvent(TimerFired(..)) -> #(
          state,
          Effects([OwnEffect(StartTimer(TimerId(1), 2))]),
        )
        OwnEvent(..) | Stopping(..) | step.WatchEnded(..) ->
          hello_rule.step(state, input)
      }
    },
  )
}

/// A start the scheduler took: the shell's process, and for how long.
type Scheduled {
  Scheduled(shell: Pid, after_ms: Int)
}

// Whole server: a real shell carries out the second start of a timer that fired, where one that kept the fired timer would refuse it and end its process
pub fn a_fired_timer_can_be_started_again_under_its_id_test() -> Nil {
  use <- owned_test.run(30_000)
  // The scheduler fires the 1 ms start at once and only reports the 2 ms start the
  // rule makes on that firing. A shell that kept the fired timer would refuse the
  // second start (the id runs) and end its process.
  let scheduled = process.new_subject()
  let scheduler = fn(subject, timer, reference, after_ms) {
    process.send(scheduled, Scheduled(shell: process.self(), after_ms:))
    case after_ms == 1 {
      True -> process.send(subject, Elapsed(timer:, reference:))
      False -> Nil
    }
    fn() { Nil }
  }
  use server <- serving_scheduled(restarting_rule(), scheduler)
  let _client = ask_support.connect(server)
  let Scheduled(shell:, after_ms: first) =
    open_wait.received(from: scheduled, what: "the rule's first timer start")
  assert first == 1 as "the accept started timer 1 for 1 ms"
  let selector =
    process.new_selector()
    |> process.select_map(scheduled, fn(start) { Ok(start) })
    |> process.select_specific_monitor(process.monitor(shell), fn(down) {
      Error(down)
    })
  case
    open_wait.selected(selector:, what: "the rule's second start of timer 1")
  {
    Ok(Scheduled(after_ms: second, ..)) -> {
      assert second == 2
        as "the firing made the rule start timer 1 again, for 2 ms, and the shell carried it out"
      Nil
    }
    Error(down) ->
      panic as {
        "the shell ended instead of starting the timer again: "
        <> string.inspect(down)
      }
  }
}

// ---- a watched process that ends ----

// Whole server: the socket shell exists only under a listener's connection, which no layer below holds: a rule that watches a process is given the end as the DOWN reason says
pub fn the_socket_shell_gives_a_watch_ended_input_the_end_kind_of_the_down_test() -> Nil {
  use <- owned_test.run(60_000)
  // A rule that watches a connection gets the end as the DOWN reason says: a stop its supervisor
  // asks for is `Stopped`; a kill, a crash and a target no process holds are `Crashed`.
  list.each(watched_end_support.ways(), fn(row) {
    let #(way, expected) = row
    let #(target, end) = watched_end_support.target(way)
    let #(rule, taken) = recording(watching_rule())
    let server =
      ask_support.start_driven_sending(
        rule:,
        directory: fn(_request, _deadline, _reply) { Error(Nil) },
        wire_recorder: None,
        scripts: ask_support.driven_scripts(driven_time.new()),
        send_deadline_ms: ask_support.beyond_the_test_ms,
        registry: None,
        locate: fn(address) {
          case address, way {
            step.Connection(ConnectionId(9)), watched_end_support.Unheld ->
              Error(Nil)
            step.Connection(ConnectionId(9)), _ -> Ok(target)
            _, _ -> Error(Nil)
          }
        },
        with: fn(builder) { builder },
      )
    let _client = ask_support.connect(server)
    let _shell = accepted_shell(taken)
    // `Accepted` is taken before the shell carries out the rule's watch.
    watched_end_support.until_watched(target, way)
    end()
    assert the_end_taken(taken) == expected
      as { "the end of a watched process, " <> string.inspect(way) }
    // An unheld target is a process that runs on: it ends with the test's answer.
    process.kill(target)
    ask_support.stop(server)
  })
}

/// The hello rule that, once accepted, watches the connection 9 as its watch 1 and stops
/// when it ends.
fn watching_rule() -> HelloRule {
  Rule(
    ..hello_rule_as_rule(),
    step: fn(state, input: ConnectionInput(Nil, Nil)) {
      case input.event {
        OwnEvent(Accepted(..)) -> #(
          state,
          Effects([
            step.Watch(
              watch: step.WatchId(1),
              target: step.Connection(ConnectionId(9)),
            ),
          ]),
        )
        step.WatchEnded(..) -> #(state, Effects([Stop]))
        OwnEvent(..) | Stopping(..) -> hello_rule.step(state, input)
      }
    },
  )
}

/// The end the rule was given for its watch 1, as the shell took it.
fn the_end_taken(taken: Subject(Taken)) -> step.EndKind {
  case open_wait.received(from: taken, what: "the end of the watched process") {
    Taken(event: step.WatchEnded(watch: step.WatchId(1), end:), ..) -> end
    Taken(..) -> the_end_taken(taken)
  }
}
