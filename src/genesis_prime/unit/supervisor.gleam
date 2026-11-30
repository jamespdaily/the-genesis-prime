//// The unit supervisor: a factory supervisor that starts a unit when the map's shell carries out
//// its `StartUnit` effect, as the creature supervisor starts a creature. It is a plain
//// supervisor, not a rule: it makes no game decision.
////
//// ```
//// world supervisor (rest_for_one, 3 restarts in 10 s)       permanent
////  ├─ creature registry                                      permanent
////  ├─ unit registry: the `pg` scope, named                   permanent
////  ├─ Maps: the registry actor, named                        permanent
////  ├─ creature supervisor: factory supervisor, named         permanent
////  ├─ unit supervisor: factory supervisor, named             permanent   this module
////  │    └─ one unit per stay: service shell + unit rule, unnamed          temporary
////  └─ map supervisor: factory supervisor, named              permanent
////       └─ one map per MapId, unnamed                        temporary
////
//// a map's shell                      unit supervisor                     unit registry
////   StartUnit(watch, address, launch)
////   start_unit(launch) ──call──▶ start(UnitProcessStart(launch, run: the map's pid))
////                                 builds the unit from the launch (`unit/entry` `start`):
////                                   a fault is `InitFailed`, and no process runs
////                                 starts the shell with the unit's rule
////                                   the shell joins Unit(address) ──────▶ member
////                                   then takes its rule's first step
////   ◀── Ok / Error(reason) ◀────
////   Ok: the shell watches Unit(address)
////   Error: UnitNotStarted(watch, reason) is the rule's next input
//// ```
////
//// - **It sits after the creature supervisor and before the map supervisor** under
////   `rest_for_one`: its restart ends every map, whose units end with them, and the unit
////   registry's or Maps' restart ends it and its units. A host that lost its unit takes the
////   end of its watch (`UnitLost`), saves the last report it holds and ends with reason 8.
//// - **Each unit is temporary.** A unit that ends is never restarted: its host rebuilds
////   nothing and the client logs in again. The restart limit (`service.temporary_factory`) is
////   stated and never reached; a unit has `shutdown_ms` to give its last report once the
////   supervisor stops it (`unit/process`, input `Stopping`).
//// - **The run's pid** is the process that asks for the unit, the map's: the unit watches its
////   map by it, as a creature does, so its start never asks Maps (genesis_prime/world_map/registry).
//// - **A start that fails** gives the map's shell the reason, as the supervisor reported it,
////   and the map removes the player it placed. A supervisor that is not running is a failed
////   start.

import genesis_prime/service
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/start.{type UnitLaunch}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}

/// What the unit supervisor starts a unit with: the launch, and the pid of the run of the map
/// that asked, which the unit watches.
pub type UnitProcessStart {
  UnitProcessStart(launch: UnitLaunch, run: Pid)
}

/// The unit supervisor's messages.
pub type UnitSupervisor =
  factory_supervisor.Message(
    UnitProcessStart,
    Subject(service.Call(Mail, Outgoing)),
  )

/// The unit supervisor, named, whose children are units started by `start`, each temporary. A
/// unit has `shutdown_ms` to stop.
pub fn supervisor(
  name name: Name(UnitSupervisor),
  shutdown_ms shutdown_ms: Int,
  start start: fn(UnitProcessStart) ->
    actor.StartResult(Subject(service.Call(Mail, Outgoing))),
) -> ChildSpecification(
  factory_supervisor.Supervisor(
    UnitProcessStart,
    Subject(service.Call(Mail, Outgoing)),
  ),
) {
  service.temporary_factory(name:, shutdown_ms:, start:)
}

/// Starts the unit under the named supervisor, as the process that calls it is the run it
/// belongs to: `Ok` once it is running and joined to its address, or the reason it did not
/// start.
pub fn start_unit(
  supervisor _supervisor: Name(UnitSupervisor),
  launch _launch: UnitLaunch,
) -> Result(Nil, service.StartChildError) {
  panic as "shape: a start is service.start_child with the caller as the run"
}
