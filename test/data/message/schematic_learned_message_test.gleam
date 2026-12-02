//// The server's message that tells the client of a learned crafting recipe, 0x85F. Expected values
//// come from this place.
//// - `opcode.0x85f`, reader 0x1400a3c60: two 32-bit values (the tradeskill id, the
////   TradeskillSchematic2 id), then two floats of 32 bits each, in that order. The bit stream puts
////   each field from the lowest bit up (`message_support.packed`), so the body is the widths of the
////   client's code in its order, and the bytes owe nothing to the codec under test. Worked by hand
////   for tradeskill 17 and recipe 374 (row 374 of TradeskillSchematic2 has tradeSkillId 17) with
////   both floats 0.0: 17, 374, 0, 0 as 16 bytes with the low byte first.
//// - Handler 0x1403b6760 stores the two floats beside the recipe; what they mean for a recipe an
////   item taught is not read, so the schema marks both open, with no safe_by, and the server
////   writes the row's own vectorX and vectorY (0.0 on a base row such as 374, non-zero on the
////   variant rows: `character_schematic_rule_test` has the variant 1256).
////
//// Gap: no vector is a client's or a recording's bytes. The live sitting of this step shows the
//// client taking the 0x85F.

import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import qcheck
import simplifile
import support/character_tables
import support/message_support
import tools/message_schema
import tools/owned_test

const schema_path = "src/genesis_prime/data/message/schema.toml"

const largest_32_bit_value = 4_294_967_295

pub fn schematic_0x85f_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  let body = message_support.packed([#(32, 17), #(32, 374), #(32, 0), #(32, 0)])
  assert body == <<0x11, 0, 0, 0, 0x76, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0>>
    as "the hand-worked bytes: four 32-bit fields, the low byte first"
  message_support.assert_codec(
    name: "0x85F (opcode.0x85f)",
    body:,
    value: SchematicLearned(
      tradeskill_id: 17,
      tradeskill_schematic2_id: 374,
      field_3: 0,
      field_4: 0,
    ),
    encode: schematic_learned.encode,
    decode: schematic_learned.decode,
  )
  let value = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  use #(tradeskill_id, tradeskill_schematic2_id, field_3, field_4) <- qcheck.given(
    qcheck.tuple4(value(), value(), value(), value()),
  )
  message_support.assert_codec(
    name: "0x85F over any four 32-bit values",
    body: message_support.packed([
      #(32, tradeskill_id),
      #(32, tradeskill_schematic2_id),
      #(32, field_3),
      #(32, field_4),
    ]),
    value: SchematicLearned(
      tradeskill_id:,
      tradeskill_schematic2_id:,
      field_3:,
      field_4:,
    ),
    encode: schematic_learned.encode,
    decode: schematic_learned.decode,
  )
}

pub fn schematic_0x85f_open_floats_are_marked_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(text) = simplifile.read(schema_path)
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert [message] =
    list.filter(schema.messages, fn(message) { message.id == 0x085F })
    as "the schema holds 0x85F once"
  let floats = list.drop(message.fields, 2)
  assert list.map(floats, fn(field) { field.name }) == ["field_3", "field_4"]
    as "the two floats are the third and fourth fields, named by their position"
  list.each(floats, fn(field) {
    let assert Some(question) = field.open
      as { field.name <> " is marked open in the schema" }
    assert string.contains(question, "recipe an item taught")
      as {
        field.name <> "'s question asks what it is for an item-taught recipe"
      }
    assert field.safe_by == None
      as { field.name <> " names no fact that shows its value is safe" }
  })
  let assert Ok(learned) =
    schematic_book.learn(
      known: set.new(),
      tables: character_tables.shared(),
      schematic: 374,
    )
    |> learned_of
  assert schematic_book.frame(message: learned).body
    == message_support.packed([#(32, 17), #(32, 374), #(32, 0), #(32, 0)])
    as "the frame writes both floats 0.0, row 374 being a base row whose vectors are 0.0"
}

fn learned_of(
  learn: schematic_book.Learn,
) -> Result(schematic_learned.SchematicLearned, Nil) {
  case learn {
    schematic_book.Learned(message:) -> Ok(message)
    schematic_book.AlreadyKnown | schematic_book.NoRow -> Error(Nil)
  }
}
