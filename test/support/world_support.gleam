//// A world subtree as the server builds it, for the tests that start maps and
//// their creatures, and the connections that see them: a registry the maps and
//// creatures find their players' connections in, and players' connections that
//// are plain processes handing what they are sent to the test.

import character/world_entry_support
import genesis_prime/map/message as map_message
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/group_registry
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/socket/script
import genesis_prime/platform/step/step.{type Address, Connection, ConnectionId}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/unit/creature/creature_registry.{type CreatureRegistry}
import genesis_prime/unit/creature/creature_supervisor
import genesis_prime/unit/exchange.{type StaySent}
import genesis_prime/unit/registry.{type UnitRegistry} as unit_registry
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import root/ask_support
import shared/creature/spawn_support
import support/character_tables
import support/driven_time
import support/send_gate.{type Gate}
import support/supervisor_children
import tools/open_wait

/// What a stand-in connection is handed: a send of the map or a creature to its player's unit
/// (the stand-in is its own unit), and the marker `sent_before_the_marker` sends through the
/// registry.
pub type Message {
  ForUnit(address: UnitAddress, sent: StaySent)
  Marker
}

/// A running world: its supervisor, Maps, the creatures' registry, the registry the
/// players' connections are found in and the driven clock its maps and creatures run on.
pub type World {
  World(
    time: driven_time.Time,
    gate: Option(Gate),
    tree: Pid,
    maps: process.Name(world_map_registry.Message),
    creatures: CreatureRegistry,
    creature_supervisor: process.Name(creature_supervisor.CreatureSupervisor),
    connections: Registry(Message),
    units: UnitRegistry,
  )
}

/// The creature processes the creature supervisor runs now.
pub fn creature_pids(world world: World) -> List(Pid) {
  let assert Ok(supervisor) = process.named(world.creature_supervisor)
    as "the creature supervisor runs"
  supervisor_children.in_start_order(supervisor)
}

/// The world `start` makes, with its maps' sends to connections held at a gate the test
/// closes and opens (`send_gate`): the gate is open until the test closes it.
pub fn start_gated(
  time time: driven_time.Time,
  spawns spawns: List(Spawn),
  respawn_ms respawn_ms: Int,
  idle_stop_ms idle_stop_ms: Int,
  sweep_ms sweep_ms: Int,
) -> World {
  started(
    time:,
    spawns:,
    respawn_ms:,
    idle_stop_ms:,
    sweep_ms:,
    gate: Some(send_gate.start()),
    book: creature_route_book.empty(),
  )
}

/// A world whose maps stand a creature at each of the spawns a player sees: the
/// spawns are put in the world's term (World 3460's), a spawn returns
/// `respawn_ms` after its creature crashed, a creature that no player has
/// seen for `idle_stop_ms` stops at the next sweep, and the sweep runs every
/// `sweep_ms`. Its maps and creatures take their time from `time`: their
/// timers fire only when the test advances it.
pub fn start(
  time time: driven_time.Time,
  spawns spawns: List(Spawn),
  respawn_ms respawn_ms: Int,
  idle_stop_ms idle_stop_ms: Int,
  sweep_ms sweep_ms: Int,
) -> World {
  started(
    time:,
    spawns:,
    respawn_ms:,
    idle_stop_ms:,
    sweep_ms:,
    gate: None,
    book: creature_route_book.empty(),
  )
}

/// The same for spawns that walk the routes of `book`: a spawn with a route is found by the sphere of its route.
pub fn start_routed(
  time time: driven_time.Time,
  spawns spawns: List(Spawn),
  book book: creature_route_book.RouteBook,
  respawn_ms respawn_ms: Int,
  idle_stop_ms idle_stop_ms: Int,
  sweep_ms sweep_ms: Int,
) -> World {
  started(
    time:,
    spawns:,
    respawn_ms:,
    idle_stop_ms:,
    sweep_ms:,
    gate: None,
    book:,
  )
}

fn started(
  time time: driven_time.Time,
  spawns spawns: List(Spawn),
  respawn_ms respawn_ms: Int,
  idle_stop_ms idle_stop_ms: Int,
  sweep_ms sweep_ms: Int,
  gate gate: Option(Gate),
  book book: creature_route_book.RouteBook,
) -> World {
  let maps = process.new_name("maps")
  let connections = registry.new()
  let creatures = creature_registry.new()
  let creature_supervisor = process.new_name("creature_supervisor")
  let key =
    spawn_support.key_in_routed(world_id: 3460, spawns:, book:, respawn_ms:)
  let units = unit_registry.new()
  let world =
    server.World(
      maps:,
      map_supervisor: process.new_name("map_supervisor"),
      maps_call_ms: ask_support.beyond_the_test_ms,
      maps_reach: fn(reach) {
        service.Reach(
          ..reach,
          send: fn(to, outgoing) {
            case to {
              step.Unit(address:) ->
                told_to_the_stand_in(units:, gate:, address:, outgoing:)
              step.Sessions
              | step.HandOff
              | step.Store
              | step.Maps
              | step.Map(..)
              | step.Connection(..)
              | step.Creature(..)
              | step.CharacterNamed(..)
              | step.ZoneChannel(..)
              | step.RealmChannel(..)
              | step.GuildChannel(..)
              | step.HomeVisitors(..)
              | step.CustomChannel(..)
              | step.WhoIndex
              | step.WhoTable
              | step.Groups
              | step.Guilds
              | step.Channels
              | step.Trades -> reach.send(to, outgoing)
            }
          },
          start_unit: fn(outgoing) {
            stand_in_started(connections:, units:, outgoing:)
          },
        )
      },
      map_shutdown_ms: 1000,
      creatures:,
      map_tells: group_registry.new(label: "map_tells"),
      creature_supervisor:,
      creature_shutdown_ms: 1000,
      units:,
      unit_supervisor: process.new_name("unit_supervisor"),
      unit_shutdown_ms: 1000,
      unit_entry_deadline_ms: 60_000,
      idle_stop_ms:,
      sweep_ms:,
      spawns: key,
    )
  let tree =
    supervisor.new(supervisor.RestForOne)
    |> supervisor.restart_tolerance(intensity: 3, period: 10)
    |> supervisor.add(registry.supervised(connections))
  let assert Ok(started) =
    server.add_world(
      tree:,
      world:,
      time: driven_time.service_time(time),
      realm_id: 1,
      tables: character_tables.shared(),
      reach: service.Reach(
        locate: fn(address) { locate(connections:, units:, address:) },
        send: fn(_to, _outgoing) { Error(Nil) },
        start_creature: fn(_creature) { Error(service.SupervisorNotRunning) },
        start_unit: fn(_launch) { Error(service.SupervisorNotRunning) },
      ),
      unit_settings: world_entry_support.unit_settings(),
      players: script.operating_system_player,
      unit_reach: service.watch_only(locate: fn(address) {
        locate(connections:, units:, address:)
      }),
    )
    |> supervisor.start
    as "the world tree started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  World(
    time:,
    gate:,
    tree: started.pid,
    maps:,
    creatures:,
    creature_supervisor:,
    connections:,
    units:,
  )
}

/// Stops the world's tree and waits for it to end, as a test that drives its clock
/// does before it returns, while the clock its maps and creatures read still runs
/// (the clock ends with the test).
pub fn stop(world world: World) -> Nil {
  let _reason = ask_support.stop_tree(world.tree)
  Nil
}

fn locate(
  connections connections: Registry(Message),
  units units: UnitRegistry,
  address address: Address,
) -> Result(Pid, Nil) {
  case address {
    Connection(connection:) -> registry.find(connections, connection)
    step.Unit(address: unit) -> unit_registry.find(units, unit)
    step.Sessions
    | step.HandOff
    | step.Store
    | step.Maps
    | step.Map(..)
    | step.Creature(..)
    | step.CharacterNamed(..)
    | step.ZoneChannel(..)
    | step.RealmChannel(..)
    | step.GuildChannel(..)
    | step.HomeVisitors(..)
    | step.CustomChannel(..)
    | step.WhoIndex
    | step.WhoTable
    | step.Groups
    | step.Guilds
    | step.Channels
    | step.Trades -> Error(Nil)
  }
}

/// The map's start of a unit stood in for: the connection the launch names, a plain process of the
/// test, becomes the unit at the launch's address, so what the map sends the unit reaches the
/// test and no unit process starts.
fn stand_in_started(
  connections connections: Registry(Message),
  units units: UnitRegistry,
  outgoing outgoing: map_message.Outgoing,
) -> Result(Nil, service.StartChildError) {
  case server.unit_launch(outgoing:) {
    Ok(launch) ->
      case registry.find(connections, launch.link) {
        Ok(stand_in) -> {
          group_registry.join(
            unit_registry.scope(units),
            step.Unit(address: launch.placement.address),
            stand_in,
          )
          Ok(Nil)
        }
        Error(Nil) -> Error(service.SupervisorNotRunning)
      }
    Error(Nil) -> Error(service.SupervisorNotRunning)
  }
}

/// What the map sent the unit at `address`, handed to the stand-in that is the unit, or held at
/// the gate.
fn told_to_the_stand_in(
  units units: UnitRegistry,
  gate gate: Option(Gate),
  address address: UnitAddress,
  outgoing outgoing: map_message.Outgoing,
) -> Result(Nil, Nil) {
  case gate {
    None -> deliver(units:, address:, outgoing:)
    Some(gate) -> {
      send_gate.send(gate:, carry: fn() {
        let _delivered = deliver(units:, address:, outgoing:)
        Nil
      })
      Ok(Nil)
    }
  }
}

fn deliver(
  units units: UnitRegistry,
  address address: UnitAddress,
  outgoing outgoing: map_message.Outgoing,
) -> Result(Nil, Nil) {
  use sent <- result.try(server.stay_sent(outgoing:))
  use pid <- result.map(unit_registry.find(units, address))
  group_registry.deliver_to(pid, ForUnit(address:, sent:))
}

/// The gate the maps' sends to connections pass, of a world made with `start_gated`.
pub fn gate(world world: World) -> Gate {
  let assert Some(gate) = world.gate
    as "the world was started with a gate (`start_gated`)"
  gate
}

/// A process that is the connection with this id until the test ends, and hands
/// the test each message the world sends it, in the order it arrives.
pub fn connection(world world: World, id id: Int) -> Subject(Message) {
  let received = process.new_subject()
  join_connection(world:, id:, handle: process.send(received, _))
  received
}

/// Ends the process that is the connection with this id, as a connection ends that sends
/// no leave, and returns once it has ended.
pub fn end_connection(world world: World, id id: Int) -> Nil {
  let assert Ok(pid) = registry.find(world.connections, ConnectionId(id))
    as "the connection is in the registry"
  let monitor = process.monitor(pid)
  process.kill(pid)
  let _reason =
    ask_support.ended(watched: monitor, what: "the connection to end")
  Nil
}

/// A process that is the connection with this id until the test ends and keeps
/// nothing it is sent, for a test whose player must stay in the world but that
/// reads none of what the world sends: a test body holds each message it is
/// handed until it reads it, and a crowd's frames would fill its mailbox.
pub fn connection_that_keeps_nothing(world world: World, id id: Int) -> Nil {
  join_connection(world:, id:, handle: fn(_message) { Nil })
}

fn join_connection(
  world world: World,
  id id: Int,
  handle handle: fn(Message) -> Nil,
) -> Nil {
  let ready = process.new_subject()
  let _pid =
    process.spawn_unlinked(fn() {
      registry.join(world.connections, connection: ConnectionId(id))
      let selector =
        registry.select_delivered(
          world.connections,
          process.new_selector(),
          fn(message) { message },
        )
      process.send(ready, Nil)
      handle_each(selector:, handle:)
    })
  open_wait.received(from: ready, what: "the connection to join the registry")
}

/// Everything the world sent the connection `id` (the one `connection` made, whose messages
/// `received` holds) before this call, in the order it came. The clock's participants are
/// quiet first, so a message a creature told its map has been relayed by it. A marker then goes
/// to the connection through the registry and the forwarding process hands it to the test after
/// every message it held, so what comes back before the marker is all that was sent: a check
/// that expects nothing inspects this batch, never a read that returns when no message is
/// waiting yet.
pub fn sent_before_the_marker(
  world world: World,
  id id: Int,
  received received: Subject(Message),
) -> List(Message) {
  driven_time.wait_until_quiet(world.time)
  let assert Ok(Nil) =
    registry.deliver(
      registry: world.connections,
      connection: ConnectionId(id),
      message: Marker,
    )
    as "the connection is a member of the registry"
  until_the_marker(received:, before: [])
}

fn until_the_marker(
  received received: Subject(Message),
  before before: List(Message),
) -> List(Message) {
  case
    open_wait.received(
      from: received,
      what: "the marker sent through the connection to come back",
    )
  {
    Marker -> list.reverse(before)
    ForUnit(..) as other ->
      until_the_marker(received:, before: [other, ..before])
  }
}

fn handle_each(
  selector selector: process.Selector(Message),
  handle handle: fn(Message) -> Nil,
) -> Nil {
  handle(process.selector_receive_forever(selector))
  handle_each(selector:, handle:)
}
