//// The place of a creature that walks an open one-way route (a spawn route of data mode 0 or 3 whose first and last
//// travelled node are 1 unit or more apart): it walks back along the route at its end and never jumps. Expected
//// values come from these places.
//// - The client's route code (`SplineWalkModePosition`, `0x1407a3400`): modes 0 and 3 walk once and hold the end node,
////   modes 1 and 4 turn at both ends, so the unit's place changes continuously.
//// - The sitting 2026-12-05-001940-play-f82f2c77e, connection 49: the server put unit 686 (spline 7149, data mode 0)
////   back at the route's start 96.4 units away, 193 kind 5 commands about 9,976 ms apart, each with blend bit 0.
//// - A route of a leg of 100 along x at speed 10 is a pass of 10 s at an even 10 units a second
////   (`route_walk_support.plain`), so the unit moves 0.1 units in 10 ms.
//// - Which mode the server walks for a data mode is its own choice [guess] (Jim, 2026-12-05).

import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_route_phase
import gleam/float
import gleam/int
import gleam/list
import support/route_walk_support as walk
import tools/owned_test

/// The most a unit at 10 units a second moves in 10 ms, and the rounding the places are compared with.
const most_in_a_step = 0.101

/// A planted route of this data mode over a leg of 100 at speed 10, built through the book: the place of its creature,
/// created on its spawn's node at time 0 and sampled every 10 ms over three passes, never moves more than the speed
/// over 10 ms plus 0.001, and it does move.
pub fn the_place_of_an_open_one_way_route_never_jumps_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([0, 3], fn(mode) {
    let content = walk.installed([walk.plain(spawn: 1, mode:, speed: 10.0)])
    let key = walk.key_of(content:, spawn: 1)
    let biggest =
      walk.biggest_step(
        place_at: walk.walked_place(key:),
        step_ms: 10,
        until_ms: 30_000,
      )
    assert biggest <=. most_in_a_step
      as {
        "data mode "
        <> int.to_string(mode)
        <> ": the place never moves more than 0.101 in 10 ms, the most it moved was "
        <> float.to_string(biggest)
      }
    assert biggest >=. 0.099
      as {
        "data mode "
        <> int.to_string(mode)
        <> ": the creature walks, the most it moved in 10 ms was "
        <> float.to_string(biggest)
      }
  })
}

/// A spawn that stands on the last travelled node of an open mode 0 route (a leg of 100 at speed 10, the spawn at
/// x = 100) starts there, and a second later is 10 units back along the route toward its start.
pub fn a_spawn_on_the_last_node_of_an_open_one_way_route_starts_there_and_walks_back_test() -> Nil {
  use <- owned_test.run(30_000)
  let content =
    walk.installed([
      walk.Planted(..walk.plain(spawn: 1, mode: 0, speed: 10.0), stands: 100.0),
    ])
  let key = walk.key_of(content:, spawn: 1)
  let #(route, _) = creature_route_book.found(key:)
  let #(base_ms, _) =
    creature_route_phase.created(
      route:,
      start_elapsed_ms: creature_route_book.start_elapsed_ms(key:),
      clock_origin_ms: 0,
      now_ms: 0,
    )
  let place_at = fn(now_ms) {
    creature_path.place_at(
      path: creature_path.routed_at(key:, home: walk.at(0.0), base_ms:, now_ms:),
      now_ms:,
    )
  }
  let near = fn(found, expected) {
    float.absolute_value(found -. expected) <=. 0.001
  }
  assert near(start_place.x(place_at(0)), 100.0)
    as {
      "the creature starts on the last node, x = 100, it started at "
      <> float.to_string(start_place.x(place_at(0)))
    }
  assert near(start_place.x(place_at(1000)), 90.0)
    as {
      "a second later it is 10 units back toward the start, x = 90, it is at "
      <> float.to_string(start_place.x(place_at(1000)))
    }
  assert near(start_place.y(place_at(1000)), 0.0)
    && near(start_place.z(place_at(1000)), 0.0)
    as "and it is on the route's line"
}
