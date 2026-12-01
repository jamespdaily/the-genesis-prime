//// A unit's shield arithmetic (`genesis_prime/shared/combat/shield`), the one the player and the
//// creature share. Expected values come from these places.
//// - The maximum is property 41 cut to a whole number, as the client's own getter cuts it
////   (`LuaUnitGetShieldCapacityMax`, `creature.shield_max`); retail records the cut value:
////   12 of 12 spawns whose fraction is 0.5 or more equal it, none the rounded one
////   (`world_data.spawn_shield`).
//// - A tick adds floor(maximum x ShieldRegenPct) (text 531859: 450 x 0.25 = 112.5 gives
////   112), raised to at least 1 (the server's choice, `regen.client`), and stops at the
////   maximum.

import genesis_prime/shared/combat/shield
import gleam/list
import tools/owned_test

pub fn a_maximum_shield_is_its_property_41_cut_to_a_whole_number_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(450.6, 450, "a fraction of 0.6 is cut, not rounded up"),
      #(101.116, 101, "Creature2 11388 at level 4: 101.116 gives 101"),
      #(58.077, 58, "Creature2 24099 at level 3: 58.08 gives 58"),
      #(0.4, 0, "under 1 is 0"),
      #(0.0, 0, "no shield"),
    ],
    fn(row) {
      assert shield.maximum_of(property: row.0) == row.1 as row.2
    },
  )
}

pub fn a_shield_tick_adds_the_larger_of_1_and_its_share_of_the_maximum_and_stops_at_the_maximum_test() -> Nil {
  use <- owned_test.run(5000)
  // #(shield, maximum, percent, after, reason)
  list.each(
    [
      #(0, 450, 0.25, 112, "450 x 0.25 = 112.5 gives 112 (text 531859)"),
      #(112, 450, 0.25, 224, "the next tick adds the same share"),
      #(400, 450, 0.25, 450, "the last tick stops at the maximum"),
      #(0, 58, 0.05, 2, "58 x 0.05 = 2.9 gives 2"),
      #(0, 10, 0.05, 1, "10 x 0.05 = 0.5 gives 0, raised to 1"),
      #(449, 450, 0.25, 450, "one short of the maximum reaches it"),
      #(450, 450, 0.25, 450, "a full shield stays"),
      #(0, 0, 0.05, 0, "a unit with no shield stays at 0"),
    ],
    fn(row) {
      assert shield.ticked(shield: row.0, max_shield: row.1, percent: row.2)
        == row.3
        as row.4
    },
  )
}
