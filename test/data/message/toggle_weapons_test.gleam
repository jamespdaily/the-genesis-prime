//// The client's weapons toggle (`genesis_prime/data/message/toggle_weapons`).
//// Expected values come from these places.
//// - `opcode.0x177`: the body is one bit, 1 to sheathe the weapon and 0 to draw it.
//// - `0x14007e610`: the writer of the body, WriteBitsSlow of (value != 0) in 1 bit, called
////   by ToggleWeapons (`0x1404da9d0`) with 1 when the weapon is shown drawn.

import genesis_prime/data/message/client_message
import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import support/message_support
import tools/owned_test

pub fn toggle_weapons_reads_one_bit_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0x177: bit 1 sheathes",
    body: <<1>>,
    value: ToggleWeapons(sheathe: 1),
    encode: toggle_weapons.encode,
    decode: toggle_weapons.decode,
  )
  message_support.assert_codec(
    name: "opcode.0x177: bit 0 draws",
    body: <<0>>,
    value: ToggleWeapons(sheathe: 0),
    encode: toggle_weapons.encode,
    decode: toggle_weapons.decode,
  )
  assert client_message.decode(message_id: toggle_weapons.message_id, body: <<
      1,
    >>)
    == Ok(client_message.ToggleWeapons(message: ToggleWeapons(sheathe: 1)))
    as "message 0x177 is the client's weapons toggle"
  assert toggle_weapons.message_id == 0x0177
  Nil
}
