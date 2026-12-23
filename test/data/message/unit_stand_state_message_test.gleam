//// The stand state message 0x93c against bytes packed by hand from the client's layout: the
//// reader 0x140097540 (`opcode.0x93c`) takes a unit id of 32 bits, a stand state of 4 and an
//// id of 14, 50 bits, 7 bytes. Each vector was packed by following the bit stream's rule, the
//// least significant bit of the first byte first, field by field, and shares no code with the
//// codec.

import genesis_prime/data/message/unit_stand_state.{UnitStandState}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/unit/unit_frame
import gleam/list
import support/message_support
import tools/owned_test

pub fn a_stand_state_message_is_the_readers_layout_test() -> Nil {
  use <- owned_test.run(20_000)
  assert unit_stand_state.message_id == 0x093c
    as "opcode.0x93c: the stand state message is message 0x93c"
  list.each(
    [
      #("unit 5 in state 3", "05 00 00 00 03 00 00", #(5, 3, 0)),
      #("every bit set", "ff ff ff ff ff ff 03", #(0xFFFFFFFF, 15, 0x3FFF)),
      #(
        "each field in its place",
        "04 03 02 01 b3 a5 02",
        #(0x01020304, 3, 0x2A5B),
      ),
    ],
    fn(vector) {
      let #(name, bytes, #(unit_id, stand_state, emote_id)) = vector
      message_support.assert_codec(
        name: "opcode.0x93c, " <> name,
        body: message_support.hex(bytes),
        value: UnitStandState(unit_id:, stand_state:, emote_id:),
        encode: unit_stand_state.encode,
        decode: unit_stand_state.decode,
      )
    },
  )
  assert unit_frame.stand_state_frame(unit_id: 5, stand_state: 4)
    == Frame(
      message_id: 0x093c,
      body: message_support.hex("05 00 00 00 04 00 00"),
    )
    as "a door's state goes with no emote beside it"
}
