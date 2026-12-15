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
////  ├─ map supervisor: factory supervisor, named              permanent
////  │    └─ one map per MapId, unnamed                        temporary
////  └─ unit supervisor: factory supervisor, named             permanent   this module
////       └─ one unit per stay: service shell + unit rule, unnamed          temporary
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
//// - **It is the last child, after the map supervisor** under `rest_for_one`: the world's stop
////   ends it first, so its units give `MapEnded` while their maps stand. Its own restart ends
////   its units and leaves the maps standing, so each map drops the players whose units ended; the
////   restart of any child before it ends it and its units. A host that lost its unit takes the
////   end of its watch (`UnitLost`), saves the last report it holds and ends with reason 8. A unit
////   whose map alone crashed sends `MapLost` first, and its connection joins the rebuilt map.
//// - **Each unit is temporary.** A unit that ends is never restarted: its host rebuilds
////   nothing and the client logs in again. The restart limit (`service.temporary_factory`) is
////   stated and never reached; a unit has `shutdown_ms` to give its last report once the
////   supervisor stops it (`unit/process`, input `Stopping`).
//// - **The run's pid** is the process that asks for the unit, the map's: the unit watches its
////   map by it, as a creature does, so its start never asks Maps (genesis_prime/map/registry).
//// - **A start that fails** gives the map's shell the reason, as the supervisor reported it,
////   and the map removes the player it placed. A supervisor that is not running is a failed
////   start.

import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/service/service.{type Reach}
import genesis_prime/platform/service/shell.{type ServiceTime} as service_shell
import genesis_prime/platform/socket/script.{type Players, type Script}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/unit/entry
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/process as unit_process
import genesis_prime/unit/registry.{type UnitRegistry} as unit_registry
import genesis_prime/unit/start.{type UnitLaunch}
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result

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
  supervisor supervisor: Name(UnitSupervisor),
  launch launch: UnitLaunch,
) -> Result(Nil, service.StartChildError) {
  service.start_child(
    supervisor:,
    argument: UnitProcessStart(launch:, run: process.self()),
  )
  |> result.replace(Nil)
}

/// Starts one unit as the supervisor asks: the unit's settings from the launch (a fault of the
/// tables is `InitFailed`, and no process runs), and the shell of the unit's rule
/// (`unit/process`), which joins `Unit(address)` in `registry` as it starts. `reach` is what the
/// unit watches and sends by, made for this start by the server (the map's run is
/// `start.run`).
pub fn start_process(
  start start: UnitProcessStart,
  registry registry: UnitRegistry,
  unit_settings unit_settings: UnitSettings,
  entry_deadline_ms entry_deadline_ms: Int,
  shutdown_ms shutdown_ms: Int,
  players players: Players,
  reach reach: Reach(Outgoing),
) -> actor.StartResult(Subject(service.Call(Mail, Outgoing))) {
  case
    unit_process.settings(
      launch: start.launch,
      unit_settings:,
      entry_deadline_ms:,
    ),
    players(start.launch.ordinal)
  {
    Error(entry.NoBaseHealth(text:)), _ -> Error(actor.InitFailed(text))
    Ok(_), Error(Nil) ->
      Error(actor.InitFailed(
        "no script is held for the connection of ordinal "
        <> int.to_string(start.launch.ordinal),
      ))
    Ok(settings), Ok(script) -> {
      script.dispatched()
      service_shell.start_unnamed(service_shell.Settings(
        rule: unit_process.rule(settings),
        reach:,
        directory: service.no_asks,
        shutdown_ms:,
        found_at: Some(service_shell.FoundAt(
          scope: unit_registry.scope(registry),
          address: step.Unit(address: start.launch.placement.address),
        )),
        time: started_by(
          script:,
          stamp: start.launch.stamp,
          writer: start.launch.writer,
          shell: unit_process.rule_name,
        ),
      ))
    }
  }
}

/// The unit's time: its player's script, except that the unit's start (its only `Accepted`
/// input) takes the time the host stamped on the join, as the script's `caused` gives it, so a
/// replay of the player's recording gives the start no line of its own. `dispatched` was called
/// before the start, and `caused` takes that message in flight. Every other input is written as
/// a line of its connection's recording, named by `shell`, through `writer` when there is one,
/// after the script gives it its time and before the rule's step. A line the writer does not
/// take is the writer's to report: the unit goes on.
fn started_by(
  script script: Script,
  stamp stamp: Now,
  writer writer: Option(Writer),
  shell shell: String,
) -> ServiceTime {
  service_shell.ServiceTime(
    ..service_shell.script_time(script:),
    clock: fn(taking) {
      case taking {
        wire_recording.Accepted -> script.caused(stamp)
        wire_recording.Read(..)
        | wire_recording.Woken
        | wire_recording.TimerFired(..)
        | wire_recording.Answered(..)
        | wire_recording.WatchEnded
        | wire_recording.Stopping
        | wire_recording.PeerClosed
        | wire_recording.ReadFailed
        | wire_recording.WriteFailed -> {
          let now = script.clock(taking)
          case writer {
            Some(writer) -> {
              let _written =
                writer.taken_by(writer, shell:, at: now, input: taking)
              now
            }
            None -> now
          }
        }
      }
    },
  )
}
