//// The places of the Explorer's and Settler's path missions (genesis_prime/character/path_place),
//// pure reads of the client's own rows. Expected values come from these places.
//// - `0x140720cc0`: each PathExplorerNode row, in table order, joins its area only when its
////   WorldLocation2 row exists and has a radius above 1e-5; its number is how many nodes the
////   area held before it.
//// - `0x14056fbe0`: the client sends the claim when the distance, height included, is within a
////   quarter of the WorldLocation2 radius. The 5 units more are the server's guess.
//// - The rows: PathExplorerNode 554, 555 and 1053 are area 261 (Explorer mission 2203, type 3)
////   at WorldLocation2 32622, 42396 and 33870; 400, 401 and 402 are area 217 (Settler mission
////   1824, type 27) at 25718 to 25720; 61 is area 37 (mission 35, type 15) at 8912.

import genesis_prime/character/path_place.{type Node, Node}
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place
import gleam/list
import support/fixture_tables
import support/planted_table.{Float}
import tools/owned_test

/// The node the WorldLocation2 row `location` makes.
fn node_at(tables tables: table_store.Tables, location location: Int) -> Node {
  let assert Ok(row) =
    world_location2.get(tables:, id: WorldLocation2Id(location))
    as "the fixture holds the location"
  Node(
    world_id: row.world_id,
    x: row.position0,
    y: row.position1,
    z: row.position2,
    radius: row.radius,
  )
}

/// The area holds the nodes at these locations, numbered from 0 in this order, and no more.
fn holds(
  tables tables: table_store.Tables,
  area area: Int,
  locations locations: List(Int),
  because because: String,
) -> Nil {
  assert path_place.count(tables:, area_id: area) == list.length(locations)
    as because
  list.index_map(locations, fn(location, number) {
    assert path_place.node(tables:, area_id: area, number:)
      == Ok(node_at(tables:, location:))
      as because
  })
  assert path_place.node(tables:, area_id: area, number: list.length(locations))
    == Error(Nil)
    as because
}

pub fn a_node_is_numbered_by_its_place_in_its_area_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  holds(
    tables:,
    area: 261,
    locations: [32_622, 42_396, 33_870],
    because: "Vista: the nodes of mission 2203 by row order",
  )
  holds(
    tables:,
    area: 217,
    locations: [25_718, 25_719, 25_720],
    because: "Area: the caches of mission 1824 by row order",
  )
  holds(
    tables:,
    area: 37,
    locations: [8912],
    because: "Scout: the one place of mission 35",
  )
  // No client row holds a node with no radius, so the second vista's location is given none.
  use tables <- fixture_tables.changed(
    table: "WorldLocation2",
    id: 42_396,
    with: [#("radius", Float(0.0))],
  )
  holds(
    tables:,
    area: 261,
    locations: [32_622, 33_870],
    because: "a node whose location has no radius takes no number",
  )
}

pub fn a_place_counts_at_the_clients_edge_test() -> Nil {
  use <- owned_test.run(60_000)
  let node = node_at(tables: fixture_tables.shared(), location: 8912)
  let quarter = node.radius /. 4.0
  let at = fn(world, dx, dy) {
    let assert Ok(stand) =
      start_place.place(
        world_id: world,
        world_zone_id: 949,
        x: node.x +. dx,
        y: node.y +. dy,
        z: node.z,
        facing: start_place.unturned,
      )
      as "a world above 0"
    stand
  }
  list.each(
    [
      #(at(426, 1.0, 0.0), True, "inside a quarter of the radius"),
      #(at(426, quarter, 0.0), True, "at a quarter of the radius"),
      #(at(426, quarter +. 4.9, 0.0), True, "inside the 5 units of slack"),
      #(at(426, quarter +. 5.1, 0.0), False, "past the slack"),
      #(at(426, 0.0, quarter +. 5.1), False, "height counts"),
      #(at(426, 6.0, 6.0), False, "6 along and 6 up is 8.5 away"),
      #(at(51, 0.0, 0.0), False, "the same numbers in another world"),
    ],
    fn(row) {
      let #(stand, within, because) = row
      assert path_place.within(node:, stand:) == within as because
    },
  )
}
