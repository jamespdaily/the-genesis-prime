//// The two messages of a bind at a Transmat Terminal: 0x16D (the server tells the client its
//// bind point) and 0x98 (the client casts the terminal's bind spell). Expected values come from
//// these places.
//// - `opcode.0x16d`, reader 0x14008ed80 (registered at 0x14006c290.c:533): one 16-bit value, the
////   BindPoint id. The bit stream puts each field from the lowest bit up
////   (`message_support.packed`), so the body is the widths of the client's code, and the bytes
////   owe nothing to the codec under test. Worked by hand for BindPoint 66: 66, 0 as two bytes.
//// - `opcode.0x98`, writer 0x14007ec70 (registered at 0x14006c290.c:649, size 8): the cast's
////   client id then the primary target's unit id, 32 bits each, the same eight bytes as 0x97's
////   (`opcode.0x97`).
////
//// Gap: no vector is a client's or a recording's bytes. The live sitting of this step shows the
//// client taking the 0x16D.

import genesis_prime/data/message/bind_point.{BindPoint}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_activate
import genesis_prime/data/message/cast_bind_point.{CastBindPoint}
import gleam/int
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const largest_16_bit_value = 65_535

const largest_32_bit_value = 4_294_967_295

pub fn bind_point_message_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  let body = message_support.packed([#(16, 66)])
  assert body == <<66, 0>>
    as "the hand-worked bytes: one 16-bit field, the low byte first"
  message_support.assert_codec(
    name: "0x16D (opcode.0x16d) for BindPoint 66",
    body:,
    value: BindPoint(bind_point_id: 66),
    encode: bind_point.encode,
    decode: bind_point.decode,
  )
  list.each([0, 1, 0xFFFF], fn(bind_point_id) {
    message_support.assert_codec(
      name: "0x16D for BindPoint " <> int.to_string(bind_point_id),
      body: message_support.packed([#(16, bind_point_id)]),
      value: BindPoint(bind_point_id:),
      encode: bind_point.encode,
      decode: bind_point.decode,
    )
  })
  assert bind_point.encode(BindPoint(bind_point_id: 0x10000))
    == Error(bit_stream.ValueDoesNotFit("bind_point_id", 16, 0x10000))
    as "a value of 17 bits does not fit the client's 16-bit field"
  use bind_point_id <- qcheck.given(qcheck.bounded_int(
    from: 0,
    to: largest_16_bit_value,
  ))
  message_support.assert_codec(
    name: "0x16D over any 16-bit value",
    body: message_support.packed([#(16, bind_point_id)]),
    value: BindPoint(bind_point_id:),
    encode: bind_point.encode,
    decode: bind_point.decode,
  )
}

pub fn cast_bind_point_message_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  let body = message_support.packed([#(32, 7), #(32, 5000)])
  assert body == <<7, 0, 0, 0, 0x88, 0x13, 0, 0>>
    as "the hand-worked bytes: the cast id 7, then the unit id 5000, 32 bits each, the low byte first"
  message_support.assert_codec(
    name: "0x98 (opcode.0x98)",
    body:,
    value: CastBindPoint(client_cast_id: 7, target_unit_id: 5000),
    encode: cast_bind_point.encode,
    decode: cast_bind_point.decode,
  )
  let assert Ok(as_0x97) =
    cast_activate.encode(cast_activate.CastActivate(
      client_cast_id: 7,
      target_unit_id: 5000,
    ))
  assert as_0x97 == body
    as "the bytes of 0x97 (opcode.0x97) for the same two values"
  let value = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  use #(client_cast_id, target_unit_id) <- qcheck.given(qcheck.tuple2(
    value(),
    value(),
  ))
  message_support.assert_codec(
    name: "0x98 over any two 32-bit values",
    body: message_support.packed([#(32, client_cast_id), #(32, target_unit_id)]),
    value: CastBindPoint(client_cast_id:, target_unit_id:),
    encode: cast_bind_point.encode,
    decode: cast_bind_point.decode,
  )
}
