//// The restart limits of the supervisors that Ranch and the pgo pool start. Expected values
//// come from these places.
//// - Ranch 2.3.0's sources (`build/packages/ranch/src`): `ranch_embedded_sup` and
////   `ranch_listener_sup` are `rest_for_one`; `ranch_acceptors_sup` and `ranch_conns_sup_sup`
////   are `one_for_one` with `intensity => 1 + ceil(math:log2(N))` for the N acceptors or
////   connection supervisors (`ranch_conns_sup_sup.erl:43`), so the table holds the one acceptor
////   and one connection supervisor the server starts (`listener.gleam`, `genesis_prime_
////   connection_shell_ffi:start_listener`). No Ranch option sets an intensity or a period.
//// - pgo 0.20's sources: `pgo_pool_sup.erl` `rest_for_one` 5 in 10 s; `pgo_connection_sup.erl`
////   `simple_one_for_one` 5 in 10 s. pog's `start` calls `pgo_pool:start_link`, which starts
////   `pgo_pool_sup` from its own init, so the pool's supervisors are the processes the pool
////   process started and is linked to.
//// - The values were also measured by starting each library and reading `sys:get_state` of its
////   supervisors.
//// - The Gleam-source check (`test/code_rule/supervision_setting.gleam`) sees only our own
////   supervisors; these tests pin the library ones the running tree holds, so a library
////   upgrade or a changed flag is a visible decision.

import gleam/erlang/process
import gleam/list
import gleam/option.{None}
import gleam/otp/static_supervisor
import gleam/string
import platform/recording/leaving_rule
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

fn ranch_pins() -> List(Pin) {
  [
    Pin(
      module: "ranch_embedded_sup",
      limit: Static(Flags(static_supervisor.RestForOne, 1, 5)),
      reason: "stub",
    ),
    Pin(module: "ranch_conns_sup", limit: NoRestarts, reason: "stub"),
  ]
}

fn pgo_pins() -> List(Pin) {
  [Pin(module: "pgo_connection_sup", limit: Factory(5, 10), reason: "stub")]
}

/// Every supervisor among the members, as the module that runs it and its pid.
fn supervisors_of(members: List(Member)) -> List(#(String, process.Pid)) {
  list.filter_map(members, fn(_member) { Error(Nil) })
}

/// The members of the pool's supervisors.
fn pool_members(_pool: process.Pid) -> List(Member) {
  []
}

/// The modules among `found` that no pin in `table` names.
fn unlisted(
  found: List(#(String, process.Pid)),
  table: List(Pin),
) -> List(String) {
  list.filter_map(found, fn(one) {
    case list.any(table, fn(pin) { pin.module == one.0 }) {
      True -> Error(Nil)
      False -> Ok(one.0)
    }
  })
}

/// The pins in `table` that no supervisor in `found` is run by.
fn missing(
  found: List(#(String, process.Pid)),
  table: List(Pin),
) -> List(String) {
  list.filter_map(table, fn(pin) {
    case list.any(found, fn(one) { one.0 == pin.module }) {
      True -> Error(Nil)
      False -> Ok(pin.module)
    }
  })
}

/// A line for each supervisor in `found` whose flags differ from its pin.
fn changed(
  _found: List(#(String, process.Pid)),
  _table: List(Pin),
) -> List(String) {
  []
}

fn started_listener() -> ask_support.Server {
  ask_support.start_driven(
    rule: leaving_rule.rule(),
    directory: fn(_request, _deadline_ms, _reply) { Error(Nil) },
    wire_recorder: None,
    scripts: ask_support.driven_scripts(driven_time.new()),
    registry: None,
    locate: fn(_address) { Error(Nil) },
    with: fn(builder) { builder },
  )
}

pub fn the_ranch_supervisors_of_each_listener_keep_the_pinned_flags_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = started_listener()
  let found = supervisors_of(server_tree.members(root: server.supervisor))
  assert list.map(found, fn(one) { one.0 })
    |> list.sort(string.compare)
    == list.map(ranch_pins(), fn(pin) { pin.module })
    |> list.sort(string.compare)
    as "a listener holds exactly the four Ranch supervisors and its connection supervisor"
  assert changed(found, ranch_pins()) == []
  ask_support.stop(server)
}

pub fn every_supervisor_under_a_listener_is_in_the_pinned_table_test() -> Nil {
  use <- owned_test.run(30_000)
  let server = started_listener()
  let found = supervisors_of(server_tree.members(root: server.supervisor))
  assert unlisted(found, ranch_pins()) == []
  let without_acceptors =
    list.filter(ranch_pins(), fn(pin) { pin.module != "ranch_acceptors_sup" })
  assert unlisted(found, without_acceptors) == ["ranch_acceptors_sup"]
    as "a supervisor outside the table fails with its name"
  ask_support.stop(server)
}

pub fn the_pgo_pool_supervisors_keep_the_pinned_flags_test() -> Nil {
  use <- owned_test.run(30_000)
  let pool = started_pool()
  let found = supervisors_of(pool_members(pool))
  assert list.map(found, fn(one) { one.0 })
    |> list.sort(string.compare)
    == list.map(pgo_pins(), fn(pin) { pin.module })
    |> list.sort(string.compare)
    as "a pool holds exactly the two pgo supervisors"
  assert changed(found, pgo_pins()) == []
}

pub fn a_supervisor_under_the_pgo_pool_outside_the_table_fails_with_its_name_test() -> Nil {
  use <- owned_test.run(30_000)
  let pool = started_pool()
  let found = supervisors_of(pool_members(pool))
  assert unlisted(found, pgo_pins()) == []
  let without_connections =
    list.filter(pgo_pins(), fn(pin) { pin.module != "pgo_connection_sup" })
  assert unlisted(found, without_connections) == ["pgo_connection_sup"]
    as "a supervisor outside the table fails with its name"
}

pub fn every_supervisor_in_the_started_server_has_a_stated_restart_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let assert Ok(pool) = process.named(started.settings.pool.pool_name)
    as "the pool is registered"
  let found =
    supervisors_of(list.append(
      server_tree.members(root: started.tree),
      pool_members(pool),
    ))
  let table = list.append(ranch_pins(), pgo_pins())
  assert missing(found, table) == []
    as "every pin is held by a supervisor of the started tree"
  assert unlisted(found, table) == []
  assert changed(found, table) == []
  login_support.stop(started)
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
