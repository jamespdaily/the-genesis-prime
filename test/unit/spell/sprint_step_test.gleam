//// The sprint on the unit (`genesis_prime/unit/spell/sprint_step`), taken as the unit's rule takes
//// it: the move speed setting the client sends and the sprint key's frames in, the frames
//// the unit writes out. Expected values come from these places.
//// - `opcode.0x63b`: the client sends 0x63B after its 0xF1 of each entry; a setting above 2 is
////   one the client's own code never sends, so it ends the connection
////   (`movement.speed_setting`, `0x140c45dd0`).
//// - `opcode.0x17e`: the client's frame at the Run setting starts and ends the sprint.
//// - `opcode.0x7ff` and `opcode.0x93a`: the cast starts as a 0x7ff, and the change of the
////   player's own property 100 follows it as a 0x93A; the end takes the change off.
//// - The entry's sprint is this project's marked guess (the issue's decision of 2026-12-03).
//// - The combat sprint (`opcode.0x17e`): in combat the key casts Spell4 1316 and pays its cost of
////   25 of the sprint energy (stat 2) first, so the frames are 0x7ff, the payment's 0x935, the
////   go, then the property change's 0x93A. A press the energy cannot pay is dropped with a log
////   line and the true value sent again, as a dash is (`dash_step`); the persistence of
////   Spell4 1316 (38044) holds 25 of the energy, so a cast that stops holding it ends with the
////   rule told.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/message/sprint.{Sprint}
import genesis_prime/data/message/unit_float_stat_changed.{
  type UnitFloatStatChanged, UnitFloatStatChanged,
}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/class_resource.{Payment}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/unit/cast/cast
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/spell/sprint_spell
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/string
import root/unit_take_support
import support/fixture_tables
import support/resource_frames_support
import support/ride_support
import tools/owned_test

/// The unit begun, with the effects of its entry.
fn begun() -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state: unit_take_support.entering(),
    input: unit_input.FromCharacter(message: unit_message.Begin(
      from: unit_take_support.the_character(),
      block: [],
      quests: unit_take_support.loaded_quests(),
    )),
  )
}

fn setting(
  state state: unit_state.State,
  setting setting: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state:,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        intent_unit.SpeedChosen(setting: MoveSpeedSetting(move_speed: setting)),
      ),
    ),
  )
}

fn key(
  state state: unit_state.State,
  start start: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state:,
    input: unit_input.Intended(
      intent: intent_unit.Sprinting(sprint: Sprint(start:)),
    ),
  )
}

/// The ids of the frames among the outs that are a sprint's: the cast's 0x7ff and 0x7fe and the
/// change of the player's properties, 0x93A.
fn sprint_frames(outs outs: List(Out)) -> List(Int) {
  frames_among(outs:, ids: [0x07FF, 0x07FE, 0x093A])
}

/// The ids of the frames among the outs that are among `ids`, in the order written.
fn frames_among(outs outs: List(Out), ids ids: List(Int)) -> List(Int) {
  out.frames(outs:)
  |> list.map(fn(frame) { frame.message_id })
  |> list.filter(fn(id) { list.contains(ids, id) })
}

/// The ids of a combat press's frames: the cast's 0x7ff, the payment's 0x935 and the property
/// change's 0x93A.
const combat_press_ids = [0x07FF, 0x0935, 0x093A]

/// The unit begun, with the setting chosen and a creature's threat on it: in combat.
fn fighting(setting chosen: Int) -> unit_state.State {
  let #(unit, _) = begun()
  let #(unit, _) = setting(state: unit, setting: chosen)
  let #(unit, _) =
    unit_take_support.take(
      state: unit,
      input: unit_input.Sent(
        address: unit.address,
        sent: exchange.SentByFoe(fight: strike_tell.Threatened(
          unit_id: 9,
          life: 3,
        )),
      ),
    )
  unit
}

/// The unit with the sprint energy at `energy` of its 1000.
fn holding(
  unit unit: unit_state.State,
  energy energy: Int,
) -> unit_state.State {
  unit_state.State(
    ..unit,
    resources: class_resource.paid(resources: unit.resources, payments: [
      Payment(slot: class_resource.sprint_slot, amount: 1000 - energy),
    ]),
  )
}

/// The 0x935s among the outs, decoded.
fn energy_written(outs outs: List(Out)) -> List(UnitFloatStatChanged) {
  resource_frames_support.resource_changes(out.frames(outs:))
}

fn energy_of(
  unit unit: unit_state.State,
  value value: Float,
) -> List(UnitFloatStatChanged) {
  [
    UnitFloatStatChanged(
      unit_id: unit.unit_id,
      stat_id: 2,
      value: float32.to_bits(value),
    ),
  ]
}

pub fn move_speed_setting_above_2_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = begun()
  let #(refused, outs) = setting(state: unit, setting: 3)
  assert list.any(outs, fn(out) {
    case out {
      out.ToCharacter(character_message.UnitFailed(..)) -> True
      _ -> False
    }
  })
    as "0x140c45dd0: a setting of 3 is none the client sends, so the connection ends"
  assert sprint_rule.setting(state: refused.sprint) == 2
    as "and the sprint rule keeps the setting it held"
  assert out.frames(outs:) == [] as "a refused setting writes nothing"
}

pub fn shell_carries_out_the_sprint_effects_in_order_0x7ff_then_0x93a_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = begun()
  let #(unit, _) = setting(state: unit, setting: 1)
  let #(unit, started) = key(state: unit, start: 1)
  assert sprint_frames(outs: started) == [0x07FF, 0x093A]
    as "the cast starts, then the change of property 100 follows"
  let #(_, ended) = key(state: unit, start: 0)
  assert sprint_frames(outs: ended) == [0x093A, 0x07FE]
    as "the release takes the change off, then ends the cast, as the cast rule ends a cast (`live_ended`: modifiers first)"
}

pub fn the_shell_carries_out_start_combat_cast_by_paying_then_sending_0x7ff_and_gives_the_refusal_back_as_combat_cast_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = fighting(setting: 1)
  let #(pressed, started) = key(state: unit, start: 1)
  assert frames_among(outs: started, ids: combat_press_ids)
    == [0x07FF, 0x0935, 0x093A, 0x093A]
    as "the cast starts, its 25 is paid from stat 2 and the changes follow the go, one 0x93A for each of the properties 100 and 16: the order the cast rule's first go gives"
  assert energy_written(outs: started) == energy_of(unit:, value: 975.0)
    as "1000 less 25"
  assert sprint_rule.combat_cast(state: pressed.sprint)
    as "the rule holds the cast as running"
  let #(_, second) = key(state: pressed, start: 1)
  assert out.frames(outs: second) == []
    as "a second press of the held key asks for nothing"
  let thin = holding(unit:, energy: 20)
  let #(refused, dropped) = key(state: thin, start: 1)
  assert frames_among(outs: dropped, ids: [0x07FF, 0x093A]) == []
    as "a press the energy cannot pay starts no cast"
  assert energy_written(outs: dropped) == energy_of(unit:, value: 20.0)
    as "the true value, 20, is sent again so the client's meter is corrected"
  let assert [line] =
    list.filter_map(dropped, fn(out) {
      case out {
        out.Log(level: LogWarning, text:) -> Ok(text)
        _ -> Error(Nil)
      }
    })
    as "one warning line: the client's own press check refuses a cast below its cost, so this client holds a stale value"
  assert string.contains(line, "0x017E")
  assert !sprint_rule.combat_cast(state: refused.sprint)
    as "the refusal is given back to the rule as the cast gone"
  let #(released, quiet) = key(state: refused, start: 0)
  assert out.frames(outs: quiet) == []
    as "the release of a cast the rule no longer holds ends nothing"
  let #(_, again) =
    key(
      state: unit_state.State(..released, resources: unit.resources),
      start: 1,
    )
  assert frames_among(outs: again, ids: combat_press_ids)
    == [0x07FF, 0x0935, 0x093A, 0x093A]
    as "with the energy back, the next press starts the cast: the rule was told"
}

pub fn the_shell_gives_a_persistence_end_back_to_the_rule_as_combat_cast_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = fighting(setting: 1)
  let #(pressed, started) = key(state: holding(unit:, energy: 30), start: 1)
  assert frames_among(outs: started, ids: combat_press_ids)
    == [0x07FF, 0x0935, 0x093A, 0x093A]
    as "30 pays the 25 and the cast starts, with 5 left"
  assert sprint_rule.combat_cast(state: pressed.sprint)
  let #(settled, ended) = unit_take_support.settled(state: pressed)
  assert frames_among(outs: ended, ids: [0x07F9, 0x07FE]) == [0x07F9, 0x07FE]
    as "the persistence of Spell4 1316 (38044) holds 25 of the energy, and 5 is below it: the cast ends with its failure and its end"
  assert !sprint_rule.combat_cast(state: settled.sprint)
    as "the end is given back to the rule as the cast gone"
  let #(released, quiet) = key(state: settled, start: 0)
  assert out.frames(outs: quiet) == []
    as "the release of a cast already ended ends nothing again"
  let #(_, again) =
    key(
      state: unit_state.State(..released, resources: unit.resources),
      start: 1,
    )
  assert frames_among(outs: again, ids: combat_press_ids)
    == [0x07FF, 0x0935, 0x093A, 0x093A]
    as "with the energy back, the next press starts the cast again"
}

/// Property 191, the client's mount speed multiplier (`UnitProperty2.191`).
const mount_speed = 191

/// A mount's sprint, Spell4 80530, multiplies it by 1.5: the client's ride speed follows it
/// (`0x1405b45e0`).
pub fn a_mounts_sprint_raises_the_riders_property_191_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = begun()
  assert ride_support.property_is(unit, mount_speed, 1.0) as "on foot"
  let #(riding, boarding) =
    ride_support.mounted(unit:, spell4_id: ride_support.ground_spell)
  assert ride_support.property_told(boarding, mount_speed) == [1.5]
    as "opcode.0x93a: the rider's property 191 goes from 1.0 to 1.5"
  let #(on_foot, leaving) = ride_support.dismounted(unit: riding)
  assert ride_support.property_told(leaving, mount_speed) == [1.0]
    as "off the mount its sprint ends"
  assert ride_support.property_is(on_foot, 100, 1.5)
    as "and the foot sprint runs again"
}

/// Riding Skill 3 (Spell4 75442) adds 0.35 before the sprint multiplies: the property's
/// changes apply in the order they start, and the licence starts with the ride.
pub fn a_licence_and_a_sprint_multiply_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = begun()
  let unit = ride_support.collecting(unit:, spell4_ids: [75_442])
  let #(riding, _) =
    ride_support.mounted(unit:, spell4_id: ride_support.ground_spell)
  assert ride_support.property_is(riding, mount_speed, 2.025)
    as "(1.0 + 0.35) x 1.5, not 1.0 x 1.5 + 0.35"
}

/// UnitVehicle 536 is of type 4, a hoverboard's (`0x14047be40`), and UnitVehicle 1 is not.
pub fn a_hoverboard_is_told_from_another_mount_by_its_vehicle_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = begun()
  let riding_on = fn(mount) {
    let #(riding, _) = ride_support.mounted_on(unit:, mount:)
    sprint_rule.riding(state: riding.sprint)
  }
  assert riding_on(ride_support.board()) == sprint_rule.OnHoverboard
  assert riding_on(ride_support.ground()) == sprint_rule.OnMount
}

pub fn a_running_mount_sprint_is_not_taken_for_gone_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(riding, _) =
    ride_support.mounted(
      unit: fighting(setting: 1),
      spell4_id: ride_support.ground_spell,
    )
  let #(pressed, _) = key(state: riding, start: 1)
  let #(once, first) = unit_take_support.settled(state: pressed)
  let #(twice, second) = unit_take_support.settled(state: once)
  assert sprint_frames(outs: list.append(first, second)) == []
    as "neither input ends the cast or starts another"
  assert sprint_rule.combat_cast(state: twice.sprint)
    as "the rule still holds the mount's combat sprint as running"
  assert cast.spell_stands(
    cast: twice.cast,
    spell: sprint_spell.combat_spell(
      tables: fixture_tables.shared(),
      riding: sprint_rule.OnMount,
    ),
  )
    as "and it is Spell4 56476 that stands"
}
