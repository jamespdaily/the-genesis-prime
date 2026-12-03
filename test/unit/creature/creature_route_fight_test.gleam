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
//// - The notice (step 1b): the client holds no aggro rule, so the distance of a notice is this project's choice
////   (marked): a patroller aggroes the players within `aggro_range` (10) of the place it is at, by the map's
////   `sight.squared_distance`, inclusive.

import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/start_place
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, Started, Told,
}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{Change}
import genesis_prime/unit/creature/creature.{type State}
import genesis_prime/unit/creature/creature_fight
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

/// A patroller of a one-way route struck 5 s in, at x = 50, by a player at `from_x`.
fn struck_at_50(
  from_x from_x: Float,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  struck_on(mode: 0, from_x:)
}

/// The same for a route of this mode (2 goes there and back).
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
  // edge, leashes there and walks straight home to its spawn point; a walking creature takes no strike.
  let book = book_of(mode: 2, length: 1400.0)
  let #(state, first) =
    route_support.tell(
      state: patrolling(book:),
      at_ms: 130_000,
      message: route_support.strike(from_x: 1301.0, damage: 3, controls: []),
    )
  let tick = first_tick(first)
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
    as "straight to the spawn point, 1.3 km away"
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
      route_support.fire(state:, at_ms: at_ms + 1500, timer: first_tick(struck))
    assert list.contains(route_support.said(taken: attacked), "0x7ff")
      && !list.contains(route_support.said(taken: attacked), "0x638")
      as {
        when <> ": its first attack strikes, from where it is, and does not run"
      }
  })
}

/// A patroller that was struck, left, and walks home: the state, the steps from the strike on, the timer of the
/// arrival of its walk and when it fires.
type Leashed {
  Leashed(
    state: State,
    steps: List(QuietServiceStep(creature.Outgoing)),
    arrival: step.TimerId,
    arrives_at_ms: Int,
  )
}

/// The state, a patroller of a back-and-forth route of 100 at x = 50 (5 s), struck by a player at x = 52 whose
/// player has gone to x = 200 (5.1 s): its first tick at 20 s finds it at the circle's edge, 105, with its target
/// out of reach, and it leashes and walks home.
fn leashed_from(state state: State) -> Leashed {
  let #(state, struck) =
    route_support.tell(
      state:,
      at_ms: 5000,
      message: route_support.strike(from_x: 52.0, damage: 3, controls: []),
    )
  let #(state, gone) =
    route_support.tell(
      state:,
      at_ms: 5100,
      message: route_support.moved(number: 1, x: 200.0, seq: 2),
    )
  let #(state, leashed) =
    route_support.fire(state:, at_ms: 20_000, timer: first_tick(struck))
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    as "the leash fires at the circle"
  let assert [#(arrival, after_ms)] =
    list.filter(support.service_timers_started(leashed), fn(started) {
      let step.TimerId(id) = started.0
      id >= 7 && id % 7 == 1
    })
    as "the leash starts the arrival of its walk home"
  Leashed(
    state:,
    steps: [struck, gone, leashed],
    arrival:,
    arrives_at_ms: 20_000 + after_ms,
  )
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
  // and the creature leashes at the edge, 355, walking home to its spawn point.
  let tick = first_tick(struck)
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
    as "it walks home"
  assert list.contains(route_support.said(taken: leashed), "0x89a(0)")
    && near(x_of(place: from), 355.0)
    && near(x_of(place: to), 0.0)
    as "from the edge of the circle round where it was hit to the spawn point"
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
  // A second fight (G-9): the first fight's creature walked home, arrived, and is struck again at its spawn point:
  // the circle is now centred there, and the first one's arrival timer does nothing.
  let leashed =
    leashed_from(state: patrolling(book: book_of(mode: 2, length: 100.0)))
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
  assert list.contains(route_support.said(taken: arrived), "0x638(placed)")
    as "it arrives at its spawn point"
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: leashed.arrives_at_ms + 1000,
      message: route_support.strike(from_x: 2.0, damage: 3, controls: []),
    )
  assert near(
    x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
    0.0,
  )
    as "the second fight's circle replaces the first's: centred where it stands, its spawn point"
  let #(state, late) =
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms + 2000,
      timer: leashed.arrival,
    )
  assert route_support.said(taken: late) == [] && route_support.fights(state:)
    as "the first walk's arrival does nothing in the second fight"
}

pub fn after_a_fight_a_patroller_walks_home_to_the_spawn_point_and_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = patrol_start(book: book_of(mode: 2, length: 100.0))
  let leashed = leashed_from(state:)
  assert near(
    x_of(place: creature_fight.leash_centre(state: creature.fight(state))),
    0.0,
  )
    as "before the fight the circle is the spawn point's"
  let assert creature_path.Running(to:, ..) =
    route_support.path_of(state: leashed.state)
    as "the leash starts the walk home"
  assert near(x_of(place: to), 0.0)
    as "straight to the spawn point, 105 away, not back to the route"
  let #(state, arrived) =
    route_support.fire(
      state: leashed.state,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  assert list.contains(route_support.said(taken: arrived), "0x638(placed)")
    as "the viewers are placed at its spawn point"
  let assert creature_path.Standing(at:) = route_support.path_of(state:)
    as "it stands there, not on its route"
  assert near(x_of(place: at), 0.0)
    && !route_support.fights(state:)
    && !is_routed(state:)
    as "at rest, at its spawn point"
  let steps = [started, ..list.append(leashed.steps, [arrived])]
  assert !list.contains(route_support.running(steps:), 0)
    && !list.any(list.drop(steps, 1), fn(taken) {
      list.any(route_support.timer_lines(taken:), fn(line) {
        string.starts_with(line, "start 0 ")
      })
    })
    as "no route timer runs after the fight, and none was started again"
  let #(state, late) =
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms + 1000,
      timer: step.TimerId(0),
    )
  assert route_support.said(taken: late) == [] && !is_routed(state:)
    as "a route timer that fires late finds no route"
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
  // Walked home after a fight, the creature is at its spawn point: a player 50 from it is not noticed at the
  // arrival, one 5 from it is.
  list.each([#(50.0, False), #(5.0, True)], fn(row) {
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
    let leashed = leashed_from(state:)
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
        "at the arrival, a player " <> float.to_string(row.0) <> " from home"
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
  let leashed = leashed_from(state:)
  let #(state, taken) =
    route_support.tell(
      state: leashed.state,
      at_ms: leashed.arrives_at_ms - 100,
      message: route_support.approached(
        number: 2,
        place: route_support.at(5.0),
        seq: 1,
      ),
    )
  assert known(state)
    && !route_support.fights(state:)
    && route_support.said(taken:) == []
    as "while walking home it only notes the player"
  let #(state, arrived) =
    route_support.fire(
      state:,
      at_ms: leashed.arrives_at_ms,
      timer: leashed.arrival,
    )
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: arrived), "0x908(20, 1)")
    as "at the arrival the player 5 from its spawn point is noticed from that sighting"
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
  let tick = first_tick(taken)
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
  let tick = first_tick(struck)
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
  let walking = leashed_from(state: patrolling(book:))
  let #(state, _) =
    route_support.tell(
      state: walking.state,
      at_ms: walking.arrives_at_ms - 1000,
      message: despawn_at(ms: walking.arrives_at_ms - 1000),
    )
  assert started_at(state:) >. 0.0
    && started_at(state:) <. 105.0
    && !route_support.fights(state:)
    as "K4: the corpse stands where the walk reached, between the circle's edge and home"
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
  // K8: the player wakes in range of the creature at home (Standing, Resting) and is noticed.
  let #(arrival, after_ms) = arrival_of(fell)
  let #(state, _) =
    route_support.fire(state:, at_ms: 5300 + after_ms, timer: arrival)
  let #(state, elsewhere) =
    route_support.tell(
      state:,
      at_ms: 5300 + after_ms + 50,
      message: route_support.approached(
        number: 1,
        place: route_support.at(55.0),
        seq: 6,
      ),
    )
  assert !route_support.fights(state:)
    && route_support.said(taken: elsewhere) == []
    as "K8: a player that wakes 55 from home is not noticed"
  let #(state, woke) =
    route_support.tell(
      state:,
      at_ms: 5300 + after_ms + 100,
      message: route_support.approached(
        number: 1,
        place: route_support.at(5.0),
        seq: 7,
      ),
    )
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: woke), "0x908(10, 1)")
    as "K8: the woken player in range of home is noticed at once"
  // G-9: the arrival of the first walk fires once; a second fight's later fire of the same timer finds a new
  // generation and does nothing.
  let walking = leashed_from(state: patrolling(book:))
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
        place: route_support.at(5.0),
        seq: 9,
      ),
    )
  assert route_support.fights(state:)
    && list.contains(route_support.said(taken: second), "0x908(10, 1)")
    as "G-9: a second fight starts from home"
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

/// The timer a leash started for its walk home (id of a generation's arrival: 7g + 1) and its length.
fn arrival_of(
  taken: QuietServiceStep(creature.Outgoing),
) -> #(step.TimerId, Int) {
  let assert [started] =
    list.filter(support.service_timers_started(taken), fn(started) {
      let step.TimerId(id) = started.0
      id >= 7 && id % 7 == 1
    })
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
