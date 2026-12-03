//// A creature that walks a route and is struck (`genesis_prime/unit/creature/creature_fight`): it leaves the
//// route before anything else is decided, fights from where it stands in a circle centred where it was first
//// hit, and a hold, a throw or a death leaves it standing where it is, never back on the route. Expected values
//// come from these places.
//// - The Design (section 5, every transition out of a route; section 6, the leash centre; section 8, a struck
////   patroller): the first strike stands the creature at its place on the route (`CreaturePlaced`, the viewers'
////   reset bit set by the viewer) before `chase` is asked, the leash circle is centred where it was first hit and
////   the walk home goes straight to the spawn point.
//// - The game numbers of the tests (`spawn_support.numbers`): leash range 55, aggro range 10.
//// - The Battle Beast's reach of 8 (`spawn_support.beast_attack`).
//// - The planted routes (`support/route_walk_support`): a leg along x at 10 units a second, the creature's clock
////   starting at 0 on the spawn's node at x = 0, so it is at x = 10 t seconds.

import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CreatureStart, OwnEffect, OwnEvent, ServiceTimerFired,
  Started, Told,
}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit.{Blow, Offence, Rolls, Worked}
import genesis_prime/shared/combat/strike_tell.{Key, PlayerStriker, Strike}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/shared/unit/unit_properties.{Change}
import genesis_prime/unit/creature/creature.{type State, Settings}
import genesis_prime/unit/creature/creature_fight
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/connection_rule_support as support
import support/creature_news_support
import support/map_spawn_support
import support/place_support
import support/route_walk_support as route_support
import tools/owned_test
import unit/cast/cast_support

const ship = MapId(world_id: 3460, instance: 0)

/// A patroller of spawn 1 at x = 0 of the book's route, the clock starting at 0, one viewer (number 1), started at 0.
fn patrolling(book book: store.Key) -> State {
  patrol_start(book:).0
}

/// The same with the step of its start.
fn patrol_start(
  book book: store.Key,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let state =
    creature.new(Settings(
      creature: CreatureStart(
        map: ship,
        incarnation: 1,
        unit_id: 7,
        life: 3,
        spawn: spawn_source.Stored(id: SpawnId(1)),
        clock_origin_ms: 0,
        viewers: [#(map_support.address(number: 1), generation.first())],
        ring: [],
      ),
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      kind: map_spawn_support.default_kinds().default,
      numbers: spawn_support.numbers,
      route: Some(route_support.key_of(content: book, spawn: 1)),
    ))
  creature.step(state, support.input_at_ms(ms: 0, event: OwnEvent(Started)))
}

/// A route of this mode over a leg of `length`, 10 units a second.
fn book_of(mode mode: Int, length length: Float) -> store.Key {
  route_support.installed([
    route_support.Planted(
      ..route_support.plain(spawn: 1, mode:, speed: 10.0),
      length:,
    ),
  ])
}

fn tell(
  state state: State,
  at_ms at_ms: Int,
  message message: creature.Message,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let #(state, taken) =
    creature.step(
      state,
      support.input_at_ms(ms: at_ms, event: OwnEvent(Told(message))),
    )
  #(state, creature_news_support.at_each_player(state:, taken:))
}

fn fire(
  state state: State,
  at_ms at_ms: Int,
  timer timer: step.TimerId,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let #(state, taken) =
    creature.step(
      state,
      support.input_at_ms(ms: at_ms, event: OwnEvent(ServiceTimerFired(timer:))),
    )
  #(state, creature_news_support.at_each_player(state:, taken:))
}

/// A strike of the player of connection 1 standing at x = `from_x`, for `damage`, with these states.
fn strike(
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

fn moved(x x: Float, seq seq: Int) -> creature.Message {
  creature.TargetMoved(
    by: map_support.address(number: 1),
    place: map_spawn_support.at(x),
    seq:,
    hit_radius: place_support.player_hit_radius,
  )
}

fn knockback(from_x from_x: Float) -> creature.Message {
  creature.Thrown(throw: forced_move.Throw(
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
    reference: forced_move.Reference(
      place: map_spawn_support.at(from_x),
      radius: 0.0,
    ),
  ))
}

fn path_of(state state: State) -> creature_path.Path {
  creature_fight.path_of(state: creature.fight(state))
}

fn is_routed(state state: State) -> Bool {
  case path_of(state:) {
    creature_path.Routed(..) -> True
    creature_path.Standing(..)
    | creature_path.Running(..)
    | creature_path.Timed(..) -> False
  }
}

fn x_of(place place: start_place.Place) -> Float {
  start_place.x(place)
}

fn near(first: Float, second: Float) -> Bool {
  case first -. second {
    difference -> difference <=. 0.001 && difference >=. -0.001
  }
}

/// The news sent to the viewer, in order, by the frame each becomes.
fn said(taken taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
  list.filter_map(support.sends(taken), fn(sent) {
    case sent.1 {
      creature.Broadcast(news: PeerNews(news:, ..), ..) ->
        Ok(creature_news_support.name_of(news))
      creature.Relay(..) | creature.Snapshot(..) | creature.Expired(..) ->
        Error(Nil)
    }
  })
}

/// The timers the step starts and cancels, one line each.
fn timers(taken taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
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

/// A patroller of a one-way route struck 5 s in, at x = 50, by a player at `from_x`.
fn struck_at_50(
  from_x from_x: Float,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  tell(
    state: patrolling(book: book_of(mode: 0, length: 100.0)),
    at_ms: 5000,
    message: strike(from_x:, damage: 3, controls: []),
  )
}

pub fn a_first_strike_leaves_the_route_before_any_chase_decision_test() -> Nil {
  use <- owned_test.run(60_000)
  // (a) A target already within reach (8): the creature stands where it is, the viewers are placed there, the
  // circle is centred there, the route's timer is cancelled and it attacks (its tick starts).
  let #(state, taken) = struck_at_50(from_x: 52.0)
  let assert creature_path.Standing(at:) = path_of(state:)
    as "it stands at its place on the route"
  assert near(x_of(place: at), 50.0) as "at x = 50, where it was struck"
  assert near(
    x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
    50.0,
  )
    as "the leash circle is centred where it was first hit"
  assert list.contains(said(taken:), "0x638(placed)")
    as "the viewers are placed where it stands (their reset bit is the viewer's)"
  assert list.contains(timers(taken:), "cancel 0")
    as "the route timer is cancelled"
  assert list.contains(timers(taken:), "start 7 after 1500")
    as "and the attack tick starts: it fights from where it stands"
  // (b) A target within reach of the route's terminal node (x = 100) while the creature is at x = 50: the same,
  // then a chase from here: `end(Routed)` is never consulted.
  let #(state, taken) = struck_at_50(from_x: 101.0)
  let assert creature_path.Running(from:, ..) = path_of(state:)
    as "out of reach of where it stands, it chases from there"
  assert near(x_of(place: from), 50.0) as "the chase starts at x = 50"
  assert list.contains(said(taken:), "0x638(placed)") as "after a placed"
  // (c) The news order: the stand, then the run.
  assert list.filter(said(taken:), fn(name) {
      name == "0x638(placed)" || name == "0x638"
    })
    == ["0x638(placed)", "0x638"]
    as "the stand comes before the chase's path, so the viewer's reset bit rides the first"
  assert !is_routed(state:) as "no chase leaves a route path"
  // (f) A patroller hit 53, 80 and 1,300 units from its spawn point does not leash at once, and its circle is
  // around where it was hit.
  list.each([53.0, 80.0, 1300.0], fn(distance) {
    let book = book_of(mode: 2, length: 1400.0)
    let at_ms = float_to_ms(distance /. 10.0)
    let #(state, taken) =
      tell(
        state: patrolling(book:),
        at_ms:,
        message: strike(from_x: distance +. 1.0, damage: 3, controls: []),
      )
    assert creature_fight.in_combat(state: creature.fight(state))
      && !list.contains(said(taken:), "0x89a(0)")
      as {
        "hit at "
        <> int.to_string(float_to_ms(distance))
        <> ": no immediate leash"
      }
    assert near(
      x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
      distance,
    )
      as "the circle is centred where it was first hit"
  })
  // The target beyond the circle around the first-hit place, out of reach: the creature chases to the circle's
  // edge, leashes there and walks straight home to its spawn point; a walking creature takes no strike.
  let book = book_of(mode: 2, length: 1400.0)
  let #(state, first) =
    tell(
      state: patrolling(book:),
      at_ms: 130_000,
      message: strike(from_x: 1301.0, damage: 3, controls: []),
    )
  let tick = first_tick(first)
  let #(state, _) =
    tell(state:, at_ms: 130_100, message: moved(x: 1380.0, seq: 2))
  let #(state, leashed) = fire(state:, at_ms: 140_000, timer: tick)
  assert list.contains(said(taken: leashed), "0x89a(0)")
    as "the target is out of reach beyond the circle: it leashes"
  let assert creature_path.Running(to:, ..) = path_of(state:)
    as "and walks home"
  assert near(x_of(place: to), 0.0)
    as "straight to the spawn point, 1.3 km away"
  let #(_, refused) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 140_500,
        event: OwnEvent(
          Told(message: strike(from_x: 1356.0, damage: 3, controls: [])),
        ),
      ),
    )
  assert creature_news_support.said_to_the_map(refused)
    == ["Refused(Returning) to 1"]
    as "a creature walking home takes no strike"
}

fn first_tick(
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

fn float_to_ms(seconds: Float) -> Int {
  float_round(seconds *. 1000.0)
}

@external(erlang, "erlang", "round")
fn float_round(value: Float) -> Int

/// The invariant: after every input of a generated sequence, a creature in a fight is not on a route.
pub fn a_fighting_creature_is_never_on_a_route_after_any_input_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    int.range(from: 1, to: 41, with: [], run: fn(all, n) { [n, ..all] }),
    fn(seed) {
      let #(state, _) = #(patrolling(book: book_of(mode: 0, length: 100.0)), 0)
      let final =
        list.fold(
          int.range(from: 1, to: 13, with: [], run: fn(all, n) { [n, ..all] }),
          #(state, seed * 7919, 1000),
          fn(held, step_number) {
            let #(state, random, at_ms) = held
            let random = { random * 1_103_515_245 + 12_345 } % 2_147_483_648
            let at_ms = at_ms + 100 + random % 3000
            let message = case random / 7 % 5 {
              0 ->
                strike(
                  from_x: int.to_float(random / 11 % 120),
                  damage: 1,
                  controls: [],
                )
              1 ->
                moved(x: int.to_float(random / 13 % 200), seq: step_number + 1)
              2 -> knockback(from_x: int.to_float(random / 17 % 100))
              3 ->
                strike(
                  from_x: int.to_float(random / 19 % 80),
                  damage: 1,
                  controls: [
                    crowd_control_support.stagger_stun(
                      instance_id: 28_000 + step_number,
                    ),
                  ],
                )
              _ -> strike(from_x: 3.0, damage: 1, controls: [])
            }
            let #(state, _) = tell(state:, at_ms:, message:)
            assert !{
              creature_fight.in_combat(state: creature.fight(state))
              && is_routed(state:)
            }
              as {
                "seed "
                <> int.to_string(seed)
                <> ", input "
                <> int.to_string(step_number)
                <> ": a creature in a fight is on its route"
              }
            #(state, random, at_ms)
          },
        )
      let _ = final
      Nil
    },
  )
}

pub fn a_patroller_that_is_held_thrown_or_killed_stands_where_it_is_test() -> Nil {
  use <- owned_test.run(60_000)
  // Held: a state that stops its run takes hold with the first strike; it stands where it was struck and never
  // goes back on the route.
  let #(state, held) =
    tell(
      state: patrolling(book: book_of(mode: 0, length: 100.0)),
      at_ms: 5000,
      message: strike(from_x: 52.0, damage: 1, controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ]),
    )
  assert list.contains(timers(taken: held), "cancel 0") && !is_routed(state:)
    as "held: the route's timer is cancelled and it stands"
  let #(state, _) =
    tell(
      state:,
      at_ms: 9000,
      message: strike(from_x: 52.0, damage: 1, controls: []),
    )
  assert !is_routed(state:)
    as "a later strike does not put it back on its route"
  // Thrown during a fight: the circle is the first-hit place's; it lands and stands.
  let #(state, fought) =
    tell(
      state: patrolling(book: book_of(mode: 0, length: 100.0)),
      at_ms: 5000,
      message: strike(from_x: 52.0, damage: 1, controls: []),
    )
  let _ = fought
  let #(state, thrown) =
    tell(state:, at_ms: 6000, message: knockback(from_x: 40.0))
  let assert creature_path.Timed(..) = path_of(state:)
    as "a throw during a fight is a flight"
  assert list.contains(said(taken: thrown), "0x638")
    as "the viewers are sent the flight"
  // Thrown before any fight, from a point more than 55 units from the spawn point: the circle is centred at the
  // creature, so the throw is not refused, and it lands and stands there as resting.
  let #(state, _) =
    tell(
      state: patrolling(book: book_of(mode: 0, length: 400.0)),
      at_ms: 30_000,
      message: knockback(from_x: 295.0),
    )
  let assert creature_path.Timed(first:, rest:, ..) = path_of(state:)
    as "the throw is not refused by a circle around the spawn point"
  assert near(x_of(place: first.1), 300.0) as "it flies from x = 300"
  let assert Ok(last) = list.last(rest) as "to a landing"
  assert near(x_of(place: last.1), 310.0)
    as "10 units on, past the spawn circle's 55"
  assert is_routed(state:) == False as "the flight is no route"
  // Killed mid-route: the corpse stands where it fell, and a viewer that arrives has no route to walk.
  let #(state, killed) =
    tell(
      state: patrolling(book: book_of(mode: 0, length: 100.0)),
      at_ms: 5000,
      message: strike(from_x: 52.0, damage: 1000, controls: []),
    )
  let assert creature_path.Standing(at:) = path_of(state:)
    as "the corpse stands"
  assert near(x_of(place: at), 50.0) as "where it fell"
  assert list.contains(timers(taken: killed), "cancel 0")
    as "its route timer is cancelled"
  let #(_, late) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 7000,
        event: OwnEvent(
          Told(message: creature_news_support.seen(by: step.ConnectionId(2))),
        ),
      ),
    )
  assert list.all(creature_news_support.to_the_map(late), fn(sent) {
    case sent {
      creature.Snapshot(burst:, ..) ->
        list.all(burst, fn(peer) {
          case peer.news {
            unit_news.CreatureMoved(..) -> False
            _ -> True
          }
        })
      creature.Broadcast(..) | creature.Relay(..) | creature.Expired(..) -> True
    }
  })
    as "a late viewer is sent no route for a corpse"
  // A speed change (a snare) leaves a walking patroller on its route: the walk keeps the data's speed.
  let #(state, changed) =
    creature.step(
      patrolling(book: book_of(mode: 0, length: 100.0)),
      support.input_at_ms(
        ms: 5000,
        event: OwnEvent(
          Told(message: creature.ModifierStarts(
            by: map_support.address(number: 9),
            source: cast_support.source_of(cast_id: 1, effect_id: 1901),
            modifier: Change(
              property: UnitProperty2Id(100),
              mode: 1,
              multiplier: 0.5,
              flat: 0.0,
              per_level: 0.0,
            ),
          )),
        ),
      ),
    )
  assert is_routed(state:) && !list.contains(timers(taken: changed), "cancel 0")
    as "a snare changes nothing of a walking route"
}

/// The ids of the timers running after these steps, in order: a start adds its id, a cancel removes it (the
/// shell's timer book).
fn running(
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
}

pub fn route_exit_standing_at_the_first_strike_leaves_no_route_timer_running_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  assert list.contains(running(steps: [started]), 0)
    as "a one-way route's timer runs from its start"
  let #(state, struck) =
    tell(
      state:,
      at_ms: 5000,
      message: strike(from_x: 52.0, damage: 3, controls: []),
    )
  assert !list.contains(running(steps: [started, struck]), 0)
    && !is_routed(state:)
    as "the first strike cancels it and the path is standing"
}

pub fn route_exit_standing_at_death_leaves_the_corpse_where_it_fell_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, killed) =
    tell(
      state:,
      at_ms: 5000,
      message: strike(from_x: 52.0, damage: 1000, controls: []),
    )
  assert !list.contains(running(steps: [started, killed]), 0)
    as "no route timer runs for a corpse"
  let assert creature_path.Standing(at:) = path_of(state:)
    as "the corpse stands"
  assert near(x_of(place: at), 50.0) as "where it fell"
  assert list.contains(said(taken: killed), "0x638(placed)")
    as "the viewers are placed there (the reset bit is the viewer's)"
  assert !list.contains(said(taken: killed), "turn(kind 14)")
    as "the corpse keeps the facing the walk showed: no turn news undoes it"
}

pub fn route_exit_standing_at_a_hold_keeps_the_viewers_placed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, held) =
    tell(
      state:,
      at_ms: 5000,
      message: strike(from_x: 52.0, damage: 1, controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ]),
    )
  assert !list.contains(running(steps: [started, held]), 0)
    && !is_routed(state:)
    as "held: no route timer, a standing path"
  assert list.count(said(taken: held), fn(name) { name == "0x638(placed)" })
    == 1
    as "the viewers are placed once, by the stand"
}

pub fn route_exit_timed_at_a_throw_sends_the_flight_from_the_route_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, thrown) =
    tell(state:, at_ms: 5000, message: knockback(from_x: 45.0))
  let assert creature_path.Timed(first:, ..) = path_of(state:)
    as "a throw is a flight"
  assert near(x_of(place: first.1), 50.0) as "from where the route had put it"
  assert !list.contains(running(steps: [started, thrown]), 0)
    && list.contains(said(taken: thrown), "0x638")
    as "no route timer, and the flight is sent"
}

pub fn route_exit_standing_at_a_throw_that_does_not_move_it_still_places_the_viewers_test() -> Nil {
  use <- owned_test.run(10_000)
  // A throw of no distance: `forced_move.path` stands the creature where it is. A route is never "arrived", so
  // the throw counts as a move: the viewers are placed, or every client would go on walking a creature the
  // server stood.
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, thrown) =
    tell(
      state:,
      at_ms: 5000,
      message: creature.Thrown(throw: forced_move.Throw(
        move: forced_move.Move(
          way: forced_move.Away,
          mover: forced_move.Flight,
          min_distance: 0.0,
          max_distance: 0.0,
          flight_ms: 0,
          gravity: 0.0,
          flags: 0,
          height: 0.0,
        ),
        draws: forced_move.Draws(distance: 0.0, angle: 0.0),
        reference: forced_move.Reference(
          place: map_spawn_support.at(45.0),
          radius: 0.0,
        ),
      )),
    )
  assert !is_routed(state:) as "the creature stands"
  assert list.contains(said(taken: thrown), "0x638(placed)")
    as "and its viewers are placed, though it did not move"
  assert !list.contains(running(steps: [started, thrown]), 0)
    as "with no route timer"
}

pub fn route_exit_removed_at_a_despawn_cancels_the_route_timer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(_, despawned) =
    tell(
      state:,
      at_ms: 5000,
      message: creature.Despawn(delay_ms: 0, went_at_ms: 5000),
    )
  assert list.contains(said(taken: despawned), "0x355") as "the unit is removed"
  assert !list.contains(running(steps: [started, despawned]), 0)
    as "and the route timer goes"
}
