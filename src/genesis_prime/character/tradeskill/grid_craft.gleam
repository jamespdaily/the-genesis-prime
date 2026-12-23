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

import genesis_prime/platform/store/store.{type CurrentCraft}
import gleam/option.{type Option}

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

/// What a unit tells its character of the finish cast it runs. The character takes it only from
/// the unit it is attached to, and a `Landed` or a `Broke` only for the cast it holds pinned.
pub type FinishCast {
  FinishCast(client_cast_id: Int, event: FinishEvent)
}

/// What happened to a finish cast.
pub type FinishEvent {
  /// The cast began, for the recipe and the station the client named.
  Began(tradeskill_schematic2_id: Int, station_unit_id: Int)
  /// The cast's last go: the craft is finished at the station it began at.
  Landed(station_unit_id: Int)
  /// The cast ended before its last go.
  Broke
}
