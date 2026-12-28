//// The client's resource conversion, against the widths of the client's writer. The expected
//// bytes are packed by hand (`message_support.packed`), so they owe nothing to the codec under
//// test.
//// - `opcode.0xd7`: the ResourceConversion id in 14 bits, the amount of the source in 32 and an
////   item's guid in 64. Every value uses more bits than a narrower field would hold.

import genesis_prime/character/intent/character as intent_character
import genesis_prime/connection/intent
import genesis_prime/data/message/client_request
import genesis_prime/data/message/conversion_asked
import genesis_prime/data/message/resource_convert.{ResourceConvert}
import support/message_support
import tools/owned_test

const conversion_id = 10_842

const amount = 0x89ABCDEF

const item_guid = 0x0123456789ABCDEF

pub fn the_conversion_request_reads_the_bits_the_client_writes_test() -> Nil {
  use <- owned_test.run(5000)
  let body =
    message_support.packed([
      #(14, conversion_id),
      #(32, amount),
      #(64, item_guid),
    ])
  assert intent.for_character(message_id: 0x00D7, body:)
    == Ok(
      intent_character.AfterUnit(
        client_request.Conversion(
          conversion_asked.ResourceConvert(ResourceConvert(
            conversion_id:,
            amount:,
            item_guid:,
          )),
        ),
      ),
    )
}
