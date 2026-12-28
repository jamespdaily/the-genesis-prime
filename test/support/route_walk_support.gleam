//// A route book for a test to walk a creature on: one straight spline along x in the test map's world,
//// installed under a key of its own, so the creature's path finds it as the server's does
//// (`genesis_prime/shared/creature/creature_route_book`).

import character/world_entry_support
import data/world/terrain_support
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_float_vector.{
  type MovementFloatVector,
}
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import genesis_prime/data/message/unit_movement
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2.{Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node, Spline2Node}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CreatureStart, OwnEffect, OwnEvent,
}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit.{Blow, Offence, Rolls, Worked}
import genesis_prime/shared/combat/strike_tell.{Key, PlayerStriker, Strike}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{
  type RouteKey, RouteKey, SpawnRoute,
}
import genesis_prime/shared/creature/creature_route_phase
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/creature/creature.{type State, Settings}
import genesis_prime/unit/creature/creature_fight
import genesis_prime/unit/sight/frames
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/creature_news_support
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

/// The server's place, as a vector, of the creature of `key`'s route at monotonic time `now_ms`: a creature created at
/// time 0 standing on its spawn's node (`creature_route_phase.created`), its place the path's (`creature_path.routed_at`
/// and `place_at`), so a one-way route's pass count and a loop's wrap are in it.
pub fn walked_place(key key: RouteKey) -> fn(Int) -> creature_route.Vector {
  let #(route, _) = creature_route_book.found(key:)
  let #(base_ms, _) =
    creature_route_phase.created(
      route:,
      start_elapsed_ms: creature_route_book.start_elapsed_ms(key:),
      clock_origin_ms: 0,
      now_ms: 0,
    )
  let home = at(0.0)
  fn(now_ms) {
    let place =
      creature_path.place_at(
        path: creature_path.routed_at(key:, home:, base_ms:, now_ms:),
        now_ms:,
      )
    #(start_place.x(place), start_place.y(place), start_place.z(place))
  }
}

/// The sampled walk of a route: 64 places along each leg, the nodes and their pauses included, offset applied.
pub fn sampled_walk(
  route route: creature_route.Route,
) -> List(creature_route.Vector) {
  let legs = list.length(creature_route.travelled(route:)) - 1
  list.flat_map(terrain_support.span(from: 1, to: legs), fn(node) {
    list.map(terrain_support.span(from: 0, to: 64), fn(step) {
      creature_route.drawn(
        route:,
        located: creature_route.Located(
          node:,
          t: int.to_float(step) /. 64.0,
          walked: creature_route.Walked(q: 0.0, sign: 1.0, ended: False),
        ),
      )
    })
  })
}

/// The biggest step of the route's own continuous motion and of the creature's place over two periods of the route
/// under `key`, the creature created on its spawn's node and both sampled from its start, a step 10 ms long and longer
/// for a route of a long period so that none is sampled more than 2,000 times a period.
pub fn biggest_steps(key key: RouteKey) -> #(Float, Float) {
  let #(route, _) = creature_route_book.found(key:)
  let span = case
    creature_route.period_ms(route:),
    creature_route.cycle_ms(route:)
  {
    Some(period), _ -> period
    None, Some(pass) -> pass
    None, None -> panic as "the route has neither a period nor a pass"
  }
  let step_ms = int.max(10, float.truncate(span /. 2000.0))
  let start_ms = float.round(creature_route_book.start_elapsed_ms(key:))
  let until_ms = float.truncate(2.0 *. span)
  #(
    biggest_step(
      place_at: fn(ms) {
        creature_route.drawn_at(route:, elapsed_ms: start_ms + ms)
      },
      step_ms:,
      until_ms:,
    ),
    biggest_step(place_at: walked_place(key:), step_ms:, until_ms:),
  )
}

/// The largest distance between consecutive places `place_at` gives, taken `step_ms` apart from time 0 to `until_ms`.
pub fn biggest_step(
  place_at place_at: fn(Int) -> creature_route.Vector,
  step_ms step_ms: Int,
  until_ms until_ms: Int,
) -> Float {
  let #(_, biggest) =
    int.range(
      from: 1,
      to: until_ms / step_ms + 1,
      with: #(place_at(0), 0.0),
      run: fn(so_far, count) {
        let #(before, biggest) = so_far
        let now = place_at(count * step_ms)
        #(now, float.max(biggest, creature_route.distance(before, now)))
      },
    )
  biggest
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
  creature_on(
    spawn:,
    book:,
    unit_id:,
    origin_ms:,
    viewers:,
    ring:,
    ground: option.None,
  )
}

/// The same for a creature of this ground (none: it walks straight lines).
pub fn creature_on(
  spawn spawn: Spawn,
  book book: Option(store.Key),
  unit_id unit_id: Int,
  origin_ms origin_ms: Int,
  viewers viewers: List(Int),
  ring ring: List(step.RingMember),
  ground ground: Option(Ground),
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
    ground:,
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

/// The creature told `message` at `at_ms`: the new state and the step as each viewer would hear it
/// (`creature_news_support.at_each_player`).
pub fn tell(
  state state: State,
  at_ms at_ms: Int,
  message message: creature.Message,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let #(state, taken) =
    creature.step(
      state,
      support.input_at_ms(ms: at_ms, event: OwnEvent(step.Told(message))),
    )
  #(state, creature_news_support.at_each_player(state:, taken:))
}

/// The creature's timer `timer` fired at `at_ms`, the step as each viewer would hear it.
pub fn fire(
  state state: State,
  at_ms at_ms: Int,
  timer timer: step.TimerId,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let #(state, taken) =
    creature.step(
      state,
      support.input_at_ms(
        ms: at_ms,
        event: OwnEvent(step.ServiceTimerFired(timer:)),
      ),
    )
  #(state, creature_news_support.at_each_player(state:, taken:))
}

/// A place `x` along the world's x axis of the Battle Beast tests.
pub fn at(x: Float) -> start_place.Place {
  map_spawn_support.at(x)
}

/// A player of connection `number`, as a ring names it: unit 10 times the number.
pub fn member(
  number number: Int,
  place place: start_place.Place,
  seq seq: Int,
) -> step.RingMember {
  step.RingMember(
    by: map_support.address(number:),
    unit_id: number * 10,
    place:,
    seq:,
    hit_radius: place_support.player_hit_radius,
  )
}

/// The map's `Approached` of that player.
pub fn approached(
  number number: Int,
  place place: start_place.Place,
  seq seq: Int,
) -> creature.Message {
  creature.Approached(member: member(number:, place:, seq:))
}

/// The connection of player `number` tells the creature it moved to x = `x`.
pub fn moved(number number: Int, x x: Float, seq seq: Int) -> creature.Message {
  creature.TargetMoved(
    by: map_support.address(number:),
    place: map_spawn_support.at(x),
    seq:,
    hit_radius: place_support.player_hit_radius,
  )
}

/// Whether the creature is in a fight.
pub fn fights(state state: State) -> Bool {
  creature_fight.in_combat(state: creature.fight(state))
}

/// The news a notice sends, in order: the stand, the target and others named, the combat state and the chase.
pub fn notice_news(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> List(String) {
  list.unique(
    list.filter(said(taken:), fn(name) {
      string.starts_with(name, "0x638")
      || string.starts_with(name, "0x908")
      || string.starts_with(name, "0x90a")
      || string.starts_with(name, "0x89a")
    }),
  )
}

/// The news sent to the viewer, in order, by the frame each becomes (a step through `creature_news_support.at_each_player`).
pub fn said(taken taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
  list.filter_map(support.sends(taken), fn(sent) {
    case sent.1 {
      creature.Broadcast(news: PeerNews(news:, ..), ..) ->
        Ok(creature_news_support.name_of(news))
      creature.Relay(..)
      | creature.Snapshot(..)
      | creature.Expired(..)
      | creature.Slain(..)
      | creature.KillShared(..) -> Error(Nil)
    }
  })
}

/// The ids of the timers running after these steps: a start adds its id, a cancel removes it (the shell's timer
/// book, which ends a process that starts an id that still runs).
pub fn running(
  steps steps: List(QuietServiceStep(creature.Outgoing)),
) -> List(Int) {
  list.fold(steps, [], fn(held, taken) {
    list.fold(support.effects_of(taken), held, fn(held, effect) {
      case effect {
        OwnEffect(step.StartServiceTimer(timer: step.TimerId(id), ..)) -> [
          id,
          ..list.filter(held, fn(other) { other != id })
        ]
        OwnEffect(step.CancelServiceTimer(timer: step.TimerId(id))) ->
          list.filter(held, fn(other) { other != id })
        _ -> held
      }
    })
  })
  |> list.sort(int.compare)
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
  creature.Strike(tell: Strike(
    key: Key(cast_id: 1, occasion: strike_tell.AtGo(phase: 0), unit_id: 7),
    from: step.Unit(map_support.address(number: 1)),
    striker: PlayerStriker(
      unit_id: 10,
      group_id: 0,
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
    stack: None,
  ))
}

/// A knockback of 10 units, 375 ms in flight, away from x = `from_x`.
pub fn knockback(from_x from_x: Float) -> creature.Message {
  creature.Thrown(throw: knockback_throw(unit_at: at(from_x)))
}

/// The throw of `knockback`, away from a unit at `unit_at`.
pub fn knockback_throw(
  unit_at unit_at: start_place.Place,
) -> forced_move.Throw {
  forced_move.Throw(
    move: forced_move.Move(
      way: forced_move.Away,
      mover: forced_move.Flight,
      min_distance: 10.0,
      max_distance: 10.0,
      flight_ms: 375,
      gravity: 0.0,
      flags: 0,
      height: 0.0,
    ),
    draws: forced_move.Draws(distance: 0.0, angle: 0.0),
    reference: forced_move.Reference(place: unit_at, radius: 0.0),
  )
}

/// A strike for no damage, with these states, that no unit sent (its `from` is the registry of maps): it lands the
/// states and makes no player the creature's target, since the creature threatens only the unit that struck it, so no
/// `StruckBy` follows.
pub fn strike_from_no_unit(
  controls controls: List(strike_tell.ControlTell),
) -> creature.Message {
  let assert creature.Strike(tell:) = strike(from_x: 0.0, damage: 0, controls:)
    as "strike gives a strike"
  creature.Strike(tell: Strike(..tell, from: step.Maps))
}

/// A patroller that was struck, left, and walks home: the state, the steps from the strike on, the timer of the
/// arrival of its walk and when it fires.
pub type Leashed {
  Leashed(
    state: State,
    steps: List(QuietServiceStep(creature.Outgoing)),
    arrival: step.TimerId,
    arrives_at_ms: Int,
  )
}

/// The state of a patroller of a route of 100 along x at 10 units a second, at x = 50 (5 s), struck by a player at
/// x = 52 whose player has gone to x = 200 (5.1 s): its first tick at 20 s finds it at the circle's edge, 105, with
/// its target out of reach, and it leashes and walks back.
pub fn leashed_from(state state: State) -> Leashed {
  leashed_at(state:, strike_ms: 5000, from_x: 52.0, away_x: 200.0)
}

/// The same for a patroller struck at `strike_ms` by a player at `from_x` (in reach of where the creature stands)
/// who goes to `away_x` 100 ms later: the first tick, 1.5 s after the strike, is fired 15 s after it, when the
/// creature has run to the circle's edge and leashes.
pub fn leashed_at(
  state state: State,
  strike_ms strike_ms: Int,
  from_x from_x: Float,
  away_x away_x: Float,
) -> Leashed {
  let #(state, struck) =
    tell(
      state:,
      at_ms: strike_ms,
      message: strike(from_x:, damage: 3, controls: []),
    )
  let #(state, gone) =
    tell(
      state:,
      at_ms: strike_ms + 100,
      message: moved(number: 1, x: away_x, seq: 2),
    )
  let #(state, leashed) =
    fire(state:, at_ms: strike_ms + 15_000, timer: first_tick(taken: struck))
  assert list.contains(said(taken: leashed), "0x89a(0)")
    as "the leash fires at the circle"
  let assert [#(arrival, after_ms)] = arrivals_started(taken: leashed)
    as "the leash starts the arrival of its walk back"
  Leashed(
    state:,
    steps: [struck, gone, leashed],
    arrival:,
    arrives_at_ms: strike_ms + 15_000 + after_ms,
  )
}

/// The timers of a walk's arrival the step starts (the id of a generation's arrival is 7g + 1), with their lengths.
pub fn arrivals_started(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> List(#(step.TimerId, Int)) {
  list.filter(support.service_timers_started(taken), fn(started) {
    let step.TimerId(id) = started.0
    id >= 7 && id % 7 == 1
  })
}

/// The timer of the fight's first attack tick, 1.5 s after the strike.
pub fn first_tick(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> step.TimerId {
  let assert [tick] =
    list.filter_map(support.service_timers_started(taken), fn(started) {
      case started.1 == 1500 {
        True -> Ok(started.0)
        False -> Error(Nil)
      }
    })
    as "the fight starts its attack tick"
  tick
}

/// The commands of the 0x638 `frame` when it moves the unit `unit_id`, decoded as the client's reader does; none for a
/// frame of another message or of another unit.
pub fn commands_of(
  frame frame: Frame,
  unit_id unit_id: Int,
) -> Result(List(RelayedMovement), Nil) {
  use <- bool.guard(
    when: frame.message_id != unit_movement.message_id,
    return: Error(Nil),
  )
  let assert Ok(unit_movement.UnitMovement(unit_id: moved, commands:, ..)) =
    unit_movement.decode(frame.body)
    as "a 0x638 the server wrote is one the client's reader takes"
  use <- bool.guard(when: moved != unit_id, return: Error(Nil))
  Ok(commands)
}

/// The kind 0 and the kind 5 of the 0x638 `frame` of the unit `unit_id`; none for a frame that moves another unit or
/// holds no kind 5.
pub fn kind_5_of(
  frame frame: Frame,
  unit_id unit_id: Int,
) -> Result(#(Int, MovementKind5), Nil) {
  use commands <- result.try(commands_of(frame:, unit_id:))
  case commands {
    [relayed_movement.Time(time), ..more] ->
      list.find_map(more, fn(command) {
        case command {
          relayed_movement.SplineWalk(walk) -> Ok(#(time.time, walk))
          _ -> Error(Nil)
        }
      })
    _ -> Error(Nil)
  }
}

/// The kind 0 and the kind 5 of the frame a viewer's connection writes for `path` at its own time `now_ms`, on a clock
/// that starts at 0 (so its kind 0 is the monotonic time itself).
pub fn kind_5_at(
  path path: creature_path.Path,
  now_ms now_ms: Int,
) -> #(Int, MovementKind5) {
  let assert Ok(walk) = kind_5_of(frame: frame_at(path:, now_ms:), unit_id: 7)
    as "the frame starts with kind 0 and holds the kind 5"
  walk
}

/// The frame of unit 7 that a viewer's connection writes for `path` at its own time `now_ms`, on a clock that starts
/// at 0.
fn frame_at(path path: creature_path.Path, now_ms now_ms: Int) -> Frame {
  let assert option.Some(frame) =
    frames.path_frame(
      entered: world_entry_support.entered_after(clock_origin_ms: 0),
      unit_id: 7,
      path:,
      face: option.None,
      now_ms:,
      replaces_route: False,
    )
    as "a route is written as one 0x638"
  frame
}

/// Where the client puts the unit of spawn 1's route in `book` at its own time `client_ms` after it handled `path`'s
/// frame, built and written at `built_ms` (`client_x_of` with that one frame).
pub fn client_x(
  book book: store.Key,
  path path: creature_path.Path,
  built_ms built_ms: Int,
  client_ms client_ms: Int,
) -> Float {
  client_x_of(
    book:,
    unit_id: 7,
    written: [#(built_ms, frame_at(path:, now_ms: built_ms))],
    client_ms:,
  )
}

/// Where the client puts the unit `unit_id` of spawn 1's route in `book` at its own time `client_ms`, when it handled
/// each of `written`'s frames (the monotonic time it was written at, the frame), in order, at that time: the walk of the
/// last kind 5 handled by then. The elapsed time is its time offset plus the time since the client handled it
/// (`movement_command.kind_5.timing`), whatever the time its kind 0 holds (the client sets its estimate of the
/// server's clock from a frame's stamp before it applies the frame's commands, `HandleMessage0638`), so a frame held
/// for the burst starts its walk when it is written. Exact when the client's clock estimate holds one or two samples
/// for the unit; from three on, the estimate is a least-squares line over up to 16 samples that does not pass through
/// the newest one (`FitServerTime`, 0x14079ab90), and the model's place is off by a few centimetres at a walk's pace.
pub fn client_x_of(
  book book: store.Key,
  unit_id unit_id: Int,
  written written: List(#(Int, Frame)),
  client_ms client_ms: Int,
) -> Float {
  let walks =
    list.filter_map(written, fn(entry) {
      let #(written_ms, frame) = entry
      case written_ms <= client_ms {
        True ->
          kind_5_of(frame:, unit_id:)
          |> result.map(fn(walk) { #(written_ms, { walk.1 }.time_offset) })
        False -> Error(Nil)
      }
    })
  let assert Ok(#(handled_ms, offset)) = list.last(walks)
    as "the client was written a frame with a kind 5 for the unit by then"
  creature_route.drawn_at(
    route: route_of(content: book, spawn: 1),
    elapsed_ms: offset + client_ms - handled_ms,
  ).0
}

/// The point a 0x638's vector holds, as the client's reader reads its three floats.
pub fn point_of(vector vector: MovementFloatVector) -> #(Float, Float, Float) {
  let value = fn(number) {
    let assert Ok(value) = float32.of_column(number:)
      as "a vector the server wrote holds finite floats"
    value
  }
  #(value(vector.x), value(vector.y), value(vector.z))
}
