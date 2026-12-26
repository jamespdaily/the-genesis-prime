//// The listed house designs on the client's own tables. Expected values come from these places.
//// - HousingPlugItem: the rows of plot types 42 to 45 whose flags lack 2 and whose HousingBuild
////   row exists (`opcode.0x508`); 125 has no build.
//// - HousingResidenceInfo: the row whose places are in the plug's world, with its default door.
//// - `0x1405b2b50` (HouseDoorPlaces): a house's inside and outside places are WorldLocation2
////   rows in the plug world, moved by the difference of two corners, the house plot's
////   WorldSocket bounds and the World's chunk bounds, and in height by the socket's
////   averageHeight less the World's plugAverageHeight, times 0.125004. A corner is the bounds
////   divided by 2048, less 0.5, times 65536.

import genesis_prime/character/residence/house_design.{type Design}
import genesis_prime/data/table/housing_build
import genesis_prime/data/table/housing_plug_item
import genesis_prime/data/table/housing_residence_info
import genesis_prime/data/table/id.{
  HousingBuildId, HousingPlugItemId, HousingResidenceInfoId, WorldId,
  WorldLocation2Id, WorldSocketId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_socket
import genesis_prime/data/world/start_place
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/client_tables
import tools/owned_test
import unitest

/// Each listed plug, its HousingResidenceInfo row and its price in copper.
const designs = [
  #(80, 11, 1),
  #(83, 14, 1),
  #(86, 17, 3_000_000),
  #(291, 27, 3_000_000),
  #(292, 28, 1),
  #(293, 22, 1),
  #(294, 18, 1),
  #(295, 19, 1),
  #(296, 23, 3_000_000),
  #(297, 26, 3_000_000),
  #(298, 20, 3_000_000),
  #(299, 21, 3_000_000),
  #(367, 25, 2500),
  #(530, 32, 3_000_000),
  #(534, 34, 10_000),
  #(543, 35, 10_000),
  #(554, 37, 10_000),
  #(557, 38, 2500),
]

fn corner(bounds: Int) -> Float {
  { int.to_float(bounds) /. 2048.0 -. 0.5 } *. 65_536.0
}

/// The WorldLocation2 row's place as it lies on the house plot.
fn on_the_plot(
  tables tables: table_store.Tables,
  socket socket: world_socket.WorldSocket,
  location location: Int,
) -> #(Float, Float, Float) {
  let assert Ok(row) =
    world_location2.get(tables:, id: WorldLocation2Id(location))
  let assert Ok(plug_world) = world.get(tables:, id: WorldId(row.world_id))
  #(
    row.position0 +. corner(socket.bounds0) -. corner(plug_world.chunk_bounds00),
    row.position1
      +. int.to_float(socket.average_height - plug_world.plug_average_height)
      *. 0.125004,
    row.position2 +. corner(socket.bounds1) -. corner(plug_world.chunk_bounds01),
  )
}

fn socket_1159() -> world_socket.WorldSocket {
  let assert Ok(socket) =
    world_socket.get(
      tables: client_tables.every_table(),
      id: WorldSocketId(1159),
    )
  socket
}

pub fn each_listed_house_design_has_a_build_a_residence_info_a_door_and_two_places_test() {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let listed: List(Design) = house_design.listed(tables:)
  assert list.map(listed, fn(design) {
      let cost = list.fold(design.price_words, 0, int.add)
      #(design.plug_item_id, design.parts.residence_info_id, cost)
    })
    == designs
  let socket = socket_1159()
  // The height of the plot's ground, which a place is inside below by more than 60.
  let ground = -715.0
  list.each(listed, fn(design) {
    let reason = "plug " <> int.to_string(design.plug_item_id)
    let assert Ok(plug) =
      housing_plug_item.get(tables:, id: HousingPlugItemId(design.plug_item_id))
    // The client tests these before it lists the plug and before it sends a placement
    // (`0x1404b72b0`); the server tests none, since every listed plug has none.
    assert [
        plug.prerequisite_id_unlock,
        plug.prerequisite_id00,
        plug.prerequisite_id01,
        plug.prerequisite_id02,
      ]
      == [0, 0, 0, 0]
      as reason
    let assert Ok(_) =
      housing_build.get(tables:, id: HousingBuildId(plug.housing_build_id))
      as reason
    let assert Ok(residence) =
      housing_residence_info.get(
        tables:,
        id: HousingResidenceInfoId(design.parts.residence_info_id),
      )
      as reason
    assert residence.housing_decor_info_id_default_door > 0 as reason
    assert design.parts.door_decor_info_id
      == residence.housing_decor_info_id_default_door
      as reason
    let place = fn(location) { on_the_plot(tables:, socket:, location:) }
    // The places the server's doors stand at are those of the row's two columns.
    let assert Some(doors) = design.doors as reason
    [
      #(doors.outside_column, residence.world_location2_id_outside02),
      #(doors.inside_column, residence.world_location2_id_inside02),
    ]
    |> list.each(fn(column) {
      let #(door, location) = column
      let #(x, y, z) = place(location)
      assert float.loosely_equals(start_place.x(door), x, tolerating: 0.01)
        && float.loosely_equals(start_place.y(door), y, tolerating: 0.01)
        && float.loosely_equals(start_place.z(door), z, tolerating: 0.01)
        as reason
    })
    // One of the row's two places is at the plot's ground and the other far below it. Which
    // column holds which differs: the rows of plugs 296, 298 and 530 have them the other way.
    let assert [#(_, low, _), #(x, high, z)] =
      list.sort(
        [
          place(residence.world_location2_id_outside02),
          place(residence.world_location2_id_inside02),
        ],
        fn(one, other) { float.compare(one.1, other.1) },
      )
    assert high -. ground >. -1.0 && high -. ground <. 7.0 as reason
    assert x >. 1440.0 && x <. 1504.0 && z >. 1408.0 && z <. 1472.0 as reason
    assert low -. ground <. -60.0 as reason
  })
}
