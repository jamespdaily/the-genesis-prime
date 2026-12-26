//// The plots of the Skyplot property, as the client's 0x04E1 lists them.
////
//// ```
//// load: the Skyplot property ─▶ its HousingPlotInfo rows by plot index
////       ─▶ the first (index 0) is the house plot: plug 531, its HousingPlugItem and HousingBuild rows
////       ─▶ the other rows are empty plots (plug 0)
//// ```
////
//// - The client allocates the plots in message order and takes the first as the residence's house
////   plot (`0x1404baf60`, `0x1405ada30`). `0x1405b19b0` (HousingResidencesReady) needs that first
////   plot at state 4 or 5 and every plot at 0, 4 or 5, so the loading screen ends.
//// - `0x1405a9a00` (SetPlotBuildState) leaves a plot at state 0 unless its plug has a
////   HousingPlugItem row and that row's HousingBuild row exists; with both, a message state of 4
////   gives 4 (then 5) and any state else gives 3, which fails the readiness. The stage indexes the
////   build's eight model entries (`build + 0x44 + stage * 4`), so a stage outside them reads past
////   the array.
//// - The house plot's building is a unit of type 15 (Plug): the client loads the plug's world,
////   and then the plot's decor, only from it (`opcode.0x262.plug`, `0x1403dc9f0`).
//// - A table that cannot build the plots fails the load, as every game table row the server
////   reads does.

import genesis_prime/character/residence/skyplot_property
import genesis_prime/data/table/housing_build.{type HousingBuild}
import genesis_prime/data/table/housing_plot_info
import genesis_prime/data/table/housing_plug_item.{type HousingPlugItem}
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/id.{
  HousingBuildId, HousingPlotInfoId, HousingPlugItemId, HousingPropertyInfoId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/static_object.{type Plug, Plug}
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// One plot of the property: its index, HousingPlotInfo row, plug and build.
pub type Plot {
  Plot(
    plot_info_id: Int,
    index: Int,
    plug_item_id: Int,
    build_state: Int,
    build_stage: Int,
  )
}

/// The plug of a house plot with no house, the Construction Yard: HousingPlugItem 531, whose
/// HousingBuild is 3 ("Private 2x2 Generic"). It is bezgelor's choice for a new house plot, a
/// marked source.
pub const house_plug_item_id = 531

/// The build state the house plot is sent in: the client's SetPlotBuildState makes a message
/// state of 4 the plot's state 4 and refreshes it to 5 (`0x1405a9a00`).
const house_build_state = 4

/// The build stage the house plot is sent in: the first model entry, this project's marked
/// guess.
const house_build_stage = 0

/// Why the tables cannot build the plots of a property.
pub type PlotsError {
  NoPlots(property_id: Int)
  HousePlotMissing(property_id: Int, first_index: Int)
  PlugMissing(plug_item_id: Int)
  BuildMissing(plug_item_id: Int, build_id: Int)
  StageOutsideBuild(build_id: Int, stage: Int, models: Int)
  PropertyMissing(property_id: Int)
}

/// The words of a load failure.
fn describe(error: PlotsError) -> String {
  case error {
    NoPlots(property_id:) ->
      "no HousingPlotInfo row of HousingPropertyInfo "
      <> int.to_string(property_id)
    HousePlotMissing(property_id:, first_index:) ->
      "HousingPropertyInfo "
      <> int.to_string(property_id)
      <> " has no plot of index 0, the house plot; its first is index "
      <> int.to_string(first_index)
    PlugMissing(plug_item_id:) ->
      "no HousingPlugItem row "
      <> int.to_string(plug_item_id)
      <> ", the house plug"
    BuildMissing(plug_item_id:, build_id:) ->
      "no HousingBuild row "
      <> int.to_string(build_id)
      <> ", the build of HousingPlugItem "
      <> int.to_string(plug_item_id)
    StageOutsideBuild(build_id:, stage:, models:) ->
      "stage "
      <> int.to_string(stage)
      <> " is outside the "
      <> int.to_string(models)
      <> " model entries of HousingBuild "
      <> int.to_string(build_id)
    PropertyMissing(property_id:) ->
      "no HousingPropertyInfo row " <> int.to_string(property_id)
  }
}

/// The model entries of a build: the eight columns modelSequenceId00 to 07 that a stage
/// indexes.
fn model_entries(build build: HousingBuild) -> List(Int) {
  [
    build.model_sequence_id00,
    build.model_sequence_id01,
    build.model_sequence_id02,
    build.model_sequence_id03,
    build.model_sequence_id04,
    build.model_sequence_id05,
    build.model_sequence_id06,
    build.model_sequence_id07,
  ]
}

/// The plots of this property with the house plot at this build stage, in plot index order, or
/// why the tables cannot build them. The house plot is the one of index 0, sent first.
pub fn plots_of(
  tables tables: table_store.Tables,
  property_id property_id: Int,
  house_stage house_stage: Int,
) -> Result(List(Plot), PlotsError) {
  let rows =
    housing_plot_info.all(tables)
    |> list.filter(fn(row) { row.housing_property_info_id == property_id })
    |> list.sort(fn(a, b) {
      int.compare(a.housing_property_plot_index, b.housing_property_plot_index)
    })
  use #(house, others) <- result.try(case rows {
    [] -> Error(NoPlots(property_id:))
    [first, ..others] if first.housing_property_plot_index == 0 ->
      Ok(#(first, others))
    [first, ..] ->
      Error(HousePlotMissing(
        property_id:,
        first_index: first.housing_property_plot_index,
      ))
  })
  use plug <- result.try(
    housing_plug_item.get(tables:, id: HousingPlugItemId(house_plug_item_id))
    |> result.replace_error(PlugMissing(plug_item_id: house_plug_item_id)),
  )
  use build <- result.try(
    housing_build.get(tables:, id: HousingBuildId(plug.housing_build_id))
    |> result.replace_error(BuildMissing(
      plug_item_id: house_plug_item_id,
      build_id: plug.housing_build_id,
    )),
  )
  let models = list.length(model_entries(build:))
  use <- bool.guard(
    when: house_stage < 0 || house_stage >= models,
    return: Error(StageOutsideBuild(
      build_id: build.id,
      stage: house_stage,
      models:,
    )),
  )
  let empty = fn(row: housing_plot_info.HousingPlotInfo) {
    Plot(
      plot_info_id: row.id,
      index: row.housing_property_plot_index,
      plug_item_id: 0,
      build_state: 0,
      build_stage: 0,
    )
  }
  Ok([
    Plot(
      plot_info_id: house.id,
      index: house.housing_property_plot_index,
      plug_item_id: house_plug_item_id,
      build_state: house_build_state,
      build_stage: house_stage,
    ),
    ..list.map(others, empty)
  ])
}

/// The plug of the house plot's building: the plot's WorldSocket, and the plug's World at the
/// property's facing, which is the way the house faces
/// (`HousingPropertyInfo.housingFacingEnum`); or why the tables cannot give them.
pub fn building_of(
  tables tables: table_store.Tables,
  property_id property_id: Int,
) -> Result(Plug, PlotsError) {
  use plots <- result.try(plots_of(
    tables:,
    property_id:,
    house_stage: house_build_stage,
  ))
  use house <- result.try(
    list.first(plots) |> result.replace_error(NoPlots(property_id:)),
  )
  use info <- result.try(
    housing_plot_info.get(tables:, id: HousingPlotInfoId(house.plot_info_id))
    |> result.replace_error(NoPlots(property_id:)),
  )
  use plug <- result.try(
    housing_plug_item.get(tables:, id: HousingPlugItemId(house.plug_item_id))
    |> result.replace_error(PlugMissing(plug_item_id: house.plug_item_id)),
  )
  use property <- result.map(
    housing_property_info.get(tables:, id: HousingPropertyInfoId(property_id))
    |> result.replace_error(PropertyMissing(property_id:)),
  )
  Plug(
    world_socket_id: info.world_socket_id,
    world_id: plug_world(plug:, facing: property.housing_facing_enum),
  )
}

/// The World of a plug at a facing.
pub fn plug_world(plug plug: HousingPlugItem, facing facing: Int) -> Int {
  at_facing(
    facing:,
    first: plug.world_id_plug00,
    second: plug.world_id_plug01,
    third: plug.world_id_plug02,
    last: plug.world_id_plug03,
  )
}

/// The one of a row's four facing columns for the facing: the client takes the last for any
/// other value.
pub fn at_facing(
  facing facing: Int,
  first first: Int,
  second second: Int,
  third third: Int,
  last last: Int,
) -> Int {
  case facing {
    0 -> first
    1 -> second
    2 -> third
    _ -> last
  }
}

/// The house plot's building as the tables' load builds it once.
pub fn building_derivation() -> table_store.Derivation {
  table_store.derivation(key: building_key, build: fn(tables) {
    building_of(
      tables:,
      property_id: skyplot_property.skyplot(tables:).property_id,
    )
    |> result.map_error(describe)
  })
}

const building_key: table_store.DerivedKey(Plug) =
  table_store.DerivedKey("SkyplotHouseBuilding")

/// The house plot's building the load built.
pub fn building(tables tables: table_store.Tables) -> Plug {
  table_store.derived(tables:, key: building_key)
}

/// The plots as the tables' load builds them once, from the Skyplot property the load found.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: plots_key, build: fn(tables) {
    plots_of(
      tables:,
      property_id: skyplot_property.skyplot(tables:).property_id,
      house_stage: house_build_stage,
    )
    |> result.map_error(describe)
  })
}

const plots_key: table_store.DerivedKey(List(Plot)) =
  table_store.DerivedKey("SkyplotPlots")

/// The plots the load built.
pub fn plots(tables tables: table_store.Tables) -> List(Plot) {
  table_store.derived(tables:, key: plots_key)
}
