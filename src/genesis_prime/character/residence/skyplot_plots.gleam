//// The plots of the Skyplot property, as the client's 0x04E1 lists them.
////
//// Stub: no plots; the rule comes with the code.

import genesis_prime/data/table/loader/store as table_store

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

/// Why the tables cannot build the plots of a property.
pub type PlotsError {
  NoPlots(property_id: Int)
  HousePlotMissing(property_id: Int)
  PlugMissing(plug_item_id: Int)
  BuildMissing(build_id: Int)
  StageOutsideBuild(build_id: Int, stage: Int, models: Int)
}

/// The plots of this property with the house plot at this build stage, or why the tables
/// cannot build them.
pub fn plots_of(
  tables _tables: table_store.Tables,
  property_id _property_id: Int,
  house_stage _house_stage: Int,
) -> Result(List(Plot), PlotsError) {
  Ok([])
}

/// The plots as the tables' load builds them once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: plots_key, build: fn(_tables) { Ok([]) })
}

const plots_key: table_store.DerivedKey(List(Plot)) =
  table_store.DerivedKey("SkyplotPlots")

/// The plots the load built.
pub fn plots(tables tables: table_store.Tables) -> List(Plot) {
  table_store.derived(tables:, key: plots_key)
}
