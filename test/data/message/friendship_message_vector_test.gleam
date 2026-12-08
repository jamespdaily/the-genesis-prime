//// The friends list 0x03BE and the player's own status 0x03A6 against the client's own readers, and
//// the fact records that name them. Expected values come from these places.
//// - `vector.opcode.0x3be.body`: the emulator ran the reader 0x14009be30 on the bytes 00 00
////   and read a count of 0.
//// - `opcode.0x3be`, reader `0x14009bd70` (`0x1405dfab0.fields` names the stored fields): a 16-bit
////   count, then per entry a 64-bit friendship id, a 14-bit realm, a 64-bit character id, a wide
////   text (the note) and a 4-bit type. The emulator ran only the empty list, so the bodies of a
////   listed entry below are the widths of the client's code in its order
////   (`message_support.packed`), and their bytes owe nothing to the codec under test.
//// - `vector.opcode.0x3a6.body`: the emulator ran the reader 0x14009c7a0 on the 11 bytes of the
////   note 'Hi', the name 'Jo', presence 2 and the flag 1, and read the first text into the
////   record's first word, so a codec that writes the two texts in the other order
////   fails here. The handler 0x1405e16c0 keeps the first text as the note and the second as the
////   display name (`opcode.0x3a6`).
//// - `lua.FriendshipLib.AccountPresenceState`: Available 0, Away 1, Busy 2, Invisible 3.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_entry.{FriendshipEntry}
import genesis_prime/data/message/friendship_list.{FriendshipList}
import genesis_prime/data/message/friendship_presence.{
  Available, Away, Busy, Invisible,
}
import genesis_prime/data/message/friendship_status.{FriendshipStatus}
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

/// The widths of the client's reader for one entry, in its order: the friendship id, the realm,
/// the character id, the note (a flag bit, a 7- or 15-bit count, each unit in 16 bits; the units
/// here are the code points of an ASCII note) and the type.
fn entry_bits(
  friendship_id friendship_id: Int,
  realm_id realm_id: Int,
  character_id character_id: Int,
  note note: String,
  friendship_type friendship_type: Int,
) -> List(#(Int, Int)) {
  let units =
    list.map(string.to_utf_codepoints(note), string.utf_codepoint_to_int)
  let count = list.length(units)
  let count_bits = case count > 127 {
    True -> [#(1, 1), #(15, count)]
    False -> [#(1, 0), #(7, count)]
  }
  list.flatten([
    [#(64, friendship_id), #(14, realm_id), #(64, character_id)],
    count_bits,
    list.map(units, fn(unit) { #(16, unit) }),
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
