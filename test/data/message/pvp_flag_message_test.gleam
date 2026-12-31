//// The messages of the PvP flag. Expected values come from these places.
//// - `opcode.0x173`: the client's wish is 1 bit, 1 for on.
//// - `opcode.0x13e`: the time until the flag goes off, in milliseconds, 32 bits.
//// - `opcode.0x13d`: no body.
//// - `opcode.0x8bd`: a unit's id in 32 bits and its flags in 3.
////
//// Gap: no vector is a client's or a recording's bytes. The live sitting of this step shows
//// the client taking them.

import genesis_prime/character/pvp_flag
import genesis_prime/data/message/client_message
import genesis_prime/data/message/pvp_flag_set.{PvpFlagSet}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/unit/sight/frames
import support/message_support
import tools/owned_test

pub fn each_flag_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  let wish = message_support.packed([#(1, 1)])
  assert client_message.decode(message_id: 0x0173, body: wish)
    == Ok(client_message.PvpFlagSet(PvpFlagSet(on: 1)))
    as "0x173 is one bit"
  assert pvp_flag.timer_frame(time_left_ms: 300_000)
    == Frame(message_id: 0x013E, body: message_support.packed([#(32, 300_000)]))
    as "0x13e is the time left"
  assert pvp_flag.timer_ended_frame() == Frame(message_id: 0x013D, body: <<>>)
    as "0x13d has no body"
  assert frames.unit_pvp_flags_frame(unit_id: 9, pvp_flags: 1)
    == Frame(
      message_id: 0x08BD,
      body: message_support.packed([#(32, 9), #(3, 1)]),
    )
}
