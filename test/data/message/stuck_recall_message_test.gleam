//// The message of a press of the Stuck window's recall buttons: 0x831 (the client tells the
//// server which of the three recalls it asked for). Expected values come from these places.
//// - `opcode.0x831`, writer 0x14007c7c0 (registered at 0x14006c290.c:84): a 3-bit action,
////   then the 32-bit client cast id. The bit stream puts each field from the lowest bit up
////   (`message_support.packed`), so the body is the widths of the client's code, and the
////   bytes owe nothing to the codec under test. Worked by hand for action 1 and cast id 7:
////   7 shifted up 3 bits is 56, and adding the action 1 gives 57, which is 0x39 in the low
////   byte of a 35-bit value, so five bytes: 0x39, 0, 0, 0, 0.
//// - The caller `0x14053bfc0` maps only the buttons 1, 2 and 3 to a recall, so the client
////   sends no other action: 0 and 4 to 7 are read as `Other`, never dropped, and the unit
////   refuses them (`a_recall_action_outside_one_to_three_ends_the_connection_test`).
////
//// Gap: no vector is a client's or a recording's bytes. The live sitting of this step shows
//// the client's press reaching the unit.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/recall_action.{
  type RecallAction, Other, RecallBind, RecallDeath, RecallHouse,
}
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import gleam/int
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const largest_32_bit_value = 4_294_967_295

fn assert_round_trips(action action: RecallAction, number number: Int) -> Nil {
  list.each([1, 7, largest_32_bit_value], fn(client_cast_id) {
    message_support.assert_codec(
      name: "0x831 (opcode.0x831) for the action "
        <> int.to_string(number)
        <> " and cast id "
        <> int.to_string(client_cast_id),
      body: message_support.packed([#(3, number), #(32, client_cast_id)]),
      value: StuckRecall(action:, client_cast_id:),
      encode: stuck_recall.encode,
      decode: stuck_recall.decode,
    )
  })
}

pub fn recall_action_message_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  assert message_support.packed([#(3, 1), #(32, 7)]) == <<0x39, 0, 0, 0, 0>>
    as "the hand-worked bytes: a 3-bit action then a 32-bit cast id, five bytes"
  assert message_support.packed([#(3, 2), #(32, 7)]) == <<0x3A, 0, 0, 0, 0>>
    as "the hand-worked bytes of action 2"
  assert message_support.packed([#(3, 3), #(32, 7)]) == <<0x3B, 0, 0, 0, 0>>
    as "the hand-worked bytes of action 3"
  message_support.assert_codec(
    name: "0x831 for the bind recall and cast id 7",
    body: <<0x39, 0, 0, 0, 0>>,
    value: StuckRecall(action: RecallBind, client_cast_id: 7),
    encode: stuck_recall.encode,
    decode: stuck_recall.decode,
  )
  assert_round_trips(action: RecallBind, number: 1)
  assert_round_trips(action: RecallHouse, number: 2)
  assert_round_trips(action: RecallDeath, number: 3)
  // The 3-bit field holds eight values and the client sends three: the others read as
  // `Other` and write back as they were, so the unit, not the codec, refuses them.
  list.each([0, 4, 5, 6, 7], fn(number) {
    assert_round_trips(action: Other(number), number:)
  })
  assert stuck_recall.encode(StuckRecall(action: Other(8), client_cast_id: 7))
    == Error(bit_stream.ValueDoesNotFit("action", 3, 8))
    as "an action of 4 bits does not fit the client's 3-bit field"
  assert stuck_recall.encode(StuckRecall(
      action: RecallBind,
      client_cast_id: 0x1_0000_0000,
    ))
    == Error(bit_stream.ValueDoesNotFit("client_cast_id", 32, 0x1_0000_0000))
    as "a value of 33 bits does not fit the client's 32-bit field"
  use #(number, client_cast_id) <- qcheck.given(qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: 7),
    qcheck.bounded_int(from: 0, to: largest_32_bit_value),
  ))
  message_support.assert_codec(
    name: "0x831 over any action and cast id",
    body: message_support.packed([#(3, number), #(32, client_cast_id)]),
    value: StuckRecall(
      action: recall_action.from_value(number),
      client_cast_id:,
    ),
    encode: stuck_recall.encode,
    decode: stuck_recall.decode,
  )
}
