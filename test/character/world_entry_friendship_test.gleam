//// The ignored and rival entries a character holds, through a play and a map change
//// (`genesis_prime/character/world_entry`). Expected values come from these places.
//// - `0x1405dfab0.fields` and `opcode.0x3be`: the client's list lives in its game object, which a
////   play makes new and the Holocrypt's join keeps (`opcode.0x25e.entry_order`), so a play sends
////   the list and a join from inside the world sends none, and the server keeps the entries it
////   holds in the character's state for the rest of the stay.
//// - `0x140402f20.ignore_table`: the client matches a chat line's sender against the entry's
////   realm and character id, so the realm an entry carries is the realm the line's speaker
////   carries (`opcode.0x1c8`: the sender's 14-bit realm).

import character/world_entry_support
import genesis_prime/character/chat/chat
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{HeldFriendship}
import genesis_prime/shared/chat/chat_tell.{Said}
import gleam/list
import support/character_intent_support
import support/character_tables
import tools/owned_test

/// Two entries as the store gives them, the friendship id ascending.
fn held() -> List(store.HeldFriendship) {
  [
    HeldFriendship(
      friendship_id: 281_474_976_710_657,
      other_character_id: 1234,
      friendship_type: 1,
      note: "",
    ),
    HeldFriendship(
      friendship_id: 281_474_976_710_659,
      other_character_id: 77,
      friendship_type: 3,
      note: "Rival",
    ),
  ]
}

pub fn character_friendship_map_change_keeps_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, played, entered) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
      friendships: held(),
      realm_id: 1,
    )
  assert list.length(
      world_entry_support.friendship_lists(
        frames: world_entry_support.frames_of(effects:),
      ),
    )
    == 1
    as "the play sends the list once"
  assert played.friendships == held()
    as "the play keeps the entries in the character's state, in the store's order"
  let #(rejoined, _, rejoin_effects) =
    world_entry_support.rejoined(character: played, entered:)
  assert rejoined.friendships == held()
    as "a map change keeps the entries in the state"
  assert world_entry_support.friendship_lists(
      frames: world_entry_support.frames_of(effects: rejoin_effects),
    )
    == []
    as "the join from inside the world sends no 0x3be: the client keeps the list it was sent"
}

pub fn friendship_entry_realm_matches_chat_test() -> Nil {
  use <- owned_test.run(60_000)
  // A realm that is not the support's default, so a value copied from a constant shows.
  let realm_id = 5
  let #(effects, played, _) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
      friendships: held(),
      realm_id:,
    )
  let assert [sent_list] =
    world_entry_support.friendship_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0x3be"
  assert list.map(sent_list.entries, fn(entry) { entry.realm_id })
    == [realm_id, realm_id]
    as "each entry carries the server's realm"
  // The character says "Hello" in Say (type 4): the line it tells its map names its speaker.
  let assert Ok(body) =
    send_chat_line.encode(SendChatLine(
      channel_type: 4,
      channel_id: 0,
      text: bit_stream.utf16_units("Hello"),
      formats: [],
      chat_message_id: 1,
    ))
    as "the line fits its fields"
  let #(_, said) =
    chat.take(
      chat: played.chat,
      asked: character_intent_support.chat(
        message_id: send_chat_line.message_id,
        body:,
      ),
      realm_name: "Test Realm",
      connection: ConnectionId(1),
      tables: character_tables.shared(),
      dev_commands: False,
    )
  let assert [Said(speaker:, ..)] =
    list.filter_map(said, fn(effect) {
      case effect {
        chat.TellSay(said:) -> Ok(said)
        chat.Send(..)
        | chat.Tell(..)
        | chat.TellWatched(..)
        | chat.UnknownZone(..)
        | chat.Watch(..)
        | chat.Unwatch(..)
        | chat.JoinGroup(..)
        | chat.LeaveGroup(..)
        | chat.Unhandled(..)
        | chat.RunCommand(..) -> Error(Nil)
      }
    })
    as "the character's line is told to its map once"
  assert speaker.realm_id == realm_id as "the speaker's realm is the server's"
  list.each(sent_list.entries, fn(entry) {
    assert entry.realm_id == speaker.realm_id
      as "0x140402f20.ignore_table: the client compares an entry's realm with the speaker's, so the two are one value"
  })
}
