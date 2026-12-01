//// What the service shell does for a rule that starts a unit (`StartUnit`), proven on the gate.
//// Expected values come from the doc comments of `genesis_prime/platform/step/step` (`StartUnit`,
//// `UnitStarted`, `UnitNotStarted`): a unit that runs is watched at its `Unit` address and the
//// outcome is the next input after the step that ended in `StartUnit`; one that does not start
//// comes back as `UnitNotStarted` with the watch's id and no watch is opened; an effect after
//// `StartUnit` in its step is a rule's bug that ends the process. Every wait is for an event.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/service/service
import genesis_prime/platform/step/step
import gleam/erlang/process.{type Subject}
import gleam/otp/supervision.{type ChildSpecification}
import map/map_support
import root/ask_support
import support/already_there
import support/driven_time
import support/gate_rule
import tools/open_wait
import tools/owned_test

fn a_unit() -> UnitAddress {
  map_support.address(number: 5)
}

fn starting_a_unit(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  starting starting: Result(Nil, service.StartChildError),
  started started: Subject(gate_rule.Answer),
  located located: Subject(step.Address),
  at target: process.Pid,
  time time: driven_time.Time,
  during during: fn() -> Nil,
) -> ChildSpecification(Nil) {
  ask_support.reaching(
    name: gate,
    shutdown_ms: 1000,
    reach: service.Reach(
      ..service.watch_only(locate: fn(address) {
        process.send(located, address)
        case address == step.Unit(address: a_unit()) {
          True -> Ok(target)
          False -> Error(Nil)
        }
      }),
      send: fn(_to, _message) { Error(Nil) },
      start_unit: fn(launch) {
        process.send(started, launch)
        during()
        starting
      },
    ),
    time:,
  )
}

fn awaiting(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  key key: Int,
) -> Subject(gate_rule.Answer) {
  let replies = process.new_subject()
  let assert Ok(service.ToService(_)) =
    service.call(gate, gate_rule.Await(key:), fn(answer) {
      process.send(replies, answer)
    })
    as "the gate took the wait"
  replies
}

fn starting(
  gate gate: process.Name(service.Call(gate_rule.Message, gate_rule.Answer)),
  message message: gate_rule.Message,
) -> Nil {
  let assert Ok(service.ToService(_)) =
    service.call(gate, message, fn(_answer) { Nil })
    as "the gate took the start"
  Nil
}

pub fn a_unit_that_does_not_start_gives_its_starter_the_failure_as_the_next_input_and_no_later_effect_is_carried_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let target = process.spawn_unlinked(process.sleep_forever)
  let gate = process.new_name("gate")
  let started = process.new_subject()
  let located = process.new_subject()
  let tree =
    ask_support.start_tree(
      starting_a_unit(
        gate:,
        starting: Error(service.SupervisorNotRunning),
        started:,
        located:,
        at: target,
        time:,
        during: fn() { Nil },
      ),
    )
  let outcome = awaiting(gate:, key: -1)
  starting(gate, gate_rule.StartUnitAs(watch: 1, address: a_unit()))
  assert open_wait.received(from: started, what: "the shell's ask of reach")
    == gate_rule.Echoed(1)
    as "the shell asked reach to start the unit the rule named"
  assert open_wait.received(
      from: outcome,
      what: "the rule's input for the start",
    )
    == gate_rule.Opened(-1)
    as "the failed start reached the rule as UnitNotStarted with the watch's id"
  assert already_there.look(
      located,
      because: "the shell looks the address up inside start_unit, before the outcome it sent and the test took",
    )
    == Error(Nil)
    as "no watch was opened for a unit that did not start"
  process.kill(target)
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn a_unit_that_starts_gives_its_starter_the_started_input_before_any_other_test() -> Nil {
  use <- owned_test.run(30_000)
  // Another input reaches the starter while the unit is being started (the closure that starts
  // it sends the gate an `Echo`): the shell takes the outcome of the start next, before it, and
  // both answers go to one subject, so their order is the order the rule took them in.
  let time = driven_time.new()
  let target = process.spawn_unlinked(process.sleep_forever)
  let gate = process.new_name("gate")
  let started = process.new_subject()
  let located = process.new_subject()
  let answers = process.new_subject()
  let tree =
    ask_support.start_tree(
      starting_a_unit(
        gate:,
        starting: Ok(Nil),
        started:,
        located:,
        at: target,
        time:,
        during: fn() {
          let assert Ok(service.ToService(_)) =
            service.call(gate, gate_rule.Echo(99), fn(answer) {
              process.send(answers, answer)
            })
            as "the gate took the other input while the unit started"
          Nil
        },
      ),
    )
  let assert Ok(service.ToService(_)) =
    service.call(
      gate,
      gate_rule.Await(key: gate_rule.unit_key_base + 1),
      fn(answer) { process.send(answers, answer) },
    )
    as "the gate took the wait"
  starting(gate, gate_rule.StartUnitAs(watch: 1, address: a_unit()))
  assert [
      open_wait.received(from: answers, what: "the first answer"),
      open_wait.received(from: answers, what: "the second answer"),
    ]
    == [
      gate_rule.Opened(gate_rule.unit_key_base + 1),
      gate_rule.Echoed(99),
    ]
    as "the unit's outcome is taken before the input that was queued while it started"
  assert open_wait.received(
      from: located,
      what: "the shell's lookup of the unit",
    )
    == step.Unit(address: a_unit())
    as "the unit is watched at its Unit address"
  process.kill(target)
  let _reason = ask_support.stop_tree(tree)
  Nil
}

pub fn an_effect_after_start_unit_in_its_step_ends_the_process_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let target = process.spawn_unlinked(process.sleep_forever)
  let gate = process.new_name("gate")
  let tree =
    ask_support.start_tree(
      starting_a_unit(
        gate:,
        starting: Ok(Nil),
        started: process.new_subject(),
        located: process.new_subject(),
        at: target,
        time:,
        during: fn() { Nil },
      ),
    )
  let assert Ok(pid) = process.named(gate)
  let monitor = process.monitor(pid)
  starting(gate, gate_rule.StartUnitThenTimer(watch: 1, address: a_unit()))
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(down) { down })
    |> process.selector_receive_forever
  process.kill(target)
  let _reason = ask_support.stop_tree(tree)
  Nil
}
