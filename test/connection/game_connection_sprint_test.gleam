//// The client's 0x017E on the game connection (`genesis_prime/connection/connection`): the message
//// number reaches the sprint rule through the routing table and the intent, and the rule's
//// effects are written to the player's client. The rule's decisions are `sprint_test`'s; this
//// tests the connection's own job. Expected values come from these places.
//// - `opcode.0x17e`: the frame is one bit, 1 at the start of a sprint and 0 at its stop; the
////   client sends it at the Run setting, and at Sprint out of combat it sends none.
//// - `opcode.0x63b`: the client's setting, 32 bits, 1 for Run.
//// - `opcode.0x7ff`, `opcode.0x7fe` and `opcode.0x93a`: the cast of the sprint and the change of
////   property 100 that goes with it.

import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import gleam/list
import support/game_connection_support as connection_support
import support/message_support
import tools/owned_test

pub fn connection_routes_0x17e_to_the_sprint_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = connection_support.entered()
  let assert Ok(setting_body) =
    move_speed_setting.encode(MoveSpeedSetting(move_speed: 1))
    as "the setting encodes"
  let #(state, _) =
    connection_support.read(
      state:,
      bytes: connection_support.world_message(
        message_id: 0x063B,
        body: setting_body,
      ),
    )
  let #(state, pressed) =
    connection_support.read(
      state:,
      bytes: connection_support.world_message(
        message_id: 0x017E,
        body: message_support.packed([#(1, 1)]),
      ),
    )
  assert connection_support.written_ids(pressed) == [0x07FF, 0x07F4, 0x093A]
    as "at Run the 0x17E 1 writes the cast's start, its go (castTime 0) and the change of property 100"
  let #(_, released) =
    connection_support.read(
      state:,
      bytes: connection_support.world_message(
        message_id: 0x017E,
        body: message_support.packed([#(1, 0)]),
      ),
    )
  assert connection_support.written_ids(released) == [0x093A, 0x07FE]
    as "the 0x17E 0 writes the change taken off, then the cast's end, as the cast rule ends a cast (`live_ended`: modifiers first)"
}

pub fn a_setting_holds_through_a_camp_and_the_next_entry_so_a_walk_or_run_player_starts_no_sprint_test() -> Nil {
  use <- owned_test.run(60_000)
  [0, 1, 2]
  |> list.each(fn(setting) {
    let #(state, _) = connection_support.entered()
    let assert Ok(setting_body) =
      move_speed_setting.encode(MoveSpeedSetting(move_speed: setting))
      as "the setting encodes"
    let #(state, _) =
      connection_support.read(
        state:,
        bytes: connection_support.world_message(
          message_id: 0x063B,
          body: setting_body,
        ),
      )
    let #(_, again) =
      connection_support.entered_from(
        in_character_select: connection_support.camp_from(state),
        character: connection_support.world_character(),
      )
    let started =
      connection_support.started_spells(frames: connection_support.heard(
        taken: again,
        cipher: connection_support.keyed(),
      ))
    assert list.contains(started, connection_support.sprint_spell)
      == { setting == 2 }
      as "the setting is the connection's, kept through the camp: the new stay casts the sprint at Sprint only, and the client's 0x63B after its entry need not undo a cast at Walk or Run"
  })
}
