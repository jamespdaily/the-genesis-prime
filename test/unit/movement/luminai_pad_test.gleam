//// The pad of the Strange Glade and the pad inside the Luminai complex, by the unit's own
//// step over the stored rows of the teleporter pads. Expected values come from these places.
//// - `WorldLocation2` 32354: the pad of the glade, World 22, zone 2076.
//// - `WorldLocation2` 32360: the exit marker of the complex (WorldZone 2184,
////   `worldLocation2IdExit`), where the pad leads and where its way back starts. Its height is
////   -984.64; the client's floor under it is at -989.9.

import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import root/unit_take_support
import support/portal_support
import support/quest_plan_support
import tools/owned_test
import unit/movement/pad_support

/// The unit after the echo of the placement among `outs`, which must hold one.
fn taken(
  unit unit: unit_state.State,
  outs outs: List(Out),
  unit_settings unit_settings: UnitSettings,
) -> unit_state.State {
  let assert [value] = pad_support.placements(outs) as "one placement"
  unit_take_support.echoed(unit:, value:, unit_settings:)
}

pub fn the_strange_glade_pad_leads_in_and_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings =
    UnitSettings(
      ..unit_take_support.the_unit_settings(),
      cave_pads: pad_support.stored_teleporters(),
    )
  let glade = quest_plan_support.place_of(32_354)
  let complex = quest_plan_support.place_of(32_360)
  let floor = pad_support.off(place: complex, x: 0.0, y: -5.26, z: 0.0)
  let beside = fn(place) { pad_support.off(place:, x: 6.0, y: 0.0, z: 0.0) }
  let player = portal_support.player(level: 40)
  let player =
    unit_state.State(
      ..player,
      movement: movement.placed(state: player.movement, place: beside(glade)),
    )

  // In, by a step onto the glade's pad.
  let #(placed, outs) =
    portal_support.walked_under(
      unit: player,
      to: glade,
      unit_settings: settings,
    )
  assert movement.place(state: placed.movement) == complex
    as "at the complex's exit marker"
  let inside = taken(unit: placed, outs:, unit_settings: settings)
  // The client falls onto the pad there.
  let #(landed, outs) =
    portal_support.walked_under(
      unit: inside,
      to: floor,
      unit_settings: settings,
    )
  assert pad_support.placements(outs) == [] as "the fall carries nobody back"

  // Out, by a step off the pad and onto it again.
  let #(off, outs) =
    portal_support.walked_under(
      unit: landed,
      to: beside(floor),
      unit_settings: settings,
    )
  assert pad_support.placements(outs) == []
  let #(returned, outs) =
    portal_support.walked_under(unit: off, to: floor, unit_settings: settings)
  assert pad_support.placements(outs) != [] as "carried back"
  assert movement.place(state: returned.movement) == glade
    as "at the glade's pad"
}
