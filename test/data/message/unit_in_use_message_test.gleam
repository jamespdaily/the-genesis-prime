//// The in-use message 0x0755 against bytes packed by hand from the client's layout: the reader
//// 0x14007c340 (`opcode.0x755`) takes a unit id of 32 bits and one bit, 33 bits, 5 bytes. The
//// client's oracle accepts `05 00 00 00 01` whole and refuses 4 bytes. Each vector was packed by
//// following the bit stream's rule, the least significant bit of the first byte first, field by
//// field, and shares no code with the codec. The bytes decode to the values, the values encode
//// back to them, and every shorter run of the bytes ends inside a field.

import genesis_prime/data/message/unit_in_use_set.{UnitInUseSet}
import gleam/list
import support/message_support
import tools/owned_test

pub fn message_0x755_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(20_000)
  assert unit_in_use_set.message_id == 0x0755
    as "opcode.0x755: the in-use message is message 0x755"
  list.each(
    [
      #(
        "unit 5 in use, the bytes the client's oracle accepts",
        "05 00 00 00 01",
        #(5, 1),
      ),
      #("unit 5 free", "05 00 00 00 00", #(5, 0)),
      #("every bit set", "ff ff ff ff 01", #(0xFFFFFFFF, 1)),
      #("the unit id's bytes in order", "04 03 02 01 01", #(0x01020304, 1)),
    ],
    fn(vector) {
      let #(name, bytes, #(unit_id, in_use)) = vector
      message_support.assert_codec(
        name: "opcode.0x755, " <> name,
        body: message_support.hex(bytes),
        value: UnitInUseSet(unit_id:, in_use:),
        encode: unit_in_use_set.encode,
        decode: unit_in_use_set.decode,
      )
    },
  )
}
