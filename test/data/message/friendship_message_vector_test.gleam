//// The friends list 0x03BE, the player's own status 0x03A6 and the seven messages that add, remove,
//// answer and retype one entry (0x03B4, 0x03C1, 0x03C2, 0x03B5, 0x03C3, 0x03C4 and 0x03CB) against
//// the client's own readers and writers, and the fact records that name them. Expected values come
//// from these places.
//// - `vector.opcode.0x3be.body`: the emulator ran the reader 0x14009be30 on the bytes 00 00
////   and read a count of 0.
//// - `opcode.0x3be`, reader `0x14009bd70` (`0x1405dfab0.fields` names the stored fields): a 16-bit
////   count, then per entry a 64-bit friendship id, a 14-bit realm, a 64-bit character id, a wide
////   text (the note) and a 4-bit type. The emulator ran only the empty list, so the bodies of a
////   listed entry below are the widths of the client's code in its order
////   (`message_support.packed`), and their bytes owe nothing to the codec under test.
//// - `opcode.0x3b4`, writer 0x14009b2e0: the target's name, the realm's name (both wide texts), the
////   type in 4 bits, the note (a wide text). `opcode.0x3c1`, writer 0x14009b550: the identity (the
////   realm in 14 bits, the character id in 64: 0x140085170), then the type in 4 bits, which the
////   writer masks, so every type of 0 to 15 is written. `opcode.0x3c2`, writer 0x14009b500: the
////   name, the realm (wide texts), the type in 4 bits. `opcode.0x3b5`: one entry in the reader
////   0x14009bd70's layout, the one each element of the 0x3be array has. `opcode.0x3c3`: the
////   friendship id in 64 bits. `opcode.0x3c4`, reader 0x14009c290: the name (a wide text), the
////   result in 6 bits. `opcode.0x3cb`, reader 0x140084570: the friendship id in 64 bits, the type in
////   4 bits. None of the seven has a vector in the fact file, the repository or the recordings of
////   this server (the sittings that hold a game connection were read with the recording dump), so
////   their bytes below are the widths of the client's code in its order, and owe nothing to the
////   codec under test.
//// - `vector.opcode.0x3a6.body`: the emulator ran the reader 0x14009c7a0 on the 11 bytes of the
////   note 'Hi', the name 'Jo', presence 2 and the flag 1, and read the first text into the
////   record's first word, so a codec that writes the two texts in the other order
////   fails here. The handler 0x1405e16c0 keeps the first text as the note and the second as the
////   display name (`opcode.0x3a6`).
//// - `lua.FriendshipLib.AccountPresenceState`: Available 0, Away 1, Busy 2, Invisible 3.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_add_request.{FriendshipAddRequest}
import genesis_prime/data/message/friendship_added.{FriendshipAdded}
import genesis_prime/data/message/friendship_entry.{FriendshipEntry}
import genesis_prime/data/message/friendship_list.{FriendshipList}
import genesis_prime/data/message/friendship_presence.{
  Available, Away, Busy, Invisible,
}
import genesis_prime/data/message/friendship_remove_by_identity.{
  FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_removed.{FriendshipRemoved}
import genesis_prime/data/message/friendship_result.{FriendshipResult}
import genesis_prime/data/message/friendship_status.{FriendshipStatus}
import genesis_prime/data/message/friendship_type_changed.{FriendshipTypeChanged}
import gleam/int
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

const largest_64_bit_value = 18_446_744_073_709_551_615

const largest_14_bit_value = 16_383

/// 2^48: the lowest id the table makes (an id below it the client shows as temporary).
const lowest_made_friendship_id = 281_474_976_710_656

pub fn the_friendship_status_codec_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x3a6.body",
    body: <<0x04, 0x48, 0x00, 0x69, 0x00, 0x04, 0x4a, 0x00, 0x6f, 0x00, 0x0a>>,
    value: FriendshipStatus(
      public_note: "Hi",
      display_name: "Jo",
      presence: Busy,
      ignore_stranger_invites: 1,
    ),
    encode: friendship_status.encode,
    decode: friendship_status.decode,
  )
  let named = [#(Available, 0), #(Away, 1), #(Busy, 2), #(Invisible, 3)]
  list.each(named, fn(pair) {
    let #(presence, number) = pair
    assert friendship_presence.from_value(number) == presence
      as "lua.FriendshipLib.AccountPresenceState: the number is the named state"
  })
}

/// A wide text as the client's writer lays it out (WriteWideText 0x140336040): a flag bit set when
/// the text has more than 127 UTF-16 units, the count of units in 7 or 15 bits, then each unit in
/// 16 bits.
fn wide_text_bits(units units: List(Int)) -> List(#(Int, Int)) {
  let count = list.length(units)
  let count_bits = case count > 127 {
    True -> [#(1, 1), #(15, count)]
    False -> [#(1, 0), #(7, count)]
  }
  list.append(count_bits, list.map(units, fn(unit) { #(16, unit) }))
}

/// The UTF-16 units of a text with no character above the basic plane: one unit for each code
/// point.
fn basic_units(text text: String) -> List(Int) {
  list.map(string.to_utf_codepoints(text), string.utf_codepoint_to_int)
}

/// The widths of the client's reader for one entry, in its order: the friendship id, the realm,
/// the character id, the note (a wide text; the units here are the code points of a note with no
/// character above the basic plane) and the type.
fn entry_bits(
  friendship_id friendship_id: Int,
  realm_id realm_id: Int,
  character_id character_id: Int,
  note note: String,
  friendship_type friendship_type: Int,
) -> List(#(Int, Int)) {
  list.flatten([
    [#(64, friendship_id), #(14, realm_id), #(64, character_id)],
    wide_text_bits(units: basic_units(note)),
    [#(4, friendship_type)],
  ])
}

/// The list's body: the 16-bit count, then each entry's bits.
fn list_body(entries entries: List(List(#(Int, Int)))) -> BitArray {
  message_support.packed([#(16, list.length(entries)), ..list.flatten(entries)])
}

pub fn friendship_list_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x3be.body",
    body: <<0, 0>>,
    value: FriendshipList(entries: []),
    encode: friendship_list.encode,
    decode: friendship_list.decode,
  )
  // Two entries as the reader takes them: the ids and the type each in their own width, the
  // note a counted wide text. 281474976710657 is 2^48 + 1, 14 bits hold the realm 5.
  let body =
    list_body(entries: [
      entry_bits(
        friendship_id: 281_474_976_710_657,
        realm_id: 5,
        character_id: 1234,
        note: "Hi",
        friendship_type: 3,
      ),
      entry_bits(
        friendship_id: 281_474_976_710_658,
        realm_id: 16_383,
        character_id: 18_446_744_073_709_551_615,
        note: "",
        friendship_type: 1,
      ),
    ])
  message_support.assert_codec(
    name: "0x3be with two entries",
    body:,
    value: FriendshipList(entries: [
      FriendshipEntry(
        friendship_id: 281_474_976_710_657,
        realm_id: 5,
        character_id: 1234,
        note: "Hi",
        friendship_type: 3,
      ),
      FriendshipEntry(
        friendship_id: 281_474_976_710_658,
        realm_id: 16_383,
        character_id: 18_446_744_073_709_551_615,
        note: "",
        friendship_type: 1,
      ),
    ]),
    encode: friendship_list.encode,
    decode: friendship_list.decode,
  )
  // A byte after the last entry is left unread.
  assert friendship_list.decode(<<body:bits, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
}

pub fn friendship_entry_codec_property_test() -> Nil {
  use <- owned_test.run(60_000)
  // The ids, the realm and the note each draw their edges now and then: an id at 2^48 (the
  // lowest the table makes) and at the 64-bit maximum, the realm at its 14-bit ends, the note
  // empty, at the 7-bit count's last length (127) and at the first that needs the 15-bit count.
  let wide_value =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_64_bit_value)),
      [
        #(1, qcheck.return(lowest_made_friendship_id)),
        #(1, qcheck.return(largest_64_bit_value)),
      ],
    )
  let realm =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_14_bit_value)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest_14_bit_value))],
    )
  let note =
    qcheck.from_weighted_generators(
      #(
        7,
        qcheck.generic_string(
          qcheck.alphanumeric_ascii_codepoint(),
          qcheck.bounded_int(from: 0, to: 40),
        ),
      ),
      [
        #(
          1,
          qcheck.generic_string(
            qcheck.alphanumeric_ascii_codepoint(),
            qcheck.bounded_int(from: 100, to: 300),
          ),
        ),
        #(1, qcheck.return("")),
        #(1, qcheck.return(string.repeat("n", 127))),
        #(1, qcheck.return(string.repeat("n", 128))),
      ],
    )
  let entry_generator =
    qcheck.tuple5(
      wide_value,
      realm,
      wide_value,
      note,
      qcheck.bounded_int(from: 0, to: 15),
    )
  use entries <- qcheck.given(message_support.few(entry_generator))
  message_support.assert_codec(
    name: "0x3be over any entries",
    body: list_body(
      entries: list.map(entries, fn(entry) {
        let #(friendship_id, realm_id, character_id, note, friendship_type) =
          entry
        entry_bits(
          friendship_id:,
          realm_id:,
          character_id:,
          note:,
          friendship_type:,
        )
      }),
    ),
    value: FriendshipList(
      entries: list.map(entries, fn(entry) {
        let #(friendship_id, realm_id, character_id, note, friendship_type) =
          entry
        FriendshipEntry(
          friendship_id:,
          realm_id:,
          character_id:,
          note:,
          friendship_type:,
        )
      }),
    ),
    encode: friendship_list.encode,
    decode: friendship_list.decode,
  )
}

pub fn the_fact_records_name_each_login_message_it_sends_test() -> Nil {
  use <- owned_test.run(10_000)
  let records = [
    "opcode.0x3be",
    "opcode.0x3a6",
    "vector.opcode.0x3be.body",
    "vector.opcode.0x3a6.body",
    "lua.FriendshipLib.AccountPresenceState",
  ]
  list.each(records, fn(key) {
    assert fact_record.has_record(facts: fact_file.records(), key:)
      as { "the fact file holds " <> key }
  })
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let fields =
    list.flatten([
      list.filter(schema.messages, fn(message) {
        message.id == 0x03BE || message.id == 0x03A6
      })
        |> list.flat_map(fn(message) { message.fields }),
      list.filter(schema.records, fn(record) {
        record.name == "friendship_entry"
      })
        |> list.flat_map(fn(record) { record.fields }),
    ])
  assert list.length(fields) == 10
    as "the two messages and the entry record hold 10 fields: 1, 4 and 5"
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

/// The widths of the client's writer for 0x3B4 (0x14009b2e0), in its order: the target's name and
/// the realm's name (wide texts), the type in 4 bits, the note (a wide text).
fn add_request_bits(
  target_name target_name: String,
  realm_name realm_name: String,
  friendship_type friendship_type: Int,
  note note: String,
) -> List(#(Int, Int)) {
  list.flatten([
    wide_text_bits(units: basic_units(target_name)),
    wide_text_bits(units: basic_units(realm_name)),
    [#(4, friendship_type)],
    wide_text_bits(units: basic_units(note)),
  ])
}

pub fn friendship_add_request_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x3B4: the bytes are the widths of the client's writer
  // (0x14009b2e0, `opcode.0x3b4`) in its order. The name 'Zed' and the realm 'Nexus' with the
  // note 'Hi' are 3 + 4 + 2 units of 16 bits after a flag and a 7-bit count each.
  message_support.assert_codec(
    name: "0x3b4 with a name, a realm, a type and a note",
    body: message_support.packed(add_request_bits(
      target_name: "Zed",
      realm_name: "Nexus",
      friendship_type: 1,
      note: "Hi",
    )),
    value: FriendshipAddRequest(
      target_name: "Zed",
      realm_name: "Nexus",
      friendship_type: 1,
      note: "Hi",
    ),
    encode: friendship_add_request.encode,
    decode: friendship_add_request.decode,
  )
  // The type is 4 bits: every value of 0 to 15 is one the client's writer can write.
  int.range(from: 0, to: 16, with: Nil, run: fn(_, friendship_type) {
    message_support.assert_codec(
      name: "0x3b4 with the type " <> int.to_string(friendship_type),
      body: message_support.packed(add_request_bits(
        target_name: "Ann",
        realm_name: "R",
        friendship_type:,
        note: "",
      )),
      value: FriendshipAddRequest(
        target_name: "Ann",
        realm_name: "R",
        friendship_type:,
        note: "",
      ),
      encode: friendship_add_request.encode,
      decode: friendship_add_request.decode,
    )
  })
  assert friendship_add_request.encode(FriendshipAddRequest(
      target_name: "Zed",
      realm_name: "Nexus",
      friendship_type: 16,
      note: "",
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "friendship_type",
      bits: 4,
      value: 16,
    ))
    as "a type of 5 bits does not fit the client's 4"
}

pub fn friendship_remove_by_identity_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x3C1: the bytes are the widths of the client's writer
  // (0x14009b550, `opcode.0x3c1`) in its order: the identity (0x140085170) as the realm in 14 bits
  // and the character id in 64, then the type in 4 bits. 14 + 64 + 4 = 82 bits are 11 bytes.
  message_support.assert_codec(
    name: "0x3c1 with a realm, a character id and a type",
    body: message_support.packed([#(14, 5), #(64, 1234), #(4, 2)]),
    value: FriendshipRemoveByIdentity(
      realm_id: 5,
      character_id: 1234,
      friendship_type: 2,
    ),
    encode: friendship_remove_by_identity.encode,
    decode: friendship_remove_by_identity.decode,
  )
  // The writer masks the type to 4 bits, so every value of 0 to 15 is one it writes.
  int.range(from: 0, to: 16, with: Nil, run: fn(_, friendship_type) {
    message_support.assert_codec(
      name: "0x3c1 with the type " <> int.to_string(friendship_type),
      body: message_support.packed([
        #(14, largest_14_bit_value),
        #(64, largest_64_bit_value),
        #(4, friendship_type),
      ]),
      value: FriendshipRemoveByIdentity(
        realm_id: largest_14_bit_value,
        character_id: largest_64_bit_value,
        friendship_type:,
      ),
      encode: friendship_remove_by_identity.encode,
      decode: friendship_remove_by_identity.decode,
    )
  })
  assert friendship_remove_by_identity.encode(FriendshipRemoveByIdentity(
      realm_id: 0x4000,
      character_id: 0,
      friendship_type: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "realm_id",
      bits: 14,
      value: 0x4000,
    ))
    as "a realm of 15 bits does not fit the client's 14"
  assert friendship_remove_by_identity.encode(FriendshipRemoveByIdentity(
      realm_id: 0,
      character_id: 0,
      friendship_type: 16,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "friendship_type",
      bits: 4,
      value: 16,
    ))
    as "a type of 5 bits does not fit the client's 4"
}

pub fn friendship_remove_by_name_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x3C2: the bytes are the widths of the client's writer
  // (0x14009b500, `opcode.0x3c2`) in its order: the name and the realm's name (wide texts), then
  // the type in 4 bits.
  let body = fn(name: String, realm_name: String, friendship_type: Int) {
    message_support.packed(
      list.flatten([
        wide_text_bits(units: basic_units(name)),
        wide_text_bits(units: basic_units(realm_name)),
        [#(4, friendship_type)],
      ]),
    )
  }
  message_support.assert_codec(
    name: "0x3c2 with a name, a realm and a type",
    body: body("Zed", "Nexus", 3),
    value: FriendshipRemoveByName(
      name: "Zed",
      realm_name: "Nexus",
      friendship_type: 3,
    ),
    encode: friendship_remove_by_name.encode,
    decode: friendship_remove_by_name.decode,
  )
  int.range(from: 0, to: 16, with: Nil, run: fn(_, friendship_type) {
    message_support.assert_codec(
      name: "0x3c2 with the type " <> int.to_string(friendship_type),
      body: body("", "", friendship_type),
      value: FriendshipRemoveByName(name: "", realm_name: "", friendship_type:),
      encode: friendship_remove_by_name.encode,
      decode: friendship_remove_by_name.decode,
    )
  })
  assert friendship_remove_by_name.encode(FriendshipRemoveByName(
      name: "Zed",
      realm_name: "Nexus",
      friendship_type: 16,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "friendship_type",
      bits: 4,
      value: 16,
    ))
    as "a type of 5 bits does not fit the client's 4"
}

pub fn friendship_added_is_one_entry_in_the_login_list_layout_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x3B5 is read by the entry reader 0x14009bd70 (`opcode.0x3b5`), the one that reads each
  // element of the 0x3BE array. The array's 16-bit count ends on a byte, so the body of a list of
  // one entry is the count's two bytes, then the bytes of the 0x3B5 body, bit for bit.
  // Every entry here is a case of the note: ASCII, not ASCII, empty, and the first length that
  // needs the 15-bit count.
  let notes = ["Hi", "Zoë 友達", "", string.repeat("n", 128)]
  list.each(notes, fn(note) {
    let entry =
      FriendshipEntry(
        friendship_id: lowest_made_friendship_id + 7,
        realm_id: 5,
        character_id: 1234,
        note:,
        friendship_type: 3,
      )
    let entry_body =
      message_support.packed(entry_bits(
        friendship_id: lowest_made_friendship_id + 7,
        realm_id: 5,
        character_id: 1234,
        note:,
        friendship_type: 3,
      ))
    message_support.assert_codec(
      name: "0x3b5 with the note '" <> note <> "'",
      body: entry_body,
      value: FriendshipAdded(entry:),
      encode: friendship_added.encode,
      decode: friendship_added.decode,
    )
    assert friendship_list.encode(FriendshipList(entries: [entry]))
      == Ok(<<1, 0, entry_body:bits>>)
      as "the list of one entry is its count, then the 0x3b5 body"
  })
  // A byte after the entry is left unread.
  let assert Ok(body) =
    friendship_added.encode(
      FriendshipAdded(entry: FriendshipEntry(
        friendship_id: lowest_made_friendship_id,
        realm_id: 0,
        character_id: 0,
        note: "",
        friendship_type: 0,
      )),
    )
  assert friendship_added.decode(<<body:bits, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the entry is left unread"
}

pub fn friendship_removed_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x3C3: the body is the friendship id in 64 bits (the reader
  // 0x1400806f0, `opcode.0x3c3`), 8 bytes.
  [0, 1, lowest_made_friendship_id, largest_64_bit_value]
  |> list.each(fn(friendship_id) {
    message_support.assert_codec(
      name: "0x3c3 with the id " <> int.to_string(friendship_id),
      body: message_support.packed([#(64, friendship_id)]),
      value: FriendshipRemoved(friendship_id:),
      encode: friendship_removed.encode,
      decode: friendship_removed.decode,
    )
  })
  assert friendship_removed.encode(FriendshipRemoved(
      friendship_id: largest_64_bit_value + 1,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "friendship_id",
      bits: 64,
      value: largest_64_bit_value + 1,
    ))
    as "an id of 65 bits does not fit the client's 64"
}

pub fn friendship_result_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x3C4: the bytes are the widths of the client's reader
  // (0x14009c290, `opcode.0x3c4`) in its order: the name (a wide text), then the result in 6 bits.
  let body = fn(name: String, result: Int) {
    message_support.packed(
      list.flatten([wide_text_bits(units: basic_units(name)), [#(6, result)]]),
    )
  }
  // Every result of 0 to 63 is one the 6 bits hold.
  int.range(from: 0, to: 64, with: Nil, run: fn(_, result) {
    message_support.assert_codec(
      name: "0x3c4 with the result " <> int.to_string(result),
      body: body("Zed", result),
      value: FriendshipResult(name: "Zed", result:),
      encode: friendship_result.encode,
      decode: friendship_result.decode,
    )
  })
  assert friendship_result.encode(FriendshipResult(name: "Zed", result: 64))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 6, value: 64))
    as "a result of 7 bits does not fit the client's 6"
}

pub fn friendship_type_changed_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x3CB: the bytes are the widths of the client's reader
  // (0x140084570, `opcode.0x3cb`) in its order: the friendship id in 64 bits, the type in 4.
  // 64 + 4 = 68 bits are 9 bytes.
  int.range(from: 0, to: 16, with: Nil, run: fn(_, friendship_type) {
    message_support.assert_codec(
      name: "0x3cb with the type " <> int.to_string(friendship_type),
      body: message_support.packed([
        #(64, lowest_made_friendship_id + 1),
        #(4, friendship_type),
      ]),
      value: FriendshipTypeChanged(
        friendship_id: lowest_made_friendship_id + 1,
        friendship_type:,
      ),
      encode: friendship_type_changed.encode,
      decode: friendship_type_changed.decode,
    )
  })
  assert friendship_type_changed.encode(FriendshipTypeChanged(
      friendship_id: 0,
      friendship_type: 16,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "friendship_type",
      bits: 4,
      value: 16,
    ))
    as "a type of 5 bits does not fit the client's 4"
}

pub fn friendship_texts_keep_non_ascii_and_the_empty_text_test() -> Nil {
  use <- owned_test.run(5000)
  // A text that is not ASCII is written as the UTF-16 units of the client's WriteWideText
  // (0x140336040): 'ë' and the Japanese characters are one unit each; U+1F600 is the pair
  // D83D DE00, so a count of units is not a count of characters. The empty text is the flag and
  // the 7-bit count, both zero.
  let smile = "\u{1F600}"
  let smile_units = [0xD83D, 0xDE00]
  message_support.assert_codec(
    name: "0x3b4 with texts that are not ASCII",
    body: message_support.packed(
      list.flatten([
        wide_text_bits(units: basic_units("Zoë")),
        wide_text_bits(units: smile_units),
        [#(4, 1)],
        wide_text_bits(units: basic_units("友達 Ünal")),
      ]),
    ),
    value: FriendshipAddRequest(
      target_name: "Zoë",
      realm_name: smile,
      friendship_type: 1,
      note: "友達 Ünal",
    ),
    encode: friendship_add_request.encode,
    decode: friendship_add_request.decode,
  )
  message_support.assert_codec(
    name: "0x3b4 with the empty text in each of its three texts",
    body: message_support.packed(
      list.flatten([
        wide_text_bits(units: []),
        wide_text_bits(units: []),
        [#(4, 0)],
        wide_text_bits(units: []),
      ]),
    ),
    value: FriendshipAddRequest(
      target_name: "",
      realm_name: "",
      friendship_type: 0,
      note: "",
    ),
    encode: friendship_add_request.encode,
    decode: friendship_add_request.decode,
  )
  // 128 units need the flag and the 15-bit count.
  let long_note = string.repeat("é", 128)
  message_support.assert_codec(
    name: "0x3b4 with a note of 128 units that are not ASCII",
    body: message_support.packed(
      list.flatten([
        wide_text_bits(units: basic_units("A")),
        wide_text_bits(units: basic_units("B")),
        [#(4, 2)],
        wide_text_bits(units: basic_units(long_note)),
      ]),
    ),
    value: FriendshipAddRequest(
      target_name: "A",
      realm_name: "B",
      friendship_type: 2,
      note: long_note,
    ),
    encode: friendship_add_request.encode,
    decode: friendship_add_request.decode,
  )
  message_support.assert_codec(
    name: "0x3c4 with a name that is not ASCII",
    body: message_support.packed(
      list.flatten([wide_text_bits(units: basic_units("Zoë 友達")), [#(6, 9)]]),
    ),
    value: FriendshipResult(name: "Zoë 友達", result: 9),
    encode: friendship_result.encode,
    decode: friendship_result.decode,
  )
  message_support.assert_codec(
    name: "0x3c4 with a name of a pair of units",
    body: message_support.packed(
      list.flatten([wide_text_bits(units: smile_units), [#(6, 63)]]),
    ),
    value: FriendshipResult(name: smile, result: 63),
    encode: friendship_result.encode,
    decode: friendship_result.decode,
  )
  message_support.assert_codec(
    name: "0x3c4 with the empty name",
    body: message_support.packed(
      list.flatten([wide_text_bits(units: []), [#(6, 0)]]),
    ),
    value: FriendshipResult(name: "", result: 0),
    encode: friendship_result.encode,
    decode: friendship_result.decode,
  )
}
