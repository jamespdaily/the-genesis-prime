//// The fields the client's reader reads and discards (`unread_` and a number,
//// in the schema) as `named_fields` drops them to compare what the client
//// requires: each must be a lone number, or removing its `name: value` token
//// from a message's text would take more or less than the field.

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import tools/coverage/fact_record.{Guess}
import tools/message_schema.{type Field, Float32, Unsigned}
import tools/named_fields
import tools/owned_test

const schema_path = "src/genesis_prime/data/message/schema.toml"

/// Every field definition of the schema's messages and records, with the name of
/// the generated type that holds it.
fn definitions() -> List(#(String, Field)) {
  let assert Ok(text) = simplifile.read(schema_path) as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  list.append(
    list.flat_map(schema.messages, fn(message) {
      list.map(message.fields, fn(field) {
        #(message_schema.type_name(message.name), field)
      })
    }),
    list.flat_map(schema.records, fn(record) {
      list.map(record.fields, fn(field) {
        #(message_schema.type_name(record.name), field)
      })
    }),
  )
}

pub fn every_unread_field_of_the_schema_is_scalar_and_the_mask_drops_only_those_test() -> Nil {
  use <- owned_test.run(5000)
  let all = definitions()
  // The test pins the unread fields below, not the schema's size, which
  // changes with every message.
  assert all != [] as "the schema has field definitions"
  let unread =
    list.filter(all, fn(definition) {
      string.starts_with(definition.1.name, "unread_")
    })
  assert list.length(unread) == 36 as "of them are named unread_"
  let scalar =
    list.filter(unread, fn(definition) {
      case { definition.1 }.kind {
        Unsigned(..) | Float32 -> True
        _ -> False
      }
    })
  assert list.length(scalar) == 36
    as "each unread_ field is one number, not an array or a record"
  assert list.count(unread, fn(definition) {
      case { definition.1 }.kind {
        Unsigned(..) -> True
        _ -> False
      }
    })
    == 32
    && list.count(unread, fn(definition) { { definition.1 }.kind == Float32 })
    == 4
    as "32 unsigned and 4 float32"
  let assert Ok(names) = named_fields.from_schema_file()
    as "the schema file reads"
  assert named_fields.unread_fields(names:)
    == list.sort(
      list.map(unread, fn(definition) { #(definition.0, { definition.1 }.name) }),
      fn(a, b) { string.compare(a.0 <> "." <> a.1, b.0 <> "." <> b.1) },
    )
    as "the mask drops exactly the unread_ fields, and no field of another name"
}

pub fn every_unread_field_is_named_by_a_client_fact_that_is_no_guess_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(facts) = fact_record.read() as "the fact file reads"
  let unread =
    list.filter(definitions(), fn(definition) {
      string.starts_with({ definition.1 }.name, "unread_")
    })
  assert list.length(unread) == 36 as "fields are named unread_"
  list.each(unread, fn(definition) {
    let field = definition.1
    let where = definition.0 <> "." <> field.name
    assert field.open == None
      as {
        where
        <> " is open, so the client's reader does not settle that it discards it"
      }
    let assert Some(key) = field.named_by
      as { where <> " names the fact that says the client discards it" }
    assert fact_record.has_record(facts:, key:)
      as { where <> " names " <> key <> ", which the fact file lacks" }
    assert fact_record.grade_of(facts:, key:) != Some(Guess)
      as { where <> ": " <> key <> " is a guess" }
  })
}
