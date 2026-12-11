//// The client's click on a buff icon (`genesis_prime/data/message/cancel_buff`).
//// Expected values come from these places.
//// - `opcode.0x802`: the sender 0x14039cda0 writes one u32, the server cast id of the aura
////   (`cast+0x5c`), with the writer 0x14007d010 and sends it with `SendWorldMessage`, so
////   the body is four bytes, the first the lowest. The client registers a writer only: the
////   oracle's answer for id 2050 with either vector below is `no_reader` ("the client
////   registers a writer only: it never receives this id"), so no reader settles the
////   vectors and the writer is their source. A cast id the server mints is
////   2^31 + unit id * 2^11 + number (`cast_state.cast_id`): 0x80000123 is `23 01 00 80`
////   and 2147485752 is `38 08 00 80`.

import genesis_prime/data/message/cancel_buff.{CancelBuff}
import genesis_prime/data/message/client_message
import gleam/list
import support/message_support
import tools/owned_test

pub fn client_cancel_buff_decodes_one_cast_id_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(0, <<0, 0, 0, 0>>, "the lowest id"),
    #(2_147_485_752, <<0x38, 0x08, 0x00, 0x80>>, "an id the server mints"),
    #(4_294_967_295, <<0xFF, 0xFF, 0xFF, 0xFF>>, "the highest u32"),
  ]
  list.each(rows, fn(row) {
    let #(cast_id, body, why) = row
    assert cancel_buff.decode(body) == Ok(CancelBuff(cast_id:)) as why
    assert cancel_buff.encode(CancelBuff(cast_id:)) == Ok(body)
      as { why <> ", written back as the same four bytes" }
    assert client_message.decode(message_id: cancel_buff.message_id, body:)
      == Ok(client_message.CancelBuff(message: CancelBuff(cast_id:)))
      as { why <> ", under message 0x0802" }
  })
}

pub fn client_cancel_buff_wrong_length_ends_connection_test() -> Nil {
  use <- owned_test.run(5000)
  assert cancel_buff.decode(<<1, 0, 0, 0>>) == Ok(CancelBuff(cast_id: 1))
    as "the four bytes the client writes are read, so the refusals below are of the length"
  let assert Error(_) = cancel_buff.decode(<<1, 0, 0>>)
    as "three bytes end inside the u32"
  let assert Error(_) = cancel_buff.decode(<<1, 0, 0, 0, 0>>)
    as "a fifth byte is more than the client writes"
  let assert Error(_) =
    client_message.decode(message_id: cancel_buff.message_id, body: <<
      1,
      0,
      0,
      0,
      0,
    >>)
    as "a body of five bytes under 0x0802 is refused"
  let assert Error(_) =
    client_message.decode(message_id: cancel_buff.message_id, body: <<1, 0, 0>>)
    as "a body of three bytes under 0x0802 is refused"
  Nil
}

pub fn client_message_vector_cancel_buff_test() -> Nil {
  use <- owned_test.run(5000)
  assert cancel_buff.message_id == 0x0802 as "the client's id 2050 (oracle)"
  let vectors = [
    #("23 01 00 80", 0x80000123),
    #("38 08 00 80", 2_147_485_752),
  ]
  list.each(vectors, fn(vector) {
    let #(hex, cast_id) = vector
    message_support.assert_codec(
      name: "0x802 with the cast id " <> hex,
      body: message_support.hex(hex),
      value: CancelBuff(cast_id:),
      encode: cancel_buff.encode,
      decode: cancel_buff.decode,
    )
  })
}
