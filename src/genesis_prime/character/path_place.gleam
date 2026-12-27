//// The places of the Explorer's and Settler's path missions: each PathExplorerArea's nodes,
//// numbered as the client numbers them, and whether a character stands at one.
////
//// - **The number** (`0x140720cc0`): the client walks the PathExplorerNode rows in table
////   order and adds each to its area only when its WorldLocation2 row exists and has a radius
////   above 1e-5; the number is how many nodes the area held before it.
//// - **The distance** (`0x14056fbe0`): the client sends the claim when the player is within a
////   quarter of the location's radius, height included. The server allows `slack` more, which
////   is this project's guess for the travel the position it holds may lag by.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_explorer_area
import genesis_prime/data/table/path_explorer_node
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/unit/sight
import gleam/dict.{type Dict}
import gleam/list
import gleam/result

/// The smallest radius the client gives a number to.
const smallest_radius = 1.0e-5

/// The share of a location's radius the client requires the player inside.
const radius_share = 4.0

/// The guess: how far past the client's own distance a claim is still counted.
const slack = 5.0

/// One place of an area: its WorldLocation2's world, position and radius.
pub type Node {
  Node(world_id: Int, x: Float, y: Float, z: Float, radius: Float)
}

/// Each area's nodes by number.
type Places =
  Dict(Int, Dict(Int, Node))

const places_key: table_store.DerivedKey(Places) =
  table_store.DerivedKey("PathPlaces")

/// The places as a value the tables' load builds once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: places_key, build: fn(tables) {
    Ok(build(tables))
  })
}

fn build(tables: table_store.Tables) -> Places {
  list.fold(path_explorer_node.all(tables), dict.new(), fn(places: Places, row) {
    case placed(tables:, row:) {
      Error(Nil) -> places
      Ok(node) -> {
        let held =
          dict.get(places, row.path_explorer_area_id)
          |> result.unwrap(dict.new())
        dict.insert(
          places,
          row.path_explorer_area_id,
          dict.insert(held, dict.size(held), node),
        )
      }
    }
  })
}

fn placed(
  tables tables: table_store.Tables,
  row row: path_explorer_node.PathExplorerNode,
) -> Result(Node, Nil) {
  use _ <- result.try(path_explorer_area.get(
    tables:,
    id: path_explorer_node.path_explorer_area_id(row),
  ))
  use location <- result.try(world_location2.get(
    tables:,
    id: path_explorer_node.world_location2_id(row),
  ))
  case location.radius >. smallest_radius {
    True ->
      Ok(Node(
        world_id: location.world_id,
        x: location.position0,
        y: location.position1,
        z: location.position2,
        radius: location.radius,
      ))
    False -> Error(Nil)
  }
}

fn area(
  tables tables: table_store.Tables,
  area_id area_id: Int,
) -> Dict(Int, Node) {
  table_store.derived(tables:, key: places_key)
  |> dict.get(area_id)
  |> result.unwrap(dict.new())
}

/// The node of the area with the number, or an error when the area has none.
pub fn node(
  tables tables: table_store.Tables,
  area_id area_id: Int,
  number number: Int,
) -> Result(Node, Nil) {
  dict.get(area(tables:, area_id:), number)
}

/// How many nodes the area holds.
pub fn count(tables tables: table_store.Tables, area_id area_id: Int) -> Int {
  dict.size(area(tables:, area_id:))
}

/// Whether a character standing at `stand` is at the node.
pub fn within(node node: Node, stand stand: Place) -> Bool {
  let reach = node.radius /. radius_share +. slack
  let at =
    start_place.place(
      world_id: node.world_id,
      world_zone_id: start_place.world_zone_id(stand),
      x: node.x,
      y: node.y,
      z: node.z,
      facing: start_place.unturned,
    )
  node.world_id == start_place.world_id(stand)
  && at
  |> result.map(fn(at) {
    sight.squared_distance(first: at, second: stand) <=. reach *. reach
  })
  |> result.unwrap(False)
}
