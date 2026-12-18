//// The bug report 0x0830 and the suggestion 0x0833 the client sends, against the client's own
//// writers, and the fact records that name them. Expected values come from these places.
//// - `opcode.0x830`, writer 0x14007c990 (sent by GameLib.ReportBug 0x140700340): the BugSubcategory
////   id in 16 bits (0 when the caller gave none), the unit id in 32 bits (0 for none), the quest id
////   in 32 bits (0 for none), then the description (a wide text).
//// - `opcode.0x833`, writer 0x14007ae80: one wide text (sent by the slash handler 0x14063b9f0).
//// - Neither has a vector in the fact file, the repository or the recordings of this server, so
////   the bodies below are the widths of the client's code in its order (`message_support.packed`),
////   and owe nothing to the codec under test.

import genesis_prime/data/message/bug_report.{BugReport}
import genesis_prime/data/message/suggestion.{Suggestion}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import qcheck
import simplifile
import support/fact_file
import support/message_support
import tools/coverage/fact_record
import tools/message_schema
import tools/owned_test

const largest_16_bit_value = 65_535

const largest_32_bit_value = 4_294_967_295

/// The widths of the client's writer 0x14007c990, in its order.
fn bug_report_bits(
  subcategory_id subcategory_id: Int,
  unit_id unit_id: Int,
  quest_id quest_id: Int,
  description description: String,
) -> List(#(Int, Int)) {
  list.flatten([
    [#(16, subcategory_id), #(32, unit_id), #(32, quest_id)],
    message_support.basic_text_bits(text: description),
  ])
}

pub fn support_codecs_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  // A report as the stock window sends it, one with a unit and a quest, and the edges: no text
  // and the largest numbers each field holds.
  list.each(
    [
      #("a plain report", 7, 0, 0, "The door sticks"),
      #("a report of a unit and a quest", 38, 4_000_001, 88, "It is stuck"),
      #("an empty text", 1, 0, 0, ""),
      #(
        "the largest numbers",
        largest_16_bit_value,
        largest_32_bit_value,
        largest_32_bit_value,
        "Edge",
      ),
    ],
    fn(row) {
      let #(name, subcategory_id, unit_id, quest_id, description) = row
      message_support.assert_codec(
        name: "0x830, " <> name,
        body: message_support.packed(bug_report_bits(
          subcategory_id:,
          unit_id:,
          quest_id:,
          description:,
        )),
        value: BugReport(subcategory_id:, unit_id:, quest_id:, description:),
        encode: bug_report.encode,
        decode: bug_report.decode,
      )
    },
  )
  list.each(["More benches", ""], fn(text) {
    message_support.assert_codec(
      name: "0x833 of '" <> text <> "'",
      body: message_support.packed(message_support.basic_text_bits(text:)),
      value: Suggestion(text:),
      encode: suggestion.encode,
      decode: suggestion.decode,
    )
  })
}

pub fn support_codecs_round_trip_over_any_values_test() -> Nil {
  use <- owned_test.run(60_000)
  // The text draws its edges now and then: empty, the 7-bit count's last length (127) and the
  // first that needs the 15-bit count (128).
  let text =
    qcheck.from_weighted_generators(
      #(
        7,
        qcheck.generic_string(
          qcheck.alphanumeric_ascii_codepoint(),
          qcheck.bounded_int(from: 0, to: 40),
        ),
      ),
      [
        #(1, qcheck.return("")),
        #(1, qcheck.return(string.repeat("n", 127))),
        #(1, qcheck.return(string.repeat("n", 128))),
        #(1, qcheck.return(string.repeat("n", 500))),
      ],
    )
  let number = fn(largest) {
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest))],
    )
  }
  use #(subcategory_id, unit_id, quest_id, description) <- qcheck.given(
    qcheck.tuple4(
      number(largest_16_bit_value),
      number(largest_32_bit_value),
      number(largest_32_bit_value),
      text,
    ),
  )
  message_support.assert_codec(
    name: "0x830 over any values",
    body: message_support.packed(bug_report_bits(
      subcategory_id:,
      unit_id:,
      quest_id:,
      description:,
    )),
    value: BugReport(subcategory_id:, unit_id:, quest_id:, description:),
    encode: bug_report.encode,
    decode: bug_report.decode,
  )
  message_support.assert_codec(
    name: "0x833 over any text",
    body: message_support.packed(message_support.basic_text_bits(
      text: description,
    )),
    value: Suggestion(text: description),
    encode: suggestion.encode,
    decode: suggestion.decode,
  )
}

pub fn the_fact_records_name_each_report_message_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(["opcode.0x830", "opcode.0x833"], fn(key) {
    assert fact_record.has_record(facts: fact_file.records(), key:)
      as { "the fact file holds " <> key }
  })
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let fields =
    list.filter(schema.messages, fn(message) {
      message.id == 0x0830 || message.id == 0x0833
    })
    |> list.flat_map(fn(message) { message.fields })
  assert list.map(fields, fn(field) { field.name })
    == ["subcategory_id", "unit_id", "quest_id", "description", "text"]
    as "the bug report holds a subcategory, a unit, a quest and a description, and the suggestion holds a text"
  list.each(fields, fn(field) {
    let keys =
      list.filter_map([field.evidence, field.named_by, field.safe_by], fn(key) {
        case key {
          Some(key) -> Ok(key)
          None -> Error(Nil)
        }
      })
    assert keys != [] as { field.name <> " names its evidence" }
    list.each(keys, fn(key) {
      assert fact_record.has_record(facts: fact_file.records(), key:)
        as {
          field.name <> ": the evidence key " <> key <> " is in the fact file"
        }
    })
  })
}
