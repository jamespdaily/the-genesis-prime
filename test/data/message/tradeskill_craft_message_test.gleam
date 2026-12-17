//// The craft messages: the client's press 0x852 and the server's end of a craft 0x853. Expected
//// values come from these places.
//// - `opcode.0x852`, writer 0x1405a1970 (CraftItem, registered at 0x14006c290.c:1092): four
////   32-bit words in this order: the client's cast id, the station's unit id, the
////   TradeskillSchematic2 id and the count, 16 bytes. The bit stream puts each field from the
////   lowest bit up (`message_support.packed`), so the body is the widths of the client's code,
////   and the bytes owe nothing to the codec under test. The writer never makes a shorter body,
////   so a shorter one is bytes the client's own reader would refuse and the connection ends
////   (CLAUDE.md, "Decode client bytes").
//// - `opcode.0x853`, reader 0x1400a4560 (registered at 0x14006c290.c:1066, no writer): 1 bit (the pass flag), 15 bits (the schematic id), 18
////   bits (the output item's Item2 id), 32 bits the reader never uses, 32 bits (the hot-or-cold
////   result, 3 when there is none), 4 bits (the direction), 32 bits (the experience), a 32-bit
////   count, then that many 32-bit words (the returned materials). Worked by hand for a pass of
////   schematic 1243 making item 14892 with 40 experience and no returned material: 166 bits,
////   so 21 bytes.
////
//// Gap: no vector is a client's or a recording's bytes. The live sitting of this step shows the
//// client taking the 0x853 and the server taking the 0x852.

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_result.{TradeskillCraftResult}
import gleam/bit_array
import gleam/int
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const largest_32_bit_value = 4_294_967_295

pub fn the_craft_request_decodes_to_typed_values_and_a_refused_byte_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let body =
    message_support.packed([#(32, 7), #(32, 5000), #(32, 1243), #(32, 1)])
  assert body == <<7, 0, 0, 0, 0x88, 0x13, 0, 0, 0xDB, 0x04, 0, 0, 1, 0, 0, 0>>
    as "the hand-worked bytes: four 32-bit words, the low byte first"
  message_support.assert_codec(
    name: "0x852 (opcode.0x852)",
    body:,
    value: TradeskillCraft(
      client_cast_id: 7,
      station_unit_id: 5000,
      schematic_id: 1243,
      count: 1,
    ),
    encode: tradeskill_craft.encode,
    decode: tradeskill_craft.decode,
  )
  assert intent_support.crafting(body:)
    == TradeskillCraft(
      client_cast_id: 7,
      station_unit_id: 5000,
      schematic_id: 1243,
      count: 1,
    )
    as "the whole sixteen bytes are the intent of the message"
  list.each([0, 1, 4, 8, 12, 15], fn(length) {
    let assert Ok(shorter) = bit_array.slice(body, 0, length)
      as "a prefix of the sixteen bytes exists"
    assert intent_support.refused_as_undecoded(
      outcome: intent.for_unit(
        message_id: tradeskill_craft.message_id,
        body: shorter,
      ),
      message_id: tradeskill_craft.message_id,
    )
      as {
        "a body of " <> int.to_string(length) <> " bytes is refused under 0x852"
      }
  })
  assert tradeskill_craft.encode(TradeskillCraft(
      client_cast_id: 0x1_0000_0000,
      station_unit_id: 0,
      schematic_id: 0,
      count: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit("client_cast_id", 32, 0x1_0000_0000))
    as "a value of 33 bits does not fit the client's 32-bit field"
  let word = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  use #(client_cast_id, station_unit_id, schematic_id, count) <- qcheck.given(
    qcheck.tuple4(word(), word(), word(), word()),
  )
  message_support.assert_codec(
    name: "0x852 over any four words",
    body: message_support.packed([
      #(32, client_cast_id),
      #(32, station_unit_id),
      #(32, schematic_id),
      #(32, count),
    ]),
    value: TradeskillCraft(
      client_cast_id:,
      station_unit_id:,
      schematic_id:,
      count:,
    ),
    encode: tradeskill_craft.encode,
    decode: tradeskill_craft.decode,
  )
}

fn result_body(
  pass pass: Int,
  schematic schematic: Int,
  item item: Int,
  experience experience: Int,
  returned returned: List(Int),
) -> BitArray {
  message_support.packed(
    list.flatten([
      [
        #(1, pass),
        #(15, schematic),
        #(18, item),
        #(32, 0),
        #(32, 3),
        #(4, 0),
        #(32, experience),
        #(32, list.length(returned)),
      ],
      list.map(returned, fn(word) { #(32, word) }),
    ]),
  )
}

pub fn the_craft_result_carries_every_field_traced_to_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  let body =
    result_body(
      pass: 1,
      schematic: 1243,
      item: 14_892,
      experience: 40,
      returned: [],
    )
  assert bit_array.byte_size(body) == 21
    as "1 + 15 + 18 + 32 + 32 + 4 + 32 + 32 is 166 bits, so 21 bytes"
  message_support.assert_codec(
    name: "0x853 (opcode.0x853) of a pass",
    body:,
    value: TradeskillCraftResult(
      pass: 1,
      schematic_id: 1243,
      item2_id: 14_892,
      field_4: 0,
      hot_or_cold: 3,
      direction: 0,
      experience: 40,
      returned_materials: [],
    ),
    encode: tradeskill_craft_result.encode,
    decode: tradeskill_craft_result.decode,
  )
  message_support.assert_codec(
    name: "0x853 (opcode.0x853) of an end without a go, which the client reads as pass 0",
    body: result_body(
      pass: 0,
      schematic: 1243,
      item: 0,
      experience: 0,
      returned: [],
    ),
    value: TradeskillCraftResult(
      pass: 0,
      schematic_id: 1243,
      item2_id: 0,
      field_4: 0,
      hot_or_cold: 3,
      direction: 0,
      experience: 0,
      returned_materials: [],
    ),
    encode: tradeskill_craft_result.encode,
    decode: tradeskill_craft_result.decode,
  )
  message_support.assert_codec(
    name: "0x853 with two returned materials",
    body: result_body(
      pass: 1,
      schematic: 1243,
      item: 14_892,
      experience: 40,
      returned: [14_781, 14_982],
    ),
    value: TradeskillCraftResult(
      pass: 1,
      schematic_id: 1243,
      item2_id: 14_892,
      field_4: 0,
      hot_or_cold: 3,
      direction: 0,
      experience: 40,
      returned_materials: [14_781, 14_982],
    ),
    encode: tradeskill_craft_result.encode,
    decode: tradeskill_craft_result.decode,
  )
  assert tradeskill_craft_result.encode(
      TradeskillCraftResult(
        pass: 2,
        schematic_id: 0,
        item2_id: 0,
        field_4: 0,
        hot_or_cold: 3,
        direction: 0,
        experience: 0,
        returned_materials: [],
      ),
    )
    == Error(bit_stream.ValueDoesNotFit("pass", 1, 2))
    as "a pass of 2 does not fit the client's 1-bit field"
  assert tradeskill_craft_result.encode(
      TradeskillCraftResult(
        pass: 1,
        schematic_id: 32_768,
        item2_id: 0,
        field_4: 0,
        hot_or_cold: 3,
        direction: 0,
        experience: 0,
        returned_materials: [],
      ),
    )
    == Error(bit_stream.ValueDoesNotFit("schematic_id", 15, 32_768))
    as "a schematic id of 16 bits does not fit the client's 15-bit field"
  assert tradeskill_craft_result.encode(
      TradeskillCraftResult(
        pass: 1,
        schematic_id: 0,
        item2_id: 262_144,
        field_4: 0,
        hot_or_cold: 3,
        direction: 0,
        experience: 0,
        returned_materials: [],
      ),
    )
    == Error(bit_stream.ValueDoesNotFit("item2_id", 18, 262_144))
    as "an item id of 19 bits does not fit the client's 18-bit field"
  assert tradeskill_craft_result.encode(
      TradeskillCraftResult(
        pass: 1,
        schematic_id: 0,
        item2_id: 0,
        field_4: 0,
        hot_or_cold: 3,
        direction: 16,
        experience: 0,
        returned_materials: [],
      ),
    )
    == Error(bit_stream.ValueDoesNotFit("direction", 4, 16))
    as "a direction of 5 bits does not fit the client's 4-bit field"
  let word = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  use #(experience, hot_or_cold, returned) <- qcheck.given(qcheck.tuple3(
    word(),
    word(),
    message_support.few(word()),
  ))
  message_support.assert_codec(
    name: "0x853 over any experience, hot-or-cold and returned list",
    body: message_support.packed(
      list.flatten([
        [
          #(1, 1),
          #(15, 270),
          #(18, 14_838),
          #(32, 0),
          #(32, hot_or_cold),
          #(4, 0),
          #(32, experience),
          #(32, list.length(returned)),
        ],
        list.map(returned, fn(word) { #(32, word) }),
      ]),
    ),
    value: TradeskillCraftResult(
      pass: 1,
      schematic_id: 270,
      item2_id: 14_838,
      field_4: 0,
      hot_or_cold:,
      direction: 0,
      experience:,
      returned_materials: returned,
    ),
    encode: tradeskill_craft_result.encode,
    decode: tradeskill_craft_result.decode,
  )
}
