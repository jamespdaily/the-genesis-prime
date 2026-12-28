//// The messages of an account friend's status and private note: the server's 0x0399, 0x039A,
//// 0x03A4, 0x03AE, 0x03B1 and 0x03B2 and the client's 0x039D. Expected values come from these
//// places.
//// - `vector.opcode.0x399.body`, `vector.opcode.0x39a.body`, `vector.opcode.0x3a4.body`,
////   `vector.opcode.0x3ae.body`, `vector.opcode.0x3b1.body` and `vector.opcode.0x3b2.body`: the
////   emulator ran the client's readers on the bytes, which they take whole.
//// - `opcode.0x39d`: what the client writes. It has no vector, so its bytes are the widths of
////   the client's code in its order (`message_support.packed`), which owe nothing to the codec
////   under test.

import genesis_prime/data/message/account_friend_character.{
  AccountFriendCharacter,
}
import genesis_prime/data/message/account_friend_character_offline.{
  AccountFriendCharacterOffline,
}
import genesis_prime/data/message/account_friend_characters_online.{
  AccountFriendCharactersOnline,
}
import genesis_prime/data/message/account_friend_last_online.{
  AccountFriendLastOnline,
}
import genesis_prime/data/message/account_friend_level_changed.{
  AccountFriendLevelChanged,
}
import genesis_prime/data/message/account_friend_private_note.{
  AccountFriendPrivateNote,
}
import genesis_prime/data/message/account_friend_private_note_set.{
  AccountFriendPrivateNoteSet,
}
import genesis_prime/data/message/account_friend_zone.{AccountFriendZone}
import genesis_prime/data/message/account_friend_zones.{AccountFriendZones}
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_presence
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const id = 0x0102030405060708

pub fn account_status_message_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x399.body",
    body: message_support.hex(
      "0700000009000000300802000110020800100e0c0a080604020200016000000040060000c000700a00",
    ),
    value: AccountFriendCharactersOnline(
      account_id: 7,
      presence: friendship_presence.Away,
      characters: [
        AccountFriendCharacter(
          name: "A B",
          realm_id: 1,
          character_id: id,
          class_id: 1,
          race_id: 2,
          path_id: 3,
          level: 50,
          world_zone_id: 6,
          faction_id: 167,
        ),
      ],
    ),
    encode: account_friend_characters_online.encode,
    decode: account_friend_characters_online.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x39a.body",
    body: message_support.hex("070000000100c2814101c1804000"),
    value: AccountFriendCharacterOffline(
      account_id: 7,
      realm_id: 1,
      character_id: id,
    ),
    encode: account_friend_character_offline.encode,
    decode: account_friend_character_offline.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3a4.body",
    body: message_support.hex("010008070605040302010100c2814101c18040800100"),
    value: AccountFriendZones(zones: [
      AccountFriendZone(
        friendship_id: id,
        realm_id: 1,
        character_id: id,
        world_zone_id: 6,
      ),
    ]),
    encode: account_friend_zones.encode,
    decode: account_friend_zones.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3ae.body",
    body: message_support.hex("0807060504030201044e006d00"),
    value: AccountFriendPrivateNote(friendship_id: id, note: "Nm"),
    encode: account_friend_private_note.encode,
    decode: account_friend_private_note.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3b1.body",
    body: message_support.hex("07000000000080bf"),
    value: AccountFriendLastOnline(
      account_id: 7,
      days_since_online: float32.to_bits(value: -1.0),
    ),
    encode: account_friend_last_online.encode,
    decode: account_friend_last_online.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3b2.body",
    body: message_support.hex("070000000100c2814101c18040800c"),
    value: AccountFriendLevelChanged(
      account_id: 7,
      realm_id: 1,
      character_id: id,
      level: 50,
    ),
    encode: account_friend_level_changed.encode,
    decode: account_friend_level_changed.decode,
  )
}

pub fn account_status_messages_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  let many = qcheck.default_config() |> qcheck.with_test_count(200)
  qcheck.run(
    many,
    qcheck.tuple3(
      message_support.unsigned_of(64),
      message_support.unsigned_of(32),
      message_support.short_text(),
    ),
    fn(drawn) {
      let #(friendship_id, private_data_kind, note) = drawn
      message_support.assert_codec(
        name: "0x39d",
        body: message_support.packed([
          #(64, friendship_id),
          #(32, private_data_kind),
          ..message_support.basic_text_bits(note)
        ]),
        value: AccountFriendPrivateNoteSet(
          friendship_id:,
          private_data_kind:,
          note:,
        ),
        encode: account_friend_private_note_set.encode,
        decode: account_friend_private_note_set.decode,
      )
      message_support.assert_codec(
        name: "0x3ae",
        body: message_support.packed([
          #(64, friendship_id),
          ..message_support.basic_text_bits(note)
        ]),
        value: AccountFriendPrivateNote(friendship_id:, note:),
        encode: account_friend_private_note.encode,
        decode: account_friend_private_note.decode,
      )
    },
  )
  qcheck.run(
    many,
    qcheck.tuple5(
      message_support.unsigned_of(32),
      message_support.unsigned_of(14),
      message_support.unsigned_of(64),
      message_support.unsigned_of(15),
      message_support.unsigned_of(32),
    ),
    fn(drawn) {
      let #(account_id, realm_id, character_id, world_zone_id, word) = drawn
      message_support.assert_codec(
        name: "0x39a",
        body: message_support.packed([
          #(32, account_id),
          #(14, realm_id),
          #(64, character_id),
        ]),
        value: AccountFriendCharacterOffline(
          account_id:,
          realm_id:,
          character_id:,
        ),
        encode: account_friend_character_offline.encode,
        decode: account_friend_character_offline.decode,
      )
      message_support.assert_codec(
        name: "0x3b1",
        body: message_support.packed([#(32, account_id), #(32, word)]),
        value: AccountFriendLastOnline(account_id:, days_since_online: word),
        encode: account_friend_last_online.encode,
        decode: account_friend_last_online.decode,
      )
      message_support.assert_codec(
        name: "0x3b2",
        body: message_support.packed([
          #(32, account_id),
          #(14, realm_id),
          #(64, character_id),
          #(8, word % 256),
        ]),
        value: AccountFriendLevelChanged(
          account_id:,
          realm_id:,
          character_id:,
          level: word % 256,
        ),
        encode: account_friend_level_changed.encode,
        decode: account_friend_level_changed.decode,
      )
      let zone =
        AccountFriendZone(
          friendship_id: character_id,
          realm_id:,
          character_id:,
          world_zone_id:,
        )
      let entry = [
        #(64, character_id),
        #(14, realm_id),
        #(64, character_id),
        #(15, world_zone_id),
      ]
      message_support.assert_codec(
        name: "0x3a4",
        body: message_support.counted(count_bits: 16, entries: [entry, entry]),
        value: AccountFriendZones(zones: [zone, zone]),
        encode: account_friend_zones.encode,
        decode: account_friend_zones.decode,
      )
    },
  )
  qcheck.run(
    many,
    qcheck.tuple3(
      message_support.unsigned_of(32),
      message_support.short_text(),
      message_support.unsigned_of(14),
    ),
    fn(drawn) {
      let #(account_id, name, number) = drawn
      let character =
        AccountFriendCharacter(
          name:,
          realm_id: number,
          character_id: account_id,
          class_id: number,
          race_id: number,
          path_id: account_id,
          level: account_id,
          world_zone_id: number,
          faction_id: number,
        )
      let entry =
        list.append(message_support.basic_text_bits(name), [
          #(14, number),
          #(64, account_id),
          #(14, number),
          #(14, number),
          #(32, account_id),
          #(32, account_id),
          #(15, number),
          #(14, number),
        ])
      message_support.assert_codec(
        name: "0x399",
        body: message_support.packed([
          #(32, account_id),
          #(3, 2),
          #(32, 1),
          ..entry
        ]),
        value: AccountFriendCharactersOnline(
          account_id:,
          presence: friendship_presence.Busy,
          characters: [character],
        ),
        encode: account_friend_characters_online.encode,
        decode: account_friend_characters_online.decode,
      )
    },
  )
}
