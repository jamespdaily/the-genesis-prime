//// The flight book as the server builds it at start: the client's flight routes paired with its
//// splines (genesis_prime/shared/flight/flight_book) and put under the load's key, where the
//// character reads it. A route with no path is named in the book and stops nothing.
////
//// ```
//// content.load ─▶ put(key, tables) ─▶ node rows in file order ─▶ flight_book.build ─▶ store
//// ```
////
//// - Spline2 and Spline2Node are content-only tables (`server_table.content_entries`), so the book
////   keeps the nodes of the routes' splines and the rows are dropped with the load.

import genesis_prime/data/table/loader/store.{type Key, type Tables}
import genesis_prime/data/table/spline2
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/flight/flight_book.{type FlightBook}

/// Builds the book from the load's tables, puts it under the key once, and gives it back.
pub fn put(key key: Key, tables tables: Tables) -> FlightBook {
  let book =
    flight_book.build(
      tables:,
      splines: spline2.all(tables),
      nodes: creature_route_book.node_rows(tables:, of: fn(_) { True }),
    )
  flight_book.put(key:, book:)
  book
}
