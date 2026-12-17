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
//// - The five messages of the invites and the note: `opcode.0x3ba`, reader 0x14009c100 with the
////   entry reader 0x14009bfd0: a 16-bit count, then per entry an invite id (64 bits), a realm
////   (14), a character id (64), a 3-bit state (0 shows the invite as new), a float (32 bits, the
////   days until the invite expires), the note and the character's name (wide texts, in that
////   order: the Lua builder of the record names them strNote and strCharacterName), a class (14 bits), a
////   path (3) and a level (8). `opcode.0x3bb`, reader 0x1400806f0: the invite id in 64 bits.
////   `opcode.0x3bc`, writer 0x14009b750: the invite id in 64 bits, the answer in 3 bits.
////   `opcode.0x3bd`, writer 0x14009b8f0: an 8-bit count, then that many invite ids of 64 bits;
////   its sender 0x1405df820 (from InviteMarkSeen 0x1405de890) sends only a list of 254 or fewer,
////   so a count of 255 is a value the writer's 8 bits can hold and the client never sends.
////   `opcode.0x3c7`, writer 0x140086850: the identity (14 + 64 bits), then the note (a wide
////   text). `opcode.0x3b3`, writer 0x14009b390: the identity, the type in 4 bits, the note.
////   None of the five has a vector in the fact file, the repository or the recordings of this
////   server, so their bodies below are the widths of the client's code in its order
////   (`message_support.packed`), and owe nothing to the codec under test.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_add_by_identity.{
  FriendshipAddByIdentity,
}
import genesis_prime/data/message/friendship_add_request.{FriendshipAddRequest}
import genesis_prime/data/message/friendship_added.{FriendshipAdded}
import genesis_prime/data/message/friendship_entry.{FriendshipEntry}
import genesis_prime/data/message/friendship_invite.{
  type FriendshipInvite, FriendshipInvite,
}
import genesis_prime/data/message/friendship_invite_answer
import genesis_prime/data/message/friendship_invite_removed.{
  FriendshipInviteRemoved,
}
import genesis_prime/data/message/friendship_invite_response.{
  FriendshipInviteResponse,
}
import genesis_prime/data/message/friendship_invites_received.{
  FriendshipInvitesReceived,
}
import genesis_prime/data/message/friendship_invites_seen.{FriendshipInvitesSeen}
import genesis_prime/data/message/friendship_list.{FriendshipList}
import genesis_prime/data/message/friendship_note_changed.{FriendshipNoteChanged}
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
import genesis_prime/data/message/friendship_set_note.{FriendshipSetNote}
import genesis_prime/data/message/friendship_status.{FriendshipStatus}
import genesis_prime/data/message/friendship_type_changed.{FriendshipTypeChanged}
import genesis_prime/link/routing
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import qcheck
import simplifile
import support/fact_file
import support/message_support
import support/number_support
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
    message_support.wide_text_bits(units: message_support.basic_units(note)),
    [#(4, friendship_type)],
  ])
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
    message_support.counted(count_bits: 16, entries: [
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
    body: message_support.counted(
      count_bits: 16,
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
    message_support.wide_text_bits(units: message_support.basic_units(
      target_name,
    )),
    message_support.wide_text_bits(units: message_support.basic_units(
      realm_name,
    )),
    [#(4, friendship_type)],
    message_support.wide_text_bits(units: message_support.basic_units(note)),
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
        message_support.wide_text_bits(units: message_support.basic_units(name)),
        message_support.wide_text_bits(units: message_support.basic_units(
          realm_name,
        )),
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
      list.flatten([
        message_support.wide_text_bits(units: message_support.basic_units(name)),
        [#(6, result)],
      ]),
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

pub fn friendship_note_changed_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  assert_fact_is_settled(key: "opcode.0x3c9")
  // The client's own reader accepts these bytes whole (`vector.opcode.0x3c9.body`): the friendship
  // id in 64 bits, then the note as wide text.
  message_support.assert_vector(
    name: "vector.opcode.0x3c9.body",
    body: <<
      0x08,
      0x07,
      0x06,
      0x05,
      0x04,
      0x03,
      0x02,
      0x01,
      0x04,
      0x48,
      0x00,
      0x69,
      0x00,
    >>,
    value: FriendshipNoteChanged(friendship_id: 0x0102030405060708, note: "Hi"),
    encode: friendship_note_changed.encode,
    decode: friendship_note_changed.decode,
  )
  // The widths of the client's reader (0x14009bf70, `opcode.0x3c9`) in its order, for a note of 0,
  // 32 (the most text rule 12 takes) and 128 units (the first that needs the 15-bit count).
  list.each(["", string.repeat("n", 32), string.repeat("n", 128)], fn(note) {
    let units = string.length(note)
    message_support.assert_codec(
      name: "0x3c9 with a note of " <> int.to_string(units) <> " units",
      body: message_support.packed(
        list.flatten([
          [#(64, lowest_made_friendship_id + 1)],
          message_support.wide_text_bits(units: message_support.basic_units(
            note,
          )),
        ]),
      ),
      value: FriendshipNoteChanged(
        friendship_id: lowest_made_friendship_id + 1,
        note:,
      ),
      encode: friendship_note_changed.encode,
      decode: friendship_note_changed.decode,
    )
  })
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
        message_support.wide_text_bits(units: message_support.basic_units("Zoë")),
        message_support.wide_text_bits(units: smile_units),
        [#(4, 1)],
        message_support.wide_text_bits(units: message_support.basic_units(
          "友達 Ünal",
        )),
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
        message_support.wide_text_bits(units: []),
        message_support.wide_text_bits(units: []),
        [#(4, 0)],
        message_support.wide_text_bits(units: []),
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
        message_support.wide_text_bits(units: message_support.basic_units("A")),
        message_support.wide_text_bits(units: message_support.basic_units("B")),
        [#(4, 2)],
        message_support.wide_text_bits(units: message_support.basic_units(
          long_note,
        )),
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
      list.flatten([
        message_support.wide_text_bits(units: message_support.basic_units(
          "Zoë 友達",
        )),
        [#(6, 9)],
      ]),
    ),
    value: FriendshipResult(name: "Zoë 友達", result: 9),
    encode: friendship_result.encode,
    decode: friendship_result.decode,
  )
  message_support.assert_codec(
    name: "0x3c4 with a name of a pair of units",
    body: message_support.packed(
      list.flatten([
        message_support.wide_text_bits(units: smile_units),
        [#(6, 63)],
      ]),
    ),
    value: FriendshipResult(name: smile, result: 63),
    encode: friendship_result.encode,
    decode: friendship_result.decode,
  )
  message_support.assert_codec(
    name: "0x3c4 with the empty name",
    body: message_support.packed(
      list.flatten([message_support.wide_text_bits(units: []), [#(6, 0)]]),
    ),
    value: FriendshipResult(name: "", result: 0),
    encode: friendship_result.encode,
    decode: friendship_result.decode,
  )
}

/// The widths of the client's reader for one invite of 0x3BA (0x14009bfd0), in its order.
fn invite_bits(invite invite: FriendshipInvite) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(64, invite.invite_id),
      #(14, invite.realm_id),
      #(64, invite.character_id),
      #(3, invite.state),
      #(32, invite.days_until_expiry),
    ],
    message_support.wide_text_bits(units: message_support.basic_units(
      invite.note,
    )),
    message_support.wide_text_bits(units: message_support.basic_units(
      invite.character_name,
    )),
    [#(14, invite.class_id), #(3, invite.path_id), #(8, invite.level)],
  ])
}

/// The IEEE single-precision bits of 2.5, the days an invite has left in the vector below.
const two_and_a_half_days = 0x40200000

/// The fact record `key` is in the file, and is no guess.
fn assert_fact_is_settled(key key: String) -> Nil {
  assert fact_record.has_record(facts: fact_file.records(), key:)
    as { "the fact file holds " <> key }
  assert fact_file.grade_of(record: key) != Ok(Some(fact_record.Guess))
    as { key <> " is no guess: the decode settled it" }
}

pub fn friendship_codec_invite_list_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_fact_is_settled(key: "opcode.0x3ba")
  // An empty list is the count 0, as 0x3be's is.
  message_support.assert_codec(
    name: "0x3ba with no invite",
    body: <<0, 0>>,
    value: FriendshipInvitesReceived(invites: []),
    encode: friendship_invites_received.encode,
    decode: friendship_invites_received.decode,
  )
  // One invite with every field a value of its own: the note comes before the name (the note is
  // the first text the reader reads, the builder's strNote), so a codec that swaps them fails.
  let first =
    FriendshipInvite(
      invite_id: 0x0102030405060708,
      realm_id: 5,
      character_id: 1234,
      state: 0,
      days_until_expiry: two_and_a_half_days,
      note: "Hi",
      character_name: "Zed Qu",
      class_id: 4,
      path_id: 2,
      level: 50,
    )
  message_support.assert_vector(
    name: "vector.opcode.0x3ba.body",
    body: message_support.counted(count_bits: 16, entries: [invite_bits(first)]),
    value: FriendshipInvitesReceived(invites: [first]),
    encode: friendship_invites_received.encode,
    decode: friendship_invites_received.decode,
  )
  // Two invites at the edges of their widths.
  let second =
    FriendshipInvite(
      invite_id: largest_64_bit_value,
      realm_id: largest_14_bit_value,
      character_id: largest_64_bit_value,
      state: 7,
      days_until_expiry: 0,
      note: "",
      character_name: "A",
      class_id: largest_14_bit_value,
      path_id: 7,
      level: 255,
    )
  message_support.assert_codec(
    name: "0x3ba with two invites at the edges of their widths",
    body: message_support.counted(count_bits: 16, entries: [
      invite_bits(first),
      invite_bits(second),
    ]),
    value: FriendshipInvitesReceived(invites: [first, second]),
    encode: friendship_invites_received.encode,
    decode: friendship_invites_received.decode,
  )
  assert friendship_invites_received.decode(<<0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
  assert friendship_invites_received.encode(
      FriendshipInvitesReceived(invites: [
        FriendshipInvite(..first, path_id: 8),
      ]),
    )
    == Error(bit_stream.ValueDoesNotFit(field: "path_id", bits: 3, value: 8))
    as "a path of 4 bits does not fit the client's 3"
}

pub fn friendship_codec_invite_removed_vector_test() -> Nil {
  use <- owned_test.run(5000)
  assert_fact_is_settled(key: "opcode.0x3bb")
  message_support.assert_vector(
    name: "vector.opcode.0x3bb.body",
    body: message_support.packed([#(64, 0x0102030405060708)]),
    value: FriendshipInviteRemoved(invite_id: 0x0102030405060708),
    encode: friendship_invite_removed.encode,
    decode: friendship_invite_removed.decode,
  )
  assert friendship_invite_removed.decode(<<1, 2, 3, 4, 5, 6, 7, 8, 9>>)
    == Error(bit_stream.TrailingBytes(1))
    as "the client's reader reads the id and nothing else: a byte after it is left unread"
}

pub fn friendship_codec_invite_response_vector_test() -> Nil {
  use <- owned_test.run(5000)
  assert_fact_is_settled(key: "opcode.0x3bc")
  // The answer is 3 bits: 0 Mutual, 1 Accept, 2 Decline, 3 Ignore
  // (`lua.FriendshipLib.FriendshipResponse`), and 4 to 7 are values the writer can hold.
  let answers = [
    #(0, friendship_invite_answer.Mutual),
    #(1, friendship_invite_answer.Accept),
    #(2, friendship_invite_answer.Decline),
    #(3, friendship_invite_answer.Ignore),
    #(4, friendship_invite_answer.Other(4)),
    #(7, friendship_invite_answer.Other(7)),
  ]
  list.each(answers, fn(row) {
    let #(number, answer) = row
    message_support.assert_codec(
      name: "0x3bc with the answer " <> int.to_string(number),
      body: message_support.packed([#(64, 0x0102030405060708), #(3, number)]),
      value: FriendshipInviteResponse(
        invite_id: 0x0102030405060708,
        response: answer,
      ),
      encode: friendship_invite_response.encode,
      decode: friendship_invite_response.decode,
    )
  })
  message_support.assert_codec(
    name: "0x3bc with the largest invite id",
    body: message_support.packed([#(64, largest_64_bit_value), #(3, 2)]),
    value: FriendshipInviteResponse(
      invite_id: largest_64_bit_value,
      response: friendship_invite_answer.Decline,
    ),
    encode: friendship_invite_response.encode,
    decode: friendship_invite_response.decode,
  )
  assert friendship_invite_response.encode(FriendshipInviteResponse(
      invite_id: 1,
      response: friendship_invite_answer.Other(8),
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "response", bits: 3, value: 8))
    as "an answer of 4 bits does not fit the client's 3"
}

pub fn friendship_codec_note_and_identity_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_fact_is_settled(key: "opcode.0x3c7")
  assert_fact_is_settled(key: "opcode.0x3b3")
  // A note of 0, 2, 32 (the most text rule 12 takes) and 128 units (the first that needs the
  // 15-bit count), after the identity.
  let notes = ["", "Hi", string.repeat("n", 32), string.repeat("n", 128)]
  list.each(notes, fn(note) {
    let units = string.length(note)
    message_support.assert_codec(
      name: "0x3c7 with a note of " <> int.to_string(units) <> " units",
      body: message_support.packed(
        list.flatten([
          [#(14, 5), #(64, 1234)],
          message_support.wide_text_bits(units: message_support.basic_units(
            note,
          )),
        ]),
      ),
      value: FriendshipSetNote(realm_id: 5, character_id: 1234, note:),
      encode: friendship_set_note.encode,
      decode: friendship_set_note.decode,
    )
    // The type comes before the note in 0x3b3, and the writer masks it to 4 bits.
    int.range(from: 0, to: 16, with: Nil, run: fn(_, friendship_type) {
      message_support.assert_codec(
        name: "0x3b3 with the type "
          <> int.to_string(friendship_type)
          <> " and a note of "
          <> int.to_string(units)
          <> " units",
        body: message_support.packed(
          list.flatten([
            [
              #(14, largest_14_bit_value),
              #(64, largest_64_bit_value),
              #(4, friendship_type),
            ],
            message_support.wide_text_bits(units: message_support.basic_units(
              note,
            )),
          ]),
        ),
        value: FriendshipAddByIdentity(
          realm_id: largest_14_bit_value,
          character_id: largest_64_bit_value,
          friendship_type:,
          note:,
        ),
        encode: friendship_add_by_identity.encode,
        decode: friendship_add_by_identity.decode,
      )
    })
  })
  assert friendship_set_note.encode(FriendshipSetNote(
      realm_id: 0x4000,
      character_id: 0,
      note: "",
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "realm_id",
      bits: 14,
      value: 0x4000,
    ))
    as "a realm of 15 bits does not fit the client's 14"
  assert friendship_add_by_identity.encode(FriendshipAddByIdentity(
      realm_id: 0,
      character_id: 0,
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

/// The bytes of 0x3bd for the invite ids: the count in 8 bits, then each id in 64.
fn seen_bits(ids ids: List(Int)) -> BitArray {
  message_support.counted(
    count_bits: 8,
    entries: list.map(ids, fn(id) { [#(64, id)] }),
  )
}

pub fn friendship_invites_seen_message_vector_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_fact_is_settled(key: "opcode.0x3bd")
  // No id, one id and two ids at the edges of their width.
  let rows = [
    #("no id", []),
    #("one id", [0x0102030405060708]),
    #("two ids at the edges", [1, largest_64_bit_value]),
  ]
  list.each(rows, fn(row) {
    let #(name, ids) = row
    message_support.assert_codec(
      name: "0x3bd with " <> name,
      body: seen_bits(ids),
      value: FriendshipInvitesSeen(invite_ids: ids),
      encode: friendship_invites_seen.encode,
      decode: friendship_invites_seen.decode,
    )
  })
  // The most the client's sender sends (254 ids) and the first count it never sends (255): the
  // writer's 8 bits hold both, so the codec carries both and the rule refuses the second.
  list.each([254, 255], fn(count) {
    let ids = list.map(number_range(count), fn(number) { number * 3 })
    message_support.assert_codec(
      name: "0x3bd with " <> int.to_string(count) <> " ids",
      body: seen_bits(ids),
      value: FriendshipInvitesSeen(invite_ids: ids),
      encode: friendship_invites_seen.encode,
      decode: friendship_invites_seen.decode,
    )
  })
  assert friendship_invites_seen.encode(
      FriendshipInvitesSeen(invite_ids: number_range(256)),
    )
    == Error(bit_stream.ValueDoesNotFit(
      field: "invite_ids",
      bits: 8,
      value: 256,
    ))
    as "a count of 9 bits does not fit the client's 8"
  assert friendship_invites_seen.decode(<<0, 9>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
  // The schema holds the message as client to server with every field's evidence in the fact
  // file, and the routing table takes it inside the world's message for the friendship rule.
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert [message] =
    list.filter(schema.messages, fn(message) { message.id == 0x03BD })
    as "the schema has one entry for 0x03BD"
  assert message.direction == message_schema.ClientToServer
    as "the client sends it"
  assert list.map(message.fields, fn(field) { field.name }) == ["invite_ids"]
    as "its one field is the list of ids"
  assert routing.route(routing.AtWorld, routing.InsideWorldMessage, 0x03BD)
    == Ok(routing.Friendship)
    as "the world takes it for the friendship rule"
  assert routing.route(
      routing.AtCharacterSelect,
      routing.InsideWorldMessage,
      0x03BD,
    )
    == Error(Nil)
    as "character select does not take it"
}

/// The numbers 1 to `count`.
fn number_range(count: Int) -> List(Int) {
  number_support.counting(from: 1, count:)
}
