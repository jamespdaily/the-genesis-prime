//// The two frames of a unit's entry that a death, a sight and the entry burst all write the
//// same way: 0x262 for a unit and 0x636 for the control of one.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// 0x262 for a unit, as the map built it: the entry burst's own player and
/// another player's unit that comes into sight are written the same way.
pub fn unit_created_frame(unit unit: UnitCreatePlayer) -> Frame {
  let body = bit_stream.must(unit, unit_create_player.encode)
  Frame(message_id: unit_create_player.message_id, body:)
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
