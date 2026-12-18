//// Tests of the cast messages: the fact that shows each sent default safe, the
//// item use body, and the names and evidence of the cast results.
////
//// Each named scalar field the server sends a default for keeps `safe_by`, the
//// fact whose statement gives the value sent (`code_rule/schema_evidence` holds
//// the rule for the whole schema; this holds that the key points to the fact
//// that supports the default). The element fields of the lists the server sends
//// empty (initial positions, telegraph positions, missiles, hit entries) carry
//// no `safe_by`: a list with no entries sends none of their values, and each
//// names the fact of its layout with `named_by`, so there is no sent default
//// for a fact to support.

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_message
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use
import gleam/list
import gleam/option.{Some}
import gleam/string
import simplifile
import support/fact_file
import tools/message_schema.{type Field}
import tools/owned_test

const schema_path = "src/genesis_prime/data/message/schema.toml"

/// The named fields of the cast messages the server sends a default for, by the
/// owner's name, with the fact each names and the words of that fact's
/// statement that give the value sent.
const sent_defaults = [
  #(
    "spell_started",
    "caster_item_level",
    "opcode.0x7ff.caster_item_level",
    "Safe value: 0",
  ),
  #("spell_started", "own_cast", "opcode.0x7ff.own_cast", "Safe value: 1"),
  #(
    "spell_started",
    "creature_activate",
    "opcode.0x7ff.activate",
    "Safe value for ability casts: 0",
  ),
  #(
    "spell_effect_info",
    "lifetime_ms",
    "opcode.0x7f4.effect_time",
    "Safe value: 0",
  ),
  #("spell_effect_bit", "unread_2", "opcode.0x7f4.effect_bit", "Safe value: 0"),
  #("spell_failed", "cut_visuals", "opcode.0x7f9", "Safe value for the bit: 0"),
  #("spell_miss", "time_ms", "opcode.0x7fb.time", "Safe value: 0"),
]

fn fields_of(owner owner: String) -> List(Field) {
  let assert Ok(text) = simplifile.read(schema_path)
    as "the schema file is read from the project folder"
  let assert Ok(schema) = message_schema.parse(text) as "the real schema parses"
  let assert Ok(fields) = message_schema.fields_of(schema:, owner:)
    as { "the schema holds no message or record named " <> owner }
  fields
}

pub fn each_default_the_cast_messages_send_names_the_fact_that_shows_it_safe_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(sent_defaults, fn(row) {
    let #(owner, field, key, safe_words) = row
    let assert Ok(found) =
      list.find(fields_of(owner:), fn(candidate) { candidate.name == field })
      as { owner <> " holds no field " <> field }
    assert found.safe_by == Some(key)
      as {
        owner
        <> "."
        <> field
        <> " names "
        <> key
        <> " as what shows its value safe"
      }
    let assert Ok(statement) = fact_file.statement(record: key)
      as { key <> " is a record of the fact file" }
    assert string.contains(statement, safe_words)
      as { key <> " states the safe value: " <> safe_words }
  })
}

/// The bytes are the client's writer's output for the body, least significant
/// bit first (WriteMessage0943Body `0x1400937b0`, `opcode.0x943`): the cast id
/// 7 (32 bits), the item place {1, 3} (9 bits, 32 bits), the target 0x1234
/// (32 bits), the second place {300, 0xffffffff}, then 1.0, 2.0 and 3.0 as the
/// bits of 32-bit floats (0x3f800000, 0x40000000, 0x40400000). The 242 bits
/// fill 31 bytes, the last with 6 bits of padding.
pub fn item_use_body_reads_in_the_client_order_test() -> Nil {
  use <- owned_test.run(5000)
  let body = <<
    0x07, 0x00, 0x00, 0x00, 0x01, 0x06, 0x00, 0x00, 0x00, 0x68, 0x24, 0x00, 0x00,
    0x58, 0xfe, 0xff, 0xff, 0xff, 0x03, 0x00, 0x00, 0xfe, 0x00, 0x00, 0x00, 0x00,
    0x01, 0x00, 0x00, 0x01, 0x01,
  >>
  let expected =
    item_use.ItemUse(
      client_cast_id: 7,
      item: ItemPlace(location: 1, bag_index: 3),
      target_unit_id: 0x1234,
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      position_x: 0x3f800000,
      position_y: 0x40000000,
      position_z: 0x40400000,
    )
  assert item_use.decode(body) == Ok(expected)
    as "the fields are read in the order the client writes them"
  assert client_message.decode(message_id: item_use.message_id, body:)
    == Ok(client_message.ItemUse(message: expected))
    as "message 0x943 is the client's use of an item"
  let assert Error(_) = item_use.decode(<<0x07, 0x00, 0x00, 0x00, 0x01>>)
    as "a body short of the fields is one the client's reader refuses"
  Nil
}

/// The three lists of cast results, by the message that holds each and the field's name.
const cast_result_lists = [
  #("spell_cast_refused", "result"),
  #("spell_failed", "result"),
  #("cancel_cast", "reason"),
]

pub fn the_invulnerability_cast_results_are_named_with_their_evidence_test() -> Nil {
  use <- owned_test.run(10_000)
  // `Spell.CodeEnumCastResult.306_308` and the table `Spell4CastResult` rows 306 to 308
  // (enumName Target_HostileInvulnerability, Target_InvulnerableToOther and
  // Target_BeneficialInvulnerability).
  let assert Ok(text) = simplifile.read(schema_path)
    as "the schema file is read from the project folder"
  let assert Ok(schema) = message_schema.parse(text) as "the real schema parses"
  list.each(cast_result_lists, fn(place) {
    let #(owner, field_name) = place
    let assert Ok(fields) = message_schema.fields_of(schema:, owner:)
      as { "the schema holds the message " <> owner }
    let assert Ok(message_schema.Field(
      kind: message_schema.Unsigned(values: Some(named), ..),
      ..,
    )) = list.find(fields, fn(field) { field.name == field_name })
      as { owner <> "." <> field_name <> " is a named list" }
    let found = fn(number) {
      list.find(named.values, fn(value) { value.value == number })
    }
    assert found(306)
      == Ok(message_schema.Value(
        306,
        "target_hostile_invulnerability",
        Some("Spell.CodeEnumCastResult.306_308"),
      ))
    assert found(307)
      == Ok(message_schema.Value(
        307,
        "target_invulnerable_to_other",
        Some("Spell.CodeEnumCastResult.306_308"),
      ))
    assert found(308)
      == Ok(message_schema.Value(
        308,
        "target_beneficial_invulnerability",
        Some("Spell.CodeEnumCastResult.306_308"),
      ))
  })
  let assert Ok(statement) =
    fact_file.statement(record: "Spell.CodeEnumCastResult.306_308")
    as "the evidence key is a record of the fact file"
  assert string.contains(statement, "306 Target_HostileInvulnerability")
    && string.contains(statement, "307 Target_InvulnerableToOther")
    && string.contains(statement, "308 Target_BeneficialInvulnerability")
    as "the record names the three results the schema names"
  assert cast_result.from_value(306) == cast_result.TargetHostileInvulnerability
  assert cast_result.from_value(307) == cast_result.TargetInvulnerableToOther
  assert cast_result.from_value(308)
    == cast_result.TargetBeneficialInvulnerability
    as "the generated codec reads each number as its name"
  assert list.map(
      [
        cast_result.TargetHostileInvulnerability,
        cast_result.TargetInvulnerableToOther,
        cast_result.TargetBeneficialInvulnerability,
      ],
      cast_result.to_value,
    )
    == [306, 307, 308]
}

/// The four copies of the cast result list, by the message or record that holds each, the field's
/// name and the client's name for the copy: the result of 0x7fc, of 0x7f9, the reason of 0x801 and
/// the result of the interrupted combat log entry of 0x247.
const cast_result_copies = [
  #("spell_cast_refused", "result"),
  #("spell_failed", "result"),
  #("cancel_cast", "reason"),
  #("combat_log_interrupted", "cast_result"),
]

pub fn cast_result_330_in_all_four_copies_test() -> Nil {
  use <- owned_test.run(10_000)
  // `Spell.CodeEnumCastResult.330` and the client's check `0x140520710`: the result 330 is
  // RapidTransport_Invalid, the result of a refused rapid transport.
  list.each(cast_result_copies, fn(place) {
    let #(owner, field_name) = place
    let assert Ok(fields) =
      message_schema.fields_of(schema: the_schema(), owner:)
      as { "the schema holds the message or record " <> owner }
    let assert Ok(message_schema.Field(
      kind: message_schema.Unsigned(values: Some(named), ..),
      ..,
    )) = list.find(fields, fn(field) { field.name == field_name })
      as { owner <> "." <> field_name <> " is a named list" }
    assert list.find(named.values, fn(value) { value.value == 330 })
      == Ok(message_schema.Value(
        330,
        "rapid_transport_invalid",
        Some("Spell.CodeEnumCastResult.330"),
      ))
      as {
        owner <> "." <> field_name <> " names 330 as rapid_transport_invalid"
      }
    assert list.any(named.values, fn(value) {
      value.value == 331 && value.name == "service_tokens_insufficient_funds"
    })
      as {
        owner
        <> "."
        <> field_name
        <> " names 331 as service_tokens_insufficient_funds: the client's name for the result of a rapid transport the player cannot pay (0x1403b1f40, case 0x8b), which the server sends at the cast's last go"
      }
  })
  let assert Ok(statement) =
    fact_file.statement(record: "Spell.CodeEnumCastResult.330")
    as "the evidence key is a record of the fact file"
  assert string.contains(statement, "330 RapidTransport_Invalid")
    as "the record names the result the schema names"
  assert cast_result.from_value(330) != cast_result.Other(330)
    as "the generated codec reads 330 as a name, not as a number it does not know"
  assert cast_result.to_value(cast_result.from_value(330)) == 330
    as "and writes the name back as 330"
  assert cast_result.from_value(331) != cast_result.Other(331)
    as "the generated codec reads 331 as a name, not as a number it does not know"
  assert cast_result.to_value(cast_result.from_value(331)) == 331
    as "and writes the name back as 331"
}

fn the_schema() -> message_schema.Schema {
  let assert Ok(text) = simplifile.read(schema_path)
    as "the schema file is read from the project folder"
  let assert Ok(schema) = message_schema.parse(text) as "the real schema parses"
  schema
}
