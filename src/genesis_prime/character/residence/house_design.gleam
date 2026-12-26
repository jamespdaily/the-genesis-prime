//// The plugs that stand on the house plot: the designs a home owner can buy and the
//// Construction Yard, each with what the client needs to stand it.
////
//// ```
//// load: HousingPlugItem rows of a house plot's types, not hidden, with a HousingBuild row
////   ─▶ the plug's World at the property's facing
////   ─▶ the one HousingResidenceInfo row whose inside place is in that World: the house's parts
////   ─▶ the money its HousingContributionInfo rows ask
////   ─▶ the plug's foundation prop: the frame its decor is reported in
////   ─▶ the two places of its doors, moved to the house plot, and the door's unit
//// ```
////
//// - The house plot takes the plug types 42 to 45; the client hides a plug with flag 2, and
////   stands none with no HousingBuild row (`opcode.0x508`, `0x1405a9a00`).
//// - A house's inside and outside places are WorldLocation2 rows in its plug's World
////   (`0x1405b2b50`), which ties each plug to its HousingResidenceInfo row. The client moves a
////   row's place to the house plot by the plot's and the plug World's bounds, and so does the
////   load. A column's name is not a side: in three designs the Outside column is the place down
////   inside the house.
//// - The unit of a door is the creature the door's HousingDecorInfo names as its active prop
////   (`0x1405b2450`).
//// - A price is a money cost (HousingContributionInfo of type 1); a house plug asks no other.
//// - On the house plot the client measures a decor from the foundation prop of the standing
////   plug's own map (`plug.foundation_prop`). Only plug 531's was seen on a real client.
//// - A design the tables or the frames cannot complete fails the load.

import genesis_prime/character/residence/skyplot_plots
import genesis_prime/character/residence/skyplot_property
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_info
import genesis_prime/data/table/housing_build
import genesis_prime/data/table/housing_contribution_info
import genesis_prime/data/table/housing_decor_info
import genesis_prime/data/table/housing_plug_item.{type HousingPlugItem}
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/housing_residence_info.{
  type HousingResidenceInfo,
}
import genesis_prime/data/table/id.{
  type Creature2Id, Creature2DisplayInfoId, Creature2Id, HousingBuildId,
  HousingContributionInfoId, HousingDecorInfoId, HousingPlugItemId,
  HousingPropertyInfoId, WorldId, WorldLocation2Id, WorldSocketId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_socket.{type WorldSocket}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{type HeldResidence}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type Plug, Plug}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// Which way a design's foundation prop is turned about y.
pub type Turn {
  QuarterTurn
  Unturned
}

/// Where a design's foundation prop stands, and how it is turned.
pub type PropFrame {
  PropFrame(x: Float, y: Float, z: Float, turn: Turn)
}

/// The five values of the residence record that build a house, all 0 for the Construction Yard.
pub type Parts {
  Parts(
    residence_info_id: Int,
    wallpaper_info_id: Int,
    entryway_decor_info_id: Int,
    roof_decor_info_id: Int,
    door_decor_info_id: Int,
  )
}

/// The two doors of a house: the creature of their units, its hit radius, and the place of
/// each column of the HousingResidenceInfo row, on the house plot.
pub type Doors {
  Doors(
    creature_id: Creature2Id,
    hit_radius: Float,
    outside_column: Place,
    inside_column: Place,
  )
}

/// One plug that stands on the house plot: its World, the money each of its five contributions
/// asks, its parts, its frame and its doors, none for the Construction Yard.
pub type Design {
  Design(
    plug_item_id: Int,
    world_id: Int,
    price_words: List(Int),
    parts: Parts,
    frame: PropFrame,
    doors: Option(Doors),
  )
}

/// HousingPlugItem.housingPlotTypeId of the plugs a house plot takes.
const house_plot_types = [42, 43, 44, 45]

/// The HousingPlugItem.flags bit of a plug the client does not list.
const hidden_flag = 2

/// HousingContributionInfo.housingContributionTypeId of a cost in money.
const money_contribution = 1

type Designs {
  Designs(listed: List(Design), yard: Design, facing: Int)
}

/// Why the tables and the frames cannot complete a design.
pub type DesignError {
  NoFrame(plug_item_id: Int)
  NoContribution(contribution_id: Int)
  NotMoney(contribution_id: Int)
  NotOneResidence(plug_item_id: Int, found: Int)
  NoYard(plug_item_id: Int)
  NoProperty(property_id: Int)
  NoPlotSocket(socket_id: Int)
  NoDoorPlace(location_id: Int)
  NoDoorUnit(decor_info_id: Int)
}

/// The words of a load failure.
fn describe(error: DesignError) -> String {
  let plug = fn(id) { "HousingPlugItem " <> int.to_string(id) }
  let contribution = fn(id) { "HousingContributionInfo " <> int.to_string(id) }
  case error {
    NoFrame(plug_item_id:) -> plug(plug_item_id) <> " has no frame"
    NoContribution(contribution_id:) ->
      "no " <> contribution(contribution_id) <> " row"
    NotMoney(contribution_id:) ->
      contribution(contribution_id)
      <> " asks no money, which no house is sold for"
    NotOneResidence(plug_item_id:, found:) ->
      plug(plug_item_id)
      <> ": "
      <> int.to_string(found)
      <> " HousingResidenceInfo rows have their inside place in its World, not 1"
    NoYard(plug_item_id:) -> "no " <> plug(plug_item_id) <> " row, the yard"
    NoProperty(property_id:) ->
      "no HousingPropertyInfo row " <> int.to_string(property_id)
    NoPlotSocket(socket_id:) ->
      "no WorldSocket row " <> int.to_string(socket_id) <> ", the house plot's"
    NoDoorPlace(location_id:) ->
      "no WorldLocation2 row "
      <> int.to_string(location_id)
      <> " with a World, a door's place"
    NoDoorUnit(decor_info_id:) ->
      "HousingDecorInfo "
      <> int.to_string(decor_info_id)
      <> ", a house's door, names no creature with a display for its unit"
  }
}

/// Each plug's foundation prop as its own map places it, on the house plot
/// (`plug.foundation_prop`).
fn frame_of(plug_item_id plug_item_id: Int) -> Result(PropFrame, DesignError) {
  let turned = fn(x, y, z) { Ok(PropFrame(x:, y:, z:, turn: QuarterTurn)) }
  let unturned = fn(x, y, z) { Ok(PropFrame(x:, y:, z:, turn: Unturned)) }
  case plug_item_id {
    80 -> turned(1470.762, -715.271, 1438.971)
    83 -> turned(1471.342, -715.081, 1443.496)
    86 -> turned(1470.219, -715.081, 1441.809)
    291 -> turned(1469.281, -715.084, 1431.482)
    292 -> turned(1469.977, -714.198, 1442.105)
    293 -> turned(1471.324, -714.195, 1440.941)
    294 -> turned(1471.26, -714.413, 1440.607)
    295 -> turned(1468.502, -715.43, 1444.227)
    296 -> turned(1471.502, -715.164, 1442.586)
    297 -> turned(1472.301, -715.075, 1442.957)
    298 -> turned(1469.631, -714.008, 1439.547)
    299 -> turned(1471.965, -714.127, 1440.242)
    367 | 557 -> turned(1480.25, -715.389, 1439.844)
    530 -> unturned(1471.943, -716.265, 1440.0)
    531 -> turned(1471.994, -715.834, 1440.0)
    534 -> unturned(1471.945, -705.321, 1438.375)
    543 -> turned(1471.994, -715.634, 1440.01)
    554 -> turned(1471.879, -714.709, 1440.141)
    _ -> Error(NoFrame(plug_item_id:))
  }
}

/// Whether the client lists the plug for the house plot.
fn offered(tables: table_store.Tables, plug: HousingPlugItem) -> Bool {
  list.contains(house_plot_types, plug.housing_plot_type_id)
  && int.bitwise_and(plug.flags, hidden_flag) == 0
  && result.is_ok(housing_build.get(
    tables:,
    id: HousingBuildId(plug.housing_build_id),
  ))
}

/// The money one contribution of a plug asks, 0 for none.
fn price_word(
  tables tables: table_store.Tables,
  contribution_id contribution_id: Int,
) -> Result(Int, DesignError) {
  use <- bool.guard(when: contribution_id == 0, return: Ok(0))
  use row <- result.try(
    housing_contribution_info.get(
      tables:,
      id: HousingContributionInfoId(contribution_id),
    )
    |> result.replace_error(NoContribution(contribution_id:)),
  )
  case row.housing_contribution_type_id == money_contribution {
    True -> Ok(row.contribution_point_requirement)
    False -> Error(NotMoney(contribution_id:))
  }
}

/// Whether the residence row's inside place at the facing is in the World.
fn inside_world(
  tables tables: table_store.Tables,
  row row: HousingResidenceInfo,
  facing facing: Int,
  world_id world_id: Int,
) -> Bool {
  let location =
    skyplot_plots.at_facing(
      facing:,
      first: row.world_location2_id_inside00,
      second: row.world_location2_id_inside01,
      third: row.world_location2_id_inside02,
      last: row.world_location2_id_inside03,
    )
  world_location2.get(tables:, id: WorldLocation2Id(location))
  |> result.map(fn(place) { place.world_id })
  == Ok(world_id)
}

/// A corner of a WorldSocket's or a World's bounds in the world (`0x1405b2b50`).
fn corner(bounds: Int) -> Float {
  { int.to_float(bounds) /. 2048.0 -. 0.5 } *. 65_536.0
}

/// The WorldLocation2 row's place as it lies on the house plot (`0x1405b2b50`): in the plot's
/// world and area, facing as the row does.
fn on_the_plot(
  tables tables: table_store.Tables,
  socket socket: WorldSocket,
  location_id location_id: Int,
) -> Result(Place, DesignError) {
  let missing = NoDoorPlace(location_id:)
  use row <- result.try(
    world_location2.get(tables:, id: WorldLocation2Id(location_id))
    |> result.replace_error(missing),
  )
  use plug_world <- result.try(
    world.get(tables:, id: WorldId(row.world_id))
    |> result.replace_error(missing),
  )
  use place <- result.map(
    start_place.of_row(row:) |> result.replace_error(missing),
  )
  let height =
    int.to_float(socket.average_height - plug_world.plug_average_height)
    *. 0.125004
  skyplot_property.skyplot(tables:).entry
  |> start_place.moved(
    x: row.position0
      +. corner(socket.bounds0)
      -. corner(plug_world.chunk_bounds00),
    y: row.position1 +. height,
    z: row.position2
      +. corner(socket.bounds1)
      -. corner(plug_world.chunk_bounds01),
  )
  |> start_place.turned(start_place.facing(place))
}

/// The doors of the house of a residence row, at the facing.
fn doors_of(
  tables tables: table_store.Tables,
  looks looks: spawn.Looks,
  residence residence: HousingResidenceInfo,
  facing facing: Int,
) -> Result(Doors, DesignError) {
  let decor_info_id = residence.housing_decor_info_id_default_door
  use #(creature_id, radius) <- result.try(
    {
      use decor <- result.try(housing_decor_info.get(
        tables:,
        id: HousingDecorInfoId(decor_info_id),
      ))
      let creature_id = Creature2Id(decor.creature2_id_active_prop)
      use creature <- result.try(creature2.get(tables:, id: creature_id))
      use display_id <- result.try(spawn.first_display(
        looks:,
        group: creature.creature2_display_group_id,
      ))
      use display <- result.map(creature2_display_info.get(
        tables,
        Creature2DisplayInfoId(display_id),
      ))
      #(creature_id, hit_radius.of_creature(display:))
    }
    |> result.replace_error(NoDoorUnit(decor_info_id:)),
  )
  let socket_id = skyplot_plots.house_socket(tables:)
  use socket <- result.try(
    world_socket.get(tables:, id: WorldSocketId(socket_id))
    |> result.replace_error(NoPlotSocket(socket_id:)),
  )
  let place = fn(first, second, third, last) {
    let location_id =
      skyplot_plots.at_facing(facing:, first:, second:, third:, last:)
    on_the_plot(tables:, socket:, location_id:)
  }
  use outside_column <- result.try(place(
    residence.world_location2_id_outside00,
    residence.world_location2_id_outside01,
    residence.world_location2_id_outside02,
    residence.world_location2_id_outside03,
  ))
  use inside_column <- result.map(place(
    residence.world_location2_id_inside00,
    residence.world_location2_id_inside01,
    residence.world_location2_id_inside02,
    residence.world_location2_id_inside03,
  ))
  Doors(creature_id:, hit_radius: radius, outside_column:, inside_column:)
}

fn house_of(
  tables tables: table_store.Tables,
  looks looks: spawn.Looks,
  plug plug: HousingPlugItem,
  facing facing: Int,
) -> Result(Design, DesignError) {
  let world_id = skyplot_plots.plug_world(plug:, facing:)
  use residence <- result.try(
    case
      list.filter(housing_residence_info.all(tables), fn(row) {
        inside_world(tables:, row:, facing:, world_id:)
      })
    {
      [one] -> Ok(one)
      found ->
        Error(NotOneResidence(plug_item_id: plug.id, found: list.length(found)))
    },
  )
  use price_words <- result.try(
    list.try_map(
      [
        plug.housing_contribution_info_id00,
        plug.housing_contribution_info_id01,
        plug.housing_contribution_info_id02,
        plug.housing_contribution_info_id03,
        plug.housing_contribution_info_id04,
      ],
      fn(contribution_id) { price_word(tables:, contribution_id:) },
    ),
  )
  use frame <- result.try(frame_of(plug_item_id: plug.id))
  use doors <- result.map(doors_of(tables:, looks:, residence:, facing:))
  Design(
    plug_item_id: plug.id,
    world_id:,
    price_words:,
    parts: Parts(
      residence_info_id: residence.id,
      wallpaper_info_id: residence.housing_wallpaper_info_id_default,
      entryway_decor_info_id: residence.housing_decor_info_id_default_entryway,
      roof_decor_info_id: residence.housing_decor_info_id_default_roof,
      door_decor_info_id: residence.housing_decor_info_id_default_door,
    ),
    frame:,
    doors: Some(doors),
  )
}

/// The Construction Yard: the house plot's plug while none is stored.
fn yard_of(
  tables tables: table_store.Tables,
  facing facing: Int,
) -> Result(Design, DesignError) {
  let id = skyplot_plots.house_plug_item_id
  use plug <- result.try(
    housing_plug_item.get(tables:, id: HousingPlugItemId(id))
    |> result.replace_error(NoYard(plug_item_id: id)),
  )
  use frame <- result.map(frame_of(plug_item_id: id))
  Design(
    plug_item_id: id,
    world_id: skyplot_plots.plug_world(plug:, facing:),
    price_words: [0, 0, 0, 0, 0],
    parts: Parts(0, 0, 0, 0, 0),
    frame:,
    doors: None,
  )
}

fn designs_of(tables: table_store.Tables) -> Result(Designs, DesignError) {
  let property_id = skyplot_property.skyplot(tables:).property_id
  use property <- result.try(
    housing_property_info.get(tables:, id: HousingPropertyInfoId(property_id))
    |> result.replace_error(NoProperty(property_id:)),
  )
  let facing = property.housing_facing_enum
  let looks = spawn.looks(tables:)
  use listed <- result.try(
    housing_plug_item.all(tables)
    |> list.filter(offered(tables, _))
    |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
    |> list.try_map(fn(plug) { house_of(tables:, looks:, plug:, facing:) }),
  )
  use yard <- result.map(yard_of(tables:, facing:))
  Designs(listed:, yard:, facing:)
}

/// The designs as the tables' load builds them once, after the Skyplot property.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: designs_key, build: fn(tables) {
    designs_of(tables) |> result.map_error(describe)
  })
}

const designs_key: table_store.DerivedKey(Designs) =
  table_store.DerivedKey("HouseDesigns")

/// The designs a home owner can buy, in plug id order.
pub fn listed(tables tables: table_store.Tables) -> List(Design) {
  table_store.derived(tables:, key: designs_key).listed
}

/// The way a house faces: the property's `housingFacingEnum`.
pub fn facing(tables tables: table_store.Tables) -> Int {
  table_store.derived(tables:, key: designs_key).facing
}

/// The listed design of the plug.
pub fn find(
  tables tables: table_store.Tables,
  plug_item_id plug_item_id: Int,
) -> Result(Design, Nil) {
  list.find(listed(tables:), fn(design) { design.plug_item_id == plug_item_id })
}

/// The design that stands on the residence's house plot: its stored plug's, the Construction
/// Yard for none. A stored plug is a listed one, since the server stores no other.
pub fn standing(
  tables tables: table_store.Tables,
  residence residence: HeldResidence,
) -> Design {
  case store.house_plug(residence:) {
    None -> table_store.derived(tables:, key: designs_key).yard
    Some(plug_item_id) ->
      case find(tables:, plug_item_id:) {
        Ok(design) -> design
        Error(Nil) -> panic as "the server stores only a listed design's plug"
      }
  }
}

/// The building of a design: the house plot's WorldSocket and the design's World.
pub fn building(
  tables tables: table_store.Tables,
  design design: Design,
) -> Plug {
  Plug(
    world_socket_id: skyplot_plots.house_socket(tables:),
    world_id: design.world_id,
  )
}
