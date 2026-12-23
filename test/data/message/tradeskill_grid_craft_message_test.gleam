//// The grid craft's messages: the client's start 0x851, additive 0x84a, finish 0x850 and abandon
//// 0x84d, and the server's current craft 0x854. Expected values come from these places.
//// - `opcode.0x851`, `opcode.0x84a`, `opcode.0x850`, `opcode.0x84d`: the widths of the client's
////   writers, packed from the lowest bit up (`message_support.packed`), so the bytes owe nothing to
////   the codec under test. A writer never makes a shorter body, so a shorter one is bytes the
////   client's own reader would refuse and the connection ends (CLAUDE.md, "Decode client bytes").
//// - `opcode.0x854`, `vector.opcode.0x854.body`: the client's own reader accepts those 69 bytes
////   whole, reading 545 bits of them.

import connection/intent_support
import genesis_prime/character/intent/character
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/connection/intent
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_additive_add.{TradeskillAdditiveAdd}
import genesis_prime/data/message/tradeskill_craft_abandon.{
  TradeskillCraftAbandon,
}
import genesis_prime/data/message/tradeskill_current_craft.{
  TradeskillCurrentCraft,
}
import genesis_prime/data/message/tradeskill_grid_craft.{TradeskillGridCraft}
import genesis_prime/data/message/tradeskill_grid_finish.{TradeskillGridFinish}
import genesis_prime/unit/intent/unit
import gleam/bit_array
import gleam/int
import support/message_support
import tools/owned_test

/// An Item2 id that takes all 18 bits of the client's field.
const wide_item = 131_073

/// A body of the oracle: schematic 272, one craft, two additives, the marker at (0.5, -0.25).
const current_craft_vector =
  "1001000000000000000000000080000000000100000000000000000000000000000000000000000000000000000000000000007e0000007d0100007f0000007f0000007f00"

/// Asserts that every prefix of `body` is refused under `message_id` by `decode`.
fn assert_short_refused(
  message_id message_id: Int,
  body body: BitArray,
  decode decode: fn(BitArray) -> Bool,
) -> Nil {
  int.range(
    from: 0,
    to: bit_array.byte_size(body),
    with: Nil,
    run: fn(_, length) {
      let assert Ok(shorter) = bit_array.slice(body, 0, length)
        as "a prefix of the body exists"
      assert decode(shorter)
        as {
          "a body of "
          <> int.to_string(length)
          <> " bytes is refused under "
          <> int.to_string(message_id)
        }
    },
  )
}

pub fn each_grid_craft_message_reads_and_writes_as_the_client_does_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x851: cast id, station unit, schematic, count (32 bits each) and a catalyst (18 bits).
  let start_body =
    message_support.packed([
      #(32, 7),
      #(32, 5000),
      #(32, 272),
      #(32, 1),
      #(18, wide_item),
    ])
  let start =
    TradeskillGridCraft(
      client_cast_id: 7,
      station_unit_id: 5000,
      schematic_id: 272,
      count: 1,
      catalyst_item2_id: wide_item,
    )
  message_support.assert_codec(
    name: "0x851 (opcode.0x851)",
    body: start_body,
    value: start,
    encode: tradeskill_grid_craft.encode,
    decode: tradeskill_grid_craft.decode,
  )
  assert intent.for_character(
      message_id: tradeskill_grid_craft.message_id,
      body: start_body,
    )
    == Ok(character.GridCraft(asked: grid_craft.Starts(press: start)))
    as "0x851 is the character's"
  assert_short_refused(
    message_id: tradeskill_grid_craft.message_id,
    body: start_body,
    decode: fn(shorter) {
      intent_support.refused_as_undecoded(
        outcome: intent.for_character(
          message_id: tradeskill_grid_craft.message_id,
          body: shorter,
        ),
        message_id: tradeskill_grid_craft.message_id,
      )
    },
  )
  // 0x84a: the station unit (32 bits), the additive and the catalyst (18 bits each).
  let added_body =
    message_support.packed([#(32, 5000), #(18, wide_item), #(18, 0)])
  let added =
    TradeskillAdditiveAdd(
      station_unit_id: 5000,
      additive_item2_id: wide_item,
      catalyst_item2_id: 0,
    )
  message_support.assert_codec(
    name: "0x84a (opcode.0x84a)",
    body: added_body,
    value: added,
    encode: tradeskill_additive_add.encode,
    decode: tradeskill_additive_add.decode,
  )
  assert intent.for_character(
      message_id: tradeskill_additive_add.message_id,
      body: added_body,
    )
    == Ok(character.GridCraft(asked: grid_craft.Adds(press: added)))
    as "0x84a is the character's"
  // 0x850: cast id, station unit and schematic, 32 bits each. It is the unit's.
  let finish_body =
    message_support.packed([#(32, 0xFFFF_FFFF), #(32, 5000), #(32, 272)])
  let finish =
    TradeskillGridFinish(
      client_cast_id: 0xFFFF_FFFF,
      station_unit_id: 5000,
      schematic_id: 272,
    )
  message_support.assert_codec(
    name: "0x850 (opcode.0x850)",
    body: finish_body,
    value: finish,
    encode: tradeskill_grid_finish.encode,
    decode: tradeskill_grid_finish.decode,
  )
  assert intent.for_unit(
      message_id: tradeskill_grid_finish.message_id,
      body: finish_body,
    )
    == Ok(unit.GridFinishing(press: finish))
    as "0x850 is the unit's"
  // 0x84d: no body. It is the character's.
  assert tradeskill_craft_abandon.decode(<<>>) == Ok(TradeskillCraftAbandon)
    as "0x84d has no body"
  assert tradeskill_craft_abandon.encode(TradeskillCraftAbandon) == Ok(<<>>)
    as "and none is written"
  assert intent.for_character(
      message_id: tradeskill_craft_abandon.message_id,
      body: <<>>,
    )
    == Ok(character.GridCraft(asked: grid_craft.Abandons))
    as "0x84d is the character's"
  // 0x854, against the bytes the client's own reader accepted.
  message_support.assert_codec(
    name: "0x854 (vector.opcode.0x854.body)",
    body: message_support.hex(current_craft_vector),
    value: TradeskillCurrentCraft(
      schematic_id: 272,
      circuit_stat_word: 0,
      circuit_rune_word: 0,
      craft_count: 1,
      additive_count: 2,
      catalyst_count: 0,
      catalyst_item2_id_1: 0,
      catalyst_item2_id_2: 0,
      catalyst_item2_id_3: 0,
      catalyst_item2_id_4: 0,
      catalyst_item2_id_5: 0,
      global_catalyst_item2_id: 0,
      marker_x: float32.to_bits(0.5),
      marker_y: float32.to_bits(-0.25),
      radius_multiplier: float32.to_bits(1.0),
      unread_multiplier: float32.to_bits(1.0),
      discovery_radius_multiplier: float32.to_bits(1.0),
    ),
    encode: tradeskill_current_craft.encode,
    decode: tradeskill_current_craft.decode,
  )
}
