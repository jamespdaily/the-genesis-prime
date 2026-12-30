//// The paths of the flights inside a world. A stub: the book holds no path.

import genesis_prime/data/table/loader/store.{type Key, type Tables}
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route
import gleam/dict.{type Dict}

/// The path of a route: the client's spline and its nodes in the order the client walks them.
pub type Path {
  Path(spline_id: Int, nodes: List(creature_route.Node))
}

/// The path of each route that has one, by the TaxiRoute id, and the routes inside a world that
/// have none.
pub type FlightBook {
  FlightBook(paths: Dict(Int, Path), left_out: List(Int))
}

/// The table name of the book in a content term.
const book_table = "flight_book"

/// The book of the client's TaxiRoute rows over these splines and their node rows.
pub fn build(
  tables _tables: Tables,
  splines _splines: List(Spline2),
  nodes _nodes: List(Spline2Node),
) -> FlightBook {
  FlightBook(paths: dict.new(), left_out: [])
}

/// The path of a route, or none when the book holds none for it.
pub fn path(
  book book: FlightBook,
  route_id route_id: Int,
) -> Result(Path, Nil) {
  dict.get(book.paths, route_id)
}

/// Stores the book under the content key, once (`store.put_content`).
pub fn put(key key: Key, book book: FlightBook) -> Nil {
  store.put_content(key:, table: book_table, id: 0, value: book)
}

/// The book stored under the content key the tables name.
pub fn stored(tables tables: Tables) -> FlightBook {
  store.content_of(tables:, table: book_table, id: 0)
}
