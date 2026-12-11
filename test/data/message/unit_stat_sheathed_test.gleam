//// The sheathed stat of a unit's stat change (`genesis_prime/data/message/unit_stat_sheathed`).
//// Expected values come from these places.
//// - `ApplyUnitStat` (`0x1403d9a60`) case 15 calls SetUnitSheathed (`0x140470650`) with the
////   stat's integer: a non-zero value sheathes the weapon and 0 draws it (`unit.weapon_sheathed`).
//// - `opcode.0x938`: the body is the unit id in 32 bits, the stat in 5 bits and the integer in
////   32 bits, least significant bit first, so stat 15 with 0 is `0f` in the fifth byte and with
////   1 is `2f` (the integer's lowest bit is bit 5 of that byte).

import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_sheathed.{UnitStatSheathed}
import support/message_support
import tools/owned_test

pub fn a_stat_15_frame_encodes_as_the_clients_integer_stat_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "0x938 stat 15, drawn",
    body: <<0x01, 0x10, 0x00, 0x00, 0x0f, 0x00, 0x00, 0x00, 0x00>>,
    value: UnitStatChanged(
      unit_id: 0x1001,
      change: unit_stat_change.Sheathed(UnitStatSheathed(value: 0)),
    ),
    encode: unit_stat_changed.encode,
    decode: unit_stat_changed.decode,
  )
  message_support.assert_codec(
    name: "0x938 stat 15, sheathed",
    body: <<0x01, 0x10, 0x00, 0x00, 0x2f, 0x00, 0x00, 0x00, 0x00>>,
    value: UnitStatChanged(
      unit_id: 0x1001,
      change: unit_stat_change.Sheathed(UnitStatSheathed(value: 1)),
    ),
    encode: unit_stat_changed.encode,
    decode: unit_stat_changed.decode,
  )
  Nil
}
