//// The ways of the creatures a dungeon's event has walk
//// (genesis_prime/data/world/dungeon_event), made at the load from the client's splines. A one
//// way spline is travelled from its second node to its second last, and the client draws a
//// kind 4 run straight from each point to the next (`movement_command.kind_4`, `0x1407813d0`),
//// so a curve is given as points close along it.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/table/id.{
  type Creature2Id, Spline2Id, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon_event.{
  type Ambush, type Part, type Walk, Pause, Spline, Straight,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route.{type Route}
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/spawn.{type WalkLeg, type WorldSpawns}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/result

/// Units between the points of a curve. A straight line between two of them lies within half
/// a unit of a curve of 1 unit radius.
const step_units = 2

/// What the refusals name.
const records = "dungeon events"

/// One stretch of a walk before the ways that follow each other are joined.
type Stretch {
  Way(points: List(Place))
  Stop(leg: WalkLeg)
}

/// The legs of a walk that goes through `parts` from `from`.
pub fn legs(
  tables tables: table_store.Tables,
  from from: Place,
  parts parts: List(Part),
) -> Result(List(WalkLeg), List(Refusal)) {
  use #(stretches, _) <- result.try(
    list.try_fold(parts, #([], from), fn(taken, part) {
      let #(stretches, here) = taken
      use more <- result.map(stretches_of(tables, here, part))
      let here =
        list.fold(more, here, fn(here, stretch) {
          case stretch {
            Way(points:) -> list.last(points) |> result.unwrap(here)
            Stop(..) -> here
          }
        })
      #(list.append(stretches, more), here)
    })
    |> result.map_error(fn(refusal) { [refusal] }),
  )
  joined(stretches)
  |> list.try_map(finished)
  |> result.map_error(fn(refusal) { [refusal] })
}

fn stretches_of(
  tables: table_store.Tables,
  here: Place,
  part: Part,
) -> Result(List(Stretch), Refusal) {
  case part {
    Pause(ms:) -> Ok([Stop(spawn.Pause(ms))])
    Straight(to: WorldLocation2Id(number)) ->
      case world_location2.get(tables:, id: WorldLocation2Id(number)) {
        Ok(row) -> {
          let there =
            start_place.moved(
              place: here,
              x: row.position0,
              y: row.position1,
              z: row.position2,
            )
            |> start_place.in_zone(world_zone_id: row.world_zone_id)
          Ok([Way([here, there])])
        }
        Error(Nil) -> Error(refused(number, "has no WorldLocation2 row"))
      }
    Spline(id:, ambushes:) -> spline_stretches(tables, here, id, ambushes)
  }
}

fn refused(row: Int, rule: String) -> Refusal {
  Refusal(table: records, row: RowId(row), rule:)
}

/// A spline's way from the node it starts to travel at, cut where each ambush's node is, with
/// the straight way to that start where the walk stands elsewhere.
fn spline_stretches(
  tables: table_store.Tables,
  here: Place,
  id: Int,
  ambushes: List(Ambush),
) -> Result(List(Stretch), Refusal) {
  use row <- result.try(
    spline2.get(tables, Spline2Id(id))
    |> result.replace_error(refused(id, "has no Spline2 row")),
  )
  let rows =
    spline2_node.all(tables) |> list.filter(fn(node) { node.spline_id == id })
  use route <- result.try(
    // Mode 0 is one way, and a speed of 1 makes a millisecond of the route a thousandth of a
    // unit along it.
    creature_route.build(
      curve: spline_kind.kind_of(row.spline_type),
      nodes: creature_route_book.ordered_nodes(rows:),
      mode_number: 0,
      speed: 1.0,
      offset: #(0.0, 0.0, 0.0),
    )
    |> result.replace_error(refused(id, "has too few nodes to be walked")),
  )
  let last_node = list.length(rows) - 2
  let place_of = fn(at: #(Float, Float, Float)) {
    start_place.moved(place: here, x: at.0, y: at.1, z: at.2)
  }
  let way = fn(first: Int, last: Int) {
    Way(between(route, first, last) |> list.map(place_of))
  }
  use cuts <- result.try(
    list.try_map(ambushes, fn(ambush) {
      event_node(route, rows, ambush.event_id)
      |> result.map(fn(node) { #(node, ambush) })
      |> result.replace_error(refused(
        id,
        "has no node of eventId " <> int.to_string(ambush.event_id),
      ))
    }),
  )
  let #(walked, reached) =
    list.fold(cuts, #([], 1), fn(taken, cut) {
      let #(walked, from) = taken
      let #(node, ambush) = cut
      let stop =
        Stop(spawn.Ambush(
          creatures: ambush.creatures,
          at_most_ms: ambush.at_most_ms,
        ))
      #(list.append(walked, [way(from, node), stop]), node)
    })
  let walked = list.append(walked, [way(reached, last_node)])
  let start = place_of(creature_route.node_place(route:, node: 1))
  case creature_path.distance(from: here, to: start) >. 0.01 {
    True -> Ok([Way([here, start]), ..walked])
    False -> Ok(walked)
  }
}

/// The travelled node nearest the first row of the event id.
fn event_node(
  route: Route,
  rows: List(Spline2Node),
  event_id: Int,
) -> Result(Int, Nil) {
  use row <- result.try(list.find(rows, fn(row) { row.event_id == event_id }))
  creature_route.nearest_node(route:, place: #(
    row.position0,
    row.position1,
    row.position2,
  ))
  |> option.map(fn(found) { found.0 })
  |> option.to_result(Nil)
}

/// The points of the route from the node `first` to the node `last`, both as the rows give
/// them, with points along the curve between.
fn between(
  route: Route,
  first: Int,
  last: Int,
) -> List(#(Float, Float, Float)) {
  let arrival = fn(node) {
    float.round(creature_route.arrival_ms(route:, node:))
  }
  let step_ms = step_units * 1000
  let from = arrival(first)
  let count = int.max(arrival(last) - from - 1, 0) / step_ms
  let inner =
    int.range(from: count, to: 0, with: [], run: fn(points, number) {
      [
        creature_route.drawn_at(route:, elapsed_ms: from + number * step_ms),
        ..points
      ]
    })
  list.flatten([
    [creature_route.node_place(route:, node: first)],
    inner,
    [creature_route.node_place(route:, node: last)],
  ])
}

/// The stretches with each run of ways made one way.
fn joined(stretches: List(Stretch)) -> List(Stretch) {
  list.fold_right(stretches, [], fn(after, stretch) {
    case stretch, after {
      Way(points:), [Way(points: [_, ..more]), ..rest] -> [
        Way(list.append(points, more)),
        ..rest
      ]
      Way(..), [Way(points: []), ..]
      | Way(..), [Stop(..), ..]
      | Way(..), []
      | Stop(..), _
      -> [stretch, ..after]
    }
  })
}

/// The leg of a stretch: a way's points each face the way the walker goes through it.
fn finished(stretch: Stretch) -> Result(WalkLeg, Refusal) {
  case stretch {
    Stop(leg:) -> Ok(leg)
    Way(points:) -> {
      let points = facing_the_way(points)
      case points {
        [from, ..more] -> {
          let #(via, to) = case list.reverse(more) {
            [] -> #([], from)
            [to, ..before] -> #(list.reverse(before), to)
          }
          creature_path.through(from:, via:, to:, speed: 1.0, now_ms: 0)
          |> result.replace(spawn.Along(points))
          |> result.replace_error(refused(
            list.length(points),
            "points are more than one movement message holds",
          ))
        }
        [] -> Ok(spawn.Along(points))
      }
    }
  }
}

fn facing_the_way(points: List(Place)) -> List(Place) {
  case points {
    [first, second, ..] -> [
      start_place.turned(
        place: first,
        facing: forced_move.facing_along(from: first, to: second),
      ),
      ..list.map(list.window_by_2(points), fn(leg) {
        start_place.turned(
          place: leg.1,
          facing: forced_move.facing_along(from: leg.0, to: leg.1),
        )
      })
    ]
    _ -> points
  }
}

/// The spawns of the world with the walks of its dungeon events' walkers, each from the place
/// of its creature's first stored spawn.
pub fn added(
  tables tables: table_store.Tables,
  world_id world_id: Int,
  spawns spawns: WorldSpawns,
) -> Result(WorldSpawns, List(Refusal)) {
  let walks =
    dungeon_event.all()
    |> list.filter(fn(record) {
      public_event.get(tables:, id: record.event_id)
      |> result.map(fn(row) { row.world_id == world_id })
      |> result.unwrap(False)
    })
    |> list.flat_map(fn(record) { record.walks })
  let #(found, refused) =
    list.map(walks, walk_of(tables, spawns, _)) |> result.partition
  case list.flatten(refused) {
    [] -> Ok(spawn.with_walks(world: spawns, walks: dict.from_list(found)))
    refused -> Error(refused)
  }
}

fn walk_of(
  tables: table_store.Tables,
  spawns: WorldSpawns,
  walk: Walk,
) -> Result(#(Creature2Id, List(WalkLeg)), List(Refusal)) {
  use stored <- result.try(
    first_spawn(spawns, walk.creature)
    |> result.replace_error([
      refused(walk.creature.value, "walks but has no stored spawn"),
    ]),
  )
  legs(tables:, from: stored.place, parts: walk.parts)
  |> result.map(fn(legs) { #(walk.creature, legs) })
}

fn first_spawn(
  spawns: WorldSpawns,
  creature: Creature2Id,
) -> Result(Spawn, Nil) {
  dict.values(spawns.by_id)
  |> list.filter(fn(spawn) { spawn.creature_id == creature })
  |> list.sort(fn(first, second) {
    let SpawnId(first) = first.id
    let SpawnId(second) = second.id
    int.compare(first, second)
  })
  |> list.first
}
