//// The codec of the client's salvage request (0x015E). Expected bytes are laid out by
//// `message_support.packed` from the widths the client's own writer gives, not from the codec under
//// test.
//// - `0x14006c290` registers 0x015E with a record of 0x10 bytes; its writer puts the item place
////   as the writer at `0x140088d70` does (a 9-bit location, then a 32-bit bag index; the writer
////   of 0x0149 and 0x0400), then the item's 64-bit guid.
//// - `0x1403c1460` (the salvage sender) fills the place and the guid of the item it was given.

import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import gleam/bit_array
import gleam/list
import support/message_support
import tools/owned_test

pub fn item_salvage_request_codec_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "the first bag slot",
        message_support.packed([#(9, 1), #(32, 0), #(64, 0x0102_0304)]),
        ItemSalvageRequest(
          place: ItemPlace(location: 1, bag_index: 0),
          item_guid: 0x0102_0304,
        ),
      ),
      #(
        "a bag index and a guid above 32 bits",
        message_support.packed([
          #(9, 0),
          #(32, 0x0102_0304),
          #(64, 0x0102_0304_0506_0708),
        ]),
        ItemSalvageRequest(
          place: ItemPlace(location: 0, bag_index: 0x0102_0304),
          item_guid: 0x0102_0304_0506_0708,
        ),
      ),
      #(
        "the largest of every field",
        message_support.packed([
          #(9, 511),
          #(32, 0xFFFF_FFFF),
          #(64, 0xFFFF_FFFF_FFFF_FFFF),
        ]),
        ItemSalvageRequest(
          place: ItemPlace(location: 511, bag_index: 0xFFFF_FFFF),
          item_guid: 0xFFFF_FFFF_FFFF_FFFF,
        ),
      ),
    ],
    fn(case_) {
      let #(name, body, value) = case_
      assert bit_array.byte_size(body) == 14
        as { name <> ": 9 + 32 + 64 bits fill 14 bytes on the wire" }
      message_support.assert_codec(
        name:,
        body:,
        value:,
        encode: item_salvage_request.encode,
        decode: item_salvage_request.decode,
      )
    },
  )
}
