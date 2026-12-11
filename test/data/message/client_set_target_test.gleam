//// The client's change of the player's target (`genesis_prime/data/message/client_set_target`).
//// Expected values come from these places.
//// - `opcode.0x185`: the body is the unit id, 32 bits, and nothing else; the client writes it
////   with WriteUint32Body (`0x14007d010`) at `0x14055b0e0` (SetPlayerTarget), a 4-byte record in
////   the bit stream's order (least significant bit first), and 0 is no target.
//// - The bodies of the samples are the ones recorded in the sitting 2026-11-21-021531: the unit
////   id 546 is 22 02 00 00, and a clear is four zero bytes.

import genesis_prime/data/message/client_message
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import gleam/list
import tools/owned_test

pub fn client_set_target_reads_the_unit_id_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_set_target.decode(<<0x22, 0x02, 0x00, 0x00>>)
    == Ok(ClientSetTarget(unit_id: 546))
    as "the four bytes 22 02 00 00 are the unit id 546, least significant byte first"
  assert client_set_target.decode(<<0, 0, 0, 0>>)
    == Ok(ClientSetTarget(unit_id: 0))
    as "four zero bytes are the clear of the target"
  assert client_message.decode(message_id: client_set_target.message_id, body: <<
      0x22,
      0x02,
      0x00,
      0x00,
    >>)
    == Ok(
      client_message.ClientSetTarget(message: ClientSetTarget(unit_id: 546)),
    )
    as "message 0x185 is the client's change of the target"
  list.each([0, 1, 546, 4_294_967_295], fn(unit_id) {
    let message = ClientSetTarget(unit_id:)
    let assert Ok(body) = client_set_target.encode(message)
      as "a unit id of 32 bits is written"
    assert client_set_target.decode(body) == Ok(message)
      as "the unit id is read back as it was written"
  })
  assert client_set_target.encode(ClientSetTarget(unit_id: 546))
    == Ok(<<0x22, 0x02, 0x00, 0x00>>)
    as "the body is written as the client writes it"
  let assert Error(_) = client_set_target.decode(<<0x22, 0x02, 0x00>>)
    as "a body short of 32 bits is one the client's reader refuses"
  let assert Error(_) = client_set_target.decode(<<0x22, 0x02, 0x00, 0x00, 0>>)
    as "a byte after the unit id is more than the client writes"
  Nil
}
