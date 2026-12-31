//// The 20 lifts of Grimvault (`priv/migrations/0186_lifts.sql`). Expected values come from these places.
//// - The client's Spline2 and Spline2Node rows: the 16 paths to the generators' ledges (12025 to 12032 in the
////   Exile's hall, 11570, 11573 to 11575 and 11577 to 11580 in the Dominion's) and the 4 of Core Floor 2 (12929,
////   12930, 16203, 16204). A lift stands at its path's first node, turned the way the node faces: the nodes turn
////   about the upright alone, so the yaw is twice the angle of the quaternion's y and w.
//// - The rows are this project's: a generator's lift is a marked guess (bezgelor), one of Floor 2 a server choice.
////   Each walks its path back and forth (mode 6) at the path's own timing (speed -1).

import genesis_prime/data/table/spline2_node
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import gleam_community/maths
import support/character_tables
import support/content_support
import support/database_support
import tools/import_world_data
import tools/owned_test

const generator_paths = [
  11_570, 11_573, 11_574, 11_575, 11_577, 11_578, 11_579, 11_580, 12_025, 12_026,
  12_027, 12_028, 12_029, 12_030, 12_031, 12_032,
]

const floor_paths = [12_929, 12_930, 16_203, 16_204]

fn number(text: String) -> Float {
  let assert Ok(value) = import_world_data.number(text)
    as { "a number as Postgres writes it: " <> text }
  value
}

pub fn every_new_lift_stands_on_its_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let stood =
    content_support.psql(
      database:,
      sql: "select concat_ws('|', r.spline_id, s.entity_type, s.world_id, s.source, r.mode, r.speed, s.x, s.y, s.z, s.rotation_x, s.rotation_y, s.rotation_z) from spawn as s join spawn_route as r on r.spawn_id = s.id where s.creature_id = 43196 order by r.spline_id",
    )
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
    |> list.map(string.split(_, "|"))
  let paths = list.sort(list.append(generator_paths, floor_paths), int.compare)
  assert list.map(stood, fn(row) {
      let assert [path, ..] = row
      path
    })
    == list.map(paths, int.to_string)
    as "one lift on each of the 20 paths"
  let nodes = spline2_node.all(character_tables.content_tables())
  list.each(stood, fn(row) {
    let assert [
      path,
      entity_type,
      world,
      source,
      mode,
      speed,
      x,
      y,
      z,
      yaw,
      pitch,
      roll,
    ] = row
      as "twelve columns"
    let assert Ok(path) = int.parse(path)
    let expected_source = case list.contains(floor_paths, path) {
      True -> "server_choice"
      False -> "bezgelor_guess"
    }
    assert #(entity_type, world, source, mode, speed)
      == #("11", "1061", expected_source, "6", "-1")
      as { "path " <> int.to_string(path) <> ": " <> string.inspect(row) }
    let rows = list.filter(nodes, fn(node) { node.spline_id == path })
    let assert [first, ..] = creature_route_book.ordered_nodes(rows:)
      as "the path's nodes are in the fixture"
    let assert Ok(node) =
      list.find(rows, fn(node) {
        #(node.position0, node.position1, node.position2) == first.position
      })
    let place = #(number(x), number(y), number(z))
    assert creature_route.distance(place, first.position)
      <=. creature_route_book.node_tolerance
      as { "path " <> int.to_string(path) <> ": the lift stands on its node" }
    let half = maths.atan2(node.facing1, node.facing3)
    // A quaternion with w below 0 gives twice the angle past half a turn: the row holds the same yaw a whole turn
    // away.
    let apart = float.absolute_value(number(yaw) -. 2.0 *. half)
    let turned = float.min(apart, float.absolute_value(apart -. maths.tau()))
    assert turned <. 0.001 && number(pitch) == 0.0 && number(roll) == 0.0
      as { "path " <> int.to_string(path) <> ": turned the way its path faces" }
  })
}
