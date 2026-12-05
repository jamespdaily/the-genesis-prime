//// The client's 0x98, the right-click of a Transmat Terminal (`opcode.0x98`): the body is the
//// two 32-bit words its writer 0x14007ec70 makes, the cast's id then the unit's, 8 bytes. The
//// writer never makes a shorter body, so a shorter one is bytes the client's own reader would
//// refuse and the connection ends (CLAUDE.md, "Decode client bytes").

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/cast_bind_point.{CastBindPoint}
import gleam/bit_array
import gleam/int
import gleam/list
import support/message_support
import tools/owned_test

pub fn a_cast_bind_point_message_cut_short_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let body = message_support.packed([#(32, 7), #(32, 5000)])
  assert intent_support.binding(body:)
    == CastBindPoint(client_cast_id: 7, target_unit_id: 5000)
    as "the whole eight bytes are the intent of the message"
  list.each([0, 1, 2, 3, 4, 5, 6, 7], fn(length) {
    let assert Ok(shorter) = bit_array.slice(body, 0, length)
      as "a prefix of the eight bytes exists"
    assert intent_support.refused_as_undecoded(
      outcome: intent.for_unit(
        message_id: cast_bind_point.message_id,
        body: shorter,
      ),
      message_id: cast_bind_point.message_id,
    )
      as {
        "a body of " <> int.to_string(length) <> " bytes is refused under 0x98"
      }
  })
}
