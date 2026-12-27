//// The circuit craft's messages: the client's finish 0x84f and the server's current craft
//// 0x854. Expected values come from these places.
//// - `opcode.0x84f`, writer 0x1400a5d70 and sender 0x1405a1ee0: 32 bits the client's cast id,
////   32 the station's unit id, 32 the TradeskillSchematic2 id, 64 the property word (byte i the
////   property of entry i plus 1, the top byte the version 1), 18 the power core's Item2 id, 32
////   the split step, a count of 3 bits (always 5) and that many charges of 32 bits, signed. The
////   body is packed from the widths of the client's code, so the bytes owe nothing to the codec
////   under test.
//// - `opcode.0x854.circuit_words`: the second circuit word holds the version 1 in its low byte
////   and then, from bit 8, a 3-bit group for each of the five entries; the first pins no
////   property and stays 0.

import connection/intent_support
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/data/message/tradeskill_circuit_finish.{
  TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_current_craft
import genesis_prime/data/world/grid_point
import genesis_prime/platform/store/store.{CurrentCraft}
import gleam/list
import gleam/option.{Some}
import support/message_support
import tools/owned_test

pub fn the_circuit_finish_reads_the_bits_the_client_writes_test() -> Nil {
  use <- owned_test.run(60_000)
  // One click up on entry 0, one click down on entry 1: -1 is the word 0xFFFFFFFF.
  let body =
    message_support.packed([
      #(32, 7),
      #(32, 5000),
      #(32, 5617),
      #(64, 0x0100000000002321),
      #(18, 84_107),
      #(32, 0),
      #(3, 5),
      #(32, 1),
      #(32, 0xFFFF_FFFF),
      #(32, 0),
      #(32, 0),
      #(32, 0),
    ])
  let finish =
    TradeskillCircuitFinish(
      client_cast_id: 7,
      station_unit_id: 5000,
      schematic_id: 5617,
      property_word: 0x0100000000002321,
      core_item2_id: 84_107,
      split_step: 0,
      charges: [1, 0xFFFF_FFFF, 0, 0, 0],
    )
  message_support.assert_codec(
    name: "0x84f (opcode.0x84f)",
    body:,
    value: finish,
    encode: tradeskill_circuit_finish.encode,
    decode: tradeskill_circuit_finish.decode,
  )
  assert intent_support.circuit_finishing(body:) == finish
    as "the whole body is the unit's intent"
  assert list.map(finish.charges, circuit_craft.signed) == [1, -1, 0, 0, 0]
    as "the charges are read signed"
  assert circuit_craft.signed(0x0800_0000) == 134_217_728
  assert circuit_craft.signed(0x8000_0000) == -2_147_483_648
}

pub fn the_current_craft_carries_an_element_for_each_socket_test() -> Nil {
  use <- owned_test.run(60_000)
  // Entry 0 holds Air (1) and entry 1 Fire (4): 1 + 4 x 8 = 33.
  let craft =
    CurrentCraft(
      craft_id: 1,
      tradeskill_schematic2_id: 5617,
      craft_count: 1,
      additive_count: 0,
      marker: grid_point.origin,
      socket_groups: 33,
    )
  let assert Ok(message) =
    tradeskill_current_craft.decode(grid_craft.frame(current: Some(craft)).body)
    as "the frame is an 0x854"
  assert message.schematic_id == 5617
  assert message.circuit_stat_word == 0 as "no starting property is pinned"
  assert message.circuit_rune_word == 1 + 33 * 256
    as "the version and the two elements"
  let assert Ok(grid) =
    tradeskill_current_craft.decode(
      grid_craft.frame(current: Some(CurrentCraft(..craft, socket_groups: 0))).body,
    )
    as "the frame is an 0x854"
  assert grid.circuit_rune_word == 0 as "a grid craft has no circuit word"
}
