//// How the walker follows the unit it fights (`game_client.motions`, `fight_plan.approach`).
//// Expected values come from these places.
//// - A creature's 0x262 places it with a kind 2 first (0x1404586e0); a 0x638 after it moves it.
//// - A run is a kind 0 time and a kind 4 path at one speed over its length, held at the first
////   point before the time and at the last after its end (`0x1407813d0`,
////   `creature_path.place_at`).
//// - A timed path (kind 3) is drawn in straight lines between its points at their times
////   (`0x140783e10`).
//// - A spline walk (kind 5) over the nodes at x 0, 10, 20, 30 travels from the second node to
////   the one before the last (`creature_route.build`); walk mode 0 holds there.
//// - A creature that walks back to its place refuses every strike until it stands
////   (`creature_fight`).

import bots/fight_plan
import bots/game_client
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_float_vector.{
  type MovementFloatVector, MovementFloatVector,
}
import genesis_prime/data/message/movement_kind_5.{MovementKind5}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/movement_timed_path.{MovementTimedPath}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import support/tutorial_bot_support
import tools/owned_test

const unit = 0x1001

fn close(left: #(Float, Float, Float), x x: Float) -> Bool {
  float.loosely_equals(left.0, with: x, tolerating: 0.01)
  && float.loosely_equals(
    left.1,
    with: tutorial_bot_support.line_y,
    tolerating: 0.01,
  )
  && float.loosely_equals(
    left.2,
    with: tutorial_bot_support.line_z,
    tolerating: 0.01,
  )
}

fn vector(x x: Float) -> MovementFloatVector {
  MovementFloatVector(
    x: float32.to_bits(x),
    y: float32.to_bits(tutorial_bot_support.line_y),
    z: float32.to_bits(tutorial_bot_support.line_z),
  )
}

/// The route of x 0, 10, 20, 30 on the line, walked once at 1 metre a second.
fn route(
  _command: movement_kind_5.MovementKind5,
) -> Result(creature_route.Route, Nil) {
  let node = fn(x) {
    creature_route.Node(
      position: #(x, tutorial_bot_support.line_y, tutorial_bot_support.line_z),
      frame_time: 0.0,
      delay: 0.0,
    )
  }
  let assert Ok(built) =
    creature_route.build(
      curve: spline_kind.Straight,
      nodes: list.map([0.0, 10.0, 20.0, 30.0], node),
      mode_number: 0,
      speed: 1.0,
      offset: #(0.0, 0.0, 0.0),
    )
    as "four nodes make a route"
  Ok(built)
}

/// The place the frames put the unit at, at the map time `now_ms`.
fn placed(
  frames frames: List(Frame),
  now_ms now_ms: Int,
) -> #(Float, Float, Float) {
  let motions =
    list.fold(frames, dict.new(), fn(motions, frame) {
      game_client.motions(motions:, frame:, route_of: route)
    })
  let assert Ok(motion) = dict.get(motions, unit)
    as "the unit created is a unit whose motion is held"
  game_client.place_of(motion:, now_ms:)
}

pub fn a_unit_on_a_path_is_placed_along_it_at_the_time_asked_test() -> Nil {
  use <- owned_test.run(5000)
  let created =
    tutorial_bot_support.standing_at(unit_id: unit, creature_id: 73_464, x: 4.0)
  let after_creation = fn(frame) { list.append(created, [frame]) }
  let run =
    after_creation(tutorial_bot_support.ran(
      unit_id: unit,
      time: 1000,
      from: 10.0,
      to: 20.0,
      speed: 2.0,
    ))
  let timed =
    after_creation(
      tutorial_bot_support.moving(unit_id: unit, commands: [
        relayed_movement.TimedPath(
          MovementTimedPath(times: [1000, 2000, 3000], points: [
            vector(10.0),
            vector(20.0),
            vector(30.0),
          ]),
        ),
      ]),
    )
  let splined =
    after_creation(
      tutorial_bot_support.moving(unit_id: unit, commands: [
        relayed_movement.Time(MovementTime(time: 1000)),
        relayed_movement.SplineWalk(MovementKind5(
          spline_id: 1,
          speed: float32.to_bits(1.0),
          start_position: 0,
          offset_x: 0,
          offset_y: 0,
          offset_z: 0,
          mode: 0,
          time_offset: 0,
          blends: 0,
          unread_11: 0,
          unread_12: 0,
        )),
      ]),
    )
  // Each row: what moves the unit, the time asked, the x it is at then.
  let cases = [
    #("a place", created, 9000, 4.0),
    #("a run before it began", run, 900, 10.0),
    #("a run midway", run, 3500, 15.0),
    #("a run after its end", run, 60_000, 20.0),
    #("a timed path before its first time", timed, 500, 10.0),
    #("a timed path between two times", timed, 2500, 25.0),
    #("a timed path after its last time", timed, 9000, 30.0),
    #("a spline walk before it began", splined, 500, 10.0),
    #("a spline walk midway", splined, 6000, 15.0),
    #("a spline walk after its end", splined, 60_000, 20.0),
  ]
  list.each(cases, fn(row) {
    let #(name, frames, now_ms, x) = row
    let at = placed(frames:, now_ms:)
    assert close(at, x:)
      as {
        name
        <> " at "
        <> int.to_string(now_ms)
        <> " is at x "
        <> float.to_string(x)
        <> ", not "
        <> float.to_string(at.0)
      }
  })
}

/// The Warrior's killer, Relentless Strikes, a cone of 1 to 7 metres.
fn killer() -> fight_plan.Press {
  let assert Ok(plan) =
    fight_plan.plan(
      bag: [#(0, 18_309), #(1, 37_968), #(2, 38_017)],
      rows: tutorial_bot_support.fight_rows(),
    )
    as "the Warrior's level-1 bag plans"
  plan.killer
}

fn place(x x: Float) -> start_place.Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 1,
      world_zone_id: 0,
      x:,
      y: 0.0,
      z: 0.0,
      facing: start_place.Facing(yaw: 0.0, pitch: 0.0, roll: 0.0),
    )
    as "a place in world 1"
  place
}

pub fn a_unit_walking_home_is_not_pressed_until_it_stands_test() -> Nil {
  use <- owned_test.run(5000)
  let press = killer()
  // 30 metres at 10 metres a second, from 1000 to 4000.
  let motion =
    game_client.Along(creature_path.Running(
      from: place(x: 0.0),
      via: [],
      to: place(x: 30.0),
      started_ms: 1000,
      speed: 10.0,
    ))
  let approach_at = fn(now_ms, in_combat) {
    let at = game_client.place_of(motion:, now_ms:)
    fight_plan.approach(
      press:,
      from: #(at.0 +. press.stand_metres, at.1, at.2),
      unit: at,
      walking_home: game_client.walking_home(motion:, in_combat:, now_ms:),
    )
  }
  assert approach_at(2000, False) == fight_plan.Wait
    as "a unit walking home is waited for, though it is in reach"
  assert approach_at(2000, True) == fight_plan.Strike
    as "a unit running in a fight is pressed"
  assert approach_at(9000, False) == fight_plan.Strike
    as "a unit that has arrived is pressed"
}

pub fn a_unit_that_left_the_reach_is_stood_at_again_before_the_press_test() -> Nil {
  use <- owned_test.run(5000)
  let press = killer()
  let from = #(0.0, 0.0, 0.0)
  let approach_to = fn(from, x) {
    fight_plan.approach(
      press:,
      from:,
      unit: #(x, 0.0, 0.0),
      walking_home: False,
    )
  }
  assert approach_to(from, press.stand_metres) == fight_plan.Strike
    as "a unit at the stand distance is pressed from where the bot is"
  let assert fight_plan.StandAt(place:) = approach_to(from, 13.0)
    as "a unit 13 metres away is out of the press's reach"
  assert approach_to(place, 13.0) == fight_plan.Strike
    as "from the place the bot is sent to, the unit is in reach"
}
