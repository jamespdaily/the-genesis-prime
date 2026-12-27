//// The server's message of the player's tradeskill bonuses, 0x84C. Expected values come from
//// these places.
//// - `vector.opcode.0x84c.body`: the client's own reader 0x1400a3ba0 takes both bodies here
////   whole. Each is the values packed in the reader's order and widths.
//// - `opcode.0x84c` and `0x1405e57f0`: what each word of an entry is.

import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_bonus_entry.{TradeskillBonusEntry}
import genesis_prime/data/message/tradeskill_bonus_list.{TradeskillBonusList}
import support/message_support
import tools/owned_test

pub fn the_bonus_list_is_read_whole_by_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_codec(
    name: "0x84c with two entries (vector.opcode.0x84c.body)",
    body: message_support.hex(
      "0200000006000000010000006d010000d60000000000803f070000000c0000001500000004000000000000000000000000000000",
    ),
    value: TradeskillBonusList(bonuses: [
      TradeskillBonusEntry(
        bonus_kind: 6,
        object_id_primary: 1,
        object_id_secondary: 365,
        object_id_tertiary: 214,
        value: float32.to_bits(1.0),
        value_int: 7,
      ),
      TradeskillBonusEntry(
        bonus_kind: 12,
        object_id_primary: 21,
        object_id_secondary: 4,
        object_id_tertiary: 0,
        value: float32.to_bits(0.0),
        value_int: 0,
      ),
    ]),
    encode: tradeskill_bonus_list.encode,
    decode: tradeskill_bonus_list.decode,
  )
  message_support.assert_codec(
    name: "0x84c with no entry (vector.opcode.0x84c.body)",
    body: message_support.hex("00000000"),
    value: TradeskillBonusList(bonuses: []),
    encode: tradeskill_bonus_list.encode,
    decode: tradeskill_bonus_list.decode,
  )
}
