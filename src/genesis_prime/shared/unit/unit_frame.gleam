//// The frames of a unit that more than one writer builds the same way: 0x262 for a unit, 0x636
//// for the control of one, 0x355 for its removal, 0x755 for its in-use bit and 0x16c for a
//// player's action bar.

import genesis_prime/data/message/action_bar_shortcuts.{ActionBarShortcuts}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/data/message/unit_in_use_set.{UnitInUseSet}
import genesis_prime/data/message/unit_stand_state.{UnitStandState}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// 0x262 for a unit, as the map built it: the entry burst's own player and
/// another player's unit that comes into sight are written the same way.
pub fn unit_created_frame(unit unit: UnitCreatePlayer) -> Frame {
  let body = bit_stream.must(unit, unit_create_player.encode)
  Frame(message_id: unit_create_player.message_id, body:)
}

/// 0x16C: the action bar `bar` is filled from the ActionBarShortcutSet row
/// `shortcut_set_id`, emptied for 0, with the value its buttons hold (`opcode.0x16c`).
pub fn action_bar_frame(
  bar bar: Int,
  shortcut_set_id shortcut_set_id: Int,
  value value: Int,
) -> Frame {
  let body =
    bit_stream.must(
      ActionBarShortcuts(bar:, shortcut_set_id:, value:),
      action_bar_shortcuts.encode,
    )
  Frame(message_id: action_bar_shortcuts.message_id, body:)
}

/// 0x636 for the unit `unit_id`, with the value 0 and the reset bit 1
/// (vector.opcode.0x636.body): the entry burst's for the player, and a death's
/// for its ghost and for the player again.
pub fn control_granted_frame(unit_id unit_id: Int) -> Frame {
  let body =
    bit_stream.must(
      ClientControlGranted(echo_value: 0, reset_movement: 1, unit_id:),
      client_control_granted.encode,
    )
  Frame(message_id: client_control_granted.message_id, body:)
}

/// 0x355 for another player's unit, a creature or a loot pinata, with its one bit 0
/// (opcode.0x355): the sight's removal, a ghost's end and a drop's end write it the same way.
pub fn unit_removed_frame(unit_id unit_id: Int) -> Frame {
  let body =
    bit_stream.must(
      UnitDestroyed(unit_id:, chest_world_object_delay: 0),
      unit_destroyed.encode,
    )
  Frame(message_id: unit_destroyed.message_id, body:)
}

/// 0x755 for the unit `unit_id`: the in-use bit 1 when a player holds it and 0 when it is free
/// again (opcode.0x755). The client offers no interaction with a unit while the bit is set, and a
/// unit it creates starts at 0 (unit.0x1e4.construct).
pub fn unit_in_use_frame(unit_id unit_id: Int, in_use in_use: Bool) -> Frame {
  let body =
    bit_stream.must(
      UnitInUseSet(unit_id:, in_use: case in_use {
        True -> 1
        False -> 0
      }),
      unit_in_use_set.encode,
    )
  Frame(message_id: unit_in_use_set.message_id, body:)
}

/// Message 0x93c: the unit `unit_id` now stands in `stand_state`, with no emote beside it.
pub fn stand_state_frame(
  unit_id unit_id: Int,
  stand_state stand_state: Int,
) -> Frame {
  let body =
    bit_stream.must(
      UnitStandState(unit_id:, stand_state:, emote_id: 0),
      unit_stand_state.encode,
    )
  Frame(message_id: unit_stand_state.message_id, body:)
}
