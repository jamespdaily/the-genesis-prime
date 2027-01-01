//// The paths of the flights inside a world: for each TaxiRoute, the client's spline that is its
//// path and the spline's nodes. The book is built once from the client's rows as the server starts
//// (genesis_prime/root/content/flight_path), so a flight over a route with no path is refused before
//// its fare.
////
//// ```
//// TaxiRoute + TaxiNode + WorldLocation2 (the route's two pads) ─┐
//// Spline2 + Spline2Node rows in the file's order ───────────────┴▶ build ─▶ FlightBook
//// ```
////
//// - **No client table joins a route to a spline** (`TaxiRoute.spline`), so the server pairs them by
////   place, its own choice: a route's path is the spline of its pads' world whose first and last
////   travelled points, its second node and its second-last (`movement_command.kind_6.fields`), lie
////   nearest the two pads. The distance is the larger of the two, in three dimensions.
//// - **A spline farther than `pad_reach` from a pad is no path**, and a spline of fewer than 4 nodes
////   is no candidate (`0x1407a5ba0`). The client's routes 55, 194 and 195 have none within it.
//// - **A route with its pads in two worlds**, or with a node that has no place, needs no path and is
////   not looked up.
//// - **The paths of routes 72 and 73** repeat ordinals, and their nodes are taken in the file's
////   order, as the client takes them (`Spline2Node.ordinal`): parts of them go back and forth.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{TaxiNodeId}
import genesis_prime/data/table/loader/store.{type Key, type Tables}
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/taxi_route.{type TaxiRoute}
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string

/// The farthest a route's pad may lie from the end of its path, a number the server picks [guess].
/// The client's routes 44, 45, 49 and 206 find their spline 64.6 to 100.2 away, and the next spline
/// of each is 251 or more away.
pub const pad_reach = 110.0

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

/// A route that flies inside one world, with the places of its two pads.
type Flight {
  Flight(
    route_id: Int,
    world_id: Int,
    from: creature_route.Vector,
    to: creature_route.Vector,
  )
}

/// A spline that may be a path, with the points it is flown from and to.
type Candidate {
  Candidate(
    spline_id: Int,
    first: creature_route.Vector,
    last: creature_route.Vector,
    nodes: List(creature_route.Node),
  )
}

/// The book of the client's TaxiRoute rows over these splines. `nodes` gives the node rows of the
/// splines it is asked for, in the order of their file (`creature_route_book.node_rows`): only the
/// splines of the flights' worlds are asked for, about half the table's rows. Of two splines
/// equally near, the one listed first is the path.
pub fn build(
  tables tables: Tables,
  splines splines: List(Spline2),
  nodes nodes: fn(fn(Int) -> Bool) -> List(Spline2Node),
) -> FlightBook {
  let flights = list.filter_map(taxi_route.all(tables), flight_of(tables, _))
  let worlds = set.from_list(list.map(flights, fn(flight) { flight.world_id }))
  let flown =
    list.filter(splines, fn(spline) { set.contains(worlds, spline.world_id) })
  let named = set.from_list(list.map(flown, fn(spline) { spline.id }))
  let nodes_of =
    creature_route_book.nodes_by_spline(rows: nodes(set.contains(named, _)))
  let candidates =
    list.reverse(flown)
    |> list.fold(dict.new(), fn(held, spline) {
      case candidate_of(spline:, nodes_of:) {
        Ok(candidate) ->
          dict.upsert(held, spline.world_id, fn(of_world) {
            [candidate, ..option.unwrap(of_world, [])]
          })
        Error(Nil) -> held
      }
    })
  let #(paths, left_out) =
    list.fold(flights, #(dict.new(), []), fn(so_far, flight) {
      let #(paths, left_out) = so_far
      let of_world =
        result.unwrap(dict.get(candidates, flight.world_id), or: [])
      case nearest(flight:, candidates: of_world) {
        Some(Candidate(spline_id:, nodes:, ..)) -> #(
          dict.insert(paths, flight.route_id, Path(spline_id:, nodes:)),
          left_out,
        )
        None -> #(paths, [flight.route_id, ..left_out])
      }
    })
  FlightBook(paths:, left_out: list.reverse(left_out))
}

/// The route as a flight inside one world, or `Error` for a route that needs no path: one with its
/// pads in two worlds, or with a node that has no place.
fn flight_of(tables: Tables, route: TaxiRoute) -> Result(Flight, Nil) {
  let pad = fn(node_id) {
    use node <- result.try(taxi_node.get(tables:, id: TaxiNodeId(node_id)))
    use place <- result.map(start_place.place_of_row(
      tables:,
      location_id: node.world_location2_id,
    ))
    #(
      start_place.world_id(place),
      #(start_place.x(place), start_place.y(place), start_place.z(place)),
    )
  }
  use #(from_world, from) <- result.try(pad(route.taxi_node_id_source))
  use #(to_world, to) <- result.try(pad(route.taxi_node_id_destination))
  use <- bool.guard(when: from_world != to_world, return: Error(Nil))
  Ok(Flight(route_id: route.id, world_id: from_world, from:, to:))
}

/// The spline as a candidate, or `Error` for one of fewer than 4 nodes, which the client cannot
/// fly.
fn candidate_of(
  spline spline: Spline2,
  nodes_of nodes_of: Dict(Int, List(Spline2Node)),
) -> Result(Candidate, Nil) {
  let rows = result.unwrap(dict.get(nodes_of, spline.id), or: [])
  use <- bool.guard(when: list.length(rows) < 4, return: Error(Nil))
  let nodes = creature_route_book.ordered_nodes(rows:)
  let travelled =
    creature_route.travelled_places(list.map(nodes, fn(node) { node.position }))
  use first <- result.try(list.first(travelled))
  use last <- result.map(list.last(travelled))
  Candidate(spline_id: spline.id, first:, last:, nodes:)
}

/// The candidate nearest the flight's two pads, if one lies within `pad_reach` of both.
fn nearest(
  flight flight: Flight,
  candidates candidates: List(Candidate),
) -> Option(Candidate) {
  let best =
    list.fold(candidates, None, fn(best, candidate) {
      let far =
        float.max(
          creature_route.distance(flight.from, candidate.first),
          creature_route.distance(candidate.last, flight.to),
        )
      case best {
        Some(#(nearest, _)) if nearest <=. far -> best
        Some(_) | None -> Some(#(far, candidate))
      }
    })
  case best {
    Some(#(far, candidate)) if far <=. pad_reach -> Some(candidate)
    Some(_) | None -> None
  }
}

/// The path of a route, or none when the book holds none for it.
pub fn path(
  book book: FlightBook,
  route_id route_id: Int,
) -> Result(Path, Nil) {
  dict.get(book.paths, route_id)
}

/// One line that says how many routes have a path and names the routes left out.
pub fn describe(book book: FlightBook) -> String {
  "flight paths: "
  <> int.to_string(dict.size(book.paths))
  <> " routes have a path; no path for the routes: "
  <> case book.left_out {
    [] -> "none"
    left_out -> string.join(list.map(left_out, int.to_string), ", ")
  }
}

/// Stores the book under the content key, once (`store.put_content`).
pub fn put(key key: Key, book book: FlightBook) -> Nil {
  store.put_content(key:, table: book_table, id: 0, value: book)
}

/// The book stored under the content key the tables name.
pub fn stored(tables tables: Tables) -> FlightBook {
  store.content_of(tables:, table: book_table, id: 0)
}

/// What the flight paths leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "which spline the client flies for a route: no client table joins the two, so the server pairs them by the places of the route's pads, within a reach that is the server's own number",
      "a flight over a route whose pads no path of the client's files ends at: the server refuses it",
      "a flight of two routes that goes straight to its end: their paths repeat an ordinal and are taken in the order of the table's file, as the client takes them, so parts of those flights go back and forth",
    ],
    fn(missing) { gap.Entry(area: "Flight paths", missing:) },
  )
}
