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
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route.{type Route}
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/spawn.{
  type WalkLeg, type WorldSpawns, Along,
}
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/result

/// Units between the points of a curve. A straight line between two of them lies within half
/// a unit of a curve of 1 unit radius.
const step_units = 2

/// The table of the walks, for a refusal that names a walker.
const walks_table = "dungeon_walk"

/// The legs of a walk that goes through `parts` from `from`.
pub fn legs(
  tables tables: table_store.Tables,
  from from: Place,
  parts parts: List(Part),
) -> Result(List(WalkLeg), List(Refusal)) {
  legs_along(tables, nodes_of(tables, parts), from, parts)
}

/// The node rows of the splines the parts name. The table holds a row for each node of each
/// spline of the client, so the load reads it once for all walks of a world.
fn nodes_of(
  tables: table_store.Tables,
  parts: List(Part),
) -> List(Spline2Node) {
  let splines =
    list.filter_map(parts, fn(part) {
      case part {
        Spline(id:, ..) -> Ok(id)
        Straight(..) | Pause(..) -> Error(Nil)
      }
    })
  spline2_node.all(tables)
  |> list.filter(fn(node) { list.contains(splines, node.spline_id) })
}

fn legs_along(
  tables: table_store.Tables,
  nodes: List(Spline2Node),
  from: Place,
  parts: List(Part),
) -> Result(List(WalkLeg), List(Refusal)) {
  list.try_fold(parts, #([], from), fn(taken, part) {
    let #(legs, here) = taken
    use more <- result.map(legs_of(tables, nodes, here, part))
    let here =
      list.fold(more, here, fn(here, leg) {
        case leg {
          Along(points:) -> list.last(points) |> result.unwrap(here)
          spawn.Pause(..) | spawn.Ambush(..) -> here
        }
      })
    #(list.append(legs, more), here)
  })
  |> result.try(fn(taken) { list.try_map(joined(taken.0), finished) })
  |> result.map_error(list.wrap)
}

fn legs_of(
  tables: table_store.Tables,
  nodes: List(Spline2Node),
  here: Place,
  part: Part,
) -> Result(List(WalkLeg), Refusal) {
  case part {
    Pause(ms:) -> Ok([spawn.Pause(ms)])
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
          Ok([Along([here, there])])
        }
        Error(Nil) -> Error(refused("WorldLocation2", number, "has no row"))
      }
    Spline(id:, ambushes:) -> spline_legs(tables, nodes, here, id, ambushes)
  }
}

fn refused(table: String, row: Int, rule: String) -> Refusal {
  Refusal(table:, row: RowId(row), rule:)
}

/// A spline's way from the node it starts to travel at, cut where each ambush's node is, with
/// the straight way to that start where the walk stands elsewhere.
fn spline_legs(
  tables: table_store.Tables,
  nodes: List(Spline2Node),
  here: Place,
  id: Int,
  ambushes: List(Ambush),
) -> Result(List(WalkLeg), Refusal) {
  use row <- result.try(
    spline2.get(tables, Spline2Id(id))
    |> result.replace_error(refused("Spline2", id, "has no row")),
  )
  let rows = list.filter(nodes, fn(node) { node.spline_id == id })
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
    |> result.replace_error(refused(
      "Spline2",
      id,
      "has too few nodes to be walked",
    )),
  )
  let last_node = list.length(rows) - 2
  let place_of = fn(at: #(Float, Float, Float)) {
    start_place.moved(place: here, x: at.0, y: at.1, z: at.2)
  }
  let way = fn(first: Int, last: Int) {
    Along(between(route, first, last) |> list.map(place_of))
  }
  use cuts <- result.try(
    list.try_map(ambushes, fn(ambush) {
      event_node(route, rows, ambush.event_id)
      |> result.map(fn(node) { #(node, ambush) })
      |> result.replace_error(refused(
        "Spline2",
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
        spawn.Ambush(creatures: ambush.creatures, at_most_ms: ambush.at_most_ms)
      #(list.append(walked, [way(from, node), stop]), node)
    })
  let walked = list.append(walked, [way(reached, last_node)])
  let start = place_of(creature_route.node_place(route:, node: 1))
  case creature_path.distance(from: here, to: start) >. 0.01 {
    True -> Ok([Along([here, start]), ..walked])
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

/// The legs with each run of ways made one way.
fn joined(legs: List(WalkLeg)) -> List(WalkLeg) {
  list.fold_right(legs, [], fn(after, leg) {
    case leg, after {
      Along(points:), [Along(points: [_, ..more]), ..rest] -> [
        Along(list.append(points, more)),
        ..rest
      ]
      Along(..), [Along(points: []), ..]
      | Along(..), [spawn.Pause(..), ..]
      | Along(..), [spawn.Ambush(..), ..]
      | Along(..), []
      | spawn.Pause(..), _
      | spawn.Ambush(..), _
      -> [leg, ..after]
    }
  })
}

/// The leg with a way's points each facing the way the walker goes through it.
fn finished(leg: WalkLeg) -> Result(WalkLeg, Refusal) {
  case leg {
    spawn.Pause(..) | spawn.Ambush(..) -> Ok(leg)
    Along(points:) -> {
      let count = list.length(points)
      case count > creature_path.most_points {
        True ->
          Error(refused(
            walks_table,
            count,
            "points are more than one movement message holds",
          ))
        False -> Ok(Along(facing_the_way(points)))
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
/// of its creature's first stored spawn. A world that stores none of its walkers holds no world
/// content (an emptied run database), and has no walks; one that stores some but not all is
/// refused.
pub fn added(
  tables tables: table_store.Tables,
  world_id world_id: Int,
  spawns spawns: WorldSpawns,
) -> Result(WorldSpawns, List(Refusal)) {
  let walks =
    dungeon_event.all(tables:)
    |> list.filter(fn(record) {
      public_event.get(tables:, id: record.event_id)
      |> result.map(fn(row) { row.world_id == world_id })
      |> result.unwrap(False)
    })
    |> list.flat_map(fn(record) { record.walks })
    |> list.map(fn(walk) { #(walk, first_spawn(spawns, walk.creature)) })
  use <- bool.guard(
    when: list.all(walks, fn(entry) { result.is_error(entry.1) }),
    return: Ok(spawns),
  )
  let nodes =
    nodes_of(tables, list.flat_map(walks, fn(entry) { { entry.0 }.parts }))
  let #(found, refused) =
    list.map(walks, fn(entry) { walk_of(tables, nodes, entry.1, entry.0) })
    |> result.partition
  case list.flatten(refused) {
    [] -> Ok(spawn.with_walks(world: spawns, walks: dict.from_list(found)))
    refused -> Error(refused)
  }
}

fn walk_of(
  tables: table_store.Tables,
  nodes: List(Spline2Node),
  stored: Result(Spawn, Nil),
  walk: Walk,
) -> Result(#(Creature2Id, spawn.Way), List(Refusal)) {
  use stored <- result.try(
    result.replace_error(stored, [
      refused(walks_table, walk.creature.value, "walks but has no stored spawn"),
    ]),
  )
  let run_speed = stored.combat.attack.run_speed
  use <- bool.guard(
    when: run_speed <=. 0.0,
    return: Error([
      refused(walks_table, walk.creature.value, "walks but has no run speed"),
    ]),
  )
  use legs <- result.try(legs_along(tables, nodes, stored.place, walk.parts))
  case legs {
    [Along(..), ..] -> Ok(#(walk.creature, spawn.Way(run_speed:, legs:)))
    // The rule reads from the first way where the walker stands (`event_walk.start`).
    [spawn.Pause(..), ..] | [spawn.Ambush(..), ..] | [] ->
      Error([
        refused(
          walks_table,
          walk.creature.value,
          "has a walk that begins with no way",
        ),
      ])
  }
}

fn first_spawn(
  spawns: WorldSpawns,
  creature: Creature2Id,
) -> Result(Spawn, Nil) {
  dict.values(spawns.by_id)
  |> list.filter(fn(spawn) { spawn.creature_id == creature })
  |> list.sort(fn(first, second) { spawn_id.compare(first.id, second.id) })
  |> list.first
}
