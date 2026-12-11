//// The client's auto-attack press (0xE3) on the game connection with its unit beside it: the
//// unit chooses the class's attack, casts it at the target the client's 0x0185 set, writes
//// the cast frames the client reads (0x7ff, 0x7f4) and no 0x7fd, which answers a press that
//// holds a client cast id and which this message has none of (the client keeps no pending
//// cast for it, 0x140397850).

import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/platform/step/step
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/unit/movement/movement
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/game_connection_support as connection_support
import support/shown_creature_support
import support/unit_driver
import tools/owned_test

/// The Medic's two attack spells, Class 4's spell4IdAttackPrimary00 and
/// spell4IdAttackUnarmed00.
const medic_attacks = [55_533, 26_434]

/// A Medic that has sent the client's 0x0185 for a hostile creature that stands at its own
/// place, and then sends the 0xE3 with the body 00 that 32 of the 33 recorded sends carry: the unit starts the
/// class's attack at the creature and the connection writes its cast frames, with no 0x7fd.
pub fn a_default_attack_cast_runs_through_the_unit_shell_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, _, _, _) =
    connection_support.entered_burst_with_spell_trees(
      class_id: 4,
      level: 9,
      ability: 38_210,
    )
  let assert Some(unit) = unit_driver.unit_of(entered)
  let at = movement.place(state: unit.movement)
  let assert shown.ShownCreature(..) as plain =
    shown_creature_support.a_creature(at:, face: None, faced_yaw: None)
  let creature =
    shown.ShownCreature(
      ..plain,
      hostile_to: Hostile(exile: True, dominion: True),
    )
  let seeing =
    unit_driver.with_unit(state: entered, change: fn(unit) {
      unit_state.State(..unit, shown: dict.from_list([#(40, creature)]))
    })
  let #(targeting, _) =
    connection_support.read(
      state: seeing,
      bytes: connection_support.keyed_world_message(message_id: 0x0185, body: <<
        40:32-little,
      >>),
    )
  let #(_, taken) =
    connection_support.at(
      state: targeting,
      ms: 1000,
      event: step.OwnEvent(
        step.Read(
          connection_support.world_message(message_id: 0x00E3, body: <<
            0,
          >>),
        ),
      ),
    )
  let written = connection_support.written(taken:)
  assert list.any(connection_support.started_spells(frames: written), fn(spell) {
    list.contains(medic_attacks, spell)
  })
    as "opcode.0xe3: the Medic's attack at the held creature is started and written as 0x7ff"
  assert !list.any(written, fn(frame) {
    frame.message_id == spell_cast_confirmed.message_id
  })
    as "no 0x7fd: the client keeps no pending cast for a 0xE3 (0x140397850)"
  assert connection_support.refusal_results(taken) == [] as "nothing is refused"
}
