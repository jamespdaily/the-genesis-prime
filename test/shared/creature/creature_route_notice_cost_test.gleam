//// What the search for a still player's next entry costs (`creature_route.next_entry`), on the real routes. Expected
//// values come from these places.
//// - The world database's routes (`GENESIS_WORLD_DATA`: 3,617 routed spawns) over the client's real splines: the
////   route with the most nodes, and a sample of every 9th routed spawn (402 routes).
//// - The players of a query: for each sampled route, ten stationary players, one on the route's line (3 units
////   along x from where it is drawn at 7 s) and nine on a ring inside and around the route's sphere
////   (`creature_route.bound`), so some enter the range and some never do.
//// - The gates are a time, so the machine moves them: the Design's marked guesses, set from a fixed 250 ms scan
////   of the same sample (mean 175 microseconds a query, p99 0.7 ms): a query on the longest route under 100
////   microseconds (the best of five runs of each of its players), the mean over the sample under 175 and its
////   p99 under 700. A miss is reported, not loosened.
//// - The answer is the scan of `drawn_at` by the millisecond (`route_notice_support.scan`), checked for a
////   twentieth of the pairs over their first 60 s, as the full scan of a 30,000 s route cannot run.
//// The test reads the whole files, so it is tagged `world_data` and skipped where they are missing.

import genesis_prime/platform/step/step.{OwnEvent, Started, Told}
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/unit/creature/creature
import genesis_prime/unit/creature/creature_fight
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import load/load_sample
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/route_notice_support as notice
import support/route_walk_support as route_support
import support/route_world_data
import tools/owned_test
import unitest

const range = 10.0

/// How far ahead a search looks: a period of a route that repeats by itself, the pass of a one-way route.
fn horizon_ms(route route: Route) -> Int {
  case creature_route.period_ms(route:), creature_route.cycle_ms(route:) {
    Some(period), _ -> float.truncate(float.ceiling(period))
    None, Some(pass) -> float.truncate(float.ceiling(pass))
    None, None -> 0
  }
}

/// The ten players of a route.
fn players(route route: Route) -> List(Vector) {
  let bound = creature_route.bound(route:)
  let on_the_line = creature_route.drawn_at(route:, elapsed_ms: 7000)
  let directions = [
    #(1.0, 0.0),
    #(0.8, 0.6),
    #(0.6, 0.8),
    #(0.0, 1.0),
    #(-0.6, 0.8),
    #(-0.8, 0.6),
    #(-1.0, 0.0),
    #(-0.8, -0.6),
    #(0.0, -1.0),
    #(0.6, -0.8),
  ]
  [
    #(on_the_line.0 +. 3.0, on_the_line.1, on_the_line.2),
    ..list.index_map(directions, fn(direction, index) {
      let away = bound.radius *. int.to_float(index + 1) /. 10.0 +. 5.0
      #(
        bound.centre.0 +. away *. direction.0,
        bound.centre.1,
        bound.centre.2 +. away *. direction.1,
      )
    })
  ]
}

fn query(route route: Route, target target: Vector) -> Option(Int) {
  creature_route.next_entry(
    route:,
    from_ms: 0,
    until_ms: horizon_ms(route:),
    target:,
    range:,
  )
}

/// The microseconds of one query.
fn timed(route route: Route, target target: Vector) -> #(Option(Int), Int) {
  let before = load_sample.microseconds()
  let answer = query(route:, target:)
  #(answer, load_sample.microseconds() - before)
}

pub fn one_approached_on_the_longest_route_and_every_real_route_cost_what_the_gate_allows_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
  let spawns = route_world_data.spawns()
  let routes = route_world_data.spawn_routes(spawns:)
  let book =
    route_world_data.route_book_of(
      tables: route_world_data.tables(),
      spawns:,
      routes:,
    )
  let ids = list.sort(creature_route_book.spawn_ids(book:), int.compare)
  let routed =
    list.filter_map(ids, fn(id) {
      creature_route_book.route(book:, spawn_id: id)
    })
  // The sample, each route's ten players, the answer checked against the scan for a twentieth of the pairs.
  let sample =
    list.index_map(routed, fn(route, index) { #(index, route) })
    |> list.filter(fn(entry) { entry.0 % 9 == 0 })
  assert list.length(sample) == 402 as "every 9th of the 3,617 routed spawns"
  let entries_found =
    list.fold(sample, 0, fn(found, entry) {
      let route = entry.1
      list.index_fold(players(route:), found, fn(found, target, player) {
        let answer = query(route:, target:)
        case { entry.0 / 9 + player } % 20 == 0 {
          True -> {
            let until_ms = int.min(horizon_ms(route:), 60_000)
            let expected =
              notice.scan(route:, from_ms: 0, until_ms:, target:, range:)
            let first =
              creature_route.next_entry(
                route:,
                from_ms: 0,
                until_ms:,
                target:,
                range:,
              )
            assert first == expected
              as "the entry is the first millisecond in range of the scan"
            Nil
          }
          False -> Nil
        }
        case answer {
          Some(_) -> found + 1
          None -> found
        }
      })
    })
  assert entries_found > 0 as "some of the players are reached"
  // The longest route (most nodes): the best of five runs of each of its players, and the slowest of them.
  let longest =
    list.fold(routed, None, fn(best, route) {
      let nodes = list.length(creature_route.travelled(route:))
      case best {
        Some(#(held, _)) if held >= nodes -> best
        _ -> Some(#(nodes, route))
      }
    })
  let assert Some(#(nodes, longest)) = longest as "there are routes"
  assert nodes > 100 as "the longest route has many nodes"
  let worst =
    list.fold(players(route: longest), 0, fn(worst, target) {
      let best =
        list.fold([1, 2, 3, 4, 5], 1_000_000_000, fn(best, _) {
          int.min(best, timed(route: longest, target:).1)
        })
      int.max(worst, best)
    })
  assert worst < 100
    as {
      "a query on the longest route ("
      <> int.to_string(nodes)
      <> " nodes) took "
      <> int.to_string(worst)
      <> " microseconds, the gate is 100"
    }
  // Every sampled route: the mean and p99 of a query.
  let times =
    list.flat_map(sample, fn(entry) {
      list.map(players(route: entry.1), fn(target) {
        timed(route: entry.1, target:).1
      })
    })
    |> list.sort(int.compare)
  let count = list.length(times)
  let mean = int.to_float(int.sum(times)) /. int.to_float(count)
  let p99 = case list.drop(times, count * 99 / 100) {
    [value, ..] -> value
    [] -> 0
  }
  assert float.compare(mean, 175.0) == order.Lt
    as {
      "the mean of "
      <> int.to_string(count)
      <> " queries is "
      <> float.to_string(mean)
      <> " microseconds, the gate is 175"
    }
  assert p99 < 700
    as {
      "the p99 of "
      <> int.to_string(count)
      <> " queries is "
      <> int.to_string(p99)
      <> " microseconds, the gate is 700"
    }
}

/// The microseconds of one `Approached` to the patroller of a loop (100 units in 10 s) at 1 s, with forty near
/// players who all stand out of range and hold an entry: the mean of 2,000 runs from the same state. The gate is
/// 80: the cost before the fix was 99 on the builder's machine, the fixed cost 48 on CI's slower one; 80 passes the
/// fixed code on either and fails the old one on either.
pub fn one_input_with_forty_near_players_who_stay_still_costs_what_the_gate_allows_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(route_world_data.world_data_present())
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 2, speed: 10.0),
    ])
  let numbers =
    int.range(from: 40, to: 0, with: [], run: fn(all, number) {
      [number, ..all]
    })
  let #(started, _) =
    creature.step(
      route_support.creature_of(
        spawn: spawn_support.battle_beast(number: 1, x: 0.0),
        book: Some(book),
        unit_id: 7,
        origin_ms: 0,
        viewers: numbers,
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  // Player n stands at x = 50.255 + n: 40 to 80 units from the patroller, never in its range at 1 s.
  let state =
    list.fold(numbers, started, fn(state, number) {
      route_support.tell(
        state:,
        at_ms: 1000,
        message: route_support.approached(
          number:,
          place: route_support.at(50.255 +. int.to_float(number)),
          seq: 1,
        ),
      ).0
    })
  assert list.all(numbers, fn(number) {
    case
      dict.get(
        creature_fight.entries(state: creature.fight(state)),
        map_support.address(number:),
      )
    {
      Ok(Some(_)) -> True
      _ -> False
    }
  })
    as "each of the forty holds an entry"
  let input =
    route_support.approached(number: 1, place: route_support.at(51.255), seq: 2)
  let runs = 2000
  let before = load_sample.microseconds()
  list.each(list.repeat(Nil, runs), fn(_) {
    let #(_, _) =
      creature.step(
        state,
        support.input_at_ms(ms: 1000, event: OwnEvent(Told(input))),
      )
    Nil
  })
  let mean =
    int.to_float(load_sample.microseconds() - before) /. int.to_float(runs)
  assert float.compare(mean, 80.0) == order.Lt
    as {
      "one input with forty near players costs "
      <> float.to_string(mean)
      <> " microseconds a run, the gate is 80"
    }
}
