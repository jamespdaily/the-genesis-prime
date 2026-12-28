//// A riding licence on the unit: the standing spell of a ride. Spell4 75441 (Riding Skill 2)
//// adds 0.15 to property 191 and 75442 (Riding Skill 3) adds 0.35; texts 621715 to 621723
//// say the two do not add up, and both are in Spell4StackGroup 1746, whose cap is 1.

import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/state as unit_state
import root/unit_take_support
import support/ride_support
import tools/owned_test

/// Property 191, the client's mount speed multiplier (`UnitProperty2.191`).
const mount_speed = 191

/// A unit in the world at the Walk setting, so no sprint runs.
fn walking() -> unit_state.State {
  let #(unit, _) =
    unit_take_support.take(
      state: unit_take_support.entering(),
      input: unit_input.FromCharacter(message: unit_message.Begin(
        from: unit_take_support.the_character(),
        block: [],
        quests: unit_take_support.loaded_quests(),
      )),
    )
  unit_take_support.take(
    state: unit,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        intent_unit.SpeedChosen(setting: MoveSpeedSetting(move_speed: 0)),
      ),
    ),
  ).0
}

pub fn the_better_licence_counts_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit =
    ride_support.collecting(unit: walking(), spell4_ids: [75_441, 75_442])
  assert ride_support.property_is(unit, mount_speed, 1.0)
    as "no ride, no licence"
  let #(riding, _) =
    ride_support.mounted(unit:, spell4_id: ride_support.ground_spell)
  assert ride_support.property_is(riding, mount_speed, 1.35)
    as "Riding Skill 3 alone: 1.35, not 1.50"
  let #(on_foot, _) = ride_support.dismounted(unit: riding)
  assert ride_support.property_is(on_foot, mount_speed, 1.0)
    as "the licence ends with the ride"
}
