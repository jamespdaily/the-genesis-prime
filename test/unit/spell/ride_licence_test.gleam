//// A riding licence on the unit: the standing spell of a ride. Spell4 75441 (Riding Skill 2)
//// adds 0.15 to property 191 and 75442 (Riding Skill 3) adds 0.35; texts 621715 to 621723
//// say the two do not add up, and both are in Spell4StackGroup 1746, whose cap is 1.

import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spend
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None}
import root/unit_take_support
import support/ride_support
import tools/owned_test
import unit/cast/cast_support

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

/// A spell that holds a proc which casts another spell at the holder when it starts to move.
fn holds_a_proc() -> spell_plan.Spell {
  let spell =
    spell_plan.Spell(
      ..cast_support.child(spell4_id: 250_101, base: 250_101),
      stealth_change: spell_plan.KeepsStealth,
    )
  let casts =
    spell_plan.Spell(
      ..cast_support.child(spell4_id: 250_201, base: 250_201),
      stealth_change: spell_plan.KeepsStealth,
    )
  cast_support.with_effects(spell:, kinds: [
    spell_plan.ProcEffect(spell_plan.ProcRow(
      effect_id: Spell4EffectsId(1),
      phase_flags: -1,
      holder: spell_plan.HeldByCaster,
      trigger: spell_plan.StartsMoving,
      spell: casts,
      chance: 1.0,
      limit: spell_plan.ForLife(count: 1),
      filter: spell_plan.AnySpell,
      aim: spell_plan.AtHolder,
      event_gate: None,
      holder_gate: None,
      delay_ms: 0,
      row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      condition: spell_plan.Always,
      tag: spend.always,
    )),
  ])
}

/// The ride's change makes the standing casts inside the step that ends the ride, and a proc
/// waits for the end of that step (`casting.cast_effects`).
pub fn a_proc_waits_for_the_end_of_the_ride_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) =
    ride_support.self_cast(unit: walking(), spell: holds_a_proc())
  let #(riding, _) =
    ride_support.mounted(unit:, spell4_id: ride_support.ground_spell)
  let raised =
    unit_state.State(
      ..riding,
      cast: cast.raised(cast: riding.cast, facts: [cast_state.StartedMoving]),
    )
  let #(_, left) = ride_support.dismounted(unit: raised)
  assert out.frames(outs: left)
    |> list.map(fn(frame) { frame.message_id })
    |> list.filter(fn(id) { id == 0x07FF || id == 0x07FE })
    == [0x07FE, 0x07FF, 0x07FE]
    as "the ride's cast ends, then the proc's starts and ends"
}
