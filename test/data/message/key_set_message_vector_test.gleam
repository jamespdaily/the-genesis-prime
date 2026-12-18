//// The key set messages the client sends and reads, against the client's own writer and reader,
//// and the fact records that name them. Expected values come from these places.
//// - `opcode.0x56f`, writer 0x14008cb70 and reader 0x14008cd00: a 32-bit count, that many
////   bindings, then the 64-bit set id. A binding (reader 0x14008c9d0) is the action id in 14 bits
////   and twelve 32-bit values: the device, the code and the modifier of inputs 1, 2 and 3, then
////   three values the client writes as 0 and never reads.
//// - `opcode.0x570`: one 64-bit set id. The recording 2026-11-05-main holds one, of 8 zero bytes
////   (the account's set).
//// - `opcode.0x571`: one 32-bit kind.
//// - The bodies of 0x56F and 0x571 have no vector in the fact file or the recordings of this
////   server, so they are the widths of the client's code in its order (`message_support.packed`),
////   and owe nothing to the codec under test.

import genesis_prime/data/message/input_key_set.{InputKeySet}
import genesis_prime/data/message/input_key_set_request.{InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{InputKeySetSelect}
import genesis_prime/data/message/key_binding.{type KeyBinding, KeyBinding}
import gleam/int
import gleam/list
import support/message_support
import tools/owned_test

const largest_32_bit_value = 4_294_967_295

const largest_64_bit_value = 18_446_744_073_709_551_615

/// A binding whose twelve values are all different, the last of the nine the client reads the
/// largest a 32-bit field holds, and the three it never reads as it writes them.
fn binding(action_id action_id: Int) -> KeyBinding {
  KeyBinding(
    action_id:,
    device_1: 1,
    device_2: 2,
    device_3: 3,
    code_1: 100,
    code_2: 65_536,
    code_3: 16_777_216,
    modifier_1: 4,
    modifier_2: 5,
    modifier_3: largest_32_bit_value,
    unread_10: 0,
    unread_11: 0,
    unread_12: 0,
  )
}

/// The widths of the client's binding reader 0x14008c9d0, in its order.
fn binding_bits(binding binding: KeyBinding) -> List(#(Int, Int)) {
  [
    #(14, binding.action_id),
    #(32, binding.device_1),
    #(32, binding.device_2),
    #(32, binding.device_3),
    #(32, binding.code_1),
    #(32, binding.code_2),
    #(32, binding.code_3),
    #(32, binding.modifier_1),
    #(32, binding.modifier_2),
    #(32, binding.modifier_3),
    #(32, binding.unread_10),
    #(32, binding.unread_11),
    #(32, binding.unread_12),
  ]
}

/// The widths of the client's writer 0x14008cb70, in its order.
fn key_set_bits(
  bindings bindings: List(KeyBinding),
  key_set_id key_set_id: Int,
) -> List(#(Int, Int)) {
  list.flatten([
    [#(32, list.length(bindings))],
    list.flat_map(bindings, fn(binding) { binding_bits(binding:) }),
    [#(64, key_set_id)],
  ])
}

pub fn key_set_codec_round_trips_with_twelve_words_test() -> Nil {
  use <- owned_test.run(60_000)
  // A set of none, of one binding, of two, and the edges: the largest action id the 14 bits hold
  // and the largest set id the 64 bits hold.
  list.each(
    [
      #("an empty set", [], 0),
      #("one binding", [binding(action_id: 7)], 0),
      #("two bindings", [binding(action_id: 1), binding(action_id: 49)], 5),
      #(
        "the largest numbers",
        [binding(action_id: 16_383)],
        largest_64_bit_value,
      ),
    ],
    fn(row) {
      let #(name, bindings, key_set_id) = row
      message_support.assert_codec(
        name: "0x56f, " <> name,
        body: message_support.packed(key_set_bits(bindings:, key_set_id:)),
        value: InputKeySet(bindings:, key_set_id:),
        encode: input_key_set.encode,
        decode: input_key_set.decode,
      )
    },
  )
  // The request holds one 64-bit id: the recorded body of the account's set, and the largest.
  message_support.assert_codec(
    name: "0x570 of the account's set, the recorded body",
    body: <<0, 0, 0, 0, 0, 0, 0, 0>>,
    value: InputKeySetRequest(key_set_id: 0),
    encode: input_key_set_request.encode,
    decode: input_key_set_request.decode,
  )
  message_support.assert_codec(
    name: "0x570 of the largest id",
    body: message_support.packed([#(64, largest_64_bit_value)]),
    value: InputKeySetRequest(key_set_id: largest_64_bit_value),
    encode: input_key_set_request.encode,
    decode: input_key_set_request.decode,
  )
  list.each([0, 3, 4, largest_32_bit_value], fn(kind) {
    message_support.assert_codec(
      name: "0x571 of kind " <> int.to_string(kind),
      body: message_support.packed([#(32, kind)]),
      value: InputKeySetSelect(kind:),
      encode: input_key_set_select.encode,
      decode: input_key_set_select.decode,
    )
  })
}
