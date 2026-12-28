//// The walk a dungeon's event has one creature make (`genesis_prime/map/event_walk`), as the
//// pure rule it is: legs, a time and who stands where in, the path out. Expected values come
//// from these places.
////
//// - "Close" as 45 units and the 90 seconds of an ambush are bezgelor's. The run speed of 7
////   units a second is planted. That a walker with nobody close stops and goes on from there is this
////   project's choice.
//// - The path is straight from each point to the next, as the client draws a kind 4 run
////   (`movement_command.kind_4`, `0x1407813d0`).

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/dungeon_event.{Alone, WithTheGroup}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/event_walk
import genesis_prime/shared/creature/creature_path.{Running, Standing}
import genesis_prime/shared/creature/spawn.{type WalkLeg, Along, Ambush, Pause}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import qcheck
import support/place_support
import tools/owned_test

/// The point of a test's way at `x` and `z`.
fn point(x: Float, z: Float) -> Place {
  place_support.at(world_id: 3180, world_zone_id: 4618, x:, y: 0.0, z:)
}

fn started(company: dungeon_event.Company, legs: List(WalkLeg)) {
  let assert Ok(walk) =
    event_walk.start(company:, way: spawn.Way(run_speed: 7.0, legs:), now_ms: 0)
    as "the legs begin with a way"
  walk
}

/// A straight way of 100 units from the origin, kept with the group.
fn straight_way() {
  started(WithTheGroup, [Along([point(0.0, 0.0), point(100.0, 0.0)])])
}

pub fn hugo_goes_on_only_while_someone_is_close_test() -> Nil {
  use <- owned_test.run(5000)
  let walk = straight_way()
  let going = event_walk.path(walk)
  assert going
    == Running(
      from: point(0.0, 0.0),
      via: [],
      to: point(100.0, 0.0),
      started_ms: 0,
      speed: 7.0,
    )
  // At 2000 ms the walker is 14 units along. Each row: where the living stand, and whether
  // it goes on.
  [
    #("one close", [point(20.0, 0.0)], True),
    #("one of two close", [point(500.0, 0.0), point(20.0, 0.0)], True),
    #("at 45 units", [point(59.0, 0.0)], True),
    #("past 45 units", [point(59.1, 0.0)], False),
    #("nobody living", [], False),
  ]
  |> list.each(fn(row) {
    let #(why, living, goes_on) = row
    let after = event_walk.accompanied(state: walk, living:, now_ms: 2000)
    let expected = case goes_on {
      True -> going
      False -> Standing(at: creature_path.place_at(path: going, now_ms: 2000))
    }
    assert #(why, event_walk.path(after)) == #(why, expected)
  })

  // A walker that goes alone stops for no one.
  let alone = started(Alone, [Along([point(0.0, 0.0), point(100.0, 0.0)])])
  assert event_walk.path(event_walk.accompanied(
      state: alone,
      living: [],
      now_ms: 2000,
    ))
    == going
  assert event_walk.wants_company(walk)
  assert !event_walk.wants_company(alone)
}

pub fn hugo_goes_on_from_where_he_stopped_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's monotonic clock may read below zero.
  let start = -600_000
  let assert Ok(walk) =
    event_walk.start(
      company: WithTheGroup,
      way: spawn.Way(run_speed: 7.0, legs: [
        Along([point(0.0, 0.0), point(100.0, 0.0)]),
      ]),
      now_ms: start,
    )
  let here =
    creature_path.place_at(path: event_walk.path(walk), now_ms: start + 2000)
  assert creature_path.distance(here, point(14.0, 0.0)) <. 0.001
  let stopped =
    event_walk.accompanied(state: walk, living: [], now_ms: start + 2000)
  assert event_walk.next_change(stopped) == None
  let still =
    event_walk.accompanied(state: stopped, living: [], now_ms: start + 9000)
  assert event_walk.path(still) == Standing(at: here)

  let resumed =
    event_walk.accompanied(
      state: still,
      living: [point(20.0, 0.0)],
      now_ms: start + 10_000,
    )
  assert event_walk.path(resumed)
    == Running(
      from: here,
      via: [],
      to: point(100.0, 0.0),
      started_ms: start + 10_000,
      speed: 7.0,
    )
  // 86 units are left, at 7 a second.
  assert event_walk.next_change(resumed) == Some(start + 22_286)
  let on =
    creature_path.place_at(
      path: event_walk.path(resumed),
      now_ms: start + 11_000,
    )
  assert creature_path.distance(on, point(21.0, 0.0)) <. 0.001
}

/// How far along the bent way of the property test the place lies; `Error` off the way.
fn along_the_way(place: Place) -> Result(Float, Nil) {
  let x = start_place.x(place)
  let z = start_place.z(place)
  let near = fn(one: Float, other: Float) {
    float.loosely_equals(one, other, tolerating: 0.001)
  }
  let between = fn(value: Float, low: Float, high: Float) {
    value >=. low -. 0.001 && value <=. high +. 0.001
  }
  // Each leg of the bent way: whether the place lies on it, and how far along it then is.
  [
    #(near(z, 0.0) && between(x, 0.0, 30.0), x),
    #(near(x, 30.0) && between(z, 0.0, 40.0), 30.0 +. z),
    #(near(z, 40.0) && between(x, 30.0, 80.0), 70.0 +. { x -. 30.0 }),
  ]
  |> list.find_map(fn(leg) {
    case leg.0 {
      True -> Ok(leg.1)
      False -> Error(Nil)
    }
  })
}

/// Every leg's end due by `now_ms`, in turn.
fn settled(walk: event_walk.State, now_ms: Int) -> event_walk.State {
  case event_walk.next_change(walk) {
    Some(at_ms) if at_ms <= now_ms ->
      settled(event_walk.changed(state: walk, at_ms:), now_ms)
    _ -> walk
  }
}

pub fn hugo_never_leaves_his_path_and_never_goes_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let legs = [
    Along([point(0.0, 0.0), point(30.0, 0.0), point(30.0, 40.0)]),
    Pause(1000),
    Along([point(30.0, 40.0), point(80.0, 40.0)]),
  ]
  // Each step: how long after the last, and where the one living player stands, if any.
  use steps <- qcheck.given(
    qcheck.list_from(qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 6000),
      qcheck.bounded_int(from: -40, to: 130),
      qcheck.bounded_int(from: 0, to: 3),
    )),
  )
  let #(walk, now_ms, _) =
    list.fold(steps, #(started(WithTheGroup, legs), 0, 0.0), fn(taken, step) {
      let #(walk, now_ms, last) = taken
      let #(wait, x, absent) = step
      let now_ms = now_ms + wait
      let living = case absent {
        0 -> []
        _ -> [point(int.to_float(x), 20.0)]
      }
      let walk =
        event_walk.accompanied(state: settled(walk, now_ms), living:, now_ms:)
      // The place now and half a second on, as a client would draw it.
      let last =
        list.fold([now_ms, now_ms + 500], last, fn(last, at_ms) {
          let assert Ok(along) =
            along_the_way(creature_path.place_at(
              path: event_walk.path(walk),
              now_ms: at_ms,
            ))
            as "the walker is on its way"
          assert along >=. last -. 0.001 as "the walker does not go back"
          along
        })
      #(walk, now_ms + 500, last)
    })
  // However it went, one who then stays with him brings him to the end.
  let #(walk, _) =
    list.fold([1, 2, 3, 4], #(walk, now_ms), fn(run, _) {
      let #(walk, now_ms) = run
      let here = creature_path.place_at(path: event_walk.path(walk), now_ms:)
      let walk = event_walk.accompanied(state: walk, living: [here], now_ms:)
      let now_ms = now_ms + 30_000
      #(settled(walk, now_ms), now_ms)
    })
  assert event_walk.path(walk) == Standing(at: point(80.0, 40.0))
}

pub fn an_ambush_holds_hugo_until_its_skeech_are_dead_or_90_seconds_pass_test() -> Nil {
  use <- owned_test.run(5000)
  let skeech = [Creature2Id(69_062)]
  let legs = [
    Along([point(0.0, 0.0), point(70.0, 0.0)]),
    Ambush(creatures: skeech, at_most_ms: 90_000),
    Along([point(70.0, 0.0), point(140.0, 0.0)]),
  ]
  let walk = started(WithTheGroup, legs)
  assert !event_walk.ambushed(state: walk, creatures: skeech)
  assert event_walk.next_change(walk) == Some(10_000)
  let held = event_walk.changed(state: walk, at_ms: 10_000)
  assert event_walk.path(held) == Standing(at: point(70.0, 0.0))
  assert event_walk.ambushed(state: held, creatures: skeech)
  assert !event_walk.ambushed(state: held, creatures: [Creature2Id(69_063)])
  assert event_walk.next_change(held) == Some(100_000)
  assert !event_walk.wants_company(held)

  // While a Skeech lives it stays; with all dead it goes on at once.
  let kept =
    event_walk.cleared(state: held, dead: fn(_) { False }, now_ms: 20_000)
  assert event_walk.path(kept) == Standing(at: point(70.0, 0.0))
  let freed =
    event_walk.cleared(
      state: held,
      dead: fn(asked) { asked == skeech },
      now_ms: 30_000,
    )
  let on = fn(started_ms) {
    Running(
      from: point(70.0, 0.0),
      via: [],
      to: point(140.0, 0.0),
      started_ms:,
      speed: 7.0,
    )
  }
  assert event_walk.path(freed) == on(30_000)

  // It goes on after 90 seconds, and the ambush stays reached.
  let late = event_walk.changed(state: held, at_ms: 100_000)
  assert event_walk.path(late) == on(100_000)
  assert event_walk.ambushed(state: late, creatures: skeech)
}
