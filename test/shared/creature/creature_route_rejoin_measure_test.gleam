//// Whether a patroller thrown off its route finds it again on the real routes (`creature_route_phase.rejoin`).
//// - The world database's routes (`GENESIS_WORLD_DATA`: 3,617 routed spawns) over the client's real splines, each
////   spawn started as the server starts it (`creature_route_phase.created` from the route book's own start time).
//// - Three clocks: the fight ends 0 s, 25 s and 400 s after the map clock's origin, so the walker is at three places
////   of each route, passes of a one-way route among them. At each the runner stands 30 units to the side of the walker.
//// - The run speed is 10 units a second (`Creature2DisplayInfo` runLand of the creatures' looks, marked from the v1
////   measure and re-checked here by the gate only, not per spawn).
//// - The gates: no spawn goes without a catch inside the 60 s horizon, and the p99 of the seconds to rejoin is at most
////   25 (the v1 measure: 20.1 on every 7th spawn, p50 3.1). A miss is reported, not loosened.
//// The test reads the whole files, so it is tagged `world_data` and skipped where they are missing.

import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_route_phase.{Rejoin}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/owned_key
import support/route_notice_support as notice
import support/route_world_data
import tools/owned_test
import unitest

const run = 10.0

const side = 30.0

pub fn every_routed_spawn_is_caught_within_sixty_seconds_from_30_units_off_test() -> Nil {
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
  let content = owned_key.new_fixture_key()
  creature_route_book.put(key: content, book:)
  let ids = list.sort(creature_route_book.spawn_ids(book:), int.compare)
  assert list.length(ids) == 3617
    as "the world database has 3,617 routed spawns"
  let clocks = [0, 25_000, 400_000]
  let outcomes =
    list.flat_map(ids, fn(id) {
      let assert Ok(route) = creature_route_book.route(book:, spawn_id: id)
      let assert Some(key) = creature_route_book.key_of(content:, spawn_id: id)
      list.map(clocks, fn(now_ms) {
        let #(base_ms, _) =
          creature_route_phase.created(
            route:,
            start_elapsed_ms: creature_route_book.start_elapsed_ms(key:),
            clock_origin_ms: 0,
            now_ms:,
          )
        let walker = notice.walker(route:, base_ms: base_ms, at_ms: now_ms)
        let from = #(walker.0, walker.1, walker.2 +. side)
        case
          creature_route_phase.rejoin(
            route:,
            base_ms:,
            now_ms:,
            from:,
            speed: run,
          )
        {
          Some(Rejoin(at_ms:, place:)) -> {
            assert at_ms - now_ms <= 60_000
              as "a catch is inside the 60 s horizon"
            assert notice.spaced(from, place)
              <=. run *. int.to_float(at_ms - now_ms) /. 1000.0 +. 0.001
              as "the runner has run as far as the place is from it"
            Ok(at_ms - now_ms)
          }
          None -> Error(id)
        }
      })
    })
  let failed =
    list.filter_map(outcomes, fn(outcome) {
      case outcome {
        Error(id) -> Ok(id)
        Ok(_) -> Error(Nil)
      }
    })
  assert failed == []
    as {
      "spawns with no catch inside 60 s from 30 units off: "
      <> int.to_string(list.length(failed))
      <> " of "
      <> int.to_string(list.length(outcomes))
      <> ", the first "
      <> int.to_string(case failed {
        [id, ..] -> id
        [] -> 0
      })
    }
  let times =
    list.filter_map(outcomes, fn(outcome) { outcome })
    |> list.sort(int.compare)
  let count = list.length(times)
  let p99 = case list.drop(times, count * 99 / 100) {
    [value, ..] -> value
    [] -> 0
  }
  assert p99 <= 25_000
    as {
      "the p99 of "
      <> int.to_string(count)
      <> " rejoins is "
      <> int.to_string(p99)
      <> " ms, the gate is 25,000"
    }
  Nil
}
