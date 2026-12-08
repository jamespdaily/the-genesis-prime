//// The plots of the Skyplot property as the client's 0x04E1 lists them
//// (`genesis_prime/character/residence/skyplot_plots`). Expected values come from these places.
//// - HousingPlotInfo 165 to 170 and 554 are the seven plots of HousingPropertyInfo 35, with
////   housingPropertyPlotIndex 0 to 6 (`table_rows -- HousingPlotInfo`), through the fixture's
////   rows (`roots.tsv`).
//// - `0x1404baf60`, `0x1405ada30`: the client allocates the plots in message order and takes the
////   first as the residence's house plot; `0x1405b19b0` (HousingResidencesReady) needs that
////   first plot at state 4 or 5.
//// - `0x1405a9a00` (SetPlotBuildState): a plot's state is 0 unless its plug has a HousingPlugItem
////   row and that row's HousingBuild row exists; with both, a message state of 4 gives 4 or 5.
////   The stage indexes the HousingBuild row's model array (`build + 0x44 + stage * 4`), which
////   holds the eight columns modelSequenceId00 to 07.
//// - `HousingPlugItem.531`: plug 531 has housingBuildId 3 (HousingBuild 3, `Private 2x2
////   Generic`); it is bezgelor's choice for a new house plot, a marked source (the issue's
////   decision), and the stage is 0, the first model entry.
//// - CLAUDE.md: a table row the server reads and the client holds is required, so a load whose
////   tables cannot build the property fails.

import character/world_entry_support as support
import genesis_prime/character/residence/skyplot_plots
import genesis_prime/data/message/housing_plot.{type HousingPlot}
import genesis_prime/data/table/housing_build.{type HousingBuild}
import genesis_prime/data/table/housing_plot_info
import genesis_prime/data/table/housing_plug_item
import genesis_prime/data/table/id.{
  HousingBuildId, HousingPlotInfoId, HousingPlugItemId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/platform/store/store as platform_store
import gleam/list
import gleam/option.{Some}
import gleam/result
import support/character_tables
import support/fixture_tables.{type Rows}
import tools/owned_test

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

/// The plug of the house plot.
const house_plug = 531

/// The plots of the entry of a character that holds a residence in the Skyplot, as 0x04E1
/// lists them.
fn sent_plots() -> List(HousingPlot) {
  let #(effects, _, _) =
    support.entry_residing(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      place: support.skyplot_place(),
      residence: Some(store_residence()),
      realm_id: 1,
    )
  let assert [message] =
    support.housing_plots_of(frames: support.frames_of(effects:))
    as "the entry sends one 0x04E1"
  message.plots
}

fn store_residence() -> platform_store.HeldResidence {
  platform_store.HeldResidence(
    residence_id: 5,
    housing_property_info_id: the_property,
  )
}

pub fn the_0x4e1_message_lists_the_seven_plots_of_the_property_in_index_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let plots = sent_plots()
  assert list.map(plots, fn(plot) { plot.plot_info_id })
    == [165, 166, 167, 168, 169, 170, 554]
    as "HousingPlotInfo: the seven rows of property 35, in the order of their plot index"
  assert list.map(plots, fn(plot) { plot.index }) == [0, 1, 2, 3, 4, 5, 6]
    as "0x1405ada30: the client's plot index is the message's, and the table's indexes are 0 to 6"
  list.each(plots, fn(plot) {
    let assert Ok(row) =
      housing_plot_info.get(tables:, id: HousingPlotInfoId(plot.plot_info_id))
      as "the client's HousingPlotInfo holds the row"
    assert row.housing_property_info_id == the_property
      as "the plot is a plot of property 35"
    assert row.housing_property_plot_index == plot.index
      as "HousingPlotInfo's housingPropertyPlotIndex is the message's index"
  })
  let property_rows =
    list.filter(housing_plot_info.all(tables), fn(row) {
      row.housing_property_info_id == the_property
    })
  assert list.map(property_rows, fn(row) { row.id })
    == list.map(plots, fn(plot) { plot.plot_info_id })
    as "and they are all the rows property 35 has"
  let #(effects, _, _) =
    support.entry_residing(
      tables:,
      character: support.character(class: 4, faction: 166, level: 3),
      place: support.skyplot_place(),
      residence: Some(store_residence()),
      realm_id: 9,
    )
  let frames = support.frames_of(effects:)
  let assert [residences] = support.housing_residences_of(frames:)
    as "one 0x04DF"
  let assert [record] = residences.residences as "with one record"
  let assert [message] = support.housing_plots_of(frames:) as "one 0x04E1"
  assert message.residence_id == record.residence_id
    && message.realm == record.realm
    as "0x1404baf60: the client finds the residence of a 0x04E1 by realm and id, so they are the 0x04DF's"
}

pub fn the_house_plot_is_sent_built_with_plug_531_state_4_and_a_stage_inside_its_build_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert [house, ..] = sent_plots() as "the entry sends the plots"
  assert house.plot_info_id == 165
    as "the house plot is the first, plot index 0"
  assert house.plug_item_id == house_plug
    as "HousingPlugItem.531: bezgelor's plug for a new house plot, a marked source"
  assert house.build_state == 4
    as "0x1405a9a00: a message state of 4 makes the house plot state 4, the refresh then 5, which 0x1405b19b0 accepts"
  let assert Ok(plug) =
    housing_plug_item.get(tables:, id: HousingPlugItemId(house_plug))
    as "the client's HousingPlugItem holds row 531"
  let assert Ok(build) =
    housing_build.get(tables:, id: HousingBuildId(plug.housing_build_id))
    as "0x1405a9a00: the plug's HousingBuild row exists, or the plot stays at state 0"
  assert house.build_stage >= 0
    && house.build_stage < list.length(model_entries(build:))
    as "0x1405a9a00: the stage indexes the build's eight model entries"
  assert house.build_stage == 0
    as "the issue's decision: stage 0, the first model entry"
}

pub fn the_other_six_plots_are_sent_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert [_, ..others] = sent_plots() as "the entry sends the plots"
  assert list.map(others, fn(plot) { plot.plot_info_id })
    == [166, 167, 168, 169, 170, 554]
    as "the six plots after the house plot"
  list.each(others, fn(plot) {
    assert plot.plug_item_id == 0
      as "HousingLandscape.emptyPlot: a plot with no plug is empty"
    assert plot.build_state == 0
      as "0x1405a9a00: a plot with plug 0 stays at state 0, which 0x1405b19b0 accepts"
  })
}

/// The model entries of a build, the eight columns modelSequenceId00 to 07 that a stage
/// indexes (`0x1405a9a00`: `build + 0x44 + stage * 4`).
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

/// The rows without these rows of the table.
fn without(rows rows: Rows, table table: String, ids ids: List(Int)) -> Rows {
  let assert Ok(rows) =
    list.try_fold(ids, rows, fn(rows, id) {
      fixture_tables.remove(rows:, table:, id:)
    })
    as "the fixture holds the rows"
  rows
}

type Row {
  Row(rows: Rows, why: String)
}

pub fn a_property_the_tables_cannot_build_fails_the_load_test() -> Nil {
  use <- owned_test.run(120_000)
  let rows = fixture_tables.rows()
  list.each(
    [
      Row(
        rows: without(rows:, table: "HousingPlotInfo", ids: [
          165,
          166,
          167,
          168,
          169,
          170,
          554,
        ]),
        why: "no HousingPlotInfo row of property 35: 0x1405b19b0 never ready with a count of 0",
      ),
      Row(
        rows: without(rows:, table: "HousingPlotInfo", ids: [165]),
        why: "no row for plot index 0: the house plot, which must be the first in the message, is missing",
      ),
      Row(
        rows: without(rows:, table: "HousingPlugItem", ids: [house_plug]),
        why: "the house plug has no HousingPlugItem row: 0x1405a9a00 leaves the plot at state 0",
      ),
      Row(
        rows: without(rows:, table: "HousingBuild", ids: [3]),
        why: "the house plug's HousingBuild row is missing: 0x1405a9a00 leaves the plot at state 0",
      ),
    ],
    fn(row) {
      let assert Error(store.DerivationFailed(name: "SkyplotPlots", ..)) =
        fixture_tables.load(rows: row.rows)
        as row.why
      Nil
    },
  )
  let tables = character_tables.shared()
  let assert Ok(plug) =
    housing_plug_item.get(tables:, id: HousingPlugItemId(house_plug))
    as "the client's HousingPlugItem holds row 531"
  let assert Ok(build) =
    housing_build.get(tables:, id: HousingBuildId(plug.housing_build_id))
    as "and its HousingBuild"
  assert result.is_error(skyplot_plots.plots_of(
    tables:,
    property_id: the_property,
    house_stage: list.length(model_entries(build:)),
  ))
    as "0x1405a9a00: a stage one past the build's last model entry reads past the array, so the plots are refused"
}
