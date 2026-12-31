//// The messages whose entry in the message schema names their feature, and a body of each made
//// from the widths of its fields in the schema: every field holds a value no field beside it
//// holds, so a codec that swapped two fields or read another width gives other values. A test
//// that takes these needs no line for a message added to a feature.

import genesis_prime/data/message/client_message.{type ClientMessage}
import genesis_prime/data/message/client_request
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/committed_schema
import support/message_support
import tools/message_schema.{type Field, type Message, type Schema}

/// The entries of `required`, less those of these messages that `written` holds no entry
/// for: what a test with a hand-written list compares it with. An entry of any other message
/// stays, so a missing one still fails, and a hand-written one is still compared.
pub fn needing_an_entry(
  required required: List(entry),
  written written: List(entry),
  message_id message_id: fn(entry) -> Int,
) -> List(entry) {
  let routed = list.map(client_request.routes, fn(route) { route.message_id })
  list.filter(required, fn(entry) {
    list.contains(written, entry) || !list.contains(routed, message_id(entry))
  })
}

/// A sample of each of these messages, read from its body.
pub fn samples() -> List(#(Int, ClientMessage)) {
  list.map(bodies(), fn(sample) {
    let #(message, body) = sample
    let assert Ok(decoded) =
      client_message.decode(message_id: message.id, body:)
      as { message.name <> ": the body its fields make decodes" }
    #(message.id, decoded)
  })
}

/// The messages of `bodies` whose feature this process takes.
pub fn taken_by(
  process process: message_schema.Process,
) -> List(#(Message, BitArray)) {
  list.filter(bodies(), fn(sample) {
    let #(message, _) = sample
    option.map(message.route, fn(route) { route.process }) == Some(process)
  })
}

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
  let counts =
    list.filter_map(fields, fn(field) {
      case field.kind {
        message_schema.ArrayOfRecordCountedByField(count_field:, ..) ->
          Ok(count_field)
        _ -> Error(Nil)
      }
    })
  list.index_map(fields, fn(field, index) {
    case field.kind {
      message_schema.Unsigned(bits:, ..) ->
        case list.contains(counts, field.name) {
          True -> [#(bits, 1)]
          False -> [#(bits, pattern(index, bits))]
        }
      message_schema.UnsignedBelow(bits:, limit:) -> [
        #(bits, int.max(limit - 1 - index, 0)),
      ]
      message_schema.Constant(bits:, value:) -> [#(bits, value)]
      message_schema.RawBytes(count:) -> [
        #(count * 8, pattern(index, count * 8)),
      ]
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
      message_schema.ArrayOfFloat32(count_bits:) -> [
        #(count_bits, 1),
        #(32, pattern(index, 32)),
      ]
      // The count, 1, stands in the field the array names.
      message_schema.ArrayOfRecordCountedByField(record:, ..) ->
        record_bits(schema, record)
      // One element for each of the one record of the array it is counted by.
      message_schema.UnsignedArrayCountedBy(bits:, ..) -> [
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

/// The bits of the record of this name, or, for a union, of its first variant's record, whose
/// constant kind picks it.
fn record_bits(schema: Schema, name: String) -> List(#(Int, Int)) {
  let name = case list.find(schema.unions, fn(union) { union.name == name }) {
    Ok(message_schema.Union(variants: [first, ..], ..)) -> first.record
    _ -> name
  }
  let assert Ok(record) =
    list.find(schema.records, fn(record) { record.name == name })
    as { name <> " is a record or a union of records" }
  bits_of(schema:, fields: record.fields)
}

/// A value of `bits` bits that no two neighbours share: its bytes count up from its place.
fn pattern(index: Int, bits: Int) -> Int {
  let value = { index + 1 } * 0x0101_0101_0101_0101 + 0x0706_0504_0302_0100
  int.bitwise_and(value, int.bitwise_shift_left(1, bits) - 1)
}
