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
import genesis_prime/character/character
import genesis_prime/character/character_out.{ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/friendship/own_status
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/shared/chat/chat_tell.{Said}
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/list
import support/character_intent_support
import support/character_tables
import tools/owned_test

pub fn character_friendship_map_change_keeps_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, played, entered) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
      friendships: world_entry_support.held_friendships(),
      realm_id: 1,
    )
  assert list.length(
      world_entry_support.friendship_lists(
        frames: world_entry_support.frames_of(effects:),
      ),
    )
    == 1
    as "the play sends the list once"
  assert played.friendships == world_entry_support.held_friendships()
    as "the play keeps the entries in the character's state, in the store's order"
  let #(rejoined, _, rejoin_effects) =
    world_entry_support.rejoined(character: played, entered:)
  assert rejoined.friendships == world_entry_support.held_friendships()
    as "a map change keeps the entries in the state"
  assert world_entry_support.friendship_lists(
      frames: world_entry_support.frames_of(effects: rejoin_effects),
    )
    == []
    as "the join from inside the world sends no 0x3be: the client keeps the list it was sent"
}

/// The wish to ignore duel requests is not saved, so only the character process holds it: the
/// Holocrypt's join keeps it, and the map of the new unit is told it with the ignored.
pub fn the_duel_wish_goes_on_through_a_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, played, entered) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
      friendships: world_entry_support.held_friendships(),
      realm_id: 1,
    )
  let wishing =
    character.State(
      ..played,
      status: own_status.State(..played.status, ignores_duels: True),
    )
  let #(rejoined, _, _) =
    world_entry_support.rejoined(character: wishing, entered:)
  assert rejoined.status.ignores_duels as "a map change keeps the wish"
  let #(attached, outs) = character_rule.attached(state: rejoined)
  assert list.contains(
    outs,
    ToUnit(unit_message.TellMap(
      from: attached.address,
      told: map_message.DuelTermsSet(
        unit: attached.unit,
        terms: map_message.DuelTerms(
          ignores_all: True,
          // The held entry of kind 1 is the ignored one.
          ignored: dict.from_list([#(1234, Nil)]),
          cross_faction_group: False,
        ),
      ),
    )),
  )
    as "the new map is told the terms"
  let nobody_ignored = character.State(..attached, ignored: dict.new())
  let assert [
    ToUnit(unit_message.TellMap(told: map_message.DuelTermsSet(terms:, ..), ..)),
  ] =
    friendship_step.duel_terms_changed(before: attached, state: nobody_ignored)
    as "the map is told a changed ignore list"
  assert terms.ignored == dict.new() && terms.ignores_all
    as "with the terms it leaves"
  assert friendship_step.duel_terms_changed(
      before: nobody_ignored,
      state: nobody_ignored,
    )
    == []
    as "a step that changed none tells nothing"
}

pub fn friendship_entry_realm_matches_chat_test() -> Nil {
  use <- owned_test.run(60_000)
  // A realm that is not the support's default, so a value copied from a constant shows.
  let realm_id = 5
  let #(effects, played, _) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
      friendships: world_entry_support.held_friendships(),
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
      items: [],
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
        | chat.SaysToParty(..)
        | chat.SaysToGuild(..)
        | chat.SaysToCustom(..)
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
