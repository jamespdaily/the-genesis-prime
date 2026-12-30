//// The 0x0237 that ends an interaction, against bytes packed by hand from the client's layout
//// (`opcode.0x237`): its reader 0x14007ab50 reads one value of 32 bits, the unit's id. The
//// bytes were packed under the bit stream's rule, the least significant bit of the first byte
//// first, and share no code with the codec.

import genesis_prime/data/message/interaction_ended.{InteractionEnded}
import support/message_support
import tools/owned_test

pub fn the_message_that_ends_an_interaction_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(20_000)
  assert interaction_ended.message_id == 0x0237
    as "opcode.0x237: the end of an interaction is message 0x237"
  message_support.assert_codec(
    name: "opcode.0x237, every byte of the unit id distinct",
    body: message_support.hex("04 03 02 01"),
    value: InteractionEnded(unit_id: 0x01020304),
    encode: interaction_ended.encode,
    decode: interaction_ended.decode,
  )
}
