//// The messages of the player's own status: the server's 0x3AA, 0xFE, 0x39C, 0x3AD and 0x3A5,
//// and the client's 0x3A7, 0x3B7, 0x39B, 0x3AC, 0x39E and 0xB8.
//// Expected values come from these places.
//// - `vector.opcode.0x3aa.body`, `vector.opcode.0xfe.body`, `vector.opcode.0x39c.body`,
////   `vector.opcode.0x3ad.body` and `vector.opcode.0x3a5.body`: the client's own readers take
////   the bytes whole.
//// - `opcode.0x3a7`, `opcode.0x3b7`, `opcode.0x39b`, `opcode.0x3ac`, `opcode.0x39e`,
////   `opcode.0xb8`: the widths of the client's writers in their order
////   (`message_support.packed`), which owe nothing to the codec under test.

import genesis_prime/data/message/account_display_name.{AccountDisplayName}
import genesis_prime/data/message/account_presence.{AccountPresence}
import genesis_prime/data/message/account_privacy_flags.{AccountPrivacyFlags}
import genesis_prime/data/message/account_public_note.{AccountPublicNote}
import genesis_prime/data/message/account_set_auto_replies.{
  AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_display_name.{
  AccountSetDisplayName,
}
import genesis_prime/data/message/account_set_ignore_strangers.{
  AccountSetIgnoreStrangers,
}
import genesis_prime/data/message/account_set_presence.{AccountSetPresence}
import genesis_prime/data/message/account_set_public_note.{AccountSetPublicNote}
import genesis_prime/data/message/character_flags.{CharacterFlags}
import genesis_prime/data/message/friendship_presence.{Busy}
import genesis_prime/data/message/friendship_set_lock.{FriendshipSetLock}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

pub fn own_status_message_vectors_test() -> Nil {
  use <- owned_test.run(10_000)
  message_support.assert_vector(
    name: "vector.opcode.0x3aa.body",
    body: message_support.hex("0700000002"),
    value: AccountPresence(account_id: 7, presence: Busy),
    encode: account_presence.encode,
    decode: account_presence.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0xfe.body",
    body: message_support.hex("02000000"),
    value: CharacterFlags(flags: 2),
    encode: character_flags.encode,
    decode: character_flags.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x39c.body",
    body: message_support.hex("07000000044e006d00"),
    value: AccountDisplayName(account_id: 7, name: "Nm"),
    encode: account_display_name.encode,
    decode: account_display_name.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3ad.body",
    body: message_support.hex("07000000044e006d00"),
    value: AccountPublicNote(account_id: 7, note: "Nm"),
    encode: account_public_note.encode,
    decode: account_public_note.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x3a5.body",
    body: message_support.hex("02000000"),
    value: AccountPrivacyFlags(flags: 2),
    encode: account_privacy_flags.encode,
    decode: account_privacy_flags.decode,
  )
}

fn a_text() -> qcheck.Generator(String) {
  qcheck.generic_string(
    qcheck.alphanumeric_ascii_codepoint(),
    qcheck.bounded_int(from: 0, to: 150),
  )
}

fn texts_body(texts: List(String)) -> BitArray {
  message_support.packed(list.flat_map(texts, message_support.basic_text_bits))
}

pub fn own_status_messages_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  let config = qcheck.default_config() |> qcheck.with_test_count(200)
  qcheck.run(config, message_support.unsigned_of(3), fn(number) {
    message_support.assert_codec(
      name: "0x3a7",
      body: message_support.packed([#(3, number)]),
      value: AccountSetPresence(presence: friendship_presence.from_value(number)),
      encode: account_set_presence.encode,
      decode: account_set_presence.decode,
    )
  })
  qcheck.run(config, qcheck.tuple2(a_text(), a_text()), fn(drawn) {
    let #(away_reply, busy_reply) = drawn
    message_support.assert_codec(
      name: "0x3b7",
      body: texts_body([away_reply, busy_reply]),
      value: AccountSetAutoReplies(away_reply:, busy_reply:),
      encode: account_set_auto_replies.encode,
      decode: account_set_auto_replies.decode,
    )
  })
  qcheck.run(config, a_text(), fn(text) {
    message_support.assert_codec(
      name: "0x39b",
      body: texts_body([text]),
      value: AccountSetDisplayName(name: text),
      encode: account_set_display_name.encode,
      decode: account_set_display_name.decode,
    )
    message_support.assert_codec(
      name: "0x3ac",
      body: texts_body([text]),
      value: AccountSetPublicNote(note: text),
      encode: account_set_public_note.encode,
      decode: account_set_public_note.decode,
    )
  })
  qcheck.run(config, message_support.unsigned_of(1), fn(bit) {
    message_support.assert_codec(
      name: "0x39e",
      body: message_support.packed([#(1, bit)]),
      value: AccountSetIgnoreStrangers(ignore_strangers: bit),
      encode: account_set_ignore_strangers.encode,
      decode: account_set_ignore_strangers.decode,
    )
    message_support.assert_codec(
      name: "0xb8",
      body: message_support.packed([#(1, bit)]),
      value: FriendshipSetLock(blocked: bit),
      encode: friendship_set_lock.encode,
      decode: friendship_set_lock.decode,
    )
  })
}
