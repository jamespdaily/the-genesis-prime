//// The reward tracks 0x07D3 and the Good contracts 0x0252 against the client's own readers.
//// Expected values come from these places.
//// - `opcode.0x7d3` and `opcode.0x7cd` (reader 0x14008fdc0 and 0x14008fcb0, read from the saved
////   C): a count of 32 bits, then for each track the id in 14 bits, the points in 32, the
////   claimed mask in 32, the count of ids in 32, a value in 32, the ids at 32 bits each and the
////   active bit in 1. `vector.opcode.0x7d3.body` holds the bytes, packed bit by bit, least
////   significant bit first, from that order.
//// - `opcode.0x252` (reader 0x14008fc90, handler 0x14048a460): 12 raw bytes, three little-endian
////   words stored at +0x120, +0x124 and +0x128; the handler raises the event with the second
////   and third. `vector.opcode.0x252.body` holds the bytes.

import genesis_prime/data/message/good_contracts.{GoodContracts}
import genesis_prime/data/message/reward_track_entry.{RewardTrackEntry}
import genesis_prime/data/message/reward_tracks_reload.{RewardTracksReload}
import gleam/list
import gleam/option.{Some}
import simplifile
import support/fact_file
import support/message_support
import tools/coverage/fact_record
import tools/message_schema
import tools/owned_test

pub fn message_0x7d3_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x7d3.body",
    body: <<
      0x02, 0x00, 0x00, 0x00, 0x04, 0x00, 0x77, 0x01, 0x00, 0x40, 0x00, 0x00,
      0x00, 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x43, 0x00,
      0x00, 0xc0, 0x43, 0x00, 0x00, 0x00, 0x44, 0x00, 0x00, 0xc0, 0x02, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xa0, 0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x80, 0x25, 0x00, 0x00, 0xa0, 0x25, 0x00, 0x00, 0xc0,
      0x25, 0x00, 0x00, 0xe0, 0x25, 0x00, 0x00, 0x00, 0x26, 0x00, 0x00, 0x20,
    >>,
    value: RewardTracksReload(tracks: [
      RewardTrackEntry(
        reward_track_id: 4,
        points: 1500,
        claimed_milestones: 1,
        field_5: 0,
        reward_ids: [270, 271, 272],
        active: 1,
      ),
      RewardTrackEntry(
        reward_track_id: 5,
        points: 0,
        claimed_milestones: 0,
        field_5: 0,
        reward_ids: [300, 301, 302, 303, 304],
        active: 1,
      ),
    ]),
    encode: reward_tracks_reload.encode,
    decode: reward_tracks_reload.decode,
  )
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert Ok(entry) =
    list.find(schema.records, fn(record) { record.name == "reward_track_entry" })
    as "the schema holds the record of one reward track"
  let assert Ok(value) =
    list.find(entry.fields, fn(field) { field.name == "field_5" })
    as "the fifth field of the record is the value, kept under its positional name"
  let assert Some(question) = value.open
    as "the client's value is read only by RewardTrack:IsUnlocked of a child track: it is open"
  assert question != "" as "an open field states its question"
  let assert Some(safe_by) = value.safe_by
    as "an open field the server sends as 0 says why that is safe"
  assert fact_record.has_record(facts: fact_file.records(), key: safe_by)
    as "the fact that tracks 4 and 5 have no parent, so the value is never read"
}

pub fn message_0x252_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x252.body",
    body: <<
      0x00,
      0x00,
      0x00,
      0x00,
      0x9c,
      0x26,
      0x00,
      0x00,
      0x98,
      0x26,
      0x00,
      0x00,
    >>,
    value: GoodContracts(field_1: 0, pvp_quest_id: 9884, pve_quest_id: 9880),
    encode: good_contracts.encode,
    decode: good_contracts.decode,
  )
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert Ok(message) =
    list.find(schema.messages, fn(message) { message.id == 0x0252 })
    as "the schema holds 0x0252"
  let assert Ok(none_word) =
    list.find(message.fields, fn(field) { field.name == "field_1" })
    as "the first word keeps its positional name: no reader found uses it"
  let assert Some(_) = none_word.open
    as "the first word is open: the client stores it and no reader found reads it"
  let assert Some(safe_by) = none_word.safe_by
    as "the first word sent as 0 names the readers that make 0 safe"
  assert fact_record.has_record(facts: fact_file.records(), key: safe_by)
    as "the reader 0x14048a2b0 and the stepping from +0x124 are in the fact file"
  list.each(["opcode.0x7d3", "opcode.0x7cd", "opcode.0x252"], fn(key) {
    assert fact_record.has_record(facts: fact_file.records(), key:)
      as { "the fact file holds " <> key }
  })
}
