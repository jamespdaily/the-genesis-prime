//// The ways the content load makes of a dungeon event's walkers (`genesis_prime/root/content/event_walks`)
//// from the client's own spline rows. Expected places are the rows' nodes and the curve
//// through them, as `creature_route` draws it. A one way spline is travelled from its second
//// node to its second last.

import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/table/id.{Creature2Id, Spline2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/data/world/dungeon_event.{Spline}
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/root/content/event_walks
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import shared/creature/spawn_support
import support/character_tables
import support/place_support
import tools/owned_test

/// The whole numbers below `count`.
fn whole(count: Int) -> List(Int) {
  int.range(from: 0, to: count, with: [], run: list.prepend)
}

/// The spline's node rows as the client orders them.
fn rows(tables: store.Tables, spline_id: Int) -> List(Spline2Node) {
  spline2_node.all(tables)
  |> list.filter(fn(row) { row.spline_id == spline_id })
  |> list.sort(fn(a, b) { int.compare(a.ordinal, b.ordinal) })
}

fn row_place(row: Spline2Node) -> Place {
  place_support.at(
    world_id: 3180,
    world_zone_id: 4618,
    x: row.position0,
    y: row.position1,
    z: row.position2,
  )
}

/// The places of the nodes the walker travels: the second to the second last.
fn travelled(tables: store.Tables, spline_id: Int) -> List(Place) {
  let all = rows(tables, spline_id)
  all
  |> list.drop(1)
  |> list.take(list.length(all) - 2)
  |> list.map(row_place)
}

/// The place of the first node with the event id.
fn event_place(tables: store.Tables, spline_id: Int, event_id: Int) -> Place {
  let assert Ok(row) =
    list.find(rows(tables, spline_id), fn(row) { row.event_id == event_id })
    as "the spline has the event node"
  row_place(row)
}

/// The client's curve through the spline's nodes, sampled every tenth of a unit of time at
/// one unit a second.
fn curve(tables: store.Tables, spline_id: Int) -> List(#(Float, Float, Float)) {
  let assert Ok(row) = spline2.get(tables, Spline2Id(spline_id))
  let assert Ok(route) =
    creature_route.build(
      curve: spline_kind.kind_of(row.spline_type),
      nodes: creature_route_book.ordered_nodes(rows: rows(tables, spline_id)),
      mode_number: 0,
      speed: 1.0,
      offset: #(0.0, 0.0, 0.0),
    )
  let last_ms = float.truncate(creature_route.seconds(route) *. 1000.0)
  list.map(whole(last_ms / 100 + 1), fn(step) {
    creature_route.drawn_at(route:, elapsed_ms: step * 100)
  })
}

/// The places of a way's legs that move, with the ambush and pause legs left out.
fn points(legs: List(spawn.WalkLeg)) -> List(Place) {
  list.flat_map(legs, fn(leg) {
    case leg {
      spawn.Along(points:) -> points
      spawn.Pause(..) | spawn.Ambush(..) -> []
    }
  })
}

/// How far the place lies from the straight ways between the points.
fn off(place: Place, way: List(Place)) -> Float {
  list.window_by_2(way)
  |> list.fold(1.0e9, fn(nearest, ends) {
    let #(a, b) = ends
    let length = creature_path.distance(a, b)
    // The distances to the two ends exceed the leg's length by less the nearer the place
    // lies to it: the least of 101 points along the leg.
    list.fold(whole(101), nearest, fn(nearest, hundredth) {
      let t = int.to_float(hundredth) /. 100.0
      let on = creature_path.along(from: a, to: b, fraction: t)
      case length >. 0.0 {
        True -> float.min(nearest, creature_path.distance(place, on))
        False -> nearest
      }
    })
  })
}

fn way_length(way: List(Place)) -> Float {
  list.window_by_2(way)
  |> list.fold(0.0, fn(total, ends) {
    total +. creature_path.distance(ends.0, ends.1)
  })
}

pub fn the_points_of_each_leg_lie_on_the_clients_spline_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  list.each([21_838, 21_841, 21_842, 21_920, 21_412], fn(spline_id) {
    let nodes = travelled(tables, spline_id)
    let assert Ok(first) = list.first(nodes)
    let assert Ok(last) = list.last(nodes)
    let way =
      event_walks.legs(tables:, from: first, parts: [Spline(spline_id, [])])
      |> result.map(points)
    let assert Ok(way) = way
    assert list.length(way) >= list.length(nodes) as "the way has its points"
    let assert Ok(start) = list.first(way)
    let assert Ok(end) = list.last(way)
    assert #(spline_id, creature_path.distance(start, first) <. 0.1)
      == #(spline_id, True)
    assert #(spline_id, creature_path.distance(end, last) <. 0.1)
      == #(spline_id, True)
    // Every node lies on the way, and every point of the way on the client's curve.
    list.each(nodes, fn(node) {
      assert #(spline_id, off(node, way) <. 0.5) == #(spline_id, True)
    })
    let drawn = curve(tables, spline_id)
    list.each(way, fn(point) {
      let #(x, y, z) = #(
        start_place.x(point),
        start_place.y(point),
        start_place.z(point),
      )
      let on =
        list.any(drawn, fn(at) {
          float.absolute_value(at.0 -. x) <. 0.2
          && float.absolute_value(at.1 -. y) <. 0.2
          && float.absolute_value(at.2 -. z) <. 0.2
        })
      assert #(spline_id, on) == #(spline_id, True)
    })
  })
}

pub fn the_run_is_cut_at_its_event_nodes_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let assert Ok(first) = list.first(travelled(tables, 21_842))
  let assert Ok(last) = list.last(travelled(tables, 21_842))
  let ambush = fn(event_id, creatures) {
    dungeon_event.Ambush(event_id:, creatures:, at_most_ms: 90_000)
  }
  let first_wave = [Creature2Id(69_062)]
  let second_wave = [Creature2Id(69_063)]
  let third_wave = [Creature2Id(69_064), Creature2Id(69_065)]
  let assert Ok(legs) =
    event_walks.legs(tables:, from: first, parts: [
      Spline(21_842, [
        ambush(1, first_wave),
        ambush(2, second_wave),
        ambush(3, third_wave),
      ]),
    ])
  let assert [
    spawn.Along(a),
    spawn.Ambush(creatures: held_a, at_most_ms: 90_000),
    spawn.Along(b),
    spawn.Ambush(creatures: held_b, at_most_ms: 90_000),
    spawn.Along(c),
    spawn.Ambush(creatures: held_c, at_most_ms: 90_000),
    spawn.Along(d),
  ] = legs
    as "a way, then an ambush, three times, then the rest of the way"
  assert #(held_a, held_b, held_c) == #(first_wave, second_wave, third_wave)
  // Each leg starts where the one before it ends, and the cuts are the event nodes.
  list.each([#(a, b, 1), #(b, c, 2), #(c, d, 3)], fn(cut) {
    let #(before, after, event_id) = cut
    let assert Ok(end) = list.last(before)
    let assert Ok(start) = list.first(after)
    assert creature_path.distance(end, start) <. 0.001
    assert creature_path.distance(end, event_place(tables, 21_842, event_id))
      <. 0.1
  })
  let assert Ok(start) = list.first(a)
  let assert Ok(end) = list.last(d)
  assert creature_path.distance(start, first) <. 0.1
  assert creature_path.distance(end, last) <. 0.1
  // The nodes' own distances: 100.5, 195.8 and 284.6 units to the cuts, 367.8 in all.
  list.each(
    [
      #(a, 100.5),
      #(list.append(a, b), 195.8),
      #(list.flatten([a, b, c]), 284.6),
      #(list.flatten([a, b, c, d]), 367.8),
    ],
    fn(row) {
      let #(way, units) = row
      // A curve is no shorter than the straight lines between its nodes.
      let length = way_length(way)
      assert length >=. units -. 0.1 && length <=. units *. 1.01
    },
  )
}

/// The walkers of Fragment Zero run at their creature's own speed, their model's runLand times
/// property 100: Hugo on his way out (68886) at 10 times 1.5 (Creature2DisplayInfo 28898,
/// Creature2OverrideProperties 22467), and back (68860) at 10; the friendly Skeech (67991) at
/// 10 (Creature2DisplayInfo 36881).
pub fn each_walker_goes_at_its_creatures_own_run_speed_test() -> Nil {
  use <- owned_test.run(60_000)
  let spawns =
    list.map([68_886, 68_860, 67_991], fn(creature_id) {
      Spawn(
        ..spawn_support.loaded(creature_id:, level: 50),
        id: spawn_id.SpawnId(creature_id),
        place: place_support.in_fragment_zero(x: 9597.45, z: -6524.18),
      )
    })
  let assert Ok(world) =
    event_walks.added(
      tables: character_tables.content_tables(),
      world_id: 3180,
      spawns: spawn.world_spawns(spawns:, objects: []),
    )
  assert dict.map_values(world.walks, fn(_, way) { way.run_speed })
    == dict.from_list([
      #(Creature2Id(68_886), 15.0),
      #(Creature2Id(68_860), 10.0),
      #(Creature2Id(67_991), 10.0),
    ])
}

/// A world that stores no walker is a database with no world content; one that lacks some of
/// its walkers would hold a run up for good.
pub fn a_world_that_stores_some_of_its_walkers_but_not_all_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let added = fn(creatures) {
    let spawns =
      list.map(creatures, fn(creature_id) {
        Spawn(
          ..spawn_support.beast_at(
            number: creature_id,
            place: place_support.in_fragment_zero(x: 9597.45, z: -6524.18),
          ),
          creature_id: Creature2Id(creature_id),
        )
      })
    event_walks.added(
      tables:,
      world_id: 3180,
      spawns: spawn.world_spawns(spawns:, objects: []),
    )
  }
  let assert Ok(empty) = added([])
  assert empty.walks == dict.new()
  let assert Error(refusals) = added([68_886])
  assert set.from_list(list.map(refusals, fn(refusal) { refusal.row }))
    == set.from_list([RowId(67_991), RowId(68_860)])
}

pub fn a_named_spline_with_no_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let assert Error([refusal]) =
    event_walks.legs(
      tables:,
      from: place_support.at(
        world_id: 3180,
        world_zone_id: 4618,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      parts: [Spline(999_999, [])],
    )
    as "the load is refused"
  assert refusal.row == RowId(999_999)
}
