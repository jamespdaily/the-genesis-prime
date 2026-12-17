//// The restart limits of the supervisors that Ranch and the pgo pool start. Expected values
//// come from these places.
//// - Ranch 2.3.0's sources (`build/packages/ranch/src`): `ranch_embedded_sup` and
////   `ranch_listener_sup` are `rest_for_one`; `ranch_acceptors_sup` and `ranch_conns_sup_sup`
////   are `one_for_one` with `intensity => 1 + ceil(math:log2(N))` for the N acceptors or
////   connection supervisors (`ranch_conns_sup_sup.erl:43`), so the table holds the one acceptor
////   and one connection supervisor the server starts (`listener.gleam`, `genesis_prime_
////   connection_shell_ffi:start_listener`). No listener option sets an intensity or a period.
////   Ranch's application supervisor `ranch_sup` (`ranch_sup.erl:27-39`) reads them from the
////   application settings `ranch_sup_intensity` and `ranch_sup_period`, which the server sets
////   to nothing, so it holds OTP's 1 in 5 s.
//// - pgo 0.20.0, the copy in `vendor/pgo` (`gleam.toml`), whose pinned files keep pgo's own
////   values (only `pgo_pool.erl` and `pgo_connection.erl` carry our changes):
////   `vendor/pgo/src/pgo_pool_sup.erl:35` `rest_for_one` 5 in 10 s;
////   `vendor/pgo/src/pgo_connection_sup.erl:19-21` `simple_one_for_one` 5 in 10 s;
////   `vendor/pgo/src/pgo_sup.erl` (the application's supervisor) `simple_one_for_one` 5 in 10 s.
////   pog's `start` calls `pgo_pool:start_link`, which starts `pgo_pool_sup` from its own init,
////   so the pool's supervisors are the processes the pool process started and is linked to.
//// - The values were also measured by starting each library and reading `sys:get_state` of its
////   supervisors.
//// - The Gleam-source check (`test/code_rule/supervision_setting.gleam`) sees only our own
////   supervisors; these tests pin the library ones the running tree holds, so a library
////   upgrade or a changed flag is a visible decision. Only our own `static_supervisor` and
////   `factory_supervisor` modules are told apart from a library's by the callback module
////   (`our_modules`): a library that used either would count as ours, and the Gleam-source
////   check, which reads `src/` only, would not read it.

import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/otp/static_supervisor
import gleam/result
import gleam/string
import pog
import root/ask_support
import root/server_tree.{type Member}
import root/supervisor_flags.{type Flags, Flags}
import support/driven_time
import support/login_support
import tools/owned_test

/// What a library supervisor is pinned to hold.
type Limit {
  /// An OTP supervisor with a strategy of `static_supervisor`'s kinds.
  Static(flags: Flags)
  /// An OTP `simple_one_for_one` supervisor: its intensity and its period.
  Factory(intensity: Int, period: Int)
  /// A process that supervises and has no restart limit: its children are temporary.
  NoRestarts
}

/// One library supervisor, by the module that runs it, with what it holds and why that stands.
type Pin {
  Pin(module: String, limit: Limit, reason: String)
}

/// Ranch's supervisors of one listener as the server starts it: one acceptor and one
/// connection supervisor, so the intensity `1 + ceil(log2 N)` of the last two is 1.
fn ranch_pins() -> List(Pin) {
  [
    Pin(
      module: "ranch_embedded_sup",
      limit: Static(Flags(static_supervisor.RestForOne, 1, 5)),
      reason: "no Ranch option sets them, so they are OTP's defaults of 1 restart in 5 seconds (`ranch_embedded_sup.erl` init gives only a strategy); a second fault within 5 s ends the listener's supervisor, which the login or game subtree restarts, and the listening socket failing is the case where a restart of the listener is the right response",
    ),
    Pin(
      module: "ranch_listener_sup",
      limit: Static(Flags(static_supervisor.RestForOne, 1, 5)),
      reason: "OTP's defaults, since `ranch_listener_sup.erl` init gives only a strategy: rest for one, so a restarted `ranch_conns_sup_sup` (the supervisor of the connection supervisors) restarts the acceptors after it",
    ),
    Pin(
      module: "ranch_conns_sup_sup",
      limit: Static(Flags(static_supervisor.OneForOne, 1, 5)),
      reason: "`ranch_conns_sup_sup.erl:43` sets an intensity of 1 + ceil(log2 N) for its N connection supervisors, and the server starts one (`num_conns_sups => 1`), so 1; the period is OTP's 5 seconds",
    ),
    Pin(
      module: "ranch_acceptors_sup",
      limit: Static(Flags(static_supervisor.OneForOne, 1, 5)),
      reason: "`ranch_acceptors_sup.erl:50` sets an intensity of 1 + ceil(log2 N) for its N acceptors, and the server starts one (`num_acceptors => 1`), so 1; the period is OTP's 5 seconds",
    ),
    Pin(
      module: "ranch_conns_sup",
      limit: NoRestarts,
      reason: "it is no OTP supervisor: it runs each connection as a process of its own and never restarts one (`ranch_conns_sup.erl:199-232` erases a connection that exits, reports it and goes on with its loop), so it has no limit; only its presence is checked, so a Ranch upgrade that made it restart connections would not fail here",
    ),
  ]
}

/// The supervisors of the pgo pool pog starts.
fn pgo_pins() -> List(Pin) {
  [
    Pin(
      module: "pgo_pool_sup",
      limit: Static(Flags(static_supervisor.RestForOne, 5, 10)),
      reason: "pgo's own choice in `vendor/pgo/src/pgo_pool_sup.erl:35`, which our copy keeps: rest for one, so a restarted connection supervisor restarts the connection starter and the type server after it; 5 restarts in 10 seconds, and a pool whose connections cannot open does not crash, since each connection backs off from 1,000 to 10,000 ms (`vendor/pgo/src/pgo_connection.erl:71`)",
    ),
    Pin(
      module: "pgo_connection_sup",
      limit: Factory(5, 10),
      reason: "pgo's own choice in `vendor/pgo/src/pgo_connection_sup.erl:19-21`, which our copy keeps: a simple one for one supervisor of the connections, 5 restarts in 10 seconds, each connection given 100 ms to stop",
    ),
  ]
}

/// The supervisors the Ranch and pgo applications run beside the listeners and the pool, each
/// registered under the name of its module. `ranch_sup` runs wherever a listener is started;
/// `pgo_sup` only where the pgo application runs, so it is read only when it is registered.
fn ranch_application_pin() -> Pin {
  Pin(
    module: "ranch_sup",
    limit: Static(Flags(static_supervisor.OneForOne, 1, 5)),
    reason: "`ranch_sup.erl:27-39` reads the limit from the application settings `ranch_sup_intensity` and `ranch_sup_period`, which the server sets to nothing, so it is OTP's 1 restart in 5 seconds for its one child `ranch_server`; a second fault of that child within 5 s ends the Ranch application",
  )
}

fn pgo_application_pin() -> Pin {
  Pin(
    module: "pgo_sup",
    limit: Factory(5, 10),
    reason: "pgo's own choice in `vendor/pgo/src/pgo_sup.erl`, which our copy keeps: a simple one for one supervisor of the pools, 5 restarts in 10 seconds, each pool given 1,000 ms to stop",
  )
}

/// Every supervisor among the members, as the module that runs it and its pid: a process run by
/// `supervisor` with the callback module that names it (`supervisor:ranch_embedded_sup`), and
/// Ranch's connection supervisor, which supervises with a loop of its own.
fn supervisors_of(members: List(Member)) -> List(#(String, process.Pid)) {
  list.filter_map(members, fn(member) {
    case string.split_once(member.started_as, ":") {
      Ok(#("supervisor", module)) -> Ok(#(module, member.pid))
      Ok(#("ranch_conns_sup", _)) -> Ok(#("ranch_conns_sup", member.pid))
      _ -> Error(Nil)
    }
  })
}

/// The modules that run the supervisors in `found`, sorted.
fn modules_of(found: List(#(String, process.Pid))) -> List(String) {
  list.map(found, fn(one) { one.0 }) |> list.sort(string.compare)
}

/// The modules the pins in `table` name, sorted.
fn pinned_modules(table: List(Pin)) -> List(String) {
  list.map(table, fn(pin) { pin.module }) |> list.sort(string.compare)
}

/// The modules among `wanted` that `among` does not hold.
fn not_in(wanted: List(String), among: List(String)) -> List(String) {
  list.filter(wanted, fn(module) { !list.contains(among, module) })
}

/// The modules among `found` that no pin in `table` names.
fn unlisted(
  found: List(#(String, process.Pid)),
  table: List(Pin),
) -> List(String) {
  not_in(modules_of(found), pinned_modules(table))
}

/// The pins in `table` that no supervisor in `found` is run by.
fn missing(
  found: List(#(String, process.Pid)),
  table: List(Pin),
) -> List(String) {
  not_in(pinned_modules(table), modules_of(found))
}

/// A supervisor's flags as its strategy as OTP names it, its restarts and its seconds.
type Shape =
  #(String, Int, Int)

fn shape_of(flags: Flags) -> Shape {
  let strategy = case flags.strategy {
    static_supervisor.OneForOne -> "one_for_one"
    static_supervisor.OneForAll -> "one_for_all"
    static_supervisor.RestForOne -> "rest_for_one"
  }
  #(strategy, flags.intensity, flags.period)
}

/// A shape as a phrase: its strategy, its restarts and its seconds.
fn described(shape: Shape) -> String {
  shape.0
  <> " "
  <> int.to_string(shape.1)
  <> " restarts in "
  <> int.to_string(shape.2)
  <> " s"
}

/// A line for each supervisor in `found` whose flags differ from its pin, naming it, what it
/// holds, what it is pinned to and why.
fn changed(
  found: List(#(String, process.Pid)),
  table: List(Pin),
) -> List(String) {
  list.filter_map(found, fn(one) {
    let #(module, pid) = one
    use pin <- result.try(list.find(table, fn(pin) { pin.module == module }))
    use #(held, pinned) <- result.try(case pin.limit {
      Static(flags) ->
        Ok(#(shape_of(supervisor_flags.read(pid)), shape_of(flags)))
      Factory(intensity:, period:) -> {
        let held = supervisor_flags.read_factory(pid)
        Ok(#(
          #("simple_one_for_one", held.0, held.1),
          #("simple_one_for_one", intensity, period),
        ))
      }
      NoRestarts -> Error(Nil)
    })
    case held == pinned {
      True -> Error(Nil)
      False ->
        Ok(
          module
          <> " holds "
          <> described(held)
          <> " but is pinned to "
          <> described(pinned)
          <> ", because "
          <> pin.reason,
        )
    }
  })
}

/// The callback modules of our own supervisors: `static_supervisor` and `factory_supervisor`
/// start them, and `supervision_setting` reads their limits from the Gleam source.
const our_modules = [
  "gleam@otp@static_supervisor", "gleam@otp@factory_supervisor",
]

// Whole server: a listener's Ranch supervisors and the supervisors of the whole started tree exist only in a started server, which no layer below holds
pub fn the_ranch_supervisors_of_each_listener_keep_the_pinned_flags_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = ask_support.started_listener(time: driven_time.new())
  let found = supervisors_of(server_tree.members(root: server.supervisor))
  assert modules_of(found) == pinned_modules(ranch_pins())
    as "a listener holds exactly the four Ranch supervisors and its connection supervisor"
  assert changed(found, ranch_pins()) == []
  ask_support.stop(server)
}

pub fn every_supervisor_under_a_listener_is_in_the_pinned_table_test() -> Nil {
  use <- owned_test.run(30_000)
  let here = process.self()
  let found = [
    #("ranch_embedded_sup", here),
    #("ranch_listener_sup", here),
    #("ranch_conns_sup_sup", here),
    #("ranch_acceptors_sup", here),
    #("ranch_conns_sup", here),
    #("ranch_new_sup", here),
  ]
  assert unlisted(found, ranch_pins()) == ["ranch_new_sup"]
    as "a supervisor outside the table fails with its name, and the five Ranch ones are in it"
}

pub fn the_pgo_pool_supervisors_keep_the_pinned_flags_test() -> Nil {
  use <- owned_test.run(30_000)
  let pool = started_pool()
  let found = supervisors_of(server_tree.pool_members(pool: pool))
  assert modules_of(found) == pinned_modules(pgo_pins())
    as "a pool holds exactly the two pgo supervisors"
  assert changed(found, pgo_pins()) == []
}

pub fn a_supervisor_under_the_pgo_pool_outside_the_table_fails_with_its_name_test() -> Nil {
  use <- owned_test.run(30_000)
  let pool = started_pool()
  let found = supervisors_of(server_tree.pool_members(pool: pool))
  assert unlisted(found, pgo_pins()) == []
  let without_connections =
    list.filter(pgo_pins(), fn(pin) { pin.module != "pgo_connection_sup" })
  assert unlisted(found, without_connections) == ["pgo_connection_sup"]
    as "a supervisor outside the table fails with its name"
}

// Whole server: a listener's Ranch supervisors and the supervisors of the whole started tree exist only in a started server, which no layer below holds
pub fn every_supervisor_in_the_started_server_has_a_stated_restart_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let assert Ok(pool) = process.named(started.settings.pool.pool_name)
    as "the pool is registered"
  let tree =
    supervisors_of(list.append(
      server_tree.members(root: started.tree),
      server_tree.pool_members(pool:),
    ))
  let #(ours, libraries) =
    list.partition(tree, fn(one) { list.contains(our_modules, one.0) })
  assert ours != []
    as "the tree holds supervisors of ours, which the Gleam-source check reads"
  let applications = registered_supervisors(["ranch_sup", "pgo_sup"])
  let found = list.append(libraries, applications)
  let required = [
    ranch_application_pin(),
    ..list.append(ranch_pins(), pgo_pins())
  ]
  let table = [pgo_application_pin(), ..required]
  assert missing(found, required) == []
    as "every pin is held by a supervisor of the started server"
  assert unlisted(found, table) == []
  // The flags of the listeners' and the pool's supervisors are read by tests 1 and 3; the
  // applications' supervisors are outside both, so this test reads theirs.
  assert changed(applications, table) == []
  login_support.stop(started)
}

/// The supervisors among `names` that are registered now, each under its name.
fn registered_supervisors(names: List(String)) -> List(#(String, process.Pid)) {
  list.filter_map(names, fn(name) {
    server_tree.registered(name) |> result.map(fn(pid) { #(name, pid) })
  })
}

fn started_pool() -> process.Pid {
  let assert Ok(started) =
    pog.default_config(process.new_name("pinned_pool"))
    |> pog.port(1)
    |> pog.pool_size(1)
    |> pog.start
    as "the pool started"
  process.unlink(started.pid)
  ask_support.guard_with(started.pid, fn() { process.kill(started.pid) })
  started.pid
}
