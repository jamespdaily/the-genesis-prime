//// The bytes of the stylist's two messages against the client's code. Expected values come from
//// these places.
//// - 0x0144: the client's writer 0x14008b9d0 (opcode.0x144): race 5 bits, sex 2 bits, the count
////   of labels, the labels, their values, the count of bones, the bones, 1 bit of tokens.
//// - 0x0931: the client's reader 0x14007a550 (opcode.0x931): the unit, the count of bones, the
////   bones.

import genesis_prime/data/message/new_look_request
import genesis_prime/data/message/unit_bones_changed
import support/message_support
import tools/owned_test

pub fn the_stylist_messages_have_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  message_support.assert_codec(
    name: "0x0144 as the client's writer 0x14008b9d0 lays it out",
    body: message_support.packed([
      #(5, 4),
      #(2, 1),
      #(32, 2),
      #(32, 1),
      #(32, 7),
      #(32, 3),
      #(32, 12),
      #(32, 3),
      #(32, 0x3F800000),
      #(32, 0),
      #(32, 0xBF000000),
      #(1, 1),
    ]),
    value: new_look_request.NewLookRequest(
      race_id: 4,
      sex: 1,
      customisation_labels: [1, 7],
      customisation_values: [3, 12],
      bone_values: [0x3F800000, 0, 0xBF000000],
      service_token: 1,
    ),
    encode: new_look_request.encode,
    decode: new_look_request.decode,
  )
  message_support.assert_codec(
    name: "0x0931 as the client's reader 0x14007a550 takes it",
    body: message_support.packed([
      #(32, 4001),
      #(32, 2),
      #(32, 0x3F800000),
      #(32, 0xBF000000),
    ]),
    value: unit_bones_changed.UnitBonesChanged(unit_id: 4001, bone_values: [
      0x3F800000,
      0xBF000000,
    ]),
    encode: unit_bones_changed.encode,
    decode: unit_bones_changed.decode,
  )
}
