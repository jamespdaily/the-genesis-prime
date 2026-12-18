//// The player report 0x06C5 the client sends, against the client's own writer, and the fact
//// records that name it. Expected values come from these places.
//// - `opcode.0x6c5`, writer 0x14009fd30 (sent by SendIncidentReport 0x14073e640): the reported
////   identity (14 bits of realm, 64 bits of character id), the reason in 3 bits, the source in
////   4 bits, the text (a wide text), a 64-bit context, a 32-bit float (the days from now of the
////   report's time) and one bit (ignore the player permanently).
//// - No vector of it is in the fact file, the repository or the recordings of this server, so the
////   bodies below are the widths of the client's code in its order (`message_support.packed`),
////   with the float as its 32 bits (0xBF000000 is -0.5, 0xBFC00000 is -1.5), and owe nothing to
////   the codec under test.

import genesis_prime/data/message/player_report.{PlayerReport}
import gleam/list
import gleam/option.{None, Some}
import simplifile
import support/fact_file
import support/message_support
import tools/coverage/fact_record
import tools/message_schema
import tools/owned_test

const largest_14_bit_value = 16_383

const largest_64_bit_value = 18_446_744_073_709_551_615

/// The widths of the client's writer 0x14009fd30, in its order; the float is given as its bits.
fn bits(
  realm_id realm_id: Int,
  character_id character_id: Int,
  reason reason: Int,
  source source: Int,
  text text: String,
  context_id context_id: Int,
  float_bits float_bits: Int,
  ignore_permanently ignore_permanently: Int,
) -> List(#(Int, Int)) {
  list.flatten([
    [#(14, realm_id), #(64, character_id), #(3, reason), #(4, source)],
    message_support.basic_text_bits(text:),
    [#(64, context_id), #(32, float_bits), #(1, ignore_permanently)],
  ])
}

pub fn player_report_codec_test() -> Nil {
  use <- owned_test.run(60_000)
  // A report from the typed name (the identity zero: realm 0, id 0, `0x1407058b0`), one of a chat
  // line, one of a unit with the ignore bit, and the edges: the largest identity and context, and
  // the largest reason and source the fields hold.
  list.each(
    [
      #("a report from the typed name", 0, 0, 0, 0, "Zed Qu", 0, 0x0, 0),
      #(
        "a report of a chat line",
        5,
        1_000_001,
        0,
        5,
        "Buy gold",
        0,
        0xBF000000,
        0,
      ),
      #(
        "a report of a unit with the ignore bit",
        5,
        1_000_001,
        3,
        4,
        "",
        4_000_001,
        0xBFC00000,
        1,
      ),
      #(
        "the largest numbers",
        largest_14_bit_value,
        largest_64_bit_value,
        7,
        15,
        "Edge",
        largest_64_bit_value,
        0x0,
        1,
      ),
    ],
    fn(row) {
      let #(
        name,
        realm_id,
        character_id,
        reason,
        source,
        text,
        context_id,
        float_bits,
        ignore_permanently,
      ) = row
      message_support.assert_codec(
        name: "0x6c5, " <> name,
        body: message_support.packed(bits(
          realm_id:,
          character_id:,
          reason:,
          source:,
          text:,
          context_id:,
          float_bits:,
          ignore_permanently:,
        )),
        value: PlayerReport(
          realm_id:,
          character_id:,
          reason:,
          source:,
          text:,
          context_id:,
          days_from_now: float_bits,
          ignore_permanently:,
        ),
        encode: player_report.encode,
        decode: player_report.decode,
      )
    },
  )
}

pub fn the_fact_records_name_the_player_report_test() -> Nil {
  use <- owned_test.run(10_000)
  assert fact_record.has_record(facts: fact_file.records(), key: "opcode.0x6c5")
    as "the fact file holds opcode.0x6c5"
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert [message] =
    list.filter(schema.messages, fn(message) { message.id == 0x06C5 })
    as "the schema holds message 0x06C5"
  assert list.map(message.fields, fn(field) { field.name })
    == [
      "realm_id",
      "character_id",
      "reason",
      "source",
      "text",
      "context_id",
      "days_from_now",
      "ignore_permanently",
    ]
    as "the report holds the identity, the reason, the source, the text, the context, the days and the ignore bit"
  list.each(message.fields, fn(field) {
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
