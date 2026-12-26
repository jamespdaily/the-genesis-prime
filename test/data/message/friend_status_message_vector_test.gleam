//// The messages of the friends' status: 0x03CA (came or went), 0x03C6 (level), 0x03C0 (zones),
//// the client's 0x03BF that asks for the zones and its 0x03C8 that sets a note by name.
//// Expected values come from these places.
//// - `vector.opcode.0x3c0.body`, `vector.opcode.0x3c6.body` and `vector.opcode.0x3ca.body`: the
////   emulator ran the client's readers on the bytes, which they take whole.
//// - `opcode.0x3bf`: an 8-bit count of identities (a realm in 14 bits, a character id in 64),
////   then an 8-bit count of friendship ids of 64 bits.
//// - `opcode.0x3c8`: the name, the realm's name and the note, three wide texts.
////   Neither of the two the client sends has a vector, so their bytes are the widths of the
////   client's code in its order (`message_support.packed`), which owe nothing to the codec under
////   test.

import genesis_prime/data/message/friendship_level_changed.{
  FriendshipLevelChanged,
}
import genesis_prime/data/message/friendship_locations.{FriendshipLocations}
import genesis_prime/data/message/friendship_locations_request.{
  FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_online_changed.{
  FriendshipOnlineChanged,
}
import genesis_prime/data/message/friendship_set_note_by_name.{
  FriendshipSetNoteByName,
}
import genesis_prime/data/message/group_identity.{GroupIdentity}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const id = 0x0102030405060708

const largest_64_bit_value = 18_446_744_073_709_551_615

pub fn friend_status_message_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x3c0.body",
    body: message_support.hex("01080706050403020106000000"),
    value: FriendshipLocations(friendship_ids: [id], world_zone_ids: [6]),
    encode: friendship_locations.encode,
    decode: friendship_locations.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3c6.body",
    body: message_support.hex("0100c2814101c18040800c000000"),
    value: FriendshipLevelChanged(realm_id: 1, character_id: id, level: 50),
    encode: friendship_level_changed.encode,
    decode: friendship_level_changed.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3ca.body",
    body: message_support.hex("0100c2814101c180400000000000"),
    value: FriendshipOnlineChanged(
      realm_id: 1,
      character_id: id,
      last_online_days: 0,
    ),
    encode: friendship_online_changed.encode,
    decode: friendship_online_changed.decode,
  )
}

fn an_id() -> qcheck.Generator(Int) {
  qcheck.from_weighted_generators(
    #(6, qcheck.bounded_int(from: 0, to: largest_64_bit_value)),
    [#(1, qcheck.return(0)), #(1, qcheck.return(largest_64_bit_value))],
  )
}

fn an_identity() -> qcheck.Generator(group_identity.GroupIdentity) {
  qcheck.map2(
    qcheck.bounded_int(from: 0, to: 16_383),
    an_id(),
    fn(realm_id, character_id) { GroupIdentity(realm_id:, character_id:) },
  )
}

fn a_text() -> qcheck.Generator(String) {
  qcheck.generic_string(
    qcheck.alphanumeric_ascii_codepoint(),
    qcheck.bounded_int(from: 0, to: 150),
  )
}

fn a_few(item: qcheck.Generator(a)) -> qcheck.Generator(List(a)) {
  qcheck.generic_list(
    elements_from: item,
    length_from: qcheck.bounded_int(from: 0, to: 6),
  )
}

pub fn friend_status_messages_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple2(a_few(an_identity()), a_few(an_id())),
    fn(drawn) {
      let #(account_identities, friendship_ids) = drawn
      let body =
        message_support.packed(
          list.flatten([
            [#(8, list.length(account_identities))],
            list.flat_map(account_identities, fn(identity) {
              [#(14, identity.realm_id), #(64, identity.character_id)]
            }),
            [#(8, list.length(friendship_ids))],
            list.map(friendship_ids, fn(friendship_id) { #(64, friendship_id) }),
          ]),
        )
      message_support.assert_codec(
        name: "0x3bf",
        body:,
        value: FriendshipLocationsRequest(account_identities:, friendship_ids:),
        encode: friendship_locations_request.encode,
        decode: friendship_locations_request.decode,
      )
    },
  )
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple3(a_text(), a_text(), a_text()),
    fn(drawn) {
      let #(name, realm_name, note) = drawn
      let body =
        message_support.packed(list.flat_map(
          [name, realm_name, note],
          message_support.basic_text_bits,
        ))
      message_support.assert_codec(
        name: "0x3c8",
        body:,
        value: FriendshipSetNoteByName(name:, realm_name:, note:),
        encode: friendship_set_note_by_name.encode,
        decode: friendship_set_note_by_name.decode,
      )
    },
  )
  // The three the server writes, at the ends of their fields.
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 16_383),
      an_id(),
      qcheck.bounded_int(from: 0, to: 4_294_967_295),
    ),
    fn(drawn) {
      let #(realm_id, character_id, word) = drawn
      let body =
        message_support.packed([
          #(14, realm_id),
          #(64, character_id),
          #(32, word),
        ])
      message_support.assert_codec(
        name: "0x3c6",
        body:,
        value: FriendshipLevelChanged(realm_id:, character_id:, level: word),
        encode: friendship_level_changed.encode,
        decode: friendship_level_changed.decode,
      )
      message_support.assert_codec(
        name: "0x3ca",
        body:,
        value: FriendshipOnlineChanged(
          realm_id:,
          character_id:,
          last_online_days: word,
        ),
        encode: friendship_online_changed.encode,
        decode: friendship_online_changed.decode,
      )
      message_support.assert_codec(
        name: "0x3c0",
        body: message_support.packed([
          #(8, 1),
          #(64, character_id),
          #(32, word),
        ]),
        value: FriendshipLocations(
          friendship_ids: [character_id],
          world_zone_ids: [word],
        ),
        encode: friendship_locations.encode,
        decode: friendship_locations.decode,
      )
    },
  )
}
