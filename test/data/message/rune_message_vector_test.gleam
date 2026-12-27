//// The messages of the rune slots at the widths of the client's code, built apart from the
//// codec under test (`message_support.packed`).
//// - `opcode.0x85b`: the item's guid in 64 bits, a count in 32 bits and as many 32-bit ids.
//// - `opcode.0x56d`: the guid in 64 bits, the rune slot word in 32, a count in 4 bits and as
////   many 32-bit ids; the client copies them into eight words, so 8 at most (`0x14056aba0`).
//// - `opcode.0x85d`: one result code of 4 bits.

import genesis_prime/data/message/code_enum_tradeskill_result.{RuneExists}
import genesis_prime/data/message/item_runes_changed.{ItemRunesChanged}
import genesis_prime/data/message/rune_install_request.{RuneInstallRequest}
import genesis_prime/data/message/rune_result.{RuneResult}
import gleam/list
import support/message_support
import tools/owned_test

const guid = 0x1122334455667788

pub fn rune_message_vectors_test() -> Nil {
  use <- owned_test.run(5000)
  assert rune_install_request.decode(
      message_support.packed([#(64, guid), #(32, 2), #(32, 78_240), #(32, 0)]),
    )
    == Ok(RuneInstallRequest(item_guid: guid, rune_item_ids: [78_240, 0]))
  let ids = [78_240, 0, 78_247, 0, 0, 0, 0, 78_250]
  assert item_runes_changed.encode(ItemRunesChanged(
      item_guid: guid,
      rune_slots: 0x0fedcb80,
      rune_item_ids: ids,
    ))
    == Ok(
      message_support.packed(list.append(
        [#(64, guid), #(32, 0x0fedcb80), #(4, 8)],
        list.map(ids, fn(id) { #(32, id) }),
      )),
    )
  assert rune_result.encode(RuneResult(result: RuneExists))
    == Ok(message_support.packed([#(4, 7)]))
}
