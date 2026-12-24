//// The messages whose entry in the message schema names their feature, and a body of each made
//// from the widths of its fields in the schema: every field holds a value no field beside it
//// holds, so a codec that swapped two fields or read another width gives other values. A test
//// that takes these needs no line for a message added to a feature.

import gleam/int
import gleam/list
import gleam/option.{None}
import support/committed_schema
import support/message_support
import tools/message_schema.{type Field, type Message, type Schema}

/// Each of these messages with the bytes of a body.
pub fn bodies() -> List(#(Message, BitArray)) {
  let schema = committed_schema.read()
  list.filter(schema.messages, fn(message) { message.route != None })
  |> list.map(fn(message) {
    #(message, message_support.packed(bits_of(schema:, fields: message.fields)))
  })
}

fn bits_of(
  schema schema: Schema,
  fields fields: List(Field),
) -> List(#(Int, Int)) {
  list.index_map(fields, fn(field, index) {
    case field.kind {
      message_schema.Unsigned(bits:, ..) -> [#(bits, pattern(index, bits))]
      message_schema.UnsignedBelow(bits:, limit:) -> [
        #(bits, int.max(limit - 1 - index, 0)),
      ]
      message_schema.Constant(bits:, value:) -> [#(bits, value)]
      message_schema.Float32 -> [#(32, pattern(index, 32))]
      message_schema.WideText ->
        message_support.basic_text_bits(text: "text " <> int.to_string(index))
      message_schema.OneRecord(record:) -> record_bits(schema, record)
      message_schema.ArrayOfRecord(count_bits:, record:) -> [
        #(count_bits, 1),
        ..record_bits(schema, record)
      ]
      message_schema.ArrayOfUnsigned(count_bits:, bits:) -> [
        #(count_bits, 1),
        #(bits, pattern(index, bits)),
      ]
      _ ->
        panic as {
          field.name <> " is of a kind this support makes no body for: add it"
        }
    }
  })
  |> list.flatten
}

fn record_bits(schema: Schema, name: String) -> List(#(Int, Int)) {
  let assert Ok(record) =
    list.find(schema.records, fn(record) { record.name == name })
    as { name <> " is a record: a union needs a body of its own here" }
  bits_of(schema:, fields: record.fields)
}

/// A value of `bits` bits that no two neighbours share: its bytes count up from its place.
fn pattern(index: Int, bits: Int) -> Int {
  let value = { index + 1 } * 0x0101_0101_0101_0101 + 0x0706_0504_0302_0100
  int.bitwise_and(value, int.bitwise_shift_left(1, bits) - 1)
}
