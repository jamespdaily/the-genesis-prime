//// What the tests of asks, of the service shell and of the account store
//// share: a listener whose connections run the asking rule, a gate service
//// the connections ask, the directory that reaches both the gate and the
//// store, and a client that sends the rule's commands and reads its records.

import bots/socket_read
import genesis_prime/platform/recording/writer.{type Records}
import genesis_prime/platform/service/service
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/socket/listener.{Listener}
import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/socket/script.{type Scripts}
import genesis_prime/platform/socket/shell
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step.{
  type Address, type ConnectionRule, type ServiceRule, Rule,
}
import genesis_prime/platform/step/watch
import genesis_prime/platform/store/worker.{type Job}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/erlang/atom
import gleam/erlang/port.{type Port}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor as supervisor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import mug
import support/asking_rule.{
  type Answer, type Request, FromGate, FromStore, OfGate, OfStore,
}
import support/driven_time
import support/event_wait
import support/gate_rule
import tools/open_wait

/// The wait, in milliseconds, of an ask whose answer is expected: the most a
/// command's 16-bit wait field holds, past the 60 seconds of the longest test
/// deadline, so no passing test reaches it.
pub const patient = 65_535

/// The scripts of connections on a driven clock (`driven_time.connection_scripts`).
/// A listener given them reads its time from `time` and starts its timers there;
/// they fire when the test advances the clock.
pub fn driven_scripts(time time: driven_time.Time) -> Scripts {
  driven_time.connection_scripts(time)
}

/// A running listener and the tree it started under.
pub type Server {
  Server(supervisor: Pid, name: Name(Nil), port: Int)
}

/// One record the asking rule wrote.
pub type Record {
  Record(letter: Int, ask: Int, code: Int, extra: Int, milliseconds: Int)
}

/// Starts a listener whose connections run `rule` with this directory, beside what
/// `with` adds to the same supervisor, on the driven clock `time`: its connections
/// read their time from it and start their timers there, and no write or
/// shutdown of the tree has a limit a test can reach (`beyond_the_test_ms`).
pub fn start_on(
  time time: driven_time.Time,
  rule rule: ConnectionRule(settings, state, request, Nil, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
) -> Server {
  start_driven(
    rule:,
    directory:,
    wire_recorder: None,
    scripts: driven_scripts(time:),
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with:,
  )
}

/// The settings of a connection that runs on a driven clock, which every
/// driven listener and connection of the tests takes: its `scripts` (a driven
/// clock's, `driven_scripts`), and a send deadline and a shutdown that no test
/// reaches (`beyond_the_test_ms`), so a write or a stop ends by the test's own
/// condition. `send_deadline_ms` is the one limit a test may pass, as 0, to
/// fail a write.
pub fn driven_settings(
  rule rule: ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  wire_recorder wire_recorder: Option(Records),
  scripts scripts: Scripts,
  send_deadline_ms send_deadline_ms: Int,
  registry registry: Option(Registry(message)),
  locate locate: fn(Address) -> Result(watch.Found(fn(request) -> Nil), Nil),
  deliver deliver: fn(Address, request) -> Result(Nil, Nil),
) -> shell.Settings(settings, state, message, answer, request) {
  shell.Settings(
    rule:,
    send_deadline_ms:,
    shutdown_ms: 2 * beyond_the_test_ms,
    wire_recorder:,
    scripts:,
    directory:,
    registry:,
    locate:,
    deliver:,
    stamped: fn(_message) { None },
    recorded: fn(request, _writer) { request },
  )
}

/// Starts a listener whose connections run on a driven clock, with the limits
/// of `driven_settings` and a send deadline of `beyond_the_test_ms`: they run
/// `rule`, take their `scripts`, are recorded on the wire by `wire_recorder`,
/// join `registry` when there is one, and find what their rule watches with
/// `locate`.
pub fn start_driven(
  rule rule: ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  wire_recorder wire_recorder: Option(Records),
  scripts scripts: Scripts,
  registry registry: Option(Registry(message)),
  locate locate: service.Locate,
  with with: fn(supervisor.Builder) -> supervisor.Builder,
) -> Server {
  start_driven_sending(
    rule:,
    directory:,
    wire_recorder:,
    scripts:,
    send_deadline_ms: beyond_the_test_ms,
    registry:,
    locate:,
    with:,
  )
}

/// Starts a listener as `start_driven` does, whose writes wait at most
/// `send_deadline_ms`.
pub fn start_driven_sending(
  rule rule: ConnectionRule(settings, state, request, message, answer),
  directory directory: fn(request, Deadline, fn(answer) -> Nil) ->
    Result(service.Sent, Nil),
  wire_recorder wire_recorder: Option(Records),
  scripts scripts: Scripts,
  send_deadline_ms send_deadline_ms: Int,
  registry registry: Option(Registry(message)),
  locate locate: service.Locate,
  with with: fn(supervisor.Builder) -> supervisor.Builder,
) -> Server {
  start_with(
    connection: driven_settings(
      rule:,
      directory:,
      wire_recorder:,
      scripts:,
      send_deadline_ms:,
      registry:,
      locate: fn(address) { result.map(locate(address), watch.Watched) },
      deliver: fn(_address, _request) { Error(Nil) },
    ),
    with:,
  )
}

/// Starts a listener as `start_driven` does, whose connections also find the
/// process a rule tells with `locate` (`Tellable`) and send the connections a
/// rule tells with `deliver`.
pub fn start_driven_telling(
  rule rule: ConnectionRule(settings, state, request, message, answer),
  scripts scripts: Scripts,
  registry registry: Option(Registry(message)),
  locate locate: fn(Address) -> Result(watch.Found(fn(request) -> Nil), Nil),
  deliver deliver: fn(Address, request) -> Result(Nil, Nil),
) -> Server {
  start_with(
    connection: driven_settings(
      rule:,
      directory: fn(_request, _deadline, _reply) { Error(Nil) },
      wire_recorder: None,
      scripts:,
      send_deadline_ms: beyond_the_test_ms,
      registry:,
      locate:,
      deliver:,
    ),
    with: fn(builder) { builder },
  )
}

/// Starts a listener whose connections start with `connection`, beside what
/// `with` adds to the same supervisor.
pub fn start_with(
  connection connection: shell.Settings(
    settings,
    state,
    message,
    answer,
    request,
  ),
  with with: fn(supervisor.Builder) -> supervisor.Builder,
) -> Server {
  let name = process.new_name("test_listener")
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> with
    |> supervisor.add(
      listener.supervised(Listener(
        name:,
        port: 0,
        max_connections: 1000,
        connection:,
      )),
    )
    |> supervisor.start
    as "the tree started"
  process.unlink(started.pid)
  guard(started.pid)
  let assert Ok(port) = listener.port(name) as "the listener has a port"
  Server(supervisor: started.pid, name:, port:)
}

/// Why a guardian wakes.
type Guarded {
  OwnerEnded
  TreeEnded
}

/// Stops the tree when the calling process ends, however it ends, so a test
/// whose assertion fails leaves no supervisor, listener or service running.
/// The tree is unlinked from the caller, since the caller does not trap the
/// exit its stop gives; a guardian of its own watches both.
pub fn guard(tree: Pid) -> Nil {
  guard_with(tree, fn() {
    let _reason = stop_tree(tree)
    Nil
  })
}

/// As `guard`, for a tree that is not the caller's child, which `stop` ends in
/// the way its parent does.
pub fn guard_with(tree: Pid, stop: fn() -> Nil) -> Nil {
  let owner = process.self()
  let _guardian =
    process.spawn_unlinked(fn() {
      let selector =
        process.new_selector()
        |> process.select_specific_monitor(process.monitor(owner), fn(_down) {
          OwnerEnded
        })
        |> process.select_specific_monitor(process.monitor(tree), fn(_down) {
          TreeEnded
        })
      case process.selector_receive_forever(selector) {
        OwnerEnded -> stop()
        TreeEnded -> Nil
      }
    })
  Nil
}

/// Waits until a process other than `old` holds the name, and returns it. A
/// supervisor that restarts a service does so within milliseconds, and the name
/// has no event to wait for, so it is read again every millisecond
/// (`event_wait`). The wait has no limit of its own: a service that is never
/// restarted keeps the test waiting past its deadline, which warns and names this
/// wait.
pub fn await_new_pid(name name: Name(message), not old: Pid) -> Pid {
  event_wait.until("a process other than the old one to take its name", fn() {
    case process.named(name) {
      Ok(pid) -> pid != old
      Error(Nil) -> False
    }
  })
  let assert Ok(pid) = process.named(name)
    as "the process that took the name still holds it"
  pid
}

/// Runs `body` with the process suspended, so what `body` sends it queues in
/// the order it is sent and nothing is taken until `body` returns, when the
/// process is resumed.
pub fn while_suspended(process process: Pid, body body: fn() -> a) -> a {
  let assert True = suspend_process(process) as "the process was suspended"
  let result = body()
  let assert True = resume_process(process) as "the process was resumed"
  result
}

/// Stops the process from running until it is resumed.
@external(erlang, "erlang", "suspend_process")
pub fn suspend_process(process: Pid) -> Bool

/// Lets a process this one suspended run again.
@external(erlang, "erlang", "resume_process")
pub fn resume_process(process: Pid) -> Bool

/// Sends the tree the exit the server's own stop sends, and watches it.
pub fn begin_stop_tree(tree: Pid) -> process.Monitor {
  let watched = process.monitor(tree)
  process.send_abnormal_exit(tree, atom.create("shutdown"))
  watched
}

/// Stops a tree as the server's stop does, and waits for it to end.
pub fn stop_tree(tree: Pid) -> process.ExitReason {
  ended(watched: begin_stop_tree(tree), what: "the tree to end at its stop")
}

/// Stops the server's tree and waits for it to end.
pub fn stop(server: Server) -> Nil {
  let _reason = stop_tree(server.supervisor)
  Nil
}

/// Why a process the server's stop ended exits: the atom `shutdown`.
pub fn shutdown() -> process.ExitReason {
  process.Abnormal(atom.to_dynamic(atom.create("shutdown")))
}

/// Waits for a watched process to end and says how. The wait has no limit of its
/// own: a process that does not end keeps the test waiting past its deadline,
/// which warns and names it as `what` says (`open_wait`).
pub fn ended(
  watched watched: process.Monitor,
  what what: String,
) -> process.ExitReason {
  let down =
    open_wait.named(what, fn() {
      process.new_selector()
      |> process.select_specific_monitor(watched, fn(down) { down })
      |> process.selector_receive_forever
    })
  case down {
    process.ProcessDown(reason:, ..) -> reason
    process.PortDown(reason:, ..) -> reason
  }
}

/// Runs `work` in a process of its own that starts only once this process is
/// watching it, and says how it ended: a process that ended before the watch
/// began would end with `noproc`, whatever `work` does.
pub fn ended_running(work: fn() -> Nil) -> process.ExitReason {
  let ready = process.new_subject()
  let worker =
    process.spawn_unlinked(fn() {
      let go = process.new_subject()
      process.send(ready, go)
      let Nil =
        open_wait.received(from: go, what: "the test to release the process")
      work()
    })
  let go =
    open_wait.received(from: ready, what: "the process to wait to be released")
  let watched = process.monitor(worker)
  process.send(go, Nil)
  ended(watched:, what: "the process to end after its work")
}

/// What a process raised when it crashed: the error of the `{Error, Stacktrace}`
/// its exit carries. A panic's is the map of its `message`, `module`, `function`
/// and `line`; an Erlang `error(Term)`'s is the term.
pub fn raised(reason: process.ExitReason) -> Dynamic {
  let assert process.Abnormal(exit) = reason as "the process crashed"
  let assert Ok(error) =
    decode.run(exit, decode.field(0, decode.dynamic, decode.success))
    as "the exit of a crash holds its error first"
  error
}

/// The text a panic gave.
pub fn panic_message(raised: Dynamic) -> String {
  let message = atom.to_dynamic(atom.create("message"))
  let assert Ok(text) =
    decode.run(raised, decode.field(message, decode.string, decode.success))
    as "a panic's error holds its message"
  text
}

/// A client's connect to the listener on this machine at `port`, with a limit
/// far beyond the test's deadline (`beyond_the_test_ms`): the test's deadline
/// warns of a connect that is never answered, and names it (`open_wait`).
pub fn connecting(port port: Int) -> Result(mug.Socket, mug.ConnectError) {
  open_wait.named("the listener's answer to the connect", fn() {
    mug.new("127.0.0.1", port:)
    |> mug.ip_version_preference(mug.Ipv4Only)
    |> mug.timeout(beyond_the_test_ms)
    |> mug.connect
  })
}

/// A client connected to the server's listener.
pub fn connect(server: Server) -> mug.Socket {
  let assert Ok(client) = connecting(port: server.port)
    as "the client connected"
  client
}

/// Sends one command of the asking rule.
pub fn command(
  client client: mug.Socket,
  letter letter: Int,
  n n: Int,
  wait_ms wait_ms: Int,
) -> Nil {
  let assert Ok(Nil) = mug.send(client, <<letter, n, wait_ms:16>>)
    as "the command was sent"
  Nil
}

/// Reads the next twelve-byte record the rule wrote.
pub fn read_record(client: mug.Socket) -> Record {
  let assert Ok(<<letter, ask, code, extra, milliseconds:64-signed>>) =
    socket_read.receive_exactly(
      socket: client,
      byte_size: 12,
      what: "the next record the server wrote",
    )
    as "a record arrived"
  Record(letter:, ask:, code:, extra:, milliseconds:)
}

/// Reads the pong the rule writes for a ping, two bytes.
pub fn read_pong(client: mug.Socket) -> BitArray {
  read_bytes(client:, bytes: 2)
}

/// Reads exactly `bytes` bytes the server wrote.
pub fn read_bytes(client client: mug.Socket, bytes bytes: Int) -> BitArray {
  let assert Ok(received) =
    socket_read.receive_exactly(
      socket: client,
      byte_size: bytes,
      what: "the bytes the server wrote",
    )
    as "the bytes arrived"
  received
}

/// The server's connection processes, as Ranch lists them.
pub fn connections(server: Server) -> List(Pid) {
  connections_of(server.name)
}

/// The connection processes of the listener Ranch knows by `listener`.
pub fn connections_of(listener: Name(Nil)) -> List(Pid) {
  procs(listener, atom.create("connections"))
}

/// The acceptor processes of the listener Ranch knows by `listener`.
pub fn acceptors_of(listener: Name(Nil)) -> List(Pid) {
  procs(listener, atom.create("acceptors"))
}

/// The listening sockets of the listener Ranch knows by `listener`: one while
/// it accepts, none once it has stopped accepting.
@external(erlang, "listener_socket_ffi", "listening_sockets_of")
pub fn listening_sockets_of(listener: Name(Nil)) -> List(Port)

/// Whether the socket is still open in the runtime, which is what the system
/// answers a connect by: a closed listening socket has no port to reach.
@external(erlang, "listener_socket_ffi", "is_open")
pub fn is_open(socket: Port) -> Bool

/// The most connections the listener Ranch knows by `listener` holds.
@external(erlang, "ranch", "get_max_connections")
pub fn max_connections_of(listener: Name(Nil)) -> Int

/// How long, in milliseconds, the listener Ranch knows by `listener` gives a
/// connection to stop when told to, before it kills it (Ranch's `shutdown`
/// transport option).
pub fn shutdown_ms_of(listener: Name(Nil)) -> Int {
  let assert Ok(shutdown_ms) =
    decode.run(
      transport_options(listener),
      decode.field(atom.create("shutdown"), decode.int, fn(shutdown_ms) {
        decode.success(shutdown_ms)
      }),
    )
    as "the listener's transport options hold an integer shutdown time"
  shutdown_ms
}

@external(erlang, "ranch", "get_transport_options")
fn transport_options(ref: Name(Nil)) -> Dynamic

/// The gate as a child of a supervisor, registered as `name`, that reaches
/// no process and reads its time from the driven clock `time`.
pub fn gate(
  name name: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  shutdown_ms shutdown_ms: Int,
  time time: driven_time.Time,
) -> ChildSpecification(Nil) {
  reaching(name:, shutdown_ms:, reach: reaching_nothing(), time:)
}

/// The gate as a child of a supervisor, registered as `name`, that finds and
/// sends to the processes `reach` gives and reads its time from the driven clock
/// `time`.
pub fn reaching(
  name name: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  shutdown_ms shutdown_ms: Int,
  reach reach: service.Reach(gate_rule.Answer),
  time time: driven_time.Time,
) -> ChildSpecification(Nil) {
  service_shell.supervised(
    name:,
    settings: gate_settings(shutdown_ms:, reach:, time:),
  )
}

/// What the gate's shell is started with: the gate's rule, the processes it
/// reaches, how long it has to stop and the driven clock it reads.
fn gate_settings(
  shutdown_ms shutdown_ms: Int,
  reach reach: service.Reach(gate_rule.Answer),
  time time: driven_time.Time,
) -> service_shell.Settings(
  Nil,
  gate_rule.State,
  step.NoAsk,
  gate_rule.Message,
  step.NoAnswer,
  gate_rule.Answer,
) {
  service_shell.Settings(
    directory: service.no_asks,
    rule: gate_as_rule(),
    reach:,
    shutdown_ms:,
    found_at: None,
    time: driven_time.service_time(time),
  )
}

/// A reach that finds no process and sends to none.
fn reaching_nothing() -> service.Reach(gate_rule.Answer) {
  service.watch_only(locate: fn(_address) { Error(Nil) })
}

/// The gate's rule as its shell runs it.
fn gate_as_rule() -> ServiceRule(
  Nil,
  gate_rule.State,
  step.NoAsk,
  gate_rule.Message,
  step.NoAnswer,
  gate_rule.Answer,
) {
  Rule(
    name: "gate_rule",
    settings: Nil,
    new: gate_rule.new,
    step: gate_rule.step,
  )
}

/// The gate as `gate` makes it, whose shell hands each input it takes to `into`
/// as it takes it: a test's own reading of what the shell fed the rule, in the
/// order it took the inputs.
pub fn observed_gate(
  name name: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  shutdown_ms shutdown_ms: Int,
  into into: Subject(
    step.Event(step.ServiceEvent(gate_rule.Message, step.NoAnswer)),
  ),
  time time: driven_time.Time,
) -> ChildSpecification(Nil) {
  observed_reaching(
    name:,
    shutdown_ms:,
    reach: reaching_nothing(),
    into:,
    time:,
  )
}

/// `observed_gate` that finds and sends to the processes `reach` gives.
pub fn observed_reaching(
  name name: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  shutdown_ms shutdown_ms: Int,
  reach reach: service.Reach(gate_rule.Answer),
  into into: Subject(
    step.Event(step.ServiceEvent(gate_rule.Message, step.NoAnswer)),
  ),
  time time: driven_time.Time,
) -> ChildSpecification(Nil) {
  let settings = gate_settings(shutdown_ms:, reach:, time:)
  service_shell.supervised(
    name:,
    settings: service_shell.Settings(
      ..settings,
      rule: Rule(
        ..settings.rule,
        step: fn(state, input: step.QuietServiceInput(gate_rule.Message)) {
          process.send(into, input.event)
          gate_rule.step(state, input)
        },
      ),
    ),
  )
}

/// How a connection reaches what its rule asks: the gate by `service.call`
/// and the store by `worker.ask`. A store that is `None` is not running. Each
/// request that reaches a process is reported to `sent`.
pub fn directory(
  gate gate: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  store store: Option(Name(factory_supervisor.Message(Job, Nil))),
  sent sent: fn(service.Sent) -> Nil,
) -> fn(Request, Deadline, fn(Answer) -> Nil) -> Result(service.Sent, Nil) {
  fn(request, deadline, reply) {
    let reached = case request, store {
      OfGate(message), _ ->
        service.call(gate, message, fn(answer) { reply(FromGate(answer)) })
      OfStore(request), Some(name) ->
        worker.ask(name, request, deadline, fn(answer) {
          reply(FromStore(answer))
        })
      OfStore(_), None -> Error(Nil)
    }
    case reached {
      Ok(reached) -> sent(reached)
      Error(Nil) -> Nil
    }
    reached
  }
}

/// Asks from the test and waits for the answer. `send` hands the reply to the
/// process asked, as a directory does, and says where it went; returns that
/// and the answer.
pub fn ask_and_wait(
  send send: fn(fn(answer) -> Nil) -> Result(service.Sent, Nil),
) -> #(service.Sent, answer) {
  let replies = process.new_subject()
  let assert Ok(sent) = send(fn(answer) { process.send(replies, answer) })
    as "the ask reached a process"
  let answer = open_wait.received(from: replies, what: "the process's answer")
  #(sent, answer)
}

/// Asks the gate from the test, and waits for its answer.
pub fn call_gate(
  gate gate: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  message message: gate_rule.Message,
) -> gate_rule.Answer {
  let #(sent, answer) =
    ask_and_wait(send: fn(reply) { service.call(gate, message, reply) })
  let assert service.ToService(_) = sent as "the gate is a service"
  answer
}

/// Opens a key of the gate from the test, and returns how many callers were
/// waiting for it.
pub fn open_key(
  gate gate: Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  key key: Int,
) -> Int {
  let assert gate_rule.Echoed(waiting) =
    call_gate(gate:, message: gate_rule.Open(key))
    as "opening a key is answered with the count of waiting callers"
  waiting
}

/// A directory that reports nothing.
pub fn unreported(_sent: service.Sent) -> Nil {
  Nil
}

@external(erlang, "ranch", "procs")
fn procs(ref: Name(Nil), kind: atom.Atom) -> List(Pid)

/// The test's own reading of the monotonic clock, in milliseconds, to set
/// beside the readings a shell takes.
pub fn monotonic_ms() -> Int {
  monotonic_time(atom.create("millisecond"))
}

@external(erlang, "erlang", "monotonic_time")
fn monotonic_time(unit: atom.Atom) -> Int

/// Returns once the node's clock has moved `ms` on: a real-time wait of at least `ms`, polled
/// at each millisecond. The shells count an ask's deadline and a stop's bound from the node's
/// own clock, so this is the wait that passes them. It is not a wait on a driven clock
/// (`driven_time`), which no real time moves; the real-time rule does not catch it
/// (`code_rule/real_time_rule`).
pub fn let_pass(ms ms: Int) -> Nil {
  let until_ms = monotonic_ms() + ms
  event_wait.until(
    "the node's clock to move " <> int.to_string(ms) <> " ms on",
    fn() { monotonic_ms() >= until_ms },
  )
}

/// How long, in milliseconds, a limit that a test is not about lasts: an hour,
/// far beyond any test's deadline (`owned_test.run`), so the test's own
/// deadline warns of a connect, a statement or a find that is never answered.
pub const beyond_the_test_ms = 3_600_000

/// The moment, on the monotonic clock, of a server deadline that the test is
/// not about (`beyond_the_test_ms`).
pub fn deadline_far_beyond_the_tests_deadline() -> Int {
  monotonic_ms() + beyond_the_test_ms
}

/// Starts a supervisor tree of one child, unlinked from the test and ended with
/// it, and gives the supervisor's pid.
pub fn start_tree(child: ChildSpecification(Nil)) -> process.Pid {
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.restart_tolerance(intensity: 10, period: 5)
    |> supervisor.add(child)
    |> supervisor.start
    as "the tree started"
  process.unlink(started.pid)
  guard(started.pid)
  started.pid
}

/// A listener on the driven clock `time` whose rule asks nothing of a directory.
pub fn started_listener(time time: driven_time.Time) -> Server {
  start_on(
    time:,
    rule: asking_rule.rule(),
    directory: fn(_request, _deadline, _reply) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

/// A process that runs and never ends by itself, which a test ends.
pub fn idle_process() -> Pid {
  process.spawn_unlinked(process.sleep_forever)
}

/// The message of a process's crash: its exit reason is the pair of the panic's
/// map, which holds `message`, and the stack.
pub fn crash_message() -> decode.Decoder(String) {
  use message <- decode.field(0, {
    use message <- decode.field(
      atom.to_dynamic(atom.create("message")),
      decode.string,
    )
    decode.success(message)
  })
  decode.success(message)
}
