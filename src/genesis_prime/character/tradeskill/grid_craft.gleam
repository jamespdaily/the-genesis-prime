//// A grid craft at a station: a recipe of a tradeskill whose finish depends on where a marker
//// lies on a grid. A pure decision; the character rule asks the store for each change as one
//// transaction and tells the client when it is saved.
////
//// ```
//// 0x851 start ────▶ materials out, craft in ───────────────▶ 0x854 (marker at 0, 0)
//// 0x84a additive ─▶ (the host draws) credits out, marker moved ─▶ 0x854
//// 0x850 finish ───▶ unit: the craft spell's cast
////                     Began  ─▶ the craft and its additive count are pinned
////                     Broke  ─▶ the pin goes, the craft stays, nothing is told
////                     Landed ─▶ craft out, item and experience in ─▶ items, 0x860, 0x853
//// 0x84d abandon ──▶ craft out ────────────────────────────▶ 0x854 (schematic 0)
//// ```
////
//// - **The finish is of the craft its cast began on.** The unit sends the client's messages and
////   the cast's events in one order, so the pin made at `Began` names the craft the client
////   finished. A cast that lands on another craft, or on another additive count, makes nothing.
//// - **An additive during the finish cast is refused**, as it would move the marker of a finish
////   the client has asked for already.
//// - **A refusal tells 0x854 with what the character holds**, and never 0x853, which clears the
////   client's craft (`0x1405e6690`).

import genesis_prime/data/message/tradeskill_additive_add.{
  type TradeskillAdditiveAdd,
}
import genesis_prime/data/message/tradeskill_grid_craft.{
  type TradeskillGridCraft,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_additive.{type TradeskillAdditive}
import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/platform/store/store.{type CurrentCraft}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// What the character holds of its grid craft: the craft as the store holds it, and the finish
/// cast that runs on it.
pub type State {
  State(current: Option(CurrentCraft), finishing: Option(Finishing))
}

/// The craft a finish cast began on. A new unit's character holds none: the cast went with the
/// unit it ran in, and the craft stays.
pub type Finishing {
  Finishing(client_cast_id: Int, craft_id: Int, additive_count: Int)
}

/// What the client asked of its grid craft.
pub type Asked {
  /// 0x851, the start of a craft of a recipe that uses the grid.
  Starts(press: TradeskillGridCraft)
  /// 0x84a, one additive added to the craft held.
  Adds(press: TradeskillAdditiveAdd)
  /// 0x84d, the craft held is given up.
  Abandons
}

/// The bytes of entropy that one additive's landing takes.
pub const landing_bytes = 8

/// Where the marker lies after `additive` is added to a craft whose marker lies at `marker`.
pub fn landed(
  marker marker: GridPoint,
  additive _additive: TradeskillAdditive,
  entropy _entropy: BitArray,
) -> GridPoint {
  marker
}

/// The recipe that a finish of `base` makes with its marker at `marker`, for a character that
/// knows the recipes `known`.
pub fn made(
  tables _tables: table_store.Tables,
  base base: TradeskillSchematic2,
  marker _marker: GridPoint,
  known _known: Set(Int),
) -> TradeskillSchematic2 {
  base
}
