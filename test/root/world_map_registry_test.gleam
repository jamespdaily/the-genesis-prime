//// Maps and the maps it starts (`genesis_prime/map/registry`), started under
//// a world supervisor as the server's tree starts them. Expected values come
//// from these places.
//// - The doc comment of `genesis_prime/map/registry`: the first find for
////   a map starts it, the next finds the same run; each start has an
////   incarnation, unique in the node's life; `find` answers only the run with
////   the incarnation it is given and never starts a map; a map that ended is
////   started again, with a new incarnation, by the next `find_or_start`; the
////   deadline of a find is the asker's, and Maps not running, or a start that
////   fails, is `Error(Nil)` for `find_or_start`; `find` says `NotFound` for a
////   map that is not running as that run (or Maps not running) and `NoReply`
////   for a Maps that gives no answer by the deadline, and `ask_run` sends only
////   to the run `find` finds: a map not running is `Error(Nil)`, and a Maps
////   that gives no answer is `NoReplyInTime` and never `NotRunning`.
//// - The map's doc comment (`genesis_prime/map/map`): a player's
////   connection is watched, and its end removes the player.
//// - OTP's supervisor: a child exits with `shutdown` when told to, and a
////   permanent child is restarted when it crashes.
//// Every wait is for an event, with a deadline a passing test never reaches.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/map/message as map_message
import genesis_prime/map/registry.{type MapProcess} as world_map_registry
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/group_registry
import genesis_prime/platform/service/service
import genesis_prime/platform/service/shell.{type ServiceTime} as service_shell
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/registry.{type Registry}
import genesis_prime/platform/socket/script
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step.{
  type Address, Connection, ConnectionId, Input, Now, OwnEvent,
}
import genesis_prime/platform/store/store.{type Character}
import genesis_prime/root/server
import genesis_prime/unit/creature/creature_registry
import genesis_prime/unit/exchange.{FromMap}
import genesis_prime/unit/mail.{type Outgoing}
import genesis_prime/unit/registry as unit_registry
import genesis_prime/unit/start.{type UnitLaunch, UnitLaunch}
import genesis_prime/unit/supervisor as unit_supervisor
import gleam/erlang/atom
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/function
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/set
import root/ask_support
import root/unit_take_support
import shared/creature/spawn_support
import support/already_there
import support/character_support
import support/character_tables
import support/connection_rule_support as support
import support/driven_time
import support/event_wait
import support/fixture_tables
import support/game_connection_support
import support/join_support
import support/mailbox_support
import support/place_support
import support/supervisor_children
import support/unit_driver
import tools/open_wait
import tools/owned_test

/// The world supervisor as the server builds it, with the names it was built
/// with, a registry the maps find their players' connections in, and, when the
/// test records, the folder of the maps' recordings.
type World {
  World(
    tree: Pid,
    maps: Name(world_map_registry.Message),
    map_supervisor: Name(world_map_registry.MapSupervisor),
    registry: Registry(Nil),
    units: unit_registry.UnitRegistry,
    unit_supervisor: Name(unit_supervisor.UnitSupervisor),
  )
}

/// The world on the node's own time, with a call to Maps that ends after 1 s: for
/// the tests that check a deadline passing.
fn start_world() -> World {
  start_world_on(time: service_shell.real_time(), maps_call_ms: 1000)
}

/// The world on the driven clock `time`, with a call to Maps far beyond the
/// test's deadline.
fn start_driven_world(time time: driven_time.Time) -> World {
  start_world_on(
    time: driven_time.service_time(time),
    maps_call_ms: ask_support.beyond_the_test_ms,
  )
}

fn start_world_on(
  time time: ServiceTime,
  maps_call_ms maps_call_ms: Int,
) -> World {
  start_world_sending(time:, maps_call_ms:, sink: None)
}

/// The world as `start_world_on` starts it, whose units, when `sink` is given, send it what they
/// send their host and their map, with the address it goes to.
fn start_world_sending(
  time time: ServiceTime,
  maps_call_ms maps_call_ms: Int,
  sink sink: Option(Subject(#(Address, Outgoing))),
) -> World {
  let maps_name = process.new_name("maps")
  let map_supervisor_name = process.new_name("map_supervisor")
  let units = unit_registry.new()
  let unit_supervisor_name = process.new_name("unit_supervisor")
  let scope = registry.new()
  let world =
    server.World(
      maps: maps_name,
      map_supervisor: map_supervisor_name,
      maps_call_ms:,
      maps_reach: function.identity,
      map_shutdown_ms: 1000,
      creatures: creature_registry.new(),
      map_tells: group_registry.new(label: "map_tells"),
      creature_supervisor: process.new_name("creature_supervisor"),
      creature_shutdown_ms: 1000,
      units:,
      unit_supervisor: unit_supervisor_name,
      unit_shutdown_ms: 1000,
      unit_entry_deadline_ms: 60_000,
      idle_stop_ms: 60_000,
      sweep_ms: 10_000,
      spawns: spawn_support.key_without_spawns(),
    )
  let tree =
    supervisor.new(supervisor.RestForOne)
    |> supervisor.restart_tolerance(intensity: 3, period: 10)
    |> supervisor.add(registry.supervised(scope))
  let assert Ok(started) =
    server.add_world(
      tree:,
      world:,
      time:,
      realm_id: 1,
      tables: character_tables.shared(),
      reach: service.watch_only(locate: locate(scope, _)),
      unit_settings: world_entry_support.unit_settings(),
      players: script.operating_system_player,
      unit_reach: service.Reach(
        ..service.watch_only(locate: locate(scope, _)),
        send: fn(to, outgoing) {
          case sink {
            Some(sink) -> {
              process.send(sink, #(to, outgoing))
              Ok(Nil)
            }
            None -> Error(Nil)
          }
        },
      ),
    )
    |> supervisor.start
    as "the world tree started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  World(
    tree: started.pid,
    maps: maps_name,
    map_supervisor: map_supervisor_name,
    registry: scope,
    units:,
    unit_supervisor: unit_supervisor_name,
  )
}

fn locate(scope: Registry(Nil), address: Address) -> Result(Pid, Nil) {
  case address {
    Connection(connection:) -> registry.find(scope, connection)
    step.Sessions
    | step.HandOff
    | step.Store
    | step.Maps
    | step.Map(..)
    | step.Unit(..)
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

/// A process that is the connection with this id until it is stopped.
fn connection(world: World, id: Int) -> Pid {
  let ready = process.new_subject()
  let pid =
    process.spawn_unlinked(fn() {
      registry.join(world.registry, connection: ConnectionId(id))
      process.send(ready, Nil)
      process.sleep_forever()
    })
  let Nil =
    open_wait.received(from: ready, what: "the connection to join the registry")
  pid
}

const nexus = MapId(world_id: 426, instance: 0)

const ship = MapId(world_id: 3460, instance: 0)

fn started(world: World, map: MapId) -> MapProcess {
  let assert Ok(found) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        world.maps,
        map,
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "Maps started the map or found it running"
  found
}

/// What Maps answers a find of the run of `map` with `incarnation`, waited for
/// with no limit of its own.
fn found_run(
  world world: World,
  map map: MapId,
  incarnation incarnation: Int,
) -> Result(MapProcess, world_map_registry.FindFailure) {
  open_wait.named("Maps to answer the find", fn() {
    world_map_registry.find(
      world.maps,
      map,
      incarnation:,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
  })
}

/// The join of the connection as `character`, at the live character's place.
fn join_of(id id: Int, character character: Character) -> map_message.Message {
  map_message.Join(
    joiner: step.ConnectionId(id),
    character:,
    place: place_support.live_character_place(),
    alive: True,
    hidden: set.new(),
    start: join_support.start(),
    ordinal: 1,
    stamp: step.Now(monotonic_ms: 0, filetime: 0),
    writer: None,
    plugs: [],
  )
}

/// What a join of the connection, as `character`, to the running map was
/// answered with.
fn joined_as(
  found found: MapProcess,
  id id: Int,
  character character: Character,
) -> map_message.Outgoing {
  let #(_, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(found.subject, join_of(id:, character:), reply)
    })
  answer
}

/// The unit id and the incarnation a join of the connection, as the character
/// 100 more than its id, to the running map was answered with.
fn joined(found: MapProcess, id: Int) -> #(Int, Int) {
  let assert map_message.Joined(unit:, incarnation:, ..) =
    joined_as(
      found:,
      id:,
      character: character_support.character(number: 100 + id),
    )
  #(unit.unit_id, incarnation)
}

pub fn the_first_find_for_a_map_starts_it_and_the_second_finds_the_same_run_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  assert found_run(world:, map: ship, incarnation: 1)
    == Error(world_map_registry.NotFound)
    as "find never starts a map: no map is running"
  let first = started(world, ship)
  let second = started(world, ship)
  assert second == first
    as "the second find answers the process, subject and incarnation of the first: the map is not started twice"
  assert found_run(world:, map: ship, incarnation: first.incarnation)
    == Ok(first)
    as "find with the incarnation of the run that is running answers it"
  assert found_run(world:, map: ship, incarnation: first.incarnation + 1)
    == Error(world_map_registry.NotFound)
    as "another incarnation is another run: a watch on a run that ended ends at once"
  let other = started(world, nexus)
  assert other.pid != first.pid && other.incarnation != first.incarnation
    as "each map is a process of its own, and each start has its own incarnation"
  assert started(world, ship) == first
    as "starting another map left the first running"
}

pub fn concurrent_finds_for_one_map_start_it_once_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let results = process.new_subject()
  list.each([1, 2, 3, 4, 5, 6, 7, 8], fn(_) {
    process.spawn_unlinked(fn() {
      process.send(
        results,
        world_map_registry.find_or_start(
          world.maps,
          ship,
          deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
        ),
      )
    })
  })
  let found =
    list.map([1, 2, 3, 4, 5, 6, 7, 8], fn(_) {
      let assert Ok(found) =
        open_wait.received(from: results, what: "each find to be answered")
        as "each find was answered with a map run"
      found
    })
  assert list.unique(found) |> list.length == 1
    as "one actor serialises the finds, so two connections that enter a map at once never start it twice"
}

/// The map a character holding residence `residence_id` of the Skyplot property joins.
fn map_of_residence(residence residence_id: Int) -> MapId {
  residence_map.map_of(
    tables: fixture_tables.shared(),
    place: world_entry_support.skyplot_place(),
    residence: Some(store.HeldResidence(
      residence_id:,
      housing_property_info_id: 35,
    )),
    character_id: store.character_id(1),
    group_id: 0,
    held: None,
  )
}

pub fn the_registry_starts_one_map_per_residence_and_finds_only_started_ones_test() -> Nil {
  use <- owned_test.run(30_000)
  // The registry keys a map by its whole `MapId`, so the maps of two residences of World 1229
  // are two runs of their own (the module doc: one map per `MapId`), and a find that never
  // starts finds none that was not started.
  let time = driven_time.new()
  let world = start_driven_world(time:)
  assert map_of_residence(residence: 1) == MapId(world_id: 1229, instance: 1)
    && map_of_residence(residence: 2) == MapId(world_id: 1229, instance: 2)
    && map_of_residence(residence: 3) == MapId(world_id: 1229, instance: 3)
    as "the instance is the residence id, in the Skyplot's world"
  assert found_run(world:, map: map_of_residence(residence: 3), incarnation: 1)
    == Error(world_map_registry.NotFound)
    as "find never starts a map: none runs"
  let first = started(world, map_of_residence(residence: 1))
  let second = started(world, map_of_residence(residence: 2))
  assert first.pid != second.pid && first.incarnation != second.incarnation
    as "the second residence's map is a process of its own, with its own incarnation"
  assert started(world, map_of_residence(residence: 1)) == first
    as "a second find of the first residence's map finds the run: it is not started twice"
  assert found_run(
      world:,
      map: map_of_residence(residence: 1),
      incarnation: first.incarnation,
    )
    == Ok(first)
    as "find answers the run of the first residence's map"
  assert found_run(
      world:,
      map: map_of_residence(residence: 2),
      incarnation: second.incarnation,
    )
    == Ok(second)
    as "and the run of the second residence's"
  assert found_run(
      world:,
      map: map_of_residence(residence: 2),
      incarnation: first.incarnation,
    )
    == Error(world_map_registry.NotFound)
    as "a run is found by its own map: the first run's incarnation is not the second map's"
  list.each([first.incarnation, second.incarnation], fn(incarnation) {
    assert found_run(world:, map: map_of_residence(residence: 3), incarnation:)
      == Error(world_map_registry.NotFound)
      as "a residence whose map was never started is not found, and the finds before did not start it"
  })
  assert world_map_registry.running(
      world.maps,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
    == Ok([
      world_map_registry.RunningMap(
        map: map_of_residence(residence: 1),
        process: first,
      ),
      world_map_registry.RunningMap(
        map: map_of_residence(residence: 2),
        process: second,
      ),
    ])
    as "Maps lists the two maps of the residences that were started, and no third"
}

pub fn a_map_that_ended_is_started_again_with_a_new_incarnation_and_the_old_run_is_not_found_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let first = started(world, ship)
  let ended = process.monitor(first.pid)
  process.kill(first.pid)
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the first map run to end when killed",
    )
  // Maps takes the end of the map from its monitor; the old run is not found
  // once it has.
  await_not_found(world:, map: ship, incarnation: first.incarnation)
  let again = started(world, ship)
  assert again.pid != first.pid && again.incarnation != first.incarnation
    as "the next find started the map again, empty, as another run"
  assert found_run(world:, map: ship, incarnation: first.incarnation)
    == Error(world_map_registry.NotFound)
    as "a find with the old incarnation is an error: a player's connection that watches the old run learns it ended"
  assert found_run(world:, map: ship, incarnation: again.incarnation)
    == Ok(again)
}

pub fn maps_lists_each_running_map_with_its_incarnation_and_drops_one_that_ended_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let listed = fn() {
    world_map_registry.running(
      world.maps,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
  }
  assert listed() == Ok([])
    as "Maps answered and no map runs yet: an empty list"
  let first = started(world, ship)
  let other = started(world, nexus)
  assert listed()
    == Ok([
      world_map_registry.RunningMap(map: nexus, process: other),
      world_map_registry.RunningMap(map: ship, process: first),
    ])
    as "each running map with the process and incarnation the find answered, in the order of the maps' ids"
  let ended = process.monitor(first.pid)
  process.kill(first.pid)
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the first map run to end when killed",
    )
  event_wait.until("Maps stops listing the map that ended", fn() {
    listed() == Ok([world_map_registry.RunningMap(map: nexus, process: other)])
  })
}

pub fn a_map_that_ended_keeps_no_player_so_the_same_connection_joins_the_new_run_as_unit_1_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let first = started(world, ship)
  let _connection = connection(world, 1)
  let assert map_message.Joined(unit: before, ..) =
    joined_as(
      found: first,
      id: 1,
      character: character_support.character(number: 101),
    )
  assert before.unit_id == 1 && before.character_id == 101
    as "the connection is unit 1 of the first run, as character 101"
  let ended = process.monitor(first.pid)
  process.kill(first.pid)
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the first map run to end when killed",
    )
  await_not_found(world:, map: ship, incarnation: first.incarnation)
  let again = started(world, ship)
  let assert map_message.Joined(unit: after, incarnation:, ..) =
    joined_as(
      found: again,
      id: 1,
      character: character_support.character(number: 900),
    )
  assert after.unit_id == 1 && after.character_id == 900
    as "the new run holds no player of the old one: the same connection joins it as a new player, unit 1, built from the new Join, where a kept player would answer the old unit of character 101"
  assert incarnation == again.incarnation
}

/// Waits until Maps no longer finds the run with the incarnation, which it
/// does once it has taken the map's end from its monitor. It stays a poll, not
/// a `driven_time.wait_for`: the map's exit signals Maps and the test's own
/// monitor as two receivers with no order between them, so when the test's
/// answer returns, Maps may not have the end in its mailbox yet, and the
/// barrier would look too early and fail a run that was on its way.
fn await_not_found(
  world world: World,
  map map: MapId,
  incarnation incarnation: Int,
) -> Nil {
  event_wait.until("Maps stops finding a map that ended", fn() {
    found_run(world:, map:, incarnation:) == Error(world_map_registry.NotFound)
  })
}

pub fn an_ask_is_given_up_at_the_askers_deadline_and_maps_not_running_is_an_error_test() -> Nil {
  use <- owned_test.run(30_000)
  let world = start_world()
  assert world_map_registry.find_or_start(
      world.maps,
      ship,
      deadline_ms: ask_support.monotonic_ms() - 1,
    )
    == Error(Nil)
    as "a deadline that has passed leaves no time to wait for Maps' answer"
  let nobody = process.new_name("no_maps")
  assert world_map_registry.find_or_start(
      nobody,
      ship,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
    == Error(Nil)
    as "Maps is not running: no process holds its name"
  assert world_map_registry.find(
      nobody,
      ship,
      incarnation: 1,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
    == Error(world_map_registry.NotFound)
}

pub fn an_ask_past_its_deadline_is_never_sent_to_maps_test() -> Nil {
  use <- owned_test.run(30_000)
  let stand_in = process.new_name("stand_in_maps")
  let assert Ok(Nil) = process.register(process.self(), stand_in)
    as "the test process holds the name Maps would"
  assert world_map_registry.find_or_start(
      stand_in,
      ship,
      deadline_ms: ask_support.monotonic_ms() - 1,
    )
    == Error(Nil)
  let anything =
    process.new_selector() |> process.select_other(fn(message) { message })
  assert already_there.look_selected(
      anything,
      because: "find_or_start ran in this process and the registered name is this process, so a send would be this process's own earlier send",
    )
    == Error(Nil)
    as "the asker's deadline had passed before it sent, so Maps is never asked: the find would start a map nobody waits for"
}

pub fn a_map_gives_each_player_a_unit_id_and_never_gives_one_twice_after_a_leave_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let found = started(world, ship)
  let first_connection = connection(world, 1)
  assert joined(found, 1) == #(1, found.incarnation)
    as "the first player of the map is unit 1, in the run Maps started"
  let _second = connection(world, 2)
  assert joined(found, 2) == #(2, found.incarnation)
    as "the second joins and is a unit of its own"
  let ended = process.monitor(first_connection)
  process.kill(first_connection)
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the first connection to end when killed",
    )
  // The next joiner is another connection: a rejoin by the killed one's id
  // would race the map's taking of its end, which comes from another sender
  // than this test's join. That the end removes the player is the rule's,
  // tested in map_test.
  let _next = connection(world, 4)
  assert joined(found, 4) == #(3, found.incarnation)
    as "a player that joins after one has left is a new unit, never unit 1 again"
}

pub fn a_restart_of_maps_ends_every_map_and_the_map_supervisor_restarts_with_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let first = started(world, ship)
  let assert Ok(maps_pid) = process.named(world.maps) as "Maps is registered"
  let assert Ok(supervisor_pid) = process.named(world.map_supervisor)
    as "the map supervisor is registered"
  let ended = process.monitor(first.pid)
  process.kill(maps_pid)
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the first map run to end when the map supervisor is killed",
    )
  let new_maps = ask_support.await_new_pid(name: world.maps, not: maps_pid)
  assert new_maps != maps_pid as "the supervisor restarted Maps"
  // Under rest_for_one the map supervisor restarts after Maps, so a request
  // that reaches the new Maps before the new map supervisor is answered
  // `Error(Nil)`, since the start fails: a handled gap, so the test asks only
  // once the map supervisor runs again.
  let new_supervisor =
    ask_support.await_new_pid(name: world.map_supervisor, not: supervisor_pid)
  assert new_supervisor != supervisor_pid
    as "the supervisor restarted the map supervisor"
  let again = started(world, ship)
  assert again.pid != first.pid && again.incarnation != first.incarnation
    as "rest_for_one: the map supervisor restarted with Maps, so every map ended, and a registry that lost its list never starts a second copy of a running map"
}

pub fn a_unit_registry_restart_ends_the_units_and_the_maps_after_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let #(first, placement, unit) = a_unit_in_a_run(world:)
  let assert Ok(maps_pid) = process.named(world.maps) as "Maps is registered"
  let assert Ok(unit_supervisor_pid) = process.named(world.unit_supervisor)
    as "the unit supervisor is registered"
  let assert Ok(map_supervisor_pid) = process.named(world.map_supervisor)
    as "the map supervisor is registered"
  let assert Ok(units_pid) =
    group_registry.process(unit_registry.scope(world.units))
    as "the unit registry's scope is running"
  let unit_ended = process.monitor(unit)
  let map_ended = process.monitor(first.pid)
  process.kill(units_pid)
  let _reason =
    ask_support.ended(
      watched: unit_ended,
      what: "the unit to end with the unit registry",
    )
  let _reason =
    ask_support.ended(
      watched: map_ended,
      what: "the map run to end with the unit registry",
    )
  let _new_supervisor =
    ask_support.await_new_pid(
      name: world.unit_supervisor,
      not: unit_supervisor_pid,
    )
  let _new_maps = ask_support.await_new_pid(name: world.maps, not: maps_pid)
  // The map supervisor is the last child but one the world's restart starts: a find that
  // reaches Maps before it is up cannot start a run.
  let _new_map_supervisor =
    ask_support.await_new_pid(
      name: world.map_supervisor,
      not: map_supervisor_pid,
    )
  assert unit_registry.find(world.units, placement.address) == Error(Nil)
    as "the restarted registry holds no unit: rest_for_one ended the unit and the map that held its stay"
  let again = started(world, ship)
  assert again.pid != first.pid as "the world serves a new run of the map"
}

/// A run of the map `ship` in `world` with the unit of a player started in it, and the unit's
/// placement and process. The unit watches its player's connection, so one is there.
fn a_unit_in_a_run(world world: World) -> #(MapProcess, start.Placement, Pid) {
  let first = started(world, ship)
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let launch =
    UnitLaunch(
      start:,
      placement:,
      link: ConnectionId(7),
      ordinal: 1,
      stamp: step.Now(monotonic_ms: 0, filetime: 0),
      writer: None,
    )
  let _host = connection(world, 7)
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.unit_supervisor, launch:)
  let assert Ok(unit) = unit_registry.find(world.units, placement.address)
    as "the unit joined its address"
  #(first, placement, unit)
}

/// A host that joined a map and was answered, and the unit its answer named: the host's state
/// after the answer, the launch of the unit as the join and the answer give it, and the address
/// the host's step watches.
fn a_host_that_joined() -> #(game_connection.State, UnitLaunch, step.Address) {
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the host asks the map"
  let assert connection_exchange.AskGame(exchange.AskMap(
    map:,
    message: map_message.Join(joiner:, start:, ordinal:, stamp:, ..),
  )) = ask.request
    as "the ask is the join of the player's unit"
  let assert map_message.Joined(
    unit:,
    loadout:,
    address:,
    incarnation:,
    clock_origin_ms:,
    buildings:,
  ) = answer
    as "the map took the player"
  let now =
    Now(
      monotonic_ms: support.now_ms,
      filetime: game_connection_support.filetime,
    )
  let #(joined, hosted) =
    game_connection.step(
      state,
      Input(
        now:,
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  // The entry ends in the read of the character's due mail, and the shell takes no input while it
  // is out.
  let assert Some(_) = unit_driver.entry_read_answer(taken: hosted)
    as "the entry ends in the read of the inbox"
  let waiting =
    unit_driver.entry_reads_answered(state: joined, taken: hosted, now:)
  let assert [
    #(_, watched),
    #(_, step.Groups),
    #(_, step.Guilds),
    #(_, step.Channels),
  ] = support.watches(hosted)
    as "the host's step opens a watch on its unit, then on the groups, guilds and channels services"
  #(
    waiting,
    UnitLaunch(
      start:,
      placement: start.Placement(
        map:,
        address:,
        incarnation:,
        unit:,
        loadout:,
        clock_origin_ms:,
        buildings:,
      ),
      link: joiner,
      ordinal:,
      stamp:,
      writer: None,
    ),
    watched,
  )
}

pub fn a_unit_supervisor_or_maps_or_unit_registry_restart_gives_each_host_reason_8_test() -> Nil {
  use <- owned_test.run(60_000)
  // Row 12: the world subtree restarts after the process that ended (the unit registry, Maps or
  // the unit supervisor): the units end with it (the maps too, but for the unit supervisor's
  // end, which leaves them), the connections outlive it, and
  // each host takes the end of its watch on its unit as the unit's loss: it saves the last report
  // it holds and the client is told reason 8. The host is the real rule: the unit is started at
  // the address its step watches, the host's connection is in the world's registry and outlives
  // the restart, and the end of the watch is the unit's process ending.
  let rows = [
    #("the unit registry", fn(world: World) {
      let assert Ok(pid) =
        group_registry.process(unit_registry.scope(world.units))
        as "the unit registry's scope is running"
      pid
    }),
    #("Maps", fn(world: World) {
      let assert Ok(pid) = process.named(world.maps) as "Maps is registered"
      pid
    }),
    #("the unit supervisor", fn(world: World) {
      let assert Ok(pid) = process.named(world.unit_supervisor)
        as "the unit supervisor is registered"
      pid
    }),
  ]
  list.each(rows, fn(row) {
    let #(name, process_of) = row
    let world = start_driven_world(time: driven_time.new())
    let #(host, launch, watched) = a_host_that_joined()
    let assert step.Unit(address:) = watched as "the host watches a unit"
    let _run = started(world, launch.placement.map)
    let ConnectionId(link) = launch.link
    let connection = connection(world, link)
    let assert Ok(Nil) =
      unit_supervisor.start_unit(supervisor: world.unit_supervisor, launch:)
    let assert Ok(unit) = unit_registry.find(world.units, address)
      as "the unit joined the address the host watches"
    let unit_ended = process.monitor(unit)
    process.kill(process_of(world))
    let _reason =
      ask_support.ended(
        watched: unit_ended,
        what: "the unit to end with " <> name,
      )
    assert process.is_alive(connection)
      as { name <> ": the host's connection outlives the restart" }
    // The shell turns the end of the watched process into the host's input.
    let #(state, taken) =
      game_connection_support.feed(
        host,
        step.WatchEnded(connection_state.unit_watch, step.Crashed),
      )
    let assert Some(_) = support.asked(taken)
      as { name <> ": the host saves the last report it holds" }
    let #(_, ended) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert game_connection_support.disconnect(
        ended,
        game_connection_support.keyed(),
      )
      == LostUserServer
      as { name <> ": the client is told reason 8" }
  })
}

pub fn a_recovery_join_never_targets_the_dead_map_test() -> Nil {
  use <- owned_test.run(30_000)
  // A player whose map crashed asks Maps for the map again. The ask reaches Maps before the
  // monitor's DOWN of the dead run does (both are queued behind Maps' running; here Maps is
  // stopped to make that order certain), so Maps holds the dead run when it takes the ask.
  let world = start_driven_world(time: driven_time.new())
  let first = started(world, ship)
  let assert Ok(maps_pid) = process.named(world.maps) as "Maps is registered"
  let first_ended = process.monitor(first.pid)
  let found = process.new_subject()
  ask_support.while_suspended(process: maps_pid, body: fn() {
    process.spawn_unlinked(fn() {
      process.send(
        found,
        world_map_registry.find_or_start(
          world.maps,
          ship,
          deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
        ),
      )
    })
    event_wait.until("the ask to be in Maps' mailbox", fn() {
      mailbox_support.sent_by_name(maps_pid, world.maps) == 1
    })
    process.kill(first.pid)
    let _reason =
      ask_support.ended(
        watched: first_ended,
        what: "the first map run to end when killed",
      )
    event_wait.until("the DOWN of the run to be in Maps' mailbox", fn() {
      mailbox_support.tagged(maps_pid, atom.create("DOWN")) == 1
    })
  })
  let assert Ok(again) =
    open_wait.received(from: found, what: "Maps to answer the ask")
    as "Maps answered with a map run"
  assert again.pid != first.pid && again.incarnation != first.incarnation
    as "the ask taken while Maps holds the dead run is answered with a new run, not the dead one"
  assert process.is_alive(again.pid) as "the run it answered is running"
  assert found_run(world:, map: ship, incarnation: again.incarnation)
    == Ok(again)
    as "the dead run's DOWN, taken after the new run was started, removed nothing of the new run"
}

pub fn a_map_crash_does_not_touch_other_maps_test() -> Nil {
  use <- owned_test.run(30_000)
  let world = start_driven_world(time: driven_time.new())
  let crashed = started(world, ship)
  let other = started(world, nexus)
  let crashed_ended = process.monitor(crashed.pid)
  process.kill(crashed.pid)
  let _reason =
    ask_support.ended(watched: crashed_ended, what: "the killed map run to end")
  let _connection = connection(world, 1)
  assert started(world, nexus) == other
    as "the map that was not killed is the same run, with the same incarnation"
  assert joined(other, 1) == #(1, other.incarnation)
    as "the other map still takes a player"
  assert started(world, ship).pid != crashed.pid
    as "the killed map is started anew by the next ask"
}

/// A world whose unit sends to a sink, with a player of the map `ship` joined to a real run
/// and its unit begun: the world, the run, the sink and the unit's process.
fn a_begun_unit_in_a_world_that_reports() -> #(
  World,
  MapProcess,
  Subject(#(Address, Outgoing)),
  Pid,
) {
  let sink = process.new_subject()
  let world =
    start_world_sending(
      time: driven_time.service_time(driven_time.new()),
      maps_call_ms: ask_support.beyond_the_test_ms,
      sink: Some(sink),
    )
  let run = started(world, ship)
  let _connection = connection(world, 1)
  let assert map_message.Joined(address:, ..) =
    joined_as(
      found: run,
      id: 1,
      character: character_support.character(number: 101),
    )
    as "the map took the player"
  let assert Ok(unit) = unit_registry.find(world.units, address)
    as "the map started the player's unit"
  let assert Ok(Nil) =
    unit_registry.tell(world.units, address, unit_take_support.begin_mail())
  let #(_, entered) =
    open_wait.received(from: sink, what: "the unit's burst to reach its host")
  let assert mail.ToLink(mail: exchange.Entered(..), ..) = entered
    as "the unit began"
  #(world, run, sink, unit)
}

pub fn a_map_killed_by_its_shutdown_timeout_ends_its_unit_with_map_ended_test() -> Nil {
  use <- owned_test.run(30_000)
  // The map run does not answer its supervisor's shutdown, so the supervisor kills it after its
  // budget and the run's end is `killed`, the same as an outside kill. The unit supervisor stops
  // first, so the unit ends, with the end of its map, before the run does: no loss of the map is
  // reported and nothing asks to join again.
  let #(world, run, sink, unit) = a_begun_unit_in_a_world_that_reports()
  let assert Ok(maps_pid) = process.named(world.maps) as "Maps is registered"
  let assert True = ask_support.suspend_process(run.pid)
    as "the map run was suspended"
  let map_ended = process.monitor(run.pid)
  let unit_ended = process.monitor(unit)
  process.kill(maps_pid)
  // The test's mailbox keeps the two DOWNs in the order they were sent, so the first one taken
  // from it is the end that came first, whenever the test reads it: the supervisor kills the run
  // only after its budget, and only once the unit supervisor has ended the unit.
  let first_end =
    open_wait.named("the first end of the unit or the map's run", fn() {
      process.new_selector()
      |> process.select_specific_monitor(unit_ended, fn(_down) { "the unit" })
      |> process.select_specific_monitor(map_ended, fn(_down) {
        "the map's run"
      })
      |> process.selector_receive_forever
    })
  assert first_end == "the unit"
    as "the unit ended with the world's stop before its map's run, which does not answer its stop"
  let assert mail.ToCharacter(message: character_message.MapEnded(..), ..) =
    unit_take_support.last_message_in(sink:)
    as "the unit's last message is the end of the map, not its loss"
  assert ask_support.ended(
      watched: map_ended,
      what: "the run to be killed after its shutdown budget",
    )
    == process.Killed
    as "the supervisor killed the run that missed its budget"
}

pub fn a_world_stop_ends_every_responsive_entered_unit_with_map_ended_and_no_rejoin_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each process of the world that ends and restarts the units gives a unit that answers its
  // stop the end of its map as its last message, never the loss of the map (which the host
  // would join again). A unit-supervisor end leaves the map's run standing. A map
  // supervisor's end ends the run, and the unit still sends the end of the map.
  let rows = [
    #(
      "the unit registry",
      fn(world: World) {
        let assert Ok(pid) =
          group_registry.process(unit_registry.scope(world.units))
          as "the unit registry's scope is running"
        pid
      },
      False,
    ),
    #(
      "Maps",
      fn(world: World) {
        let assert Ok(pid) = process.named(world.maps) as "Maps is registered"
        pid
      },
      False,
    ),
    #(
      "the unit supervisor",
      fn(world: World) {
        let assert Ok(pid) = process.named(world.unit_supervisor)
          as "the unit supervisor is registered"
        pid
      },
      True,
    ),
    #(
      "the map supervisor",
      fn(world: World) {
        let assert Ok(pid) = process.named(world.map_supervisor)
          as "the map supervisor is registered"
        pid
      },
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, process_of, run_stays) = row
    let #(world, run, sink, unit) = a_begun_unit_in_a_world_that_reports()
    let unit_ended = process.monitor(unit)
    process.kill(process_of(world))
    let _reason =
      ask_support.ended(
        watched: unit_ended,
        what: "the unit to end with " <> name,
      )
    case run_stays {
      True -> {
        assert process.is_alive(run.pid)
          as { name <> ": the map's run stands when only the units end" }
        Nil
      }
      False -> Nil
    }
    let assert mail.ToCharacter(message: character_message.MapEnded(..), ..) =
      unit_take_support.last_message_in(sink:)
      as { name <> ": the unit's last message is the end of the map" }
    Nil
  })
}

/// The players a `Look` of the running map lists.
fn players_looked_at(run: MapProcess) -> List(map_message.PlayerLook) {
  let #(_, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(run.subject, map_message.Look, reply)
    })
  let assert map_message.Looked(look:) = answer as "the map answered the look"
  look.players
}

pub fn a_unit_supervisor_killed_alone_leaves_the_maps_and_removes_its_players_from_them_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit supervisor starts after the map supervisor, so its end restarts nothing but itself:
  // every unit ends, the map's run stands as the same run, and the map drops each player whose
  // unit ended. (The units are all its children, so no unit of another player is left.)
  let world =
    start_world_sending(
      time: service_shell.real_time(),
      maps_call_ms: 1000,
      sink: Some(process.new_subject()),
    )
  let run = started(world, ship)
  let _first_connection = connection(world, 1)
  let _second_connection = connection(world, 2)
  let assert map_message.Joined(address: first_address, ..) =
    joined_as(
      found: run,
      id: 1,
      character: character_support.character(number: 101),
    )
    as "the map took the first player"
  let assert map_message.Joined(address: second_address, ..) =
    joined_as(
      found: run,
      id: 2,
      character: character_support.character(number: 102),
    )
    as "the map took the second player"
  let assert Ok(first_unit) = unit_registry.find(world.units, first_address)
    as "the first player has a unit"
  let assert Ok(second_unit) = unit_registry.find(world.units, second_address)
    as "the second player has a unit"
  assert list.length(players_looked_at(run)) == 2
    as "the map lists both players before the unit supervisor ends"
  let first_ended = process.monitor(first_unit)
  let second_ended = process.monitor(second_unit)
  let assert Ok(supervisor_pid) = process.named(world.unit_supervisor)
    as "the unit supervisor is registered"
  process.kill(supervisor_pid)
  let _reason =
    ask_support.ended(watched: first_ended, what: "the first unit to end")
  let _reason =
    ask_support.ended(watched: second_ended, what: "the second unit to end")
  let _new_supervisor =
    ask_support.await_new_pid(name: world.unit_supervisor, not: supervisor_pid)
  assert process.is_alive(run.pid)
    as "the map's run stood through the unit supervisor's restart"
  event_wait.until("the map to list no player whose unit ended", fn() {
    players_looked_at(run) == []
  })
  assert started(world, ship) == run
    as "the map is the same run, with the same incarnation"
}

pub fn the_world_starts_the_map_supervisor_before_the_unit_supervisor_and_a_map_supervisor_restart_restarts_units_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(world, _run, sink, unit) = a_begun_unit_in_a_world_that_reports()
  let assert Ok(map_supervisor_pid) = process.named(world.map_supervisor)
    as "the map supervisor is registered"
  let assert Ok(unit_supervisor_pid) = process.named(world.unit_supervisor)
    as "the unit supervisor is registered"
  let started_in_order = supervisor_children.in_start_order(world.tree)
  assert list.drop(started_in_order, list.length(started_in_order) - 2)
    == [map_supervisor_pid, unit_supervisor_pid]
    as "the world starts the map supervisor, then the unit supervisor, so the unit supervisor stops first"
  let unit_ended = process.monitor(unit)
  process.kill(map_supervisor_pid)
  let _reason =
    ask_support.ended(
      watched: unit_ended,
      what: "the unit to end with the map supervisor's restart",
    )
  let assert mail.ToCharacter(message: character_message.MapEnded(..), ..) =
    unit_take_support.last_message_in(sink:)
    as "the unit's last message is the end of its map"
  let new_unit_supervisor =
    ask_support.await_new_pid(
      name: world.unit_supervisor,
      not: unit_supervisor_pid,
    )
  assert new_unit_supervisor != unit_supervisor_pid
    as "the restart of the map supervisor restarted the unit supervisor behind it"
}

pub fn a_unit_past_its_own_shutdown_budget_is_lost_and_its_host_ends_with_reason_eight_test() -> Nil {
  use <- owned_test.run(60_000)
  // A unit that does not answer its stop within its budget is killed by its supervisor: its end
  // is `killed`, the host takes it as a crash of its unit, saves the last report it holds, and
  // the client is told reason 8.
  let world = start_world()
  let #(host, launch, watched) = a_host_that_joined()
  let assert step.Unit(address:) = watched as "the host watches a unit"
  let _run = started(world, launch.placement.map)
  let ConnectionId(link) = launch.link
  let connection = connection(world, link)
  let assert Ok(Nil) =
    unit_supervisor.start_unit(supervisor: world.unit_supervisor, launch:)
  let assert Ok(unit) = unit_registry.find(world.units, address)
    as "the unit joined the address the host watches"
  let assert True = ask_support.suspend_process(unit)
    as "the unit was suspended"
  let unit_ended = process.monitor(unit)
  let assert Ok(maps_pid) = process.named(world.maps) as "Maps is registered"
  process.kill(maps_pid)
  let reason =
    ask_support.ended(
      watched: unit_ended,
      what: "the unit to be killed after its shutdown budget",
    )
  assert reason == process.Killed
    as "the supervisor killed the unit that did not answer its stop"
  assert process.is_alive(connection)
    as "the host's connection outlives the restart"
  let #(state, taken) =
    game_connection_support.feed(
      host,
      step.WatchEnded(connection_state.unit_watch, runtime.end_kind(reason)),
    )
  let assert Some(_) = support.asked(taken)
    as "the host saves the last report it holds"
  let #(_, ended) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the client is told reason 8"
}

pub fn a_join_whose_reach_cannot_start_units_is_answered_unit_failed_to_start_and_the_map_stays_test() -> Nil {
  use <- owned_test.run(60_000)
  // The window of a world restart in which the map supervisor runs and the unit supervisor does
  // not: the world's tree is held while the unit supervisor is killed, so the window stays open
  // until the test lets the tree go on. A join in it is answered that the unit failed to start,
  // the map stays, and the next join, once the unit supervisor runs, is taken.
  let world =
    start_world_sending(
      time: service_shell.real_time(),
      maps_call_ms: 1000,
      sink: Some(process.new_subject()),
    )
  let run = started(world, ship)
  let _connection = connection(world, 1)
  let assert Ok(unit_supervisor_pid) = process.named(world.unit_supervisor)
    as "the unit supervisor is registered"
  let in_the_window =
    ask_support.while_suspended(process: world.tree, body: fn() {
      process.kill(unit_supervisor_pid)
      event_wait.until("the unit supervisor to be gone", fn() {
        process.named(world.unit_supervisor) == Error(Nil)
      })
      joined_as(
        found: run,
        id: 1,
        character: character_support.character(number: 101),
      )
    })
  let assert map_message.UnitFailedToStart(..) = in_the_window
    as "a join that no unit supervisor can serve is answered that the unit failed to start"
  let _new_supervisor =
    ask_support.await_new_pid(
      name: world.unit_supervisor,
      not: unit_supervisor_pid,
    )
  let _settled = mailbox_support.settled(world.tree)
  assert process.is_alive(run.pid) as "the map's run stood through the window"
  let assert map_message.Joined(..) =
    joined_as(
      found: run,
      id: 1,
      character: character_support.character(number: 101),
    )
    as "the next join, with the unit supervisor running, is taken"
  Nil
}

// ---- the typed find and the ask of a run ----

/// The join of the connection as the character 100 more than its id, as
/// `joined` sends it.
fn join_message(id: Int) -> map_message.Message {
  join_of(id:, character: character_support.character(number: 100 + id))
}

/// How long a stand-in Maps that never answers is given to be asked.
const unanswered_ms = 100

/// How many finds Maps has been sent: the messages waiting in the stand-in's
/// mailbox, which is the test's own, and which nothing else writes to.
fn finds_sent_to_stand_in() -> Int {
  mailbox_support.queued(process.self())
}

/// How many times a find is tried for Maps to be asked before the test fails.
const asking_tries = 50

/// What `find` makes of a deadline `unanswered_ms` ahead, taken again until Maps
/// was asked: a find whose deadline passed before it asked sends nothing and
/// gives the same answer as one Maps left unanswered, so only a run that asked
/// shows the unanswered path. Each of `asking_tries` tries takes a fresh
/// deadline; a machine that stalls longer than the deadline on every try fails.
fn find_left_unanswered(find find: fn(Int) -> answer) -> answer {
  find_left_unanswered_in(find:, tries_left: asking_tries)
}

fn find_left_unanswered_in(
  find find: fn(Int) -> answer,
  tries_left tries_left: Int,
) -> answer {
  let asked_before = finds_sent_to_stand_in()
  let answer = find(ask_support.monotonic_ms() + unanswered_ms)
  case finds_sent_to_stand_in() > asked_before, tries_left > 1 {
    True, _ -> answer
    False, True -> find_left_unanswered_in(find:, tries_left: tries_left - 1)
    False, False ->
      panic as "Maps was never asked: every try's deadline passed before the find asked, so none showed the unanswered path"
  }
}

/// The one test here that is about the deadline of a find, so it gives the find
/// a real deadline of its own (`unanswered_ms`) and not one far beyond the
/// test's (`ask_support.deadline_far_beyond_the_tests_deadline`).
pub fn a_find_that_maps_does_not_answer_by_its_deadline_is_no_reply_and_not_not_found_test() -> Nil {
  use <- owned_test.run(30_000)
  let stand_in = process.new_name("stand_in_maps")
  let assert Ok(Nil) = process.register(process.self(), stand_in)
    as "the test process holds the name Maps would and never answers"
  assert find_left_unanswered(find: fn(deadline_ms) {
      world_map_registry.find(stand_in, ship, incarnation: 1, deadline_ms:)
    })
    == Error(world_map_registry.NoReply)
    as "Maps was asked and gave no answer: a live map may still hold the player, so the find does not say the map is not running"
  let asked = finds_sent_to_stand_in()
  assert world_map_registry.find(
      stand_in,
      ship,
      incarnation: 1,
      deadline_ms: ask_support.monotonic_ms() - 1,
    )
    == Error(world_map_registry.NoReply)
    as "a deadline that has passed leaves no time to ask, and says nothing about the map"
  assert finds_sent_to_stand_in() == asked
    as "the find whose deadline had passed asked Maps nothing"
}

pub fn maps_gives_no_list_in_time_when_it_does_not_answer_and_never_an_empty_list_test() -> Nil {
  use <- owned_test.run(30_000)
  let nobody = process.new_name("no_maps")
  assert world_map_registry.running(
      nobody,
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
    )
    == Error(Nil)
    as "Maps is not running: no process holds its name, which says nothing of the maps, so it is no list and not an empty one"
  let stand_in = process.new_name("stand_in_maps")
  let assert Ok(Nil) = process.register(process.self(), stand_in)
    as "the test process holds the name Maps would and never answers"
  assert find_left_unanswered(find: fn(deadline_ms) {
      world_map_registry.running(stand_in, deadline_ms:)
    })
    == Error(Nil)
    as "Maps was asked and gave no answer: a live map may be running, so the list is no list and not an empty one"
  let asked = finds_sent_to_stand_in()
  assert world_map_registry.running(
      stand_in,
      deadline_ms: ask_support.monotonic_ms() - 1,
    )
    == Error(Nil)
    as "a deadline that has passed leaves no time to ask, and says nothing about the maps"
  assert finds_sent_to_stand_in() == asked
    as "the ask whose deadline had passed asked Maps nothing"
}

pub fn a_find_that_maps_takes_and_ends_before_answering_is_no_reply_in_time_at_the_deadline_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(answer, deadline_ms, returned_ms) =
    taken_and_ended(tries_left: asking_tries)
  assert answer == Ok(service.NoReplyInTime)
    as "Maps took the find and ended with no answer: the ask is not NotRunning, which would let a live map keep a stale unit"
  assert returned_ms >= deadline_ms
    as "the ask waited to its deadline: Maps ending is no answer, and the ask holds no monitor of Maps"
}

/// An ask of a run, with a deadline `unanswered_ms` ahead, of a fresh stand-in Maps
/// that takes the find and ends: its answer, its deadline and when it returned. A try
/// whose deadline passed before the find was sent shows nothing about a Maps that
/// took it, so it is taken again with a fresh stand-in, as `find_left_unanswered`
/// does; a machine that stalls longer than the deadline on every try fails.
fn taken_and_ended(
  tries_left tries_left: Int,
) -> #(Result(service.Sent, Nil), Int, Int) {
  let stand_in = process.new_name("stand_in_maps")
  let took = process.new_subject()
  let registered = process.new_subject()
  let stand_in_pid =
    process.spawn_unlinked(fn() {
      let assert Ok(Nil) = process.register(process.self(), stand_in)
        as "the stand-in holds the name Maps would"
      process.send(registered, Nil)
      let taken =
        process.new_selector()
        |> process.select_other(fn(_) { Nil })
        |> process.selector_receive_forever
      process.send(took, taken)
    })
  let Nil =
    open_wait.received(
      from: registered,
      what: "the stand-in Maps to hold its name",
    )
  let deadline_ms = ask_support.monotonic_ms() + unanswered_ms
  let answer =
    world_map_registry.ask_run(
      stand_in,
      ship,
      incarnation: 1,
      message: join_message(7),
      deadline_ms:,
      reply: fn(_) { Nil },
    )
  let returned_ms = ask_support.monotonic_ms()
  case process.receive(took, within: unanswered_ms), tries_left > 1 {
    Ok(Nil), _ -> #(answer, deadline_ms, returned_ms)
    Error(Nil), True -> {
      process.kill(stand_in_pid)
      taken_and_ended(tries_left: tries_left - 1)
    }
    Error(Nil), False ->
      panic as "the stand-in Maps never took the find: every try's deadline passed before the ask sent it"
  }
}

pub fn an_ask_of_a_run_that_is_not_the_running_one_or_of_a_map_not_running_is_not_running_and_starts_no_map_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  assert open_wait.named("Maps to answer the ask", fn() {
      world_map_registry.ask_run(
        world.maps,
        ship,
        incarnation: 1,
        message: join_message(7),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
        reply: fn(_) { Nil },
      )
    })
    == Error(Nil)
    as "no map is running: the asker's shell gives its rule NotRunning"
  assert found_run(world:, map: ship, incarnation: 1)
    == Error(world_map_registry.NotFound)
    as "the ask started no map, as an ask of find_or_start would"
  let first = started(world, ship)
  assert open_wait.named("Maps to answer the ask", fn() {
      world_map_registry.ask_run(
        world.maps,
        ship,
        incarnation: first.incarnation + 1,
        message: join_message(7),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
        reply: fn(_) { Nil },
      )
    })
    == Error(Nil)
    as "another incarnation is another run: the player the asker had is not in the running one"
  let _seventh = connection(world, 7)
  assert joined(first, 7) == #(1, first.incarnation)
    as "the refused ask's join never reached the running map: the next join is its first unit"
  let nobody = process.new_name("no_maps")
  assert world_map_registry.ask_run(
      nobody,
      ship,
      incarnation: 1,
      message: join_message(7),
      deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      reply: fn(_) { Nil },
    )
    == Error(Nil)
    as "Maps is not running, so no map is"
}

pub fn an_ask_of_the_running_run_reaches_it_and_its_answer_goes_to_the_reply_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let first = started(world, ship)
  let _third = connection(world, 3)
  let #(sent, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      open_wait.named("Maps to answer the ask", fn() {
        world_map_registry.ask_run(
          world.maps,
          ship,
          incarnation: first.incarnation,
          message: join_message(3),
          deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
          reply:,
        )
      })
    })
  assert sent == service.ToService(first.pid)
    as "the ask went to the run it names, which the asker watches"
  let assert map_message.Joined(unit:, incarnation:, ..) = answer
  assert unit.unit_id == 1 && incarnation == first.incarnation
}

pub fn an_ask_of_a_run_when_maps_does_not_answer_in_time_is_sent_nowhere_and_left_to_time_out_never_not_running_test() -> Nil {
  use <- owned_test.run(30_000)
  let stand_in = process.new_name("stand_in_maps")
  let assert Ok(Nil) = process.register(process.self(), stand_in)
    as "the test process holds the name Maps would and never answers"
  assert find_left_unanswered(find: fn(deadline_ms) {
      world_map_registry.ask_run(
        stand_in,
        ship,
        incarnation: 1,
        message: join_message(7),
        deadline_ms:,
        reply: fn(_) { Nil },
      )
    })
    == Ok(service.NoReplyInTime)
    as "Maps gave no answer, so the ask is not NotRunning, which would let a live map keep a stale unit: the directory says so, and the shell gives its rule NoAnswerInTime"
}

/// A map gives each join an address of its own: a player that leaves and joins again holds a new
/// address, and the unit registry, which finds the unit process by the address, holds no member of
/// the earlier one once that unit has ended, so a message sent to the earlier address reaches no
/// process (the Design, 4.2a and 6.2).
pub fn the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let found = started(world, ship)
  let _connection = connection(world, 1)
  let assert map_message.Joined(address: first, ..) =
    joined_as(
      found:,
      id: 1,
      character: character_support.character(number: 101),
    )
  driven_time.wait_until_quiet(time)
  assert unit_registry.find(world.units, first) != Error(Nil)
    as "the registry finds the first unit by its address"
  let #(_, left) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call_subject(found.subject, map_message.Leave(unit: first), reply)
    })
  assert left == map_message.Left as "the map answered the leave"
  driven_time.wait_until_quiet(time)
  event_wait.until(
    "the registry noticed the end of the first unit by itself, so it finds no process at its address",
    fn() { unit_registry.find(world.units, first) == Error(Nil) },
  )
  let assert map_message.Joined(address: second, ..) =
    joined_as(
      found:,
      id: 1,
      character: character_support.character(number: 101),
    )
  assert second != first
    as "a join after a leave is a new address, never the first again"
  driven_time.wait_until_quiet(time)
  assert unit_registry.find(world.units, second) != Error(Nil)
    as "the registry finds the second unit by its address"
  assert unit_registry.find(world.units, first) == Error(Nil)
    as "the earlier address still names no process"
}

pub fn the_question_of_a_login_starts_no_map_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  let copy = MapId(world_id: 1336, instance: -5)
  let question = fn(reply) {
    open_wait.named("Maps to answer the ask", fn() {
      world_map_registry.ask_any(
        world.maps,
        copy,
        message: map_message.InUse(saved_at_unix_ms: Some(0)),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
        reply:,
      )
    })
  }
  assert question(fn(_) { Nil }) == Error(Nil)
    as "no map runs the copy: the asker's rule gets NotRunning"
  assert found_run(world:, map: copy, incarnation: 1)
    == Error(world_map_registry.NotFound)
    as "and the question started none"
  // Whichever run is running is the one asked: the asker holds no incarnation.
  let run = started(world, copy)
  let #(sent, answer) = ask_support.ask_and_wait(send: question)
  assert sent == service.ToService(run.pid)
  assert answer == map_message.CopyUse(in_use: False)
}

pub fn two_members_who_enter_at_once_meet_in_one_copy_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let world = start_driven_world(time:)
  // The copy each of two members of the group 5 enters.
  let copy_of = fn(number: Int) {
    residence_map.map_of(
      tables: fixture_tables.shared(),
      place: place_support.in_kel_voreth(),
      residence: None,
      character_id: store.character_id(number),
      group_id: 5,
      held: None,
    )
  }
  let found = process.new_subject()
  list.each([103, 104], fn(number) {
    process.spawn_unlinked(fn() {
      process.send(
        found,
        world_map_registry.find_or_start(
          world.maps,
          copy_of(number),
          deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
        ),
      )
    })
  })
  let assert [Ok(first), Ok(second)] =
    list.map([1, 2], fn(_) {
      open_wait.received(from: found, what: "each find to be answered")
    })
  assert first == second as "one run of one copy"
  let _third = connection(world, 3)
  let _fourth = connection(world, 4)
  assert #(joined(first, 3).0, joined(second, 4).0) == #(1, 2)
    as "both are players of that run"
}
