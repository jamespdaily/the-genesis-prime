//// The generated codec matches the schema. CLAUDE.md: the codec is generated,
//// states the size and byte order of every field, and is never edited by hand.
//// The full check runs this module with the other tests; `gleam run -m
//// tools/generate_messages -- check` makes the same comparison by
//// hand. These tests prove it sees a hand edit, a missing file and a stale one,
//// and that the committed files are the generated ones. Every case is planted from the generated files, so
//// no expected text is written here.

import genesis_prime/data/gap
import genesis_prime/data/message/ability_charges.{AbilityCharges}
import genesis_prime/data/message/ability_points.{AbilityPoints}
import genesis_prime/data/message/achievement_list
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_message
import genesis_prime/data/message/client_wrapper.{ClientWrapper}
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/create_character_carrier.{
  CreateCharacterCarrier,
}
import genesis_prime/data/message/item_charges_changed.{ItemChargesChanged}
import genesis_prime/data/message/item_flags_changed.{ItemFlagsChanged}
import genesis_prime/data/message/movement_kind_4
import genesis_prime/data/message/movement_path
import genesis_prime/data/message/movement_timed_path
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/quest_log
import genesis_prime/data/message/realm_select_start.{RealmSelectStart}
import genesis_prime/data/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/data/message/reward_property_integer
import genesis_prime/data/message/shared_item
import genesis_prime/data/message/spell_damage_description
import genesis_prime/data/message/spell_effect_bit.{SpellEffectBit}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_missed
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_target_info.{
  type SpellTargetInfo, SpellTargetInfo,
}
import genesis_prime/data/message/store_catalog_begin
import genesis_prime/data/message/store_offer
import genesis_prime/data/message/store_offer_price
import genesis_prime/data/message/store_purchase_row
import genesis_prime/data/message/unit_create_cast.{
  type UnitCreateCast, UnitCreateCast,
}
import genesis_prime/data/message/unit_create_tail
import genesis_prime/data/message/vendor_items
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/platform/socket/frame
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import qcheck
import support/committed_schema
import support/database_support
import support/fact_file
import support/game_connection_support
import support/message_support
import tools/message_generator.{
  type GeneratedFile, Edited, GeneratedFile, Missing, Stale,
}
import tools/message_schema
import tools/owned_test
import unitest

/// The generator's output, the committed codec files and the parsed schema, each computed once
/// for the run: the generator writes a module for each message, record and union, so a test
/// that called it again for each message it checks spent most of the file's time there. The
/// values are never changed, so every test reads the same ones.
fn generated() -> List(GeneratedFile) {
  database_support.once("message_codec_test.generated", fn() {
    let assert Ok(files) = message_generator.generated_files()
      as "the schema file reads and is a schema"
    files
  })
}

fn committed() -> List(GeneratedFile) {
  database_support.once("message_codec_test.committed", fn() {
    let assert Ok(files) = message_generator.committed_files()
      as "the committed codec files read"
    files
  })
}

fn file_named(files: List(GeneratedFile), name: String) -> GeneratedFile {
  let assert Ok(file) =
    list.find(files, fn(file) { string.ends_with(file.path, "/" <> name) })
    as { "the schema generates " <> name }
  file
}

/// The paths the schema's messages, records and unions name, and the two modules that read the
/// messages by number.
fn named_paths(schema: message_schema.Schema) -> List(String) {
  let folder = "src/genesis_prime/data/message/"
  list.flatten([
    list.map(schema.messages, fn(message) { message.name }),
    list.map(schema.records, fn(record) { record.name }),
    list.map(schema.unions, fn(union) { union.name }),
    list.filter_map(schema.messages, fn(message) {
      case message.route {
        Some(route) -> Ok(route.feature <> "_asked")
        None -> Error(Nil)
      }
    })
      |> list.unique,
    ["client_message", "server_message", "client_request", "client_route"],
  ])
  |> list.map(fn(name) { folder <> name <> ".gleam" })
}

pub fn the_generated_file_set_equals_the_schemas_messages_without_a_literal_path_list_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("registry")
  let schema = committed_schema.read()
  let named = named_paths(schema)
  let generated_paths = list.map(generated(), fn(file) { file.path })
  let values_files =
    list.filter(generated(), fn(file) { !list.contains(named, file.path) })
  let types_named =
    list.flat_map(
      list.append(
        list.flat_map(schema.messages, fn(message) { message.fields }),
        list.flat_map(schema.records, fn(record) { record.fields }),
      ),
      fn(field) {
        case message_schema.named_values(field:) {
          Some(values) -> [values.type_name]
          None -> []
        }
      },
    )
    |> list.unique
  assert list.length(values_files) == list.length(types_named)
    as "the schema generates one module for each type of named values and no other"
  list.each(types_named, fn(type_name) {
    assert list.count(values_files, fn(file) {
        string.contains(file.text, "pub type " <> type_name <> " {")
      })
      == 1
      as { type_name <> " is the one type of exactly one generated module" }
  })
  assert list.sort(generated_paths, string.compare)
    == list.sort(
      list.append(named, list.map(values_files, fn(file) { file.path })),
      string.compare,
    )
    as "the schema generates a module for each message, record and union, the two message modules and the modules of its named values"
  assert list.sort(
      list.filter_map(committed(), fn(file) {
        case string.starts_with(file.text, message_generator.generated_marker) {
          True -> Ok(file.path)
          False -> Error(Nil)
        }
      }),
      string.compare,
    )
    == list.sort(generated_paths, string.compare)
    as "the generated files in the folder are the ones the schema generates"
}

pub fn every_client_message_with_a_whole_frame_field_gives_its_frame_test() -> Nil {
  use <- owned_test.run(30_000)
  let framed =
    committed_schema.read().messages
    |> list.filter(fn(message) {
      message.direction != message_schema.ServerToClient
      && list.any(message.fields, fn(field) {
        field.kind == message_schema.WholeFrame
      })
    })
    |> list.map(fn(message) { message.name })
  assert framed
    == ["client_wrapper", "world_message", "create_character_carrier"]
    as "the schema's `whole_frame` fields, each with its reader's address"
  let frame = frame.must_encode(message_id: 0x00F2, body: <<>>)
  list.each(
    [
      client_message.ClientWrapper(ClientWrapper(inner_frame: frame)),
      client_message.WorldMessage(WorldMessage(send_kind: 3, inner_frame: frame)),
      client_message.CreateCharacterCarrier(CreateCharacterCarrier(
        inner_frame: frame,
      )),
    ],
    fn(message) {
      assert client_message.inner_frame(message) == Some(frame)
        as { client_message.name(message) <> " gives the frame it carries" }
    },
  )
  assert client_message.inner_frame(client_message.RealmSelectStart(
      RealmSelectStart,
    ))
    == None
    as "a message with no `whole_frame` field gives none"
  // Each arm that gives a frame binds its message; the arm that gives none
  // binds nothing.
  let text = file_named(generated(), "client_message.gleam").text
  let assert Ok(#(_, from)) = string.split_once(text, "\npub fn inner_frame(")
    as "the client module has `inner_frame`"
  let assert Ok(#(body, _)) = string.split_once(from, "\n}\n")
    as "the function ends"
  let chunks = string.split(body, "(message:)")
  let given =
    list.take(chunks, list.length(chunks) - 1)
    |> list.filter_map(fn(chunk) { list.last(string.split(chunk, " ")) })
  assert given == list.map(framed, message_schema.type_name)
    as "no other message's arm gives a frame"
}

pub fn the_committed_codec_is_what_the_schema_generates_test() -> Nil {
  use <- owned_test.run(10_000)
  assert message_generator.mismatches(generated(), committed()) == []
    as "CLAUDE.md: the codec is generated and never edited by hand; run `gleam run -m tools/generate_messages`"
}

pub fn generated_codecs_are_current_and_fact_records_name_the_three_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x0597, "character_info_request", message_schema.ClientToServer),
    #(0x0598, "character_info_short_answer", message_schema.ServerToClient),
    #(0x0599, "character_info_full_answer", message_schema.ServerToClient),
  ])
}

pub fn generated_codecs_are_current_and_fact_records_name_the_seven_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x03B4, "friendship_add_request", message_schema.ClientToServer),
    #(0x03C1, "friendship_remove_by_identity", message_schema.ClientToServer),
    #(0x03C2, "friendship_remove_by_name", message_schema.ClientToServer),
    #(0x03B5, "friendship_added", message_schema.ServerToClient),
    #(0x03C3, "friendship_removed", message_schema.ServerToClient),
    #(0x03C4, "friendship_result", message_schema.ServerToClient),
    #(0x03CB, "friendship_type_changed", message_schema.ServerToClient),
    #(0x03C9, "friendship_note_changed", message_schema.ServerToClient),
  ])
}

pub fn generated_codecs_are_current_and_fact_records_name_the_four_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x018B, "owned_titles", message_schema.ServerToClient),
    #(0x018A, "owned_title_update", message_schema.ServerToClient),
    #(0x0189, "unit_title", message_schema.ServerToClient),
    #(0x078E, "title_show_request", message_schema.ClientToServer),
  ])
  assert_record_names_facts("owned_title_entry")
}

pub fn generated_codecs_are_current_and_every_housing_field_is_named_or_open_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x010E, "housing_basics", message_schema.ServerToClient),
    #(0x04DF, "housing_residences", message_schema.ServerToClient),
    #(0x04E1, "housing_plots", message_schema.ServerToClient),
    #(0x0531, "visit_home_request", message_schema.ClientToServer),
    #(0x0536, "housing_result", message_schema.ServerToClient),
  ])
  assert_empty_body_codec_current_and_facts_named(#(
    0x052E,
    "take_me_home_request",
    message_schema.ClientToServer,
  ))
  assert_record_names_facts("housing_residence")
  assert_record_names_facts("housing_plot")
}

pub fn generated_codec_is_current_and_fact_record_names_the_flight_purchase_request_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x00FF, "flight_purchase_request", message_schema.ClientToServer),
  ])
}

pub fn generated_codecs_are_current_and_fact_records_name_the_two_roll_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x071B, "random_roll_request", message_schema.ClientToServer),
    #(0x071C, "random_roll_result", message_schema.ServerToClient),
  ])
}

pub fn generated_codecs_are_current_and_fact_records_name_the_chair_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x014E, "chair_sit_request", message_schema.ClientToServer),
    #(0x08CF, "unit_seat_set", message_schema.ServerToClient),
    #(0x037E, "emote_request", message_schema.ClientToServer),
  ])
}

pub fn generated_codecs_are_current_and_the_0x1aa_entry_cites_fact_records_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x01AA, "path_experience", message_schema.ServerToClient),
  ])
}

pub fn every_refund_field_of_the_item_record_is_named_and_traced_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  // The record's whole codec is the generator's output. Its other open fields carry their own
  // questions, so only the refund fields are checked for their records below.
  assert file_named(committed(), "shared_item.gleam")
    == file_named(generated(), "shared_item.gleam")
    as "the committed item record codec is the generator's output"
  let schema = committed_schema.read()
  let assert Ok(record) =
    list.find(schema.records, fn(record) { record.name == "shared_item" })
    as "the schema holds the item record"
  // The window and the two price entries are what the client's copy 0x140569d30 reads: a
  // nonzero window starts the deadline and keeps the entries of kind 1, 2 and 3.
  let refund_fields = [
    "refund_window_ms",
    "refund_cost_0_kind",
    "refund_cost_0_value_a",
    "refund_cost_0_value_b",
    "refund_cost_1_kind",
    "refund_cost_1_value_a",
    "refund_cost_1_value_b",
  ]
  list.each(refund_fields, fn(name) {
    let assert Ok(field) =
      list.find(record.fields, fn(field) { field.name == name })
      as { name <> " is a field of the item record" }
    assert field.open == None
      as {
        name <> " is traced, not open: the server sends a window and a price"
      }
    assert field.named_by == Some("0x140569d30.refund")
      as {
        name <> " is named by the record of the client's copy that reads it"
      }
    assert fact_file.statement(record: "0x140569d30.refund") |> result.is_ok
      as "the record of the copy is in the fact file"
  })
  assert !list.any(shared_item.gaps(), fn(entry) {
    string.contains(entry.missing, "refund")
  })
    as "no gap says the window's length or its price is unread"
}

pub fn generated_codecs_are_current_and_fact_records_name_the_rapid_transport_request_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x0141, "rapid_transport_request", message_schema.ClientToServer),
  ])
}

pub fn generated_codecs_are_current_and_every_path_field_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x06B2, "path_change_request", message_schema.ClientToServer),
    #(0x06B3, "path_change_result", message_schema.ServerToClient),
    #(0x06BD, "path_unlock_request", message_schema.ClientToServer),
    #(0x06BE, "path_unlock_result", message_schema.ServerToClient),
  ])
  // Every field of the four is traced by a record: none is open, and each is the one the client's
  // writer or reader gives, in its order.
  let schema = committed_schema.read()
  list.each(
    [
      #(0x06B2, ["path", "pays_to_skip_cooldown"]),
      #(0x06B3, ["result"]),
      #(0x06BD, ["path"]),
      #(0x06BE, ["result", "unlocked_paths"]),
    ],
    fn(expected) {
      let #(id, names) = expected
      let assert Ok(message) =
        list.find(schema.messages, fn(message) { message.id == id })
        as "the schema holds the message"
      assert list.map(message.fields, fn(field) { field.name }) == names
        as { message.name <> " holds the fields of the client's code" }
      list.each(message.fields, fn(field) {
        assert field.open == None as { field.name <> " is traced, not open" }
        assert option.is_some(field.named_by)
          as { field.name <> " names the record that traces it" }
      })
    },
  )
}

/// Checks that the committed codec is the generator's output, and that each expected message has
/// its entry in the schema (its name, the way it travels and its fields) with evidence keys that
/// are records of the fact file.
fn assert_codecs_current_and_facts_named(
  expected expected: List(#(Int, String, message_schema.Direction)),
) -> Nil {
  assert_codecs_current_and_facts_named_with(expected:, empty_body: False)
}

/// The same check for a message whose body the client's writer leaves empty: its entry has no
/// field, and so no field to name.
fn assert_empty_body_codec_current_and_facts_named(
  expected expected: #(Int, String, message_schema.Direction),
) -> Nil {
  assert_codecs_current_and_facts_named_with(
    expected: [expected],
    empty_body: True,
  )
}

fn assert_codecs_current_and_facts_named_with(
  expected expected: List(#(Int, String, message_schema.Direction)),
  empty_body empty_body: Bool,
) -> Nil {
  assert message_generator.mismatches(generated(), committed()) == []
    as "CLAUDE.md: the codec is generated and never edited by hand; run `gleam run -m tools/generate_messages`"
  let schema = committed_schema.read()
  list.each(expected, fn(expected) {
    let #(id, name, direction) = expected
    let label = name <> " (0x" <> int.to_base16(id) <> ")"
    let assert Ok(message) =
      list.find(schema.messages, fn(message) { message.id == id })
      as { "the schema holds an entry for " <> label }
    assert message.name == name as { label <> " has this name" }
    assert message.direction == direction
      as { label <> " travels the way the client's code shows" }
    assert fact_file.statement(record: message.evidence)
      |> result.is_ok
      as { label <> ": its evidence key is a record of the fact file" }
    case empty_body {
      True -> {
        assert message.fields == [] as { label <> " has an empty body" }
      }
      False -> {
        assert message.fields != [] as { label <> " has fields" }
        list.each(message.fields, assert_field_names_facts(label:, field: _))
      }
    }
    let generated_file = file_named(generated(), name <> ".gleam")
    assert file_named(committed(), name <> ".gleam") == generated_file
      as { label <> ": the committed codec is the generator's output" }
    assert string.starts_with(
      generated_file.text,
      message_generator.generated_marker,
    )
      as { label <> ": the codec carries the generated marker" }
  })
}

/// Checks that a field names its evidence and is either traced or open: a traced field names the
/// record that says what it is, an open one carries its question; the schema parser refuses both.
/// Each key named is a record of the fact file.
fn assert_field_names_facts(
  label label: String,
  field field: message_schema.Field,
) -> Nil {
  let field_label = label <> " field " <> field.name
  let assert Some(evidence) = field.evidence
    as { field_label <> " names its evidence" }
  assert fact_file.statement(record: evidence) |> result.is_ok
    as { field_label <> ": its evidence key is a record of the fact file" }
  case field.open {
    Some(question) -> {
      assert string.ends_with(question, ").")
        as {
          field_label
          <> ": its open question ends with the record it asks about"
        }
    }
    None -> {
      let assert Some(named_by) = field.named_by
        as { field_label <> " names the record that says what it is" }
      assert fact_file.statement(record: named_by) |> result.is_ok
        as { field_label <> ": its named_by key is a record of the fact file" }
    }
  }
}

/// Checks that a record of the schema has its evidence key and each field's keys in the fact file.
fn assert_record_names_facts(name name: String) -> Nil {
  let schema = committed_schema.read()
  let label = "record " <> name
  let assert Ok(record) =
    list.find(schema.records, fn(record) { record.name == name })
    as { "the schema holds " <> label }
  assert fact_file.statement(record: record.evidence)
    |> result.is_ok
    as { label <> ": its evidence key is a record of the fact file" }
  assert record.fields != [] as { label <> " has fields" }
  list.each(record.fields, assert_field_names_facts(label:, field: _))
  let generated_file = file_named(generated(), name <> ".gleam")
  assert file_named(committed(), name <> ".gleam") == generated_file
    as { label <> ": the committed codec is the generator's output" }
}

pub fn a_planted_hand_edit_to_a_generated_file_is_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let target = file_named(files, "server_hello.gleam")
  let edited =
    list.map(files, fn(file) {
      case file == target {
        True -> GeneratedFile(..file, text: file.text <> "\n// a hand edit\n")
        False -> file
      }
    })
  assert message_generator.mismatches(files, edited) == [Edited(target.path)]
    as "a committed file that differs from the generated text is named"
  let narrowed =
    list.map(files, fn(file) {
      case file == target {
        True ->
          GeneratedFile(
            ..file,
            text: string.replace(
              file.text,
              "\"unread_7\", message.unread_7, 5)",
              "\"unread_7\", message.unread_7, 6)",
            ),
          )
        False -> file
      }
    })
  assert narrowed != files
    as "the planted edit changes a field's width in the generated text"
  assert message_generator.mismatches(files, narrowed) == [Edited(target.path)]
    as "a one-digit edit to a width is seen"
}

pub fn a_generated_file_that_is_not_committed_is_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let target = file_named(files, "realm_list.gleam")
  let without = list.filter(files, fn(file) { file != target })
  assert message_generator.mismatches(files, without) == [Missing(target.path)]
    as "a file the schema generates and the repository lacks is named"
}

pub fn a_committed_generated_file_the_schema_no_longer_generates_is_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let old =
    GeneratedFile(
      path: "src/genesis_prime/data/message/removed_message.gleam",
      text: message_generator.generated_marker <> " from an older schema\n",
    )
  assert message_generator.mismatches(files, [old, ..files])
    == [Stale(old.path)]
    as "a generated file with no message or record in the schema is named"
}

pub fn a_hand_written_module_beside_the_generated_ones_is_not_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let hand_written =
    GeneratedFile(
      path: "src/genesis_prime/data/message/bit_stream.gleam",
      text: "//// How a message body is written and read.\n",
    )
  assert message_generator.mismatches(files, [hand_written, ..files]) == []
    as "only files that carry the generated marker are compared"
}

pub fn a_generated_encoder_states_the_width_of_every_field_test() -> Nil {
  use <- owned_test.run(10_000)
  let text = file_named(generated(), "server_hello.gleam").text
  assert string.contains(
    text,
    "bit_stream.write_unsigned(\"build\", message.build, 32)",
  )
    as "ReadMessage0003Body 0x1400a9140: the build is 32 bits, written in the code"
  assert string.contains(
    text,
    "bit_stream.write_unsigned(\"unread_5\", message.unread_5, 64)",
  )
    as "ReadMessage0003Body 0x1400a9140: the fifth value is 64 bits"
  assert string.contains(
    text,
    "bit_stream.write_unsigned(\"unread_7\", message.unread_7, 5)",
  )
    as "ReadMessage0003Body 0x1400a9140: the seventh value is 5 bits"
  assert string.contains(text, "bit_stream.read_unsigned(reader, 5)")
    as "the reader states the same width"
}

/// `opcode.0xca`: the client's reader (0x14008de20) takes the item's guid as a 64-bit value
/// and then 32 bits for the charges, so the body is those 96 bits, low byte first, and
/// nothing else. No recording holds the message.
pub fn item_charges_changed_reads_in_the_client_order_test() -> Nil {
  use <- owned_test.run(5000)
  let body = <<0x0123_4567_89AB_CDEF:64-little, 99:32-little>>
  assert item_charges_changed.decode(body)
    == Ok(ItemChargesChanged(item_guid: 0x0123_4567_89AB_CDEF, charges: 99))
    as "the guid is the first 64 bits and the charges the next 32"
  assert item_charges_changed.encode(ItemChargesChanged(
      item_guid: 0x0123_4567_89AB_CDEF,
      charges: 99,
    ))
    == Ok(body)
    as "the message writes the same bits"
  assert result.is_error(
    item_charges_changed.decode(<<
      0x0123_4567_89AB_CDEF:64-little,
      99:31-little,
    >>),
  )
    as "a body one bit short is refused"
}

/// `opcode.0x567.reader`: the client's reader (0x1400a48d0) takes the item's guid as a
/// 64-bit value and then 8 bits for the flags, so the body is those 72 bits, low byte first,
/// and nothing else. No recording holds the message.
pub fn item_flags_changed_reads_in_the_client_order_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0x09, 0xFF], fn(flags) {
    let body = <<0x0123_4567_89AB_CDEF:64-little, flags:8>>
    assert item_flags_changed.decode(body)
      == Ok(ItemFlagsChanged(
        item_guid: 0x0123_4567_89AB_CDEF,
        item_flags: flags,
      ))
      as "the guid is the first 64 bits and the flags the next 8"
    assert item_flags_changed.encode(ItemFlagsChanged(
        item_guid: 0x0123_4567_89AB_CDEF,
        item_flags: flags,
      ))
      == Ok(body)
      as "the message writes the same bits"
  })
  assert result.is_error(
    item_flags_changed.decode(<<0x0123_4567_89AB_CDEF:64-little, 9:7>>),
  )
    as "a body one bit short is refused"
}

/// `table_rows -- Spell4CastResult 25`: the result 25 is ItemCharges; the values around it
/// that the schema names keep their numbers (22 ItemBad, 26 ItemTooHighLevel).
pub fn cast_result_25_is_item_charges_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_result.from_value(25) == cast_result.ItemCharges
    as "the value 25 names ItemCharges"
  assert cast_result.to_value(cast_result.ItemCharges) == 25
  assert cast_result.from_value(22) == cast_result.ItemBad
    && cast_result.from_value(26) == cast_result.ItemTooHighLevel
    as "the named neighbours are unchanged"
}

/// `opcode.0x914`: the client's reader (0x140095ed0) takes the Spell4Base id in 18 bits and
/// then the number held in 32 bits, from the low bit of the first byte, and nothing else
/// (50 bits, 7 bytes). No recording holds the message, so the bodies are written by hand
/// from the reader's layout: the first field fills bits 0 to 17 and the second bits 18 to
/// 49, with values that differ so a swap or a wrong width fails.
pub fn ability_charges_message_0x914_encodes_the_base_then_the_total_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "base 28756 holding 2",
        <<84, 112, 8, 0, 0, 0, 0>>,
        AbilityCharges(spell4_base_id: 28_756, charges: 2),
      ),
      #(
        "base 16336 holding none",
        <<208, 63, 0, 0, 0, 0, 0>>,
        AbilityCharges(spell4_base_id: 16_336, charges: 0),
      ),
      #(
        "the number crosses the byte boundaries after the 18 bits of the base",
        <<1, 0, 16, 12, 8, 4, 0>>,
        AbilityCharges(spell4_base_id: 1, charges: 0x01020304),
      ),
      #(
        "both fields full",
        <<255, 255, 255, 255, 255, 255, 3>>,
        AbilityCharges(spell4_base_id: 262_143, charges: 4_294_967_295),
      ),
    ],
    fn(case_) {
      let #(name, body, value) = case_
      message_support.assert_codec(
        name:,
        body:,
        value:,
        encode: ability_charges.encode,
        decode: ability_charges.decode,
      )
    },
  )
}

/// `opcode.0x169`: the client's reader (0x14007a040) takes two 32-bit values, the points to
/// spend and then the total, low byte first, and nothing else. No recording holds the
/// message, so the bodies are written by hand from the reader's layout, with fields that
/// differ so a swap fails.
pub fn the_ability_points_are_the_points_to_spend_then_the_total_in_32_bits_each_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "both zero",
        <<0:32-little, 0:32-little>>,
        AbilityPoints(ability_points: 0, total_ability_points: 0),
      ),
      #(
        "3 to spend of 41",
        <<3, 0, 0, 0, 41, 0, 0, 0>>,
        AbilityPoints(ability_points: 3, total_ability_points: 41),
      ),
      #(
        "the total fills its 32 bits",
        <<1, 0, 0, 0, 4, 3, 2, 1>>,
        AbilityPoints(ability_points: 1, total_ability_points: 0x01020304),
      ),
    ],
    fn(case_) {
      let #(name, body, value) = case_
      message_support.assert_codec(
        name:,
        body:,
        value:,
        encode: ability_points.encode,
        decode: ability_points.decode,
      )
    },
  )
}

/// `opcode.0x7a5`: the client's writer (`WriteUint32Body 0x14007d010`) writes one 32-bit
/// level, low byte first, and the client has no reader, so no body is received. The writer's
/// emulator vector is the one `vector.opcode.0x7df.body` holds, since the same writer
/// serves 0x07DF.
pub fn the_replay_level_up_is_one_32_bit_level_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("level 4", <<4, 0, 0, 0>>, 4),
      #("level 50, the highest the unlocks window lists", <<0x32, 0, 0, 0>>, 50),
      #("byte order: the low byte comes first", <<4, 3, 2, 1>>, 0x01020304),
      #("the largest of 32 bits", <<0xFF, 0xFF, 0xFF, 0xFF>>, 0xFFFFFFFF),
    ],
    fn(case_) {
      let #(name, body, level) = case_
      message_support.assert_codec(
        name:,
        body:,
        value: ReplayLevelUp(level:),
        encode: replay_level_up.encode,
        decode: replay_level_up.decode,
      )
    },
  )
  assert replay_level_up.decode(<<>>) == Error(bit_stream.EndOfData)
    as "an empty body ends inside the level"
  assert replay_level_up.decode(<<4, 0, 0>>) == Error(bit_stream.EndOfData)
    as "three bytes end inside the 32-bit level"
  assert replay_level_up.decode(<<4, 0, 0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(count: 1))
    as "the client's writer adds 32 bits, so a body of five bytes is longer than any the client writes"
}

/// The `gaps()` of each generated module the schema gives gaps, by the module's name.
fn generated_gaps() -> List(#(String, List(gap.Entry))) {
  [
    #("achievement_list", achievement_list.gaps()),
    #("movement_kind_4", movement_kind_4.gaps()),
    #("movement_path", movement_path.gaps()),
    #("movement_timed_path", movement_timed_path.gaps()),
    #("professions_list", professions_list.gaps()),
    #("quest_log", quest_log.gaps()),
    #("reward_property_integer", reward_property_integer.gaps()),
    #("shared_item", shared_item.gaps()),
    #("spell_damage_description", spell_damage_description.gaps()),
    #("spell_missed", spell_missed.gaps()),
    #("spell_started", spell_started.gaps()),
    #("store_catalog_begin", store_catalog_begin.gaps()),
    #("store_offer", store_offer.gaps()),
    #("store_offer_price", store_offer_price.gaps()),
    #("store_purchase_row", store_purchase_row.gaps()),
    #("vendor_items", vendor_items.gaps()),
  ]
}

pub fn the_committed_message_modules_equal_the_generator_output_and_hold_each_schema_gap_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  assert message_generator.mismatches(generated(), committed()) == []
    as "regeneration of the real schema reproduces every committed module"
  let schema = committed_schema.read()
  let schema_gaps =
    list.append(
      list.map(schema.messages, fn(message) { #(message.name, message.gaps) }),
      list.map(schema.records, fn(record) { #(record.name, record.gaps) }),
    )
    |> list.filter(fn(named) { named.1 != [] })
  assert list.sort(list.map(schema_gaps, fn(named) { named.0 }), string.compare)
    == list.sort(
      list.map(generated_gaps(), fn(named) { named.0 }),
      string.compare,
    )
    as "the modules this test checks are the messages and records the schema lists gaps for"
  list.each(schema_gaps, fn(named) {
    let #(name, schema_entries) = named
    let assert Ok(#(_, module_entries)) =
      list.find(generated_gaps(), fn(found) { found.0 == name })
      as { "the test lists the gaps of " <> name }
    assert module_entries
      == list.map(schema_entries, fn(entry) {
        gap.Entry(area: entry.area, missing: entry.missing)
      })
      as { name <> "'s gaps() holds the schema's entries, in order" }
  })
}

/// The numbers 1 to `most`.
fn counted(most: Int) -> List(Int) {
  list.index_map(list.repeat(Nil, most), fn(_, index) { index + 1 })
}

fn casts_encoded(
  casts: List(UnitCreateCast),
) -> Result(BitArray, bit_stream.EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("casts", casts, 9, unit_create_cast.write)
  |> bit_stream.finish
}

fn casts_decoded(
  body: BitArray,
) -> Result(List(UnitCreateCast), bit_stream.DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(casts, reader) <- result.try(bit_stream.read_array(
    reader,
    9,
    unit_create_cast.read,
  ))
  use Nil <- result.map(bit_stream.finish_reading(reader))
  casts
}

/// One entry of the 0x262 cast list in the order `ReadUnitCreateCast
/// 0x140094bf0` reads it: caster 32, primary target 32, cast id 32, Spell4 id
/// 18, one bit, a count of 32 bits and the target infos, a count of 8 bits and
/// the initial positions, a count of 8 bits and the telegraph positions.
fn cast_bits(
  cast_id cast_id: Int,
  started started: Int,
  targets targets: List(List(#(Int, Int))),
) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(32, 21),
      #(32, 22),
      #(32, cast_id),
      #(18, 32_893),
      #(1, started),
      #(32, list.length(targets)),
    ],
    list.flatten(targets),
    [#(8, 0), #(8, 0)],
  ])
}

fn cast_of(
  cast_id cast_id: Int,
  started started: Int,
  targets targets: List(SpellTargetInfo),
) -> UnitCreateCast {
  UnitCreateCast(
    caster_unit_id: 21,
    primary_target_unit_id: 22,
    cast_id:,
    spell4_id: 32_893,
    started:,
    targets:,
    initial_positions: [],
    telegraph_positions: [],
  )
}

/// A target info as `ReadSpellTargetInfo 0x140094aa0` reads it, each effect
/// an id of 19 bits, an instance id, a delay and a lifetime of 32 bits and a
/// result of kind 0 with its one bit (`0x140094890`).
fn target_bits(unit_id: Int, effects: List(Int)) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(32, unit_id),
      #(8, 1),
      #(8, 0),
      #(16, 1),
      #(4, 2),
      #(8, list.length(effects)),
    ],
    list.flat_map(effects, fn(effect_id) {
      [#(19, effect_id), #(32, 1), #(32, 0), #(32, 4000), #(2, 0), #(1, 0)]
    }),
  ])
}

fn target_of(unit_id: Int, effects: List(Int)) -> SpellTargetInfo {
  SpellTargetInfo(
    unit_id:,
    index: 1,
    flags: 0,
    instance_count: 1,
    combat_result: combat_result.Hit,
    effects: list.map(effects, fn(effect_id) {
      SpellEffectInfo(
        spell4_effects_id: effect_id,
        instance_id: 1,
        delay_ms: 0,
        lifetime_ms: 4000,
        result: spell_effect_result.Bit(SpellEffectBit(unread_2: 0)),
      )
    }),
  )
}

/// `opcode.0x262.casts`: the list is a 9-bit count and its entries in the
/// reader's order, so 511 entries are the most it can hold. The codec refuses
/// no cast id 0: the schema has no kind for it, and `unit_casts.entry_of` and
/// the viewer's filter do.
pub fn unit_create_casts_codec_test() -> Nil {
  use <- owned_test.run(10_000)
  let many = counted(511)
  let rows = [
    #("no cast", [], [#(9, 0)]),
    #(
      "one cast with no target",
      [cast_of(cast_id: 7, started: 1, targets: [])],
      [#(9, 1), ..cast_bits(cast_id: 7, started: 1, targets: [])],
    ),
    #(
      "one cast with two targets of two effects each",
      [
        cast_of(cast_id: 7, started: 0, targets: [
          target_of(21, [100, 101]),
          target_of(33, [200, 201]),
        ]),
      ],
      [
        #(9, 1),
        ..cast_bits(cast_id: 7, started: 0, targets: [
          target_bits(21, [100, 101]),
          target_bits(33, [200, 201]),
        ])
      ],
    ),
    #(
      "three casts",
      [
        cast_of(cast_id: 3, started: 1, targets: []),
        cast_of(cast_id: 1, started: 0, targets: []),
        cast_of(cast_id: 2, started: 1, targets: []),
      ],
      list.flatten([
        [#(9, 3)],
        cast_bits(cast_id: 3, started: 1, targets: []),
        cast_bits(cast_id: 1, started: 0, targets: []),
        cast_bits(cast_id: 2, started: 1, targets: []),
      ]),
    ),
    #(
      "511 entries",
      list.map(many, fn(id) { cast_of(cast_id: id, started: 1, targets: []) }),
      [
        #(9, 511),
        ..list.flat_map(many, fn(id) {
          cast_bits(cast_id: id, started: 1, targets: [])
        })
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, casts, bits) = row
    message_support.assert_codec(
      name:,
      body: message_support.packed(bits),
      value: casts,
      encode: casts_encoded,
      decode: casts_decoded,
    )
  })
  assert casts_encoded(
      list.map(counted(512), fn(id) {
        cast_of(cast_id: id, started: 1, targets: [])
      }),
    )
    == Error(bit_stream.ValueDoesNotFit(field: "casts", bits: 9, value: 512))
    as "512 entries do not fit the list's 9-bit count"
}

/// `opcode.0x262.casts`: a tail with any list of up to 511 entries, targets
/// and positions among them, reads back as written.
pub fn unit_create_tail_with_casts_roundtrips_test() -> Nil {
  use <- owned_test.run(60_000)
  let tail = game_connection_support.another_unit().tail
  use casts <- qcheck.given(
    qcheck.from_weighted_generators(
      #(9, qcheck.generic_list(cast_generator(), qcheck.bounded_int(0, 6))),
      [
        #(
          1,
          qcheck.map(cast_generator(), fn(cast) {
            list.repeat(cast, times: 511)
          }),
        ),
      ],
    ),
  )
  let assert Ok(body) =
    bit_stream.new_writer()
    |> unit_create_tail.write(unit_create_tail.UnitCreateTail(..tail, casts:))
    |> bit_stream.finish
    as "a list of up to 511 entries is within the 9-bit count"
  let assert Ok(#(read, reader)) =
    unit_create_tail.read(bit_stream.new_reader(body))
    as "the tail reads back"
  assert read.casts == casts as "the list reads back as written"
  assert bit_stream.finish_reading(reader) == Ok(Nil)
    as "the tail ends where the last field did"
}

fn cast_generator() -> qcheck.Generator(UnitCreateCast) {
  use cast_id <- qcheck.bind(qcheck.bounded_int(1, 0xFFFF_FFFF))
  use started <- qcheck.bind(qcheck.bounded_int(0, 1))
  use unit_ids <- qcheck.map(qcheck.generic_list(
    qcheck.bounded_int(1, 0xFFFF_FFFF),
    qcheck.bounded_int(0, 3),
  ))
  cast_of(
    cast_id:,
    started:,
    targets: list.index_map(unit_ids, fn(unit_id, index) {
      target_of(unit_id, counted(int.min(index + 1, 2)))
    }),
  )
}
