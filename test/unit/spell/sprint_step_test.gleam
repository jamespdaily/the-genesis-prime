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

import genesis_prime/character/message as character_message
import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/message/sprint.{Sprint}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import gleam/list
import root/unit_take_support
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
  out.frames(outs:)
  |> list.map(fn(frame) { frame.message_id })
  |> list.filter(fn(id) { id == 0x07FF || id == 0x07FE || id == 0x093A })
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
