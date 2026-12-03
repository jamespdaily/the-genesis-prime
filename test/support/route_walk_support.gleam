//// A route book for a test to walk a creature on: one straight spline along x in the test map's world,
//// installed under a key of its own, so the creature's path finds it as the server's does
//// (`genesis_prime/shared/creature/creature_route_book`).

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2.{Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node, Spline2Node}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CreatureStart, OwnEffect,
}
import genesis_prime/shared/combat/hit.{Blow, Offence, Rolls, Worked}
import genesis_prime/shared/combat/strike_tell.{Key, PlayerStriker, Strike}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{
  type RouteKey, RouteKey, SpawnRoute,
}
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/unit/creature/creature.{type State, Settings}
import genesis_prime/unit/creature/creature_fight
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option}
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/map_spawn_support
import support/owned_key
import support/place_support

/// The world of the Battle Beast tests (`spawn_support.battle_beast`).
pub const world_id = 3460

/// One planted route: the spawn it belongs to, the world it is in (`world_id` unless a test says another) and the
/// place of its first travelled node (the origin unless a test says another), the walk mode, the speed (-1 for the spline's own timing),
/// the offset, the length along x of the one leg (nodes at -10, 0, `length` and `length + 10`: the walk
/// runs from x = 0 to `length`), the pauses at the first and last travelled node in seconds, and the x along the
/// leg where the planted spawn stands (a travelled node: the load refuses a spawn off its route).
pub type Planted {
  Planted(
    spawn: Int,
    world: Int,
    base: #(Float, Float, Float),
    mode: Int,
    speed: Float,
    offset: #(Float, Float, Float),
    length: Float,
    first_pause: Float,
    last_pause: Float,
    interior: List(Float),
    stands: Float,
  )
}

/// A route of this mode at this speed over a leg of 100 along x, with no offset and no pause.
pub fn plain(spawn spawn: Int, mode mode: Int, speed speed: Float) -> Planted {
  Planted(
    spawn:,
    world: world_id,
    base: #(0.0, 0.0, 0.0),
    mode:,
    speed:,
    offset: #(0.0, 0.0, 0.0),
    length: 100.0,
    first_pause: 0.0,
    last_pause: 0.0,
    interior: [],
    stands: 0.0,
  )
}

/// Every planted route in a book stored under a new key.
pub fn installed(planted planted: List(Planted)) -> store.Key {
  let key = owned_key.new_fixture_key()
  creature_route_book.put(key:, book: book_of(planted:))
  key
}

/// The book of the planted routes: each a spline of its own along x from its base, a spawn's row beside it.
pub fn book_of(
  planted planted: List(Planted),
) -> creature_route_book.RouteBook {
  // The travelled nodes are at x = 0, the interior ones and `length`; the first and last nodes of the spline
  // only shape it. A frame time is the arrival time at an even pace of 10 units a second with the pauses before
  // the node counted in, so a positive speed gives every leg its length's share.
  let at = fn(route: Planted, x: Float) {
    #(route.base.0 +. x, route.base.1, route.base.2)
  }
  let nodes_of = fn(spline: Int, route: Planted) -> List(Spline2Node) {
    let travelled = [0.0, ..list.append(route.interior, [route.length])]
    let last = list.length(travelled) - 1
    list.flatten([
      [node(spline, 0, at(route, -10.0), 0.0, 0.0)],
      list.index_map(travelled, fn(x, index) {
        node(
          spline,
          index + 1,
          at(route, x),
          case index {
            0 -> 0.0
            _ -> x /. 10.0 +. route.first_pause
          },
          case index {
            0 -> route.first_pause
            _ if index == last -> route.last_pause
            _ -> 0.0
          },
        )
      }),
      [node(spline, last + 2, at(route, route.length +. 10.0), 1.0, 0.0)],
    ])
  }
  let numbered =
    list.index_map(planted, fn(route, index) { #(index + 1, route) })
  let splines =
    list.map(numbered, fn(entry) {
      Spline2(id: entry.0, world_id: { entry.1 }.world, spline_type: 0)
    })
  let nodes = list.flat_map(numbered, fn(entry) { nodes_of(entry.0, entry.1) })
  let rows =
    list.map(numbered, fn(entry) {
      SpawnRoute(
        spawn_id: { entry.1 }.spawn,
        world_id: { entry.1 }.world,
        spline_id: entry.0,
        mode: { entry.1 }.mode,
        speed: { entry.1 }.speed,
        offset: { entry.1 }.offset,
      )
    })
  let assert Ok(book) =
    creature_route_book.build(
      routes: rows,
      places: dict.from_list(
        list.map(planted, fn(route) { #(route.spawn, at(route, route.stands)) }),
      ),
      splines:,
      nodes:,
    )
    as "the planted routes are usable"
  book
}

/// The key of the route of `spawn` in the book under `key`.
pub fn key_of(content content: store.Key, spawn spawn: Int) -> RouteKey {
  RouteKey(content:, spawn_id: spawn)
}

/// The route of a planted spawn, for the numbers a test checks the creature against.
pub fn route_of(
  content content: store.Key,
  spawn spawn: Int,
) -> creature_route.Route {
  creature_route_book.found(key: key_of(content:, spawn:)).0
}

fn node(
  spline spline: Int,
  ordinal ordinal: Int,
  at at: #(Float, Float, Float),
  frame_time frame_time: Float,
  delay delay: Float,
) -> Spline2Node {
  Spline2Node(
    id: spline * 10 + ordinal,
    spline_id: spline,
    ordinal:,
    position0: at.0,
    position1: at.1,
    position2: at.2,
    facing0: 0.0,
    facing1: 0.0,
    facing2: 0.0,
    facing3: 1.0,
    event_id: 0,
    frame_time:,
    delay:,
    fovy: 0.0,
  )
}

/// A Battle Beast of spawn 1 standing at x = `x` that walks the route of spawn 1 in the book under `book` (none
/// for a creature of no route), unit `unit_id`, its clock starting at `origin_ms` and its first viewers the players
/// of these connections; not started.
pub fn creature(
  book book: Option(store.Key),
  x x: Float,
  unit_id unit_id: Int,
  origin_ms origin_ms: Int,
  viewers viewers: List(Int),
) -> State {
  creature_of(
    spawn: spawn_support.battle_beast(number: 1, x:),
    book:,
    unit_id:,
    origin_ms:,
    viewers:,
  )
}

/// The same for a spawn the test shapes (its armor, its shield).
pub fn creature_of(
  spawn spawn: Spawn,
  book book: Option(store.Key),
  unit_id unit_id: Int,
  origin_ms origin_ms: Int,
  viewers viewers: List(Int),
) -> State {
  creature_ringed(spawn:, book:, unit_id:, origin_ms:, viewers:, ring: [])
}

/// The same for a creature whose start carries these players of its ring (the map's respawn does).
pub fn creature_ringed(
  spawn spawn: Spawn,
  book book: Option(store.Key),
  unit_id unit_id: Int,
  origin_ms origin_ms: Int,
  viewers viewers: List(Int),
  ring ring: List(step.RingMember),
) -> State {
  creature.new(Settings(
    creature: CreatureStart(
      map: MapId(world_id:, instance: 0),
      incarnation: 1,
      unit_id:,
      life: 3,
      spawn: spawn_source.Stored(id: SpawnId(1)),
      clock_origin_ms: origin_ms,
      viewers: list.map(viewers, fn(number) {
        #(map_support.address(number:), generation.first())
      }),
      ring:,
    ),
    spawn:,
    kind: map_spawn_support.default_kinds().default,
    numbers: spawn_support.numbers,
    route: option.map(book, fn(content) { key_of(content:, spawn: 1) }),
  ))
}

/// The timers a creature's step starts and cancels, one line each (`start 0 after 3000`, `cancel 0`).
pub fn timer_lines(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> List(String) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.StartServiceTimer(timer: step.TimerId(id), after_ms:)) ->
        Ok(
          "start " <> int.to_string(id) <> " after " <> int.to_string(after_ms),
        )
      OwnEffect(step.CancelServiceTimer(timer: step.TimerId(id))) ->
        Ok("cancel " <> int.to_string(id))
      _ -> Error(Nil)
    }
  })
}

/// The path the creature holds now.
pub fn path_of(state state: State) -> creature_path.Path {
  creature_fight.path_of(state: creature.fight(state))
}

/// A strike of the player of connection 1 standing at x = `from_x`, for `damage`, with these states.
pub fn strike(
  from_x from_x: Float,
  damage damage: Int,
  controls controls: List(strike_tell.ControlTell),
) -> creature.Message {
  creature.Strike(
    tell: Strike(
      key: Key(cast_id: 1, occasion: strike_tell.AtGo(phase: 0), unit_id: 7),
      from: step.Unit(map_support.address(number: 1)),
      striker: PlayerStriker(
        unit_id: 10,
        place: map_spawn_support.at(from_x),
        seq: 1,
        hit_radius: place_support.player_hit_radius,
        dead: False,
        rolls: Rolls(crit: 0.5, deflect: 0.5, glance: 0.5),
      ),
      offence: Offence(
        blows: [
          Blow(
            spell4_effects_id: 1,
            damage_type: 3,
            damage: Worked(damage),
            delay_ms: 0,
            threat_multiplier: 1.0,
          ),
        ],
        crit_chance: 0.0,
        crit_severity: 1.5,
        strikethrough: 0.0,
      ),
      controls:,
      gates: [],
    ),
  )
}
