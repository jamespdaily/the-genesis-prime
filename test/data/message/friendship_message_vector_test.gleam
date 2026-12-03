//// The friends list 0x03BE and the player's own status 0x03A6 against the client's own readers, and
//// the fact records that name them. Expected values come from these places.
//// - `vector.opcode.0x3be.body`: the emulator ran the reader 0x14009be30 on the bytes 00 00
////   and read a count of 0.
//// - `vector.opcode.0x3a6.body`: the emulator ran the reader 0x14009c7a0 on the 11 bytes of the
////   note 'Hi', the name 'Jo', presence 2 and the flag 1, and read the first text into the
////   record's first word, so a codec that writes the two texts in the other order
////   fails here. The handler 0x1405e16c0 keeps the first text as the note and the second as the
////   display name (`opcode.0x3a6`).
//// - `lua.FriendshipLib.AccountPresenceState`: Available 0, Away 1, Busy 2, Invisible 3.

import genesis_prime/data/message/friendship_list.{FriendshipList}
import genesis_prime/data/message/friendship_presence.{
  Available, Away, Busy, Invisible,
}
import genesis_prime/data/message/friendship_status.{FriendshipStatus}
import gleam/list
import gleam/option.{None, Some}
import simplifile
import support/fact_file
import support/message_support
import tools/coverage/fact_record
import tools/message_schema
import tools/owned_test

pub fn the_friends_list_and_status_codecs_match_the_clients_readers_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x3be.body",
    body: <<0, 0>>,
    value: FriendshipList(entries: []),
    encode: friendship_list.encode,
    decode: friendship_list.decode,
  )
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
