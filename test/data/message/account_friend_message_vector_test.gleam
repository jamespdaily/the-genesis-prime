//// The messages of the account friends: the server's 0x039F, 0x03A0, 0x03A3 and 0x03B0 and the
//// client's 0x0397, 0x0398, 0x03A1, 0x03A2 and 0x03AF. Expected values come from these places.
//// - `vector.opcode.0x39f.body`, `vector.opcode.0x3a0.body`, `vector.opcode.0x3a3.body` and
////   `vector.opcode.0x3b0.body`: the emulator ran the client's readers on the bytes, which they
////   take whole.
//// - `opcode.0x397`, `opcode.0x398`, `opcode.0x3a1`, `opcode.0x3a2` and `opcode.0x3af`: what the
////   client writes. They have no vector, so their bytes are the widths of the client's code in
////   its order (`message_support.packed`), which owe nothing to the codec under test.

import genesis_prime/data/message/account_friend.{AccountFriend}
import genesis_prime/data/message/account_friend_character.{
  AccountFriendCharacter,
}
import genesis_prime/data/message/account_friend_invite.{AccountFriendInvite}
import genesis_prime/data/message/account_friend_invite_answer.{
  AccountFriendInviteAnswer,
}
import genesis_prime/data/message/account_friend_invite_by_email.{
  AccountFriendInviteByEmail,
}
import genesis_prime/data/message/account_friend_invite_by_friend.{
  AccountFriendInviteByFriend,
}
import genesis_prime/data/message/account_friend_invite_removed.{
  AccountFriendInviteRemoved,
}
import genesis_prime/data/message/account_friend_invite_seen.{
  AccountFriendInviteSeen,
}
import genesis_prime/data/message/account_friend_invites_received.{
  AccountFriendInvitesReceived,
}
import genesis_prime/data/message/account_friend_remove.{AccountFriendRemove}
import genesis_prime/data/message/account_friend_removed.{AccountFriendRemoved}
import genesis_prime/data/message/account_friends_received.{
  AccountFriendsReceived,
}
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_presence
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const id = 0x0102030405060708

pub fn account_friend_message_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x39f.body",
    body: message_support.hex(
      "07000000010000000807060504030201113801b401102001a401000080030100000000",
    ),
    value: AccountFriendInvitesReceived(account_id: 7, invites: [
      AccountFriendInvite(
        invite_id: id,
        invite_type: 1,
        inviter_name: "Nm",
        note: "Hi",
        days_until_expiry: float32.to_bits(value: 7.0),
        seen: 0,
      ),
    ]),
    encode: account_friend_invites_received.encode,
    decode: account_friend_invites_received.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3a0.body",
    body: message_support.hex("070000000807060504030201"),
    value: AccountFriendInviteRemoved(account_id: 7, invite_id: id),
    encode: account_friend_invite_removed.encode,
    decode: account_friend_invite_removed.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3a3.body",
    body: message_support.hex(
      "0100000007000000080706050403020106500075006200000080bf085000720069007600044e006d0008000000300802000110020800100e0c0a080604020200016000000040060000c000700a00",
    ),
    value: AccountFriendsReceived(friends: [
      AccountFriend(
        account_id: 7,
        friendship_id: id,
        public_note: "Pub",
        days_since_online: float32.to_bits(value: -1.0),
        private_note: "Priv",
        display_name: "Nm",
        presence: friendship_presence.Available,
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
    ]),
    encode: account_friends_received.encode,
    decode: account_friends_received.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3b0.body",
    body: message_support.hex("0807060504030201"),
    value: AccountFriendRemoved(friendship_id: id),
    encode: account_friend_removed.encode,
    decode: account_friend_removed.decode,
  )
}

pub fn account_friend_messages_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple2(message_support.short_text(), message_support.short_text()),
    fn(drawn) {
      let #(email, note) = drawn
      message_support.assert_codec(
        name: "0x397",
        body: message_support.packed(list.flat_map(
          [email, note],
          message_support.basic_text_bits,
        )),
        value: AccountFriendInviteByEmail(email:, note:),
        encode: account_friend_invite_by_email.encode,
        decode: account_friend_invite_by_email.decode,
      )
    },
  )
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple3(
      message_support.unsigned_of(14),
      message_support.unsigned_of(64),
      message_support.short_text(),
    ),
    fn(drawn) {
      let #(realm_id, character_id, note) = drawn
      message_support.assert_codec(
        name: "0x398",
        body: message_support.packed([
          #(14, realm_id),
          #(64, character_id),
          ..message_support.basic_text_bits(note)
        ]),
        value: AccountFriendInviteByFriend(realm_id:, character_id:, note:),
        encode: account_friend_invite_by_friend.encode,
        decode: account_friend_invite_by_friend.decode,
      )
    },
  )
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(200),
    qcheck.tuple2(
      message_support.unsigned_of(64),
      message_support.unsigned_of(1),
    ),
    fn(drawn) {
      let #(number, accept) = drawn
      message_support.assert_codec(
        name: "0x3a1",
        body: message_support.packed([#(64, number), #(1, accept)]),
        value: AccountFriendInviteAnswer(invite_id: number, accept:),
        encode: account_friend_invite_answer.encode,
        decode: account_friend_invite_answer.decode,
      )
      message_support.assert_codec(
        name: "0x3a2",
        body: message_support.packed([#(64, number)]),
        value: AccountFriendInviteSeen(invite_id: number),
        encode: account_friend_invite_seen.encode,
        decode: account_friend_invite_seen.decode,
      )
      message_support.assert_codec(
        name: "0x3af",
        body: message_support.packed([#(64, number)]),
        value: AccountFriendRemove(friendship_id: number),
        encode: account_friend_remove.encode,
        decode: account_friend_remove.decode,
      )
    },
  )
}
