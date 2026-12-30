//// The flight book over the client's whole tables. Expected values come from these places.
//// - TaxiRoute has 238 rows. 7 of them cross worlds (11, 12, 51, 52, 53, 77 and 78) and row 197 names no node.
//// - `TaxiRoute.spline`: with a reach of 110 from each pad, 227 of the other 230 find a spline, 227 different
////   splines; routes 55, 194 and 195 have none within 183, 2176 and 2223 units.

import genesis_prime/data/table/id.{TaxiRouteId}
import genesis_prime/data/table/spline2
import genesis_prime/data/table/taxi_route
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/flight/flight_book
import gleam/dict
import gleam/int
import gleam/list
import support/client_tables
import tools/owned_test
import unitest

pub fn every_route_of_the_client_has_its_path_or_is_named_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  let book =
    flight_book.build(
      tables:,
      splines: spline2.all(tables),
      nodes: creature_route_book.node_rows(tables:, of: fn(_) { True }),
    )
  assert dict.size(book.paths) == 227 as "227 routes have a path"
  assert list.length(
      list.unique(
        list.map(dict.values(book.paths), fn(path) { path.spline_id }),
      ),
    )
    == 227
    as "each its own spline"
  assert list.sort(book.left_out, int.compare) == [55, 194, 195]
    as "the routes left out"
  let not_looked_up =
    taxi_route.all(tables)
    |> list.map(fn(route) { route.id })
    |> list.filter(fn(id) {
      !dict.has_key(book.paths, id) && !list.contains(book.left_out, id)
    })
  assert not_looked_up == [11, 12, 51, 52, 53, 77, 78, 197]
    as "the 7 routes across worlds, and row 197"
  let assert Ok(empty) = taxi_route.get(tables:, id: TaxiRouteId(197))
    as "row 197 is a row of TaxiRoute"
  assert #(empty.taxi_node_id_source, empty.taxi_node_id_destination) == #(0, 0)
    as "row 197 has nodes 0"
}
