//// A creature that walks a route and is struck (`genesis_prime/unit/creature/creature_fight`): it leaves the
//// route before anything else is decided, fights from where it stands in a circle centred where it was first
//// hit, and a hold, a throw or a death leaves it standing where it is, never back on the route. Expected values
//// come from these places.
//// - The Design (section 5, every transition out of a route; section 6, the leash centre; section 8, a struck
////   patroller): the first strike stands the creature at its place on the route (`CreaturePlaced`, the viewers'
////   reset bit set by the viewer) before `chase` is asked, the leash circle is centred where it was first hit and
////   the walk home goes straight to the spawn point; step 2 of the route-return work (#1720) replaces that walk
////   by a run to where the route's clock has got to and a walk on from there (the choice is this project's own
////   [guess]: the client holds no rule for a return to a route), with the walk to the spawn point kept for a creature
////   the route is not caught by within 60 s.
//// - The game numbers of the tests (`spawn_support.numbers`): leash range 55, aggro range 10.
//// - The Battle Beast's reach of 8 (`spawn_support.beast_attack`).
//// - The planted routes (`support/route_walk_support`): a leg along x at 10 units a second, the creature's clock
////   starting at 0 on the spawn's node at x = 0, so it is at x = 10 t seconds.
//// - The notice (step 1b): the client holds no aggro rule, so the distance of a notice is this project's choice
////   (marked): a patroller aggroes the players within `aggro_range` (10) of the place it is at, by the map's
////   `sight.squared_distance`, inclusive.

import data/world/terrain_support
import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, Started, Told,
}
import genesis_prime/root/content/spawn_route as content_spawn_route
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route_phase
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{Change}
import genesis_prime/unit/creature/creature.{type State}
import genesis_prime/unit/creature/creature_fight
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import gleam/string
import map/map_support
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/connection_rule_support as support
import support/creature_news_support
import support/map_spawn_support
import support/route_notice_support as notice
import support/route_walk_support as route_support
import tools/owned_test
import unit/cast/cast_support

/// A patroller of spawn 1 at x = 0 of the book's route, the clock starting at 0, one viewer (number 1), started at 0.
fn patrolling(book book: store.Key) -> State {
  patrol_start(book:).0
}

/// The same with the step of its start.
fn patrol_start(
  book book: store.Key,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  patrol_among(book:, origin_ms: 0, viewers: [1])
}

/// The same for a clock that starts at `origin_ms` and these viewers (the numbers of their connections).
fn patrol_among(
  book book: store.Key,
  origin_ms origin_ms: Int,
  viewers viewers: List(Int),
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  creature.step(
    route_support.creature(
      book: Some(book),
      x: 0.0,
      unit_id: 7,
      origin_ms:,
      viewers:,
    ),
    support.input_at_ms(ms: 0, event: OwnEvent(Started)),
  )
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

fn is_routed(state state: State) -> Bool {
  case route_support.path_of(state:) {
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
  float.absolute_value(first -. second) <=. 0.001
}

/// Whether two places agree to the catch search's resolution: it stops at the millisecond, 0.01 units at 10 a second,
/// and the walk's arrival is rounded to a millisecond too.
fn close(first: Float, second: Float) -> Bool {
  float.absolute_value(first -. second) <=. 0.05
}

/// A patroller of a one-way route struck 5 s in, at x = 50, by a player at `from_x`.
fn struck_at_50(
  from_x from_x: Float,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  struck_on(mode: 0, from_x:)
}

/// The same for a route of this mode (2 is a loop: each pass of 10 s runs the leg, then the walker jumps back to its start).
fn struck_on(
  mode mode: Int,
  from_x from_x: Float,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  route_support.tell(
    state: patrolling(book: book_of(mode:, length: 100.0)),
    at_ms: 5000,
    message: route_support.strike(from_x:, damage: 3, controls: []),
  )
}

pub fn a_first_strike_leaves_the_route_before_any_chase_decision_test() -> Nil {
  use <- owned_test.run(60_000)
  // (a) A target already within reach (8): the creature stands where it is, the viewers are placed there, the
  // circle is centred there, the route's timer is cancelled and it attacks (its tick starts).
  let #(state, taken) = struck_at_50(from_x: 52.0)
  let assert creature_path.Standing(at:) = route_support.path_of(state:)
    as "it stands at its place on the route"
  assert near(x_of(place: at), 50.0) as "at x = 50, where it was struck"
  assert near(
    x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
    50.0,
  )
    as "the leash circle is centred where it was first hit"
  assert list.contains(route_support.said(taken:), "0x638(placed)")
    as "the viewers are placed where it stands (their reset bit is the viewer's)"
  assert list.contains(route_support.timer_lines(taken:), "cancel 0")
    as "the route timer is cancelled"
  assert list.contains(route_support.timer_lines(taken:), "start 7 after 1500")
    as "and the attack tick starts: it fights from where it stands"
  // (b) A target within reach of the route's terminal node (x = 100) while the creature is at x = 50: the same,
  // then a chase from here: `end(Routed)` is never consulted.
  let #(state, taken) = struck_at_50(from_x: 101.0)
  let assert creature_path.Running(from:, ..) = route_support.path_of(state:)
    as "out of reach of where it stands, it chases from there"
  assert near(x_of(place: from), 50.0) as "the chase starts at x = 50"
  assert list.contains(route_support.said(taken:), "0x638(placed)")
    as "after a placed"
  // (c) The news order: the stand, then the run.
  assert list.filter(route_support.said(taken:), fn(name) {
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
      route_support.tell(
        state: patrolling(book:),
        at_ms:,
        message: route_support.strike(
          from_x: distance +. 1.0,
          damage: 3,
          controls: [],
        ),
      )
    assert creature_fight.in_combat(state: creature.fight(state))
      && !list.contains(route_support.said(taken:), "0x89a(0)")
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
  // edge, leashes there and, the route not caught within 60 s (the walker, at its start at 140 s, is 1,355 away, so
  // 67.75 s at 10 a second each), walks straight home to its spawn point; a walking creature takes no strike.
  let book = book_of(mode: 2, length: 1400.0)
  let #(state, first) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 130_000,
      message: route_support.strike(from_x: 1301.0, damage: 3, controls: []),
    )
  let tick = route_support.first_tick(first)
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 130_100,
      message: route_support.moved(number: 1, x: 1380.0, seq: 2),
    )
  let #(state, leashed) =
    route_support.fire(state:, at_ms: 140_000, timer: tick)
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    as "the target is out of reach beyond the circle: it leashes"
  let assert creature_path.Running(to:, ..) = route_support.path_of(state:)
    as "and walks home"
  assert near(x_of(place: to), 0.0)
    as "no catch inside 60 s: straight to the spawn point, 1.3 km away"
  let #(_, refused) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 140_500,
        event: OwnEvent(
          Told(
            message: route_support.strike(
              from_x: 1356.0,
              damage: 3,
              controls: [],
            ),
          ),
        ),
      ),
    )
  assert creature_news_support.said_to_the_map(refused)
    == ["Refused(Returning) to 1"]
    as "a creature walking home takes no strike"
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
      let _final =
        list.fold(
          int.range(from: 1, to: 13, with: [], run: fn(all, n) { [n, ..all] }),
          #(state, seed * 7919, 1000),
          fn(held, step_number) {
            let #(state, random, at_ms) = held
            let random = { random * 1_103_515_245 + 12_345 } % 2_147_483_648
            let at_ms = at_ms + 100 + random % 3000
            let message = case random / 7 % 5 {
              0 ->
                route_support.strike(
                  from_x: int.to_float(random / 11 % 120),
                  damage: 1,
                  controls: [],
                )
              1 ->
                route_support.moved(
                  number: 1,
                  x: int.to_float(random / 13 % 200),
                  seq: step_number + 1,
                )
              2 ->
                route_support.knockback(from_x: int.to_float(random / 17 % 100))
              3 ->
                route_support.strike(
                  from_x: int.to_float(random / 19 % 80),
                  damage: 1,
                  controls: [
                    crowd_control_support.stagger_stun(
                      instance_id: 28_000 + step_number,
                    ),
                  ],
                )
              _ -> route_support.strike(from_x: 3.0, damage: 1, controls: [])
            }
            let #(state, _) = route_support.tell(state:, at_ms:, message:)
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
      Nil
    },
  )
}

pub fn a_patroller_that_is_held_thrown_or_killed_stands_where_it_is_test() -> Nil {
  use <- owned_test.run(60_000)
  // Held: a state that stops its run takes hold with the first strike; it stands where it was struck and never
  // goes back on the route.
  let #(state, held) =
    route_support.tell(
      state: patrolling(book: book_of(mode: 0, length: 100.0)),
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ]),
    )
  assert list.contains(route_support.timer_lines(taken: held), "cancel 0")
    && !is_routed(state:)
    as "held: the route's timer is cancelled and it stands"
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 9000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: []),
    )
  assert !is_routed(state:)
    as "a later strike does not put it back on its route"
  // Thrown during a fight: the circle is the first-hit place's; it lands and stands.
  let #(state, _) =
    route_support.tell(
      state: patrolling(book: book_of(mode: 0, length: 100.0)),
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: []),
    )
  let #(state, thrown) =
    route_support.tell(
      state:,
      at_ms: 6000,
      message: route_support.knockback(from_x: 40.0),
    )
  let assert creature_path.Timed(..) = route_support.path_of(state:)
    as "a throw during a fight is a flight"
  assert list.contains(route_support.said(taken: thrown), "0x638")
    as "the viewers are sent the flight"
  // Thrown before any fight, from a point more than 55 units from the spawn point: the circle is centred at the
  // creature, so the throw is not refused, and it lands and stands there as resting.
  let #(state, _) =
    route_support.tell(
      state: patrolling(book: book_of(mode: 0, length: 400.0)),
      at_ms: 30_000,
      message: route_support.knockback(from_x: 295.0),
    )
  let assert creature_path.Timed(first:, rest:, ..) =
    route_support.path_of(state:)
    as "the throw is not refused by a circle around the spawn point"
  assert near(x_of(place: first.1), 300.0) as "it flies from x = 300"
  let assert Ok(last) = list.last(rest) as "to a landing"
  assert near(x_of(place: last.1), 310.0)
    as "10 units on, past the spawn circle's 55"
  assert is_routed(state:) == False as "the flight is no route"
  // Killed mid-route: the corpse stands where it fell, and a viewer that arrives has no route to walk.
  let #(state, killed) =
    route_support.tell(
      state: patrolling(book: book_of(mode: 0, length: 100.0)),
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1000, controls: []),
    )
  let assert creature_path.Standing(at:) = route_support.path_of(state:)
    as "the corpse stands"
  assert near(x_of(place: at), 50.0) as "where it fell"
  assert list.contains(route_support.timer_lines(taken: killed), "cancel 0")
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
  assert is_routed(state:)
    && !list.contains(route_support.timer_lines(taken: changed), "cancel 0")
    as "a snare changes nothing of a walking route"
}

pub fn route_exit_standing_at_the_first_strike_leaves_no_route_timer_running_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  assert list.contains(route_support.running(steps: [started]), 0)
    as "a one-way route's timer runs from its start"
  let #(state, struck) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 3, controls: []),
    )
  assert !list.contains(route_support.running(steps: [started, struck]), 0)
    && !is_routed(state:)
    as "the first strike cancels it and the path is standing"
}

pub fn route_exit_standing_at_death_leaves_the_corpse_where_it_fell_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, killed) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1000, controls: []),
    )
  assert !list.contains(route_support.running(steps: [started, killed]), 0)
    as "no route timer runs for a corpse"
  let assert creature_path.Standing(at:) = route_support.path_of(state:)
    as "the corpse stands"
  assert near(x_of(place: at), 50.0) as "where it fell"
  assert list.contains(route_support.said(taken: killed), "0x638(placed)")
    as "the viewers are placed there (the reset bit is the viewer's)"
  assert !list.contains(route_support.said(taken: killed), "turn(kind 14)")
    as "the corpse keeps the facing the walk showed: no turn news undoes it"
}

pub fn route_exit_standing_at_a_hold_keeps_the_viewers_placed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, held) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ]),
    )
  assert !list.contains(route_support.running(steps: [started, held]), 0)
    && !is_routed(state:)
    as "held: no route timer, a standing path"
  assert list.count(route_support.said(taken: held), fn(name) {
      name == "0x638(placed)"
    })
    == 1
    as "the viewers are placed once, by the stand"
}

pub fn route_exit_timed_at_a_throw_sends_the_flight_from_the_route_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, thrown) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.knockback(from_x: 45.0),
    )
  let assert creature_path.Timed(first:, ..) = route_support.path_of(state:)
    as "a throw is a flight"
  assert near(x_of(place: first.1), 50.0) as "from where the route had put it"
  assert !list.contains(route_support.running(steps: [started, thrown]), 0)
    && list.contains(route_support.said(taken: thrown), "0x638")
    as "no route timer, and the flight is sent"
}

pub fn route_exit_standing_at_a_throw_that_does_not_move_it_still_places_the_viewers_test() -> Nil {
  use <- owned_test.run(10_000)
  // A throw of no distance: `forced_move.path` stands the creature where it is. A route is never "arrived", so
  // the throw counts as a move: the viewers are placed, or every client would go on walking a creature the
  // server stood.
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(state, thrown) =
    route_support.tell(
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
  assert list.contains(route_support.said(taken: thrown), "0x638(placed)")
    as "and its viewers are placed, though it did not move"
  assert !list.contains(route_support.running(steps: [started, thrown]), 0)
    as "with no route timer"
}

pub fn route_exit_removed_at_a_despawn_cancels_the_route_timer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, started) = patrol_start(book: book_of(mode: 0, length: 100.0))
  let #(_, despawned) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: creature.Despawn(delay_ms: 0, went_at_ms: 5000),
    )
  assert list.contains(route_support.said(taken: despawned), "0x355")
    as "the unit is removed"
  assert !list.contains(route_support.running(steps: [started, despawned]), 0)
    as "and the route timer goes"
}

// The notice (step 1b): the map tells a patroller of a player on every event inside its gate, and the creature keeps
// the players within `aggro_range` of where it is.

/// Where the path of the creature starts: where it stands, or where its run began.
fn started_at(state state: State) -> Float {
  case route_support.path_of(state:) {
    creature_path.Standing(at:) -> x_of(place: at)
    creature_path.Running(from:, ..) -> x_of(place: from)
    creature_path.Timed(..) | creature_path.Routed(..) ->
      panic as "a fighting creature stands or runs"
  }
}

pub fn a_fight_starts_from_the_place_along_the_route_test() -> Nil {
  use <- owned_test.run(60_000)
  let there_and_back = book_of(mode: 2, length: 100.0)
  let paused =
    route_support.installed([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 2, speed: 10.0),
        last_pause: 5.0,
      ),
    ])
  let one_way = book_of(mode: 0, length: 100.0)
  // A row: what it is, the route, the time, the player's place, where the creature is, and whether it notices.
  let rows = [
    #(
      "9.9 from where it is",
      there_and_back,
      5000,
      route_support.at(59.9),
      50.0,
      True,
    ),
    #(
      "10 from where it is, inclusive",
      there_and_back,
      0,
      route_support.at(10.0),
      0.0,
      True,
    ),
    #(
      "10.1 from where it is",
      there_and_back,
      5000,
      route_support.at(60.1),
      50.0,
      False,
    ),
    #(
      "the same place a moment earlier, when it was 20 along",
      there_and_back,
      2000,
      route_support.at(59.9),
      20.0,
      False,
    ),
    #(
      "9 from the spawn point while it is 50 along",
      there_and_back,
      5000,
      route_support.at(9.0),
      50.0,
      False,
    ),
    #(
      "6 along and 7 above where it is: 9.2 away in three dimensions",
      there_and_back,
      5000,
      map_spawn_support.standing(x: 56.0, y: 7.0),
      50.0,
      True,
    ),
    #(
      "6 along and 9 above: 10.8 away",
      there_and_back,
      5000,
      map_spawn_support.standing(x: 56.0, y: 9.0),
      50.0,
      False,
    ),
    #(
      "resting at its end node, 5 past it",
      paused,
      12_000,
      route_support.at(105.0),
      100.0,
      True,
    ),
    #(
      "resting at its end node, 11 past it",
      paused,
      12_000,
      route_support.at(111.0),
      100.0,
      False,
    ),
    #(
      "held at the end of a one-way route, 5 past it",
      one_way,
      12_000,
      route_support.at(105.0),
      100.0,
      True,
    ),
    #(
      "held at the end of a one-way route, 5 from the spawn point",
      one_way,
      12_000,
      route_support.at(5.0),
      100.0,
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(label, book, at_ms, place, walked, noticed) = row
    let #(state, _) =
      route_support.tell(
        state: patrolling(book:),
        at_ms:,
        message: route_support.approached(number: 1, place:, seq: 2),
      )
    assert route_support.fights(state:) == noticed as label
    assert !noticed || near(started_at(state:), walked)
      as { label <> ": it fights from where it is" }
  })
  // The news of a notice, in order: the stand (the viewers' reset), the threat, the combat state, then the chase
  // when the player is out of reach (the move, reset 0); in reach, no move.
  let #(_, chased) =
    route_support.tell(
      state: patrolling(book: there_and_back),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(59.9),
        seq: 2,
      ),
    )
  assert route_support.notice_news(taken: chased)
    == ["0x638(placed)", "0x908(10, 1)", "0x89a(1)", "0x638"]
    as "out of reach: the stand, the threat, the combat state, the chase"
  let #(state, in_reach) =
    route_support.tell(
      state: patrolling(book: there_and_back),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 2,
      ),
    )
  assert route_support.notice_news(taken: in_reach)
    == ["0x638(placed)", "0x908(10, 1)", "0x89a(1)"]
    as "in reach: no chase"
  assert !is_routed(state:) as "and it is off its route"
}

pub fn a_strike_reads_the_place_along_the_route_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature is 50 along at 5, 15 and 25 s of a back-and-forth route of 100 (out, back, out again). A player 6
  // past it is in reach (8) of where it is and 56 from its spawn point: its first attack finds it in reach.
  let book = book_of(mode: 2, length: 100.0)
  list.each([5000, 15_000, 25_000], fn(at_ms) {
    let when = "at " <> int.to_string(at_ms) <> " ms"
    let #(state, struck) =
      route_support.tell(
        state: patrolling(book:),
        at_ms:,
        message: route_support.strike(from_x: 56.0, damage: 3, controls: []),
      )
    assert near(started_at(state:), 50.0)
      && !list.contains(route_support.said(taken: struck), "0x638")
      as { when <> ": in reach of where it is, it stands and runs nowhere" }
    let #(_, attacked) =
      route_support.fire(
        state:,
        at_ms: at_ms + 1500,
        timer: route_support.first_tick(struck),
      )
    assert list.contains(route_support.said(taken: attacked), "0x7ff")
      && !list.contains(route_support.said(taken: attacked), "0x638")
      as {
        when <> ": its first attack strikes, from where it is, and does not run"
      }
  })
}

pub fn the_leash_circle_is_centred_where_the_creature_was_first_hit_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature 300 along its route, 300 from its spawn point, struck by a player 20 past it is not held where it
  // is: it runs from 300 toward the player.
  let book = book_of(mode: 0, length: 400.0)
  let #(state, struck) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 30_000,
      message: route_support.strike(from_x: 320.0, damage: 3, controls: []),
    )
  let assert creature_path.Running(from:, to:, ..) =
    route_support.path_of(state:)
    as "out of reach, it chases"
  assert near(x_of(place: from), 300.0)
    && x_of(place: to) >. 310.0
    && near(
      x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
      300.0,
    )
    as "from where it is, in a circle centred there"
  // The circle's edge is 55 from there: a player at 340 (40 away) is inside; a player at 400 (100 away) is not,
  // and the creature leashes at the edge, 355, running to where its route has got to: the pass of 40 s ended at
  // 40 s and the walker starts again from 0, so it and the runner (10 a second each) meet 17.75 s on, at 177.5.
  let tick = route_support.first_tick(struck)
  let #(inside, ticked) =
    route_support.fire(
      state: route_support.tell(
        state:,
        at_ms: 30_100,
        message: route_support.moved(number: 1, x: 340.0, seq: 2),
      ).0,
      at_ms: 40_000,
      timer: tick,
    )
  assert route_support.fights(state: inside)
    && !list.contains(route_support.said(taken: ticked), "0x89a(0)")
    as "a target inside the circle is not left"
  let #(beyond, leashed) =
    route_support.fire(
      state: route_support.tell(
        state:,
        at_ms: 30_100,
        message: route_support.moved(number: 1, x: 400.0, seq: 2),
      ).0,
      at_ms: 40_000,
      timer: tick,
    )
  let assert creature_path.Running(from:, to:, ..) =
    route_support.path_of(state: beyond)
    as "it runs back"
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    && near(x_of(place: from), 355.0)
    && close(x_of(place: to), 177.5)
    as "from the edge of the circle round where it was hit to the route's place at the catch, not the spawn point"
  // A throw before any fight: the circle is centred where the creature stands, so the throw is not clipped to the
  // spawn point's circle.
  let #(thrown, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 30_000,
      message: route_support.knockback(from_x: 295.0),
    )
  let assert creature_path.Timed(first:, ..) =
    route_support.path_of(state: thrown)
    as "the throw is a flight"
  assert near(x_of(place: first.1), 300.0) as "from where it stood"
  // A second fight (G-9): the first fight's creature ran back to its route, arrived (at 52.5, 25.25 s), walked on and
  // is struck again 1 s later, at 62.5: the circle is now centred there, and the first one's arrival timer does
  // nothing.
  let leashed =
    route_support.leashed_from(
      state: patrolling(book: book_of(mode: 2, length: 100.0)),
    )
  assert near(
    x_of(
      place: creature_fight.leash_centre(state: creature.fight(leashed.state)),
    ),
    50.0,
  )
    as "the first fight's circle is centred at 50"
  let #(state, arrived) =
    route_support.fire(
      state: leashed.state,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  assert !list.contains(route_support.said(taken: arrived), "0x638(placed)")
    && is_routed(state:)
    as "it arrives on its route, not placed at its spawn point"
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: leashed.arrives_at_ms + 1000,
      message: route_support.strike(from_x: 64.5, damage: 3, controls: []),
    )
  assert close(
    x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
    62.5,
  )
    as "the second fight's circle replaces the first's: centred where it stands, 62.5 along its route"
  let #(state, late) =
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms + 2000,
      timer: leashed.arrival,
    )
  assert route_support.said(taken: late) == [] && route_support.fights(state:)
    as "the first walk's arrival does nothing in the second fight"
}

/// A patroller of the book's route (spawn 1) and the path it holds before any fight, for the numbers the tests
/// compare the return with.
fn on_its_route(book book: store.Key) -> #(State, creature_path.Path) {
  let state = patrolling(book:)
  #(state, route_support.path_of(state:))
}

pub fn after_a_fight_a_patroller_runs_to_its_route_and_walks_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let route = route_support.route_of(content: book, spawn: 1)
  let #(state, before) = on_its_route(book:)
  let assert creature_path.Routed(key:, base_ms:, ..) = before
    as "the patroller walks its route before the fight"
  let leashed = route_support.leashed_from(state:)
  let assert creature_path.Running(to:, ..) =
    route_support.path_of(state: leashed.state)
    as "the leash starts a run"
  // The creature left the circle's edge (105) at 20 s; its route, a loop over a leg of 100 at 10 a second
  // (a pass of 10 s), has the walker at 52.5 when the run ends (25.25 s: 5.25 s into its third pass).
  assert close(x_of(place: to), 52.5)
    && int.absolute_value(leashed.arrives_at_ms - 25_250) <= 2
    as "the run ends where the walker is when it arrives, not at the spawn point"
  assert close(
    x_of(place: creature_path.place_at(before, now_ms: leashed.arrives_at_ms)),
    x_of(place: to),
  )
    as "that is the route's own place at the arrival"
  let #(state, arrived) =
    route_support.fire(
      state: leashed.state,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  let said = route_support.said(taken: arrived)
  assert list.contains(said, "0x638") && !list.contains(said, "0x638(placed)")
    as "the viewers get the route command, not a stop at home"
  let assert creature_path.Routed(
    key: kept_key,
    base_ms: kept_base,
    cycles:,
    ..,
  ) = route_support.path_of(state:)
    as "the path is the route again, not Standing"
  assert kept_key == key
    && kept_base == base_ms
    && cycles
    == creature_route_phase.cycles_at(
      route:,
      base_ms:,
      now_ms: leashed.arrives_at_ms,
    )
    as "the route's key and clock are kept, the passes counted at the arrival"
  assert close(
      x_of(place: creature_path.place_at(
        route_support.path_of(state:),
        now_ms: leashed.arrives_at_ms + 1000,
      )),
      x_of(place: to) +. 10.0,
    )
    && !route_support.fights(state:)
    as "it walks on from there (forward along the leg, 10 a second), at rest"
  let steps = [leashed.steps, [arrived]] |> list.flatten
  assert list.filter(
      list.flat_map(steps, fn(taken) { route_support.timer_lines(taken:) }),
      fn(line) { string.starts_with(line, "start 0 ") },
    )
    == []
    as "a route that repeats by itself needs no route timer"
  Nil
}

/// The arrival on the route sends the route command and no turn after it: the client keeps a later turn command
/// (kind 19, a point) as the current rotation, so a patroller would walk its route looking at its spawn point
/// (the client read in the review of the route-return pull request, finding 2).
pub fn the_arrival_on_the_route_sends_no_turn_after_the_route_command_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let #(state, _) = on_its_route(book:)
  let leashed = route_support.leashed_from(state:)
  let #(_, arrived) =
    route_support.fire(
      state: leashed.state,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  let said = route_support.said(taken: arrived)
  assert list.contains(said, "0x638") as "the arrival sends the route command"
  assert list.filter(said, fn(line) { string.starts_with(line, "turn(") }) == []
    as { "no turn follows the route command, but " <> string.inspect(said) }
  Nil
}

/// The same message the map sends when player `number` leaves the creature's sight.
fn died(number number: Int) -> creature.Message {
  creature.PlayerDied(by: map_support.address(number:))
}

/// A speed change (property 100, a multiplier) of the cast of a player that is not in the fight.
fn snared(
  state state: State,
  at_ms at_ms: Int,
  multiplier multiplier: Float,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  route_support.tell(
    state:,
    at_ms:,
    message: creature.ModifierStarts(
      by: map_support.address(number: 9),
      source: cast_support.source_of(cast_id: 1, effect_id: 1901),
      modifier: Change(
        property: UnitProperty2Id(100),
        mode: 1,
        multiplier:,
        flat: 0.0,
        per_level: 0.0,
      ),
    ),
  )
}

/// The single timer of a control (a stun's end) the step started.
fn control_started(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> step.TimerId {
  let assert [hold] =
    list.filter_map(support.service_timers_started(taken), fn(started) {
      case creature.control_of(timer: started.0) {
        Ok(_) -> Ok(started.0)
        Error(Nil) -> Error(Nil)
      }
    })
    as "the strike's stun starts its end timer"
  hold
}

pub fn a_patroller_held_on_the_walk_back_stands_and_is_re_aimed_when_the_hold_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let #(state, before) = on_its_route(book:)
  // A stun lands with the strike at 5 s (it lasts 2.5 s) and the target dies at 6 s: the creature leashes, held,
  // where it stands (50, the circle's centre) and starts no walk.
  let #(state, struck) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ]),
    )
  let hold = control_started(taken: struck)
  let #(state, leashed) =
    route_support.tell(state:, at_ms: 6000, message: died(number: 1))
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    && route_support.arrivals_started(taken: leashed) == []
    && near(started_at(state:), 50.0)
    as "leashed while held: it stands where it is and no walk or arrival timer starts"
  // The hold ends at 7.5 s: the creature is at 50, the walker at 75 going up at the runner's own speed, so no
  // catch before the pass ends. At 10 s the walker is back at 0 and the runner turns down: they meet at 12.5
  // (11.25 s), 3.75 s after the run starts.
  let #(state, freed) = route_support.fire(state:, at_ms: 7500, timer: hold)
  let assert creature_path.Running(to:, ..) = route_support.path_of(state:)
    as "when the hold ends it runs"
  assert close(x_of(place: to), 12.5)
    as "to the route's place at the new arrival, aimed from where it stands at the then clock"
  let assert [#(arrival, after_ms)] =
    route_support.arrivals_started(taken: freed)
    as "one new arrival timer"
  assert int.absolute_value(after_ms - 3750) <= 2
    && close(
      x_of(place: creature_path.place_at(before, now_ms: 7500 + after_ms)),
      x_of(place: to),
    )
    as "that arrives where the route is then"
  let #(state, arrived) =
    route_support.fire(state:, at_ms: 7500 + after_ms, timer: arrival)
  assert is_routed(state:)
    && list.contains(route_support.said(taken: arrived), "0x638")
    as "and rejoins the route at the arrival"
}

pub fn a_speed_change_on_the_walk_back_re_aims_the_run_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let #(state, before) = on_its_route(book:)
  let leashed = route_support.leashed_from(state:)
  // At 22 s the runner is at 85 (it left 105 at 20 s) and a snare halves its speed to 5. The walker is 2 s into
  // its third pass, at 20 going up: 85 - 5 s = 20 + 10 s gives 4.33 s and the place 63.33, not the 52.5 of the
  // old speed, where the slowed runner would arrive behind the route.
  let #(state, changed) =
    snared(state: leashed.state, at_ms: 22_000, multiplier: 0.5)
  let assert creature_path.Running(to:, ..) = route_support.path_of(state:)
    as "it still runs"
  assert close(x_of(place: to), 63.33) as "to the place for the new speed"
  let assert [#(arrival, after_ms)] =
    route_support.arrivals_started(taken: changed)
    as "with a new arrival timer"
  assert arrival != leashed.arrival
    && int.absolute_value(after_ms - 4333) <= 2
    && close(
      x_of(place: creature_path.place_at(before, now_ms: 22_000 + after_ms)),
      x_of(place: to),
    )
    && list.contains(
      route_support.timer_lines(taken: changed),
      "cancel " <> timer_number(leashed.arrival),
    )
    as "of a new generation; the old arrival is cancelled"
}

fn timer_number(timer: step.TimerId) -> String {
  let step.TimerId(id) = timer
  int.to_string(id)
}

pub fn a_patroller_standing_at_the_aimed_place_gets_no_home_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  // Struck at 5 s at 50, it stands there; the target dies at 15 s, when the walker (10 s up, 5 s down) is at 50
  // too: the aimed place is where it stands.
  let #(state, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: []),
    )
  let #(state, leashed) =
    route_support.tell(state:, at_ms: 15_000, message: died(number: 1))
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    && route_support.arrivals_started(taken: leashed) == []
    as "leashed at the aimed place: no arrival timer"
  assert is_routed(state:)
    && !route_support.fights(state:)
    && list.contains(route_support.said(taken: leashed), "0x638")
    && !list.contains(route_support.said(taken: leashed), "0x638(placed)")
    as "it is on its route at once, the viewers get the route command"
}

pub fn a_stale_home_arrival_of_an_earlier_generation_does_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let leashed = route_support.leashed_from(state: patrolling(book:))
  let #(state, changed) =
    snared(state: leashed.state, at_ms: 22_000, multiplier: 0.5)
  let assert [#(arrival, after_ms)] =
    route_support.arrivals_started(taken: changed)
    as "the snare re-aims the run with a new arrival"
  let #(state, stale) =
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  assert route_support.said(taken: stale) == [] && !is_routed(state:)
    as "the old generation's arrival, fired at its own time, does nothing"
  let #(state, arrived) =
    route_support.fire(state:, at_ms: 22_000 + after_ms, timer: arrival)
  assert is_routed(state:)
    && list.contains(route_support.said(taken: arrived), "0x638")
    as "the new generation's arrival ends the run"
}

pub fn a_patroller_that_cannot_run_still_rests_where_it_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  // A map object (it cannot run) leashes where it is: no walk, no route to run to, and so no arrival timer.
  let #(state, _) =
    creature.step(
      route_support.creature_of(
        spawn: Spawn(
          ..spawn_support.battle_beast(number: 1, x: 0.0),
          world_object_id: 1_238_827,
        ),
        book: Some(book),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  let #(state, struck) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: []),
    )
  let #(state, leashed) =
    route_support.tell(state:, at_ms: 6000, message: died(number: 1))
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    && !list.contains(route_support.said(taken: leashed), "0x638")
    && route_support.arrivals_started(taken: struck) == []
    && route_support.arrivals_started(taken: leashed) == []
    && near(started_at(state:), 50.0)
    && !is_routed(state:)
    as "it stands where it was struck: no run, no arrival timer, no route"
}

pub fn a_patroller_with_no_catch_walks_home_and_stands_as_before_test() -> Nil {
  use <- owned_test.run(60_000)
  // A control: where the route is caught, the leash does not send the creature to its spawn point.
  let caught =
    route_support.leashed_from(
      state: patrolling(book: book_of(mode: 2, length: 100.0)),
    )
  let assert creature_path.Running(to: aimed, ..) =
    route_support.path_of(state: caught.state)
    as "a creature that catches its route runs"
  assert !near(x_of(place: aimed), 0.0)
    as "to its route, not to its spawn point"
  // The walker of a leg of 1,400 is 1,355 away at 140 s and moves away at 10 a second, as fast as the runner:
  // no catch inside 60 s [guess: the walk to the spawn point, the only place the client's data names].
  let book = book_of(mode: 2, length: 1400.0)
  let #(state, first) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 130_000,
      message: route_support.strike(from_x: 1301.0, damage: 3, controls: []),
    )
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 130_100,
      message: route_support.moved(number: 1, x: 1380.0, seq: 2),
    )
  let #(state, leashed) =
    route_support.fire(
      state:,
      at_ms: 140_000,
      timer: route_support.first_tick(taken: first),
    )
  let assert creature_path.Running(to:, ..) = route_support.path_of(state:)
    as "it walks"
  assert near(x_of(place: to), 0.0) as "to the spawn point"
  let assert [#(arrival, after_ms)] =
    route_support.arrivals_started(taken: leashed)
    as "with an arrival timer"
  let #(state, arrived) =
    route_support.fire(state:, at_ms: 140_000 + after_ms, timer: arrival)
  let assert creature_path.Standing(at:) = route_support.path_of(state:)
    as "and stands there"
  assert near(x_of(place: at), 0.0)
    && list.contains(route_support.said(taken: arrived), "0x638(placed)")
    && !route_support.fights(state:)
    as "placed at its spawn point, at rest, as before"
}

/// Two creatures that walk one route (a loop over a leg of 100 at 10 a second, the same clock) with their own
/// offsets, 0 and 4 along x. The route book holds one spline per planted spawn, so each creature has a book of
/// its own over the same shape; the rule knows a route by its key only. A spawn stands on its node (the load refuses
/// one off it): the offset is applied where the creature is drawn.
fn offset_by(x x: Float) -> State {
  let book =
    route_support.installed([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 2, speed: 10.0),
        offset: #(x, 0.0, 0.0),
      ),
    ])
  route_support.creature_of(
    spawn: spawn_support.battle_beast(number: 1, x: 0.0),
    book: Some(book),
    unit_id: 7,
    origin_ms: 0,
    viewers: [1],
  )
  |> creature.step(support.input_at_ms(ms: 0, event: OwnEvent(Started)))
  |> fn(started) { started.0 }
}

pub fn two_creatures_of_one_route_struck_apart_rejoin_with_the_same_clock_and_their_own_offsets_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = offset_by(x: 0.0)
  let second = offset_by(x: 4.0)
  // The offset is the route's own frame, turned with its direction: the distance between the two is what stays.
  let apart = fn(first: State, second: State, at_ms: Int) {
    let drawn = fn(state: State) {
      let place =
        creature_path.place_at(route_support.path_of(state:), now_ms: at_ms)
      #(start_place.x(place), start_place.y(place), start_place.z(place))
    }
    notice.spaced(drawn(first), drawn(second))
  }
  assert float.absolute_value(apart(first, second, 4000) -. 4.0) <=. 0.01
    as "before any fight they walk 4 apart"
  // Struck at different times and places, they run back at different times to the same clock.
  let one = route_support.leashed_from(state: first)
  let two =
    route_support.leashed_at(
      state: second,
      strike_ms: 7000,
      from_x: 76.0,
      away_x: 204.0,
    )
  let #(first, _) =
    route_support.fire(
      state: one.state,
      at_ms: one.arrives_at_ms,
      timer: one.arrival,
    )
  let #(second, _) =
    route_support.fire(
      state: two.state,
      at_ms: two.arrives_at_ms,
      timer: two.arrival,
    )
  assert is_routed(state: first) && is_routed(state: second)
    as "both are on the route"
  assert two.arrives_at_ms != one.arrives_at_ms as "after their own runs"
  list.each([28_000, 31_000, 36_500], fn(at_ms) {
    assert float.absolute_value(apart(first, second, at_ms) -. 4.0) <=. 0.01
      as {
        "after both rejoin they walk 4 apart again at "
        <> int.to_string(at_ms)
        <> " ms"
      }
  })
}

pub fn a_patroller_that_has_rejoined_notices_a_still_player_in_range_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let rejoin_with = fn(player_x: Float) {
    let leashed = route_support.leashed_from(state: patrolling(book:))
    let #(state, _) =
      route_support.tell(
        state: leashed.state,
        at_ms: leashed.arrives_at_ms - 100,
        message: route_support.approached(
          number: 1,
          place: route_support.at(player_x),
          seq: 9,
        ),
      )
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  }
  // The player stands 5 from the place it runs to (52.5): it is the target at the arrival.
  let #(state, near_by) = rejoin_with(57.5)
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: near_by), "0x908(10, 1)")
    as "a player in range is noticed by the creature back on its route"
  // The player at 80 is 27.5 away; the walker comes within 10 of it at 70, 1.75 s on: the notice timer says so.
  let #(state, far_off) = rejoin_with(80.0)
  assert !route_support.fights(state:) && is_routed(state:)
    as "a player out of range is not noticed"
  let assert [line] =
    list.filter(route_support.timer_lines(taken: far_off), fn(line) {
      string.starts_with(line, "start -1 after ")
    })
    as "the notice timer is armed at the arrival"
  let assert Ok(after_ms) =
    int.parse(string.drop_start(line, string.length("start -1 after ")))
  assert int.absolute_value(after_ms - 1750) <= 5
    as "for the walker's arrival within range"
}

pub fn a_patroller_ignores_a_player_out_of_range_of_where_it_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let player = map_support.address(number: 1)
  // A player 30 from where the creature is (50 along): it is near and sighted, and nothing else happens.
  let #(state, taken) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(80.0),
        seq: 1,
      ),
    )
  assert set.contains(creature_fight.near(state: creature.fight(state)), player)
    && !route_support.fights(state:)
    && is_routed(state:)
    as "it is near, sighted, and the creature is resting on its route"
  // The route brings the creature to 10 from the player at 7,000 ms (x = 70): the notice timer is armed for it,
  // and nothing else is sent or started.
  assert route_support.said(taken:) == []
    && route_support.timer_lines(taken:) == ["start -1 after 2000"]
    as "nothing is sent, and the notice timer is armed for the route's arrival"
  // Run back after a fight, the creature is on its route at 52.5 (see the return test): a player 50 from it is not
  // noticed at the arrival, one 5 from it is.
  list.each([#(102.5, False), #(57.5, True)], fn(row) {
    let #(state, _) =
      route_support.tell(
        state: patrolling(book:),
        at_ms: 5000,
        message: route_support.approached(
          number: 1,
          place: route_support.at(80.0),
          seq: 1,
        ),
      )
    let leashed = route_support.leashed_from(state:)
    let #(state, _) =
      route_support.tell(
        state: leashed.state,
        at_ms: leashed.arrives_at_ms - 100,
        message: route_support.moved(number: 1, x: row.0, seq: 9),
      )
    let #(state, _) =
      route_support.fire(
        state:,
        at_ms: leashed.arrives_at_ms,
        timer: leashed.arrival,
      )
    assert route_support.fights(state:) == row.1
      as {
        "at the arrival, a player at "
        <> float.to_string(row.0)
        <> ", the creature at 52.5"
      }
  })
  // A creature that starts with two players in its ring: the one 5 from it is its target, the one 50 from it is
  // not on its threat list.
  let ringed =
    route_support.creature_ringed(
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      book: Some(book),
      unit_id: 7,
      origin_ms: 0,
      viewers: [1, 2],
      ring: [
        route_support.member(number: 1, place: route_support.at(5.0), seq: 1),
        route_support.member(number: 2, place: route_support.at(50.0), seq: 1),
      ],
    )
  let #(state, started) =
    creature.step(ringed, support.input_at_ms(ms: 0, event: OwnEvent(Started)))
  let started = creature_news_support.at_each_player(state:, taken: started)
  // The start also sends the walk's own 0x638 before the stand; it is not the notice.
  assert list.filter(route_support.notice_news(taken: started), fn(name) {
      name != "0x638"
    })
    == ["0x638(placed)", "0x908(10, 1)", "0x89a(1)"]
    && creature_fight.threatened(state: creature.fight(state))
    == set.from_list([player])
    as "the ring's player in range is the target; the one out of range is not named"
}

pub fn a_point_creature_aggroes_on_approached_with_no_distance_check_test() -> Nil {
  use <- owned_test.run(60_000)
  // A creature with no route is told by its ring only: it aggroes whoever it is told of, 500 away included.
  let #(state, _) =
    creature.step(
      route_support.creature(
        book: option.None,
        x: 0.0,
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  let #(state, taken) =
    route_support.tell(
      state:,
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(500.0),
        seq: 1,
      ),
    )
  assert route_support.fights(state:)
    && route_support.notice_news(taken:)
    == ["0x908(10, 1)", "0x89a(1)", "0x638"]
    as "the threat, the combat state and the chase, with no stand: it has no route"
}

pub fn approached_while_fighting_or_returning_only_refreshes_the_sighting_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let second = map_support.address(number: 2)
  let known = fn(state: State) {
    set.contains(creature_fight.near(state: creature.fight(state)), second)
  }
  // Fighting (G-4: a second player's notice): near, and no entry on the threat list, no news.
  let #(state, _) = patrol_among(book:, origin_ms: 0, viewers: [1, 2])
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 3, controls: []),
    )
  let #(state, taken) =
    route_support.tell(
      state:,
      at_ms: 5500,
      message: route_support.approached(
        number: 2,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  assert known(state)
    && creature_fight.threatened(state: creature.fight(state))
    == set.from_list([map_support.address(number: 1)])
    && route_support.said(taken:) == []
    && route_support.timer_lines(taken:) == []
    as "while fighting a second player is near and not on its list; nothing is sent"
  // Returning: the same, and the refreshed sighting is read at the arrival.
  let #(state, _) = patrol_among(book:, origin_ms: 0, viewers: [1, 2])
  let leashed = route_support.leashed_from(state:)
  let #(state, taken) =
    route_support.tell(
      state: leashed.state,
      at_ms: leashed.arrives_at_ms - 100,
      message: route_support.approached(
        number: 2,
        place: route_support.at(57.5),
        seq: 1,
      ),
    )
  assert known(state)
    && !route_support.fights(state:)
    && route_support.said(taken:) == []
    as "while running back it only notes the player"
  let #(state, arrived) =
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: arrived), "0x908(20, 1)")
    as "at the arrival the player 5 from where it runs to is noticed from that sighting"
  // An older notice (G-5): it leaves the sighting of the newer one, 30 from where the creature is.
  let #(state, _) = patrol_among(book:, origin_ms: 0, viewers: [1])
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(80.0),
        seq: 5,
      ),
    )
  let #(state, taken) =
    route_support.tell(
      state:,
      at_ms: 5100,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 3,
      ),
    )
  assert !route_support.fights(state:) && route_support.said(taken:) == []
    as "the older move's place is not taken, so the player is still out of range"
}

pub fn a_patroller_that_cannot_run_or_does_not_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let started = fn(spawn: creature_spawn.Spawn) {
    creature.step(
      route_support.creature_of(
        spawn:,
        book: Some(book),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  }
  // A creature that does not fight (H4): a player in range starts nothing, and it stays on its route.
  let #(state, _) =
    started(
      Spawn(
        ..beast,
        combat: creature_combat.Combat(..beast.combat, fights: False),
      ),
    )
  let #(state, taken) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  assert !route_support.fights(state:)
    && is_routed(state:)
    && route_support.said(taken:) == []
    && route_support.timer_lines(taken:) == []
    as "it does not fight: it stays on its route and its timer is untouched"
  // A creature that cannot run (H3), a map object: a player in range starts the fight; out of reach it does not
  // chase; at the leash it releases where it stands, with no walk.
  let #(state, _) = started(Spawn(..beast, world_object_id: 1_238_827))
  let #(state, taken) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(59.0),
        seq: 1,
      ),
    )
  assert route_support.notice_news(taken:)
    == ["0x638(placed)", "0x908(10, 1)", "0x89a(1)"]
    && near(started_at(state:), 50.0)
    as "it leaves the route and stands where it is, and runs nowhere"
  let tick = route_support.first_tick(taken)
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 5100,
      message: route_support.moved(number: 1, x: 200.0, seq: 2),
    )
  let #(state, leashed) = route_support.fire(state:, at_ms: 20_000, timer: tick)
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    && !list.contains(route_support.said(taken: leashed), "0x638")
    && !route_support.fights(state:)
    && near(started_at(state:), 50.0)
    as "the target is beyond the circle: it leashes where it stands, with no walk"
}

pub fn a_held_patroller_in_range_fights_from_where_it_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  // H1: a stun lands with the first strike (5 s, 50 along): the creature stands where it is, off its route, once.
  let #(state, started) = patrol_among(book:, origin_ms: 0, viewers: [1, 2])
  let #(state, held) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: [
        crowd_control_support.stagger_stun(instance_id: 28_673),
      ]),
    )
  assert near(started_at(state:), 50.0)
    && !is_routed(state:)
    && list.count(route_support.said(taken: held), fn(name) {
      name == "0x638(placed)"
    })
    == 2
    as "held: it stands where it was struck, each of its two viewers is placed once"
  // A notice of a second player in range while it is held: only refreshes (no second stand, no second cancel).
  let #(state, noticed) =
    route_support.tell(
      state:,
      at_ms: 5500,
      message: route_support.approached(
        number: 2,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  assert route_support.said(taken: noticed) == []
    && route_support.timer_lines(taken: noticed) == []
    as "a notice while held starts no second fight: no second stand, no second cancel"
  // H2: held, it starts no chase to a target that moves out of reach, and its path stays where it stands.
  let #(state, moved_away) =
    route_support.tell(
      state:,
      at_ms: 6000,
      message: route_support.moved(number: 1, x: 70.0, seq: 2),
    )
  assert route_support.said(taken: moved_away) == []
    && near(started_at(state:), 50.0)
    as "held, it does not chase"
  assert !list.contains(
    route_support.running(steps: [started, held, noticed, moved_away]),
    0,
  )
    as "no route timer runs from the stand on"
}

fn killing_strike() -> creature.Message {
  route_support.strike(from_x: 52.0, damage: 1000, controls: [])
}

fn despawn_at(ms ms: Int) -> creature.Message {
  creature.Despawn(delay_ms: 0, went_at_ms: ms)
}

pub fn kills_at_each_step_of_a_routed_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  let player = map_support.address(number: 1)
  // K1: killed, then a notice arrives: no fight; the player is only near.
  let #(dead, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: killing_strike(),
    )
  let #(dead, taken) =
    route_support.tell(
      state: dead,
      at_ms: 5500,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  assert !route_support.fights(state: dead) && route_support.said(taken:) == []
    as "K1: a dead creature notices no one"
  // K2: killed before its first attack tick: the corpse stands where it fell, and the tick that fires late finds
  // it dead and does nothing (the death leaves the tick to its generation guard, with no cancel).
  let #(state, struck) = struck_on(mode: 2, from_x: 52.0)
  let tick = route_support.first_tick(struck)
  let #(state, _) =
    route_support.tell(state:, at_ms: 5500, message: killing_strike())
  assert near(started_at(state:), 50.0) && !route_support.fights(state:)
    as "K2: the corpse is where it fell"
  let #(_, late) = route_support.fire(state:, at_ms: 6500, timer: tick)
  assert route_support.said(taken: late) == []
    && route_support.timer_lines(taken: late) == []
    as "K2: a tick that fires late does nothing"
  // K3: killed mid-chase (a notice 9 out of reach, 59): the corpse stands on the way, the chase's arrival
  // timer is not cancelled (a late fire finds a corpse and does nothing), and it never walks home.
  let #(state, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(59.0),
        seq: 1,
      ),
    )
  assert route_support.fights(state:)
  let #(state, killed) =
    route_support.tell(state:, at_ms: 5300, message: killing_strike())
  assert started_at(state:) >=. 50.0
    && started_at(state:) <=. 59.0
    && !route_support.fights(state:)
    && !list.any(support.service_timers_started(killed), fn(started) {
      let step.TimerId(id) = started.0
      id >= 7 && id % 7 == 1
    })
    as "K3: the corpse stands on the chase and no walk home starts"
  let #(state, late) =
    route_support.fire(state:, at_ms: 7000, timer: step.TimerId(5))
  assert route_support.said(taken: late) == [] && !route_support.fights(state:)
    as "K3: the chase's arrival that fires late finds a corpse and does nothing"
  // K4 and K5: killed while walking home: the corpse stands where the walk reached; the arrival that
  // fires late finds nothing (a death leaves the timers to their generation guard).
  let walking = route_support.leashed_from(state: patrolling(book:))
  let #(state, _) =
    route_support.tell(
      state: walking.state,
      at_ms: walking.arrives_at_ms - 1000,
      message: despawn_at(ms: walking.arrives_at_ms - 1000),
    )
  assert started_at(state:) >. 0.0
    && started_at(state:) <. 105.0
    && !route_support.fights(state:)
    as "K4: the corpse stands where the run reached, between the circle's edge and the place it runs to"
  let #(state, late) =
    route_support.fire(
      state:,
      at_ms: walking.arrives_at_ms,
      timer: walking.arrival,
    )
  assert route_support.said(taken: late) == [] && !route_support.fights(state:)
    as "K5: the arrival that fires late finds nothing and aggroes no one"
  // K6: the target killed after the notice, before the first tick: it leaves the list, the creature leashes
  // from the first-hit place and walks home, and at the arrival there is no one to aggro.
  let #(state, _) = struck_on(mode: 2, from_x: 52.0)
  let #(state, fell) =
    route_support.tell(
      state:,
      at_ms: 5200,
      message: creature.PlayerDied(by: player),
    )
  assert list.contains(route_support.said(taken: fell), "0x89a(0)")
    && !set.contains(creature_fight.near(state: creature.fight(state)), player)
    as "K6: the creature lets the fight go and the dead player leaves near"
  let #(arrival, after_ms) = arrival_of(fell)
  let #(state, arrived) =
    route_support.fire(state:, at_ms: 5200 + after_ms, timer: arrival)
  assert !route_support.fights(state:)
    && !list.contains(route_support.said(taken: arrived), "0x908(10, 1)")
    as "K6: no aggro at the arrival"
  // K7: the same, mid-chase.
  let #(state, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(59.0),
        seq: 1,
      ),
    )
  let #(state, fell) =
    route_support.tell(
      state:,
      at_ms: 5300,
      message: creature.PlayerDied(by: player),
    )
  assert list.contains(route_support.said(taken: fell), "0x89a(0)")
    && !route_support.fights(state:)
    as "K7: the chased player's death ends the fight"
  // K8: the player wakes in range of the creature, back on its route (Resting), and is noticed. When the chase has
  // put the creature on the walker's own place, the leash has no walk: it is on its route at once.
  let #(state, after_ms) = case route_support.arrivals_started(taken: fell) {
    [#(arrival, after_ms)] -> {
      let #(state, _) =
        route_support.fire(state:, at_ms: 5300 + after_ms, timer: arrival)
      #(state, after_ms)
    }
    _ -> #(state, 0)
  }
  assert is_routed(state:) && !route_support.fights(state:)
    as "K7: the creature is back on its route, by its walk or at once"
  let #(state, elsewhere) =
    route_support.tell(
      state:,
      at_ms: 5300 + after_ms + 50,
      message: route_support.approached(
        number: 1,
        place: route_support.at(
          here(state:, at_ms: 5300 + after_ms + 50) +. 55.0,
        ),
        seq: 6,
      ),
    )
  assert !route_support.fights(state:)
    && route_support.said(taken: elsewhere) == []
    as "K8: a player that wakes 55 from the creature is not noticed"
  let #(state, woke) =
    route_support.tell(
      state:,
      at_ms: 5300 + after_ms + 100,
      message: route_support.approached(
        number: 1,
        place: route_support.at(
          here(state:, at_ms: 5300 + after_ms + 100) +. 5.0,
        ),
        seq: 7,
      ),
    )
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: woke), "0x908(10, 1)")
    as "K8: the woken player in range of the creature is noticed at once"
  // G-9: the arrival of the first walk fires once; a second fight's later fire of the same timer finds a new
  // generation and does nothing.
  let walking = route_support.leashed_from(state: patrolling(book:))
  let #(state, _) =
    route_support.fire(
      state: walking.state,
      at_ms: walking.arrives_at_ms,
      timer: walking.arrival,
    )
  let #(state, second) =
    route_support.tell(
      state:,
      at_ms: walking.arrives_at_ms + 100,
      message: route_support.approached(
        number: 1,
        place: route_support.at(
          here(state:, at_ms: walking.arrives_at_ms + 100) +. 5.0,
        ),
        seq: 9,
      ),
    )
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: second), "0x908(10, 1)")
    as "G-9: a second fight starts from where it walks on"
  let #(state, stale) =
    route_support.fire(
      state:,
      at_ms: walking.arrives_at_ms + 200,
      timer: walking.arrival,
    )
  assert route_support.said(taken: stale) == [] && route_support.fights(state:)
    as "G-9: the old arrival timer changes nothing in the second fight"
  // G-10: first struck from 40 units, far out of the gate: the strike takes the fight, the creature leaves the
  // route, and no distance is read.
  let #(state, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: route_support.strike(from_x: 90.0, damage: 3, controls: []),
    )
  assert route_support.fights(state:)
    && !is_routed(state:)
    && near(started_at(state:), 50.0)
    as "G-10: a strike from outside the notice range starts the fight and leaves the route"
}

/// Where the creature is along x at `at_ms`, by the path it holds.
fn here(state state: State, at_ms at_ms: Int) -> Float {
  x_of(place: creature_path.place_at(
    route_support.path_of(state:),
    now_ms: at_ms,
  ))
}

/// The timer a leash started for its walk home (id of a generation's arrival: 7g + 1) and its length.
fn arrival_of(
  taken: QuietServiceStep(creature.Outgoing),
) -> #(step.TimerId, Int) {
  let assert [started] = route_support.arrivals_started(taken:)
    as "the leash starts the arrival of its walk home"
  started
}

pub fn two_sights_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let book = book_of(mode: 2, length: 100.0)
  // T1: three players in one ring: the first in range, in address order, is the target; the one out of range
  // is skipped.
  let ringed =
    route_support.creature_ringed(
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      book: Some(book),
      unit_id: 7,
      origin_ms: 0,
      viewers: [1, 2, 3],
      ring: [
        route_support.member(number: 3, place: route_support.at(2.0), seq: 1),
        route_support.member(number: 1, place: route_support.at(50.0), seq: 1),
        route_support.member(number: 2, place: route_support.at(5.0), seq: 1),
      ],
    )
  let #(state, started) =
    creature.step(ringed, support.input_at_ms(ms: 0, event: OwnEvent(Started)))
  let started = creature_news_support.at_each_player(state:, taken: started)
  assert list.contains(route_support.said(taken: started), "0x908(20, 1)")
    && !list.contains(route_support.said(taken: started), "0x908(10, 1)")
    as "T1: the first player in range in address order is the target; the one out of range is skipped"
  // T3: the same player's notice twice with one seq: one fight; the second is ignored.
  let #(state, first) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 4,
      ),
    )
  let #(state, again) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 4,
      ),
    )
  assert route_support.fights(state:)
    && route_support.notice_news(taken: first) != []
    && route_support.said(taken: again) == []
    as "T3: one fight; the second notice sends nothing"
  // T4: a strike and a notice together: whichever comes first starts the fight and leaves the route once; the
  // second finds it standing.
  let one_way = book_of(mode: 0, length: 100.0)
  let #(state, one) =
    route_support.tell(
      state: patrolling(book: one_way),
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: []),
    )
  let #(_, two) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.approached(
        number: 2,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  assert list.contains(route_support.timer_lines(taken: one), "cancel 0")
    && route_support.timer_lines(taken: two) == []
    && !list.contains(route_support.said(taken: two), "0x638(placed)")
    as "T4: strike first: it leaves the route once; the notice after it only refreshes"
  let #(state, one) =
    route_support.tell(
      state: patrolling(book: one_way),
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  let #(state, two) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 1, controls: []),
    )
  assert list.contains(route_support.timer_lines(taken: one), "cancel 0")
    && !list.contains(route_support.timer_lines(taken: two), "cancel 0")
    && !list.contains(route_support.said(taken: two), "0x638(placed)")
    && !is_routed(state:)
    as "T4: notice first: the strike after it finds the creature standing"
  // T5: two creatures of one route a phase apart, one player at 55 at 5 s: each decides on its own place.
  let #(first_state, _) = patrol_among(book:, origin_ms: 0, viewers: [1])
  let #(second_state, _) = patrol_among(book:, origin_ms: 5000, viewers: [1])
  let #(first_state, _) =
    route_support.tell(
      state: first_state,
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  let #(second_state, _) =
    route_support.tell(
      state: second_state,
      at_ms: 5000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 1,
      ),
    )
  assert route_support.fights(state: first_state)
    && !route_support.fights(state: second_state)
    && is_routed(state: second_state)
    as "T5: the creature at 50 notices the player at 55; the one at 0 on the same route does not"
  // T6: a routed and a point creature, one player 500 away: each by its own rule.
  let #(point, _) =
    creature.step(
      route_support.creature(
        book: option.None,
        x: 0.0,
        unit_id: 8,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  let #(point, _) =
    route_support.tell(
      state: point,
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(500.0),
        seq: 1,
      ),
    )
  let #(routed, _) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(500.0),
        seq: 1,
      ),
    )
  assert route_support.fights(state: point)
    && !route_support.fights(state: routed)
    as "T6: the point creature aggroes whoever it is told of; the patroller keeps its own range"
}

pub fn a_routed_creatures_start_is_grounded_and_its_route_nodes_are_not_changed_test() -> Nil {
  use <- owned_test.run(60_000)
  // The route's nodes are at y = 7, the ground under its spawn's row is lower, and the row stands 1 above the ground.
  let ground = terrain_support.ground_along_x(height: fn(_) { 3.0 }, areas: 1)
  let assert Ok(ground_y) = terrain.height_at(ground:, x: 0.0, z: 0.0)
    as "the ground is under the row"
  let planted = [
    route_support.Planted(
      ..route_support.plain(spawn: 1, mode: 0, speed: 10.0),
      base: #(0.0, 7.0, 0.0),
    ),
  ]
  let key = route_support.installed(planted)
  let bound_of =
    content_spawn_route.bound_of(book: route_support.book_of(planted))
  let row = spawn.Row(..spawn_support.beast_row(number: 1), y: ground_y +. 1.0)
  let on = spawn_support.planned_on(rows: [row], ground:, bound_of:)
  let off =
    spawn_support.planned_on(rows: [row], ground: terrain.empty(), bound_of:)
  assert dict.size(on.bounds) == 1 as "the creature walks a route"
  // The sphere that holds the route is the route's: the ground does not move it.
  assert on.bounds == off.bounds
    as "the ground leaves the route's sphere as it was"
  let assert Ok(planned) = dict.get(on.by_id, SpawnId(1)) as "the row starts"
  assert start_place.y(planned.place) == ground_y
    as "the planned spawn, which the walk home and the respawn use, is on the ground"
  // The creature's own drawn places come from the route's nodes.
  let #(state, _) =
    creature.step(
      route_support.creature_of(
        spawn: planned,
        book: Some(key),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  let start =
    creature_path.place_at(path: route_support.path_of(state:), now_ms: 0)
  assert near(start_place.y(start), 7.0)
    as "the creature starts at the route's node, not at the ground"
}
