//// What world entry sends of the login lists: 0x03BE, the friends list, 0x03A6, the player's own
//// status, and after them 0x0507, the neighbour list (`genesis_prime/character/world_entry`).
//// Expected values come from these places.
//// - `opcode.0x3be`: an empty list (a count of 0, the 16 bits 00 00) is what ends the
////   Social window's "Friends list is loading!". The entries the store holds for the character
////   (its ignored and rival characters) follow in the entry layout of the reader `0x14009bd70`,
////   in the order the store gives them, the friendship id ascending; each entry's realm is the
////   server's, the realm the character's chat speaker carries (`0x140402f20.ignore_table`).
//// - `opcode.0x3a6`: the note and the display name are wide texts, the presence 3 bits and
////   the ignore flag 1 bit. A wide text of no characters is 8 zero bits (a flag bit 0 and a
////   7-bit count 0), so the status the server sends, with two empty texts, presence 0 and
////   the flag 0, is 8 + 8 + 3 + 1 = 20 zero bits: the three bytes 00 00 00.
//// - `lua.FriendshipLib.AccountPresenceState`: presence 0 is Available.
//// - The place: once per play, right after 0x25E (the character's own state) and its achievements
////   list 0xAE, and before the quest log 0x35F. The client's manager of the lists lives in the game object, which a
////   play makes new and the Holocrypt's join keeps (`opcode.0x25e.entry_order`), so the
////   Holocrypt's join sends neither. The place within the burst is the server's: the client
////   does not order these two messages.
//// - Gaps: `world_entry.gaps()` lists each list the server does not send, with its reason
////   (the coverage measure prints them).

import character/world_entry_support
import genesis_prime/character/world_entry
import genesis_prime/data/message/friendship_entry.{FriendshipEntry}
import genesis_prime/data/message/friendship_list.{FriendshipList}
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/friendship_status
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldFriendship}
import gleam/list
import gleam/string
import support/character_tables
import tools/coverage/gaps
import tools/owned_test
import unit/cast/cast_support
import unitest

/// The frames of a play of a level 1 Medic.
fn play_frames() -> List(Frame) {
  let #(effects, _) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
    )
  world_entry_support.frames_of(effects:)
}

/// The frames of the Holocrypt's join of a Medic.
fn join_frames() -> List(Frame) {
  world_entry_support.rejoining(class_id: 4, entered_at: 1, risen_to: 1)
}

pub fn a_play_sends_the_empty_friends_list_after_the_character_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #("a play", play_frames(), True),
    #("the Holocrypt's join, in the same game object", join_frames(), False),
  ]
  list.each(rows, fn(row) {
    let #(name, frames, sent) = row
    let ids = cast_support.ids(frames:)
    case sent {
      True -> {
        assert list.drop_while(ids, fn(id) { id != 0x025E }) |> list.take(6)
          == [
            0x025E,
            0x00AE,
            friendship_list.message_id,
            0x03A6,
            0x0507,
            0x035F,
          ]
          as {
            name
            <> ": 0x3BE follows 0x25E and its 0xAE, with 0x3A6 and 0x507 after it and then 0x35F"
          }
        assert world_entry_support.only_frame(
            frames:,
            message_id: friendship_list.message_id,
          ).body
          == <<0, 0>>
          as { name <> ": the list is a 16-bit count of 0, two zero bytes" }
        Nil
      }
      False -> {
        assert !list.contains(ids, friendship_list.message_id)
          && !list.contains(ids, friendship_status.message_id)
          && !list.contains(ids, 0x0507)
          as {
            name
            <> ": the game object keeps the lists it was sent, so none is sent again"
          }
        Nil
      }
    }
  })
}

pub fn world_entry_login_lists_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 1)
  let #(effects, _, _) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character:,
      friendships: list.append(world_entry_support.held_friendships(), [
        HeldFriendship(
          friendship_id: 281_474_976_710_661,
          other_character_id: 55,
          friendship_type: 4,
          note: "Ward",
        ),
      ]),
      realm_id: 1,
    )
  let frames = world_entry_support.frames_of(effects:)
  assert list.drop_while(cast_support.ids(frames:), fn(id) { id != 0x025E })
    |> list.take(6)
    == [0x025E, 0x00AE, friendship_list.message_id, 0x03A6, 0x0507, 0x035F]
    as "the list with entries is in the place of the empty one: after 0x25E and its 0xAE, before 0x35F"
  assert world_entry_support.friendship_lists(frames:)
    == [
      FriendshipList(entries: [
        FriendshipEntry(
          friendship_id: 281_474_976_710_657,
          realm_id: 1,
          character_id: 1234,
          note: "",
          friendship_type: 1,
        ),
        FriendshipEntry(
          friendship_id: 281_474_976_710_659,
          realm_id: 1,
          character_id: 77,
          note: "Rival",
          friendship_type: 3,
        ),
        FriendshipEntry(
          friendship_id: 281_474_976_710_661,
          realm_id: 1,
          character_id: 55,
          note: "Ward",
          friendship_type: 4,
        ),
      ]),
    ]
    as "the play sends the saved entries once, in the order the store gave them, each with the server's realm"
  let #(none_effects, _, _) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character:,
      friendships: [],
      realm_id: 1,
    )
  assert world_entry_support.friendship_lists(
      frames: world_entry_support.frames_of(effects: none_effects),
    )
    == [FriendshipList(entries: [])]
    as "a character with no saved entry is still sent the empty list that ends the loading text"
}

pub fn the_status_frame_carries_presence_available_and_no_ignore_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  let status = fn(class) {
    let #(effects, _) =
      world_entry_support.entry(
        tables: character_tables.shared(),
        character: world_entry_support.character(class:, faction: 166, level: 1),
      )
    world_entry_support.only_frame(
      frames: world_entry_support.frames_of(effects:),
      message_id: friendship_status.message_id,
    )
  }
  let medic = status(4)
  let engineer = status(2)
  assert medic.body == <<0, 0, 0>>
    as "two empty texts, presence 0 (Available) and the ignore bit 0 are 20 zero bits"
  assert friendship_status.decode(medic.body)
    == Ok(friendship_status.FriendshipStatus(
      public_note: "",
      display_name: "",
      presence: friendship_presence.Available,
      ignore_stranger_invites: 0,
    ))
    as "the bytes read back as the status the decision gives"
  assert engineer.body == medic.body
    as "the status is the same for every character: the server holds no account name or note yet"
}

pub fn the_login_list_gaps_are_listed_with_their_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entered = world_entry.gaps()
  let printed = list.map(gaps.registry(), fn(entry) { entry.missing })
  let rows = [
    #("friend invites", "no friend is stored"),
    #("account friends", "no friend is stored"),
    #("mail", "read after the join"),
    #("collectibles", "the client waits for no message"),
    #("costume", "decompile of it failed"),
  ]
  list.each(rows, fn(row) {
    let #(list_name, reason) = row
    let assert Ok(entry) =
      list.find(entered, fn(entry) {
        string.contains(entry.missing, list_name)
        && string.contains(entry.missing, reason)
      })
      as {
        "world_entry.gaps() names "
        <> list_name
        <> " with its reason: "
        <> reason
      }
    assert entry.area == "World entry"
      as "the entry is under the world entry's area"
    assert list.contains(printed, entry.missing)
      as { list_name <> ": the coverage measure prints it" }
  })
}
