//// The coverage measure's lines for the answers the client sends only after a
//// message the server does not send. Expected values come from these places.
//// - The client's records of the two answers and their asking messages:
////   `opcode.0x33f` is sent only for a survey offered by 0x33e, `opcode.0x7b6`
////   only in answer to 0x78c.
//// - The schema: `schema.toml` holds neither 0x33e nor 0x78c as a message the
////   server sends, so the line is true. A schema that holds one of them takes
////   that answer's line away, since the server can then ask.

import gleam/list
import gleam/string
import simplifile
import tools/coverage/engine.{type Missing, Missing}
import tools/coverage/measurement.{DecodedMissing, Measured, TypeLine}
import tools/coverage_support
import tools/message_generator
import tools/message_schema
import tools/owned_test
import unitest

fn line_of(lines: List(Missing), id: Int) -> Result(Missing, Nil) {
  list.find(lines, fn(line) { line.type_number == id })
}

pub fn coverage_lists_survey_and_addon_answers_as_never_asked_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("coverage")
  // No message of the server asks: both answers have a line with the asking
  // message, the fact key of the answer and the reason.
  let lines = engine.never_asked(server_ids: [])
  let assert Ok(Missing(reason: survey, fact_key: survey_key, ..)) =
    line_of(lines, 0x033F)
    as "0x33f, the survey answer, has a line"
  let assert Ok(Missing(reason: addon, fact_key: addon_key, ..)) =
    line_of(lines, 0x07B6)
    as "0x7b6, the addon report, has a line"
  assert survey_key == "opcode.0x33f" as "the survey line cites the client's record"
  assert addon_key == "opcode.0x7b6" as "the addon line cites the client's record"
  assert string.contains(survey, "0x33e") && string.contains(addon, "0x78c")
    as "each reason names the message the client waits for"
  assert string.contains(survey, "only after")
    && string.contains(survey, "never sends")
    && string.contains(addon, "only after")
    && string.contains(addon, "never sends")
    as "each reason says the client sends the answer only after a message the server never sends"
  assert list.length(lines) == 2 as "no other answer has a line"
  // A server message that asks takes that answer's line away.
  assert list.map(engine.never_asked(server_ids: [0x033E]), fn(line) {
      line.type_number
    })
    == [0x07B6]
    as "with 0x33e sent, only the addon line stays"
  assert list.map(engine.never_asked(server_ids: [0x078C]), fn(line) {
      line.type_number
    })
    == [0x033F]
    as "with 0x78c sent, only the survey line stays"
  // The schema holds neither message, so the routing engine lists both lines.
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file is read from the project folder"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let sent =
    list.filter_map(schema.messages, fn(message) {
      case message.direction {
        message_schema.ClientToServer -> Error(Nil)
        message_schema.ServerToClient | message_schema.Both -> Ok(message.id)
      }
    })
  assert !list.contains(sent, 0x033E) && !list.contains(sent, 0x078C)
    as "the schema holds neither 0x33e nor 0x78c as a message the server sends"
  let routing = coverage_support.engine_named("Client message routing")
  coverage_support.assert_gaps_stated(
    declared: routing,
    gaps: list.filter(routing.missing, fn(line) {
      line.type_number == 0x033F || line.type_number == 0x07B6
    }),
    handled: False,
  )
  assert list.length(
      list.filter(routing.missing, fn(line) {
        line.type_number == 0x033F || line.type_number == 0x07B6
      }),
    )
    == 2
    as "the routing engine lists both answers as missing"
  let assert Measured(types:, ..) =
    measurement.from_values(
      engine: routing,
      values: [0x033F, 0x07B6],
      starting: [],
    )
    as "the routing engine is measured"
  list.each([0x033F, 0x07B6], fn(id) {
    let assert Ok(TypeLine(status: DecodedMissing(reason:, ..), ..)) =
      list.find(types, fn(line) { line.type_number == id })
      as "the measure has a line for the answer"
    assert string.contains(reason, "never sends")
      as "the measure prints the reason"
  })
}
