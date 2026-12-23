//// Message 0x00B6 (`genesis_prime/data/message/bag_item_to_bank`), the right-click that
//// moves an item into or out of a bank. Its bytes are the client's writer's
//// (`opcode.0xb6`): the item's guid as 64 bits, then one bit, least significant first.

import genesis_prime/character/item/inventory
import genesis_prime/data/message/bag_item_to_bank.{BagItemToBank}
import support/character_intent_support
import tools/owned_test

pub fn bag_item_to_bank_message_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  let body = <<8, 7, 6, 5, 4, 3, 2, 1, 1>>
  let message = BagItemToBank(item_guid: 0x0102030405060708, into_bank: 1)
  assert bag_item_to_bank.decode(body) == Ok(message)
  assert bag_item_to_bank.encode(message) == Ok(body)
  assert bag_item_to_bank.decode(<<8, 7, 6, 5, 4, 3, 2, 1, 0>>)
    == Ok(BagItemToBank(..message, into_bank: 0))
  // A body with no bit is not the client's.
  assert bag_item_to_bank.decode(<<8, 7, 6, 5, 4, 3, 2, 1>>) != Ok(message)
  // The connection hands it to the character as an inventory request.
  assert character_intent_support.inventory(
      message_id: bag_item_to_bank.message_id,
      body:,
    )
    == inventory.BankMoveRequested(request: message)
}
