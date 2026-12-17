//// A friend invite on the real tree, over real sockets, between two bots that are both in the
//// world: the cipher, the 0x038C wrapper at kind 11, both connections, both characters and the
//// store. Expected values come from these places.
//// - `opcode.0x3b4`, `opcode.0x3ba`: an add of type 0 (Friend) is an invite, and the invited
////   character's window is shown it by a 0x03BA that names the sender, the sender's note and the
////   sender's character.
//// - `opcode.0x3bc`, `opcode.0x3bb`: the invited character's accept (response 0, Mutual) takes
////   the invite out of its window by a 0x03BB with the invite's id.
//// - `opcode.0x3b5`: each side's client is shown its new entry by a 0x03B5 with the other
////   character's id, the type 0 and the friendship id (2^48 or more, below which the client draws
////   the entry as "(Temporary)": `friendship_support.first_id`).
//// - `opcode.0x3c7`, `opcode.0x3c9`: a note set on an entry is told by a 0x03C9 with the entry's
////   friendship id, and the list a later login sends holds the note.
//// - The names reach the server in lower case, with the empty realm name of the context menu, as
////   `game_wire_friendship_test` sends them.

import bots/friend_bot
import bots/game_client
import genesis_prime/data/message/create_result
import genesis_prime/data/message/friendship_entry.{
  type FriendshipEntry, FriendshipEntry,
}
import genesis_prime/data/message/friendship_note_changed.{FriendshipNoteChanged}
import support/driven_time
import support/friendship_support
import support/game_wire_support.{
  create_request, created_result, in_select, new_player, send_play, start,
}
import support/login_support
import tools/owned_test

/// The note the invite carries.
const invite_note = "well met"

/// The note the sender sets on the entry once it is accepted.
const entry_note = "my guide"

/// The character plays: the entries the 0x03BE of the entry burst holds, and the bytes read beyond
/// the burst.
fn plays(
  game game: game_client.Game,
  character_id character_id: Int,
) -> #(List(FriendshipEntry), BitArray) {
  send_play(game:, character_id:)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  #(friend_bot.listing_in(frames: burst), have)
}

pub fn whole_server_friend_bots_invite_accept_note_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let realm_id = started.settings.game.settings.realm_id
  let sender = in_select(started:, port:, account:)
  game_client.send_create(game: sender, body: create_request("Ab Cd"))
  let created = created_result(sender)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  let sender_id = created.character_id
  let #(invitee, invitee_id) =
    new_player(started:, number: 2, character_name: "Zed Qu")
  let #(sender_list, sender_have) = plays(game: sender, character_id: sender_id)
  let #(invitee_list, invitee_have) =
    plays(game: invitee, character_id: invitee_id)
  assert sender_list == [] && invitee_list == []
    as "a character that has added nobody holds an empty list"

  // The sender invites the other by name, as the client's menu sends it.
  let #(invited, sender_have) =
    friend_bot.add(
      game: sender,
      have: sender_have,
      name: "zed qu",
      realm_name: "",
      friendship_type: 0,
      note: invite_note,
    )
  assert invited.added == [] && invited.results == []
    as "opcode.0x3b4: an invite adds no entry and refuses nothing"

  // The invited character's window is shown the invite once its connection took the tell.
  let #(shown, invitee_have) =
    friend_bot.read_answer(game: invitee, have: invitee_have)
  let assert [[invite]] = shown.invites
    as "opcode.0x3ba: one message lists the one invite"
  assert invite.character_id == sender_id
    && invite.character_name == "Ab Cd"
    && invite.note == invite_note
    && invite.realm_id == realm_id
    as "the invite names the sender's character, name and realm, and carries the sender's note"

  // The invited character accepts: its window loses the invite and gains the entry.
  let #(accepted, _) =
    friend_bot.accept(
      game: invitee,
      have: invitee_have,
      invite_id: invite.invite_id,
    )
  let assert [invitee_entry] = accepted.added
    as "opcode.0x3b5: the accept shows the invited character's client one new entry"
  assert accepted.invites_removed == [invite.invite_id]
    && accepted.results == []
    as "opcode.0x3bb: the accepted invite is the one removed, and nothing is refused"
  assert invitee_entry.character_id == sender_id
    && invitee_entry.friendship_type == 0
    && invitee_entry.realm_id == realm_id
    && invitee_entry.friendship_id >= friendship_support.first_id
    as "the entry names the sender's character, the type 0 and an id of 2^48 or more"

  // The sender's client is shown its own entry, about the invited character.
  let #(told, sender_have) =
    friend_bot.read_answer(game: sender, have: sender_have)
  let assert [sender_entry] = told.added
    as "opcode.0x3b5: the sender's client is shown one new entry"
  assert sender_entry.character_id == invitee_id
    && sender_entry.friendship_type == 0
    && sender_entry.friendship_id >= friendship_support.first_id
    as "the sender's entry names the invited character, the type 0 and an id of 2^48 or more"

  // The sender sets a note on its entry.
  let #(noted, _) =
    friend_bot.set_note(
      game: sender,
      have: sender_have,
      realm_id:,
      character_id: invitee_id,
      note: entry_note,
    )
  assert noted.note_changes
    == [
      FriendshipNoteChanged(
        friendship_id: sender_entry.friendship_id,
        note: entry_note,
      ),
    ]
    as "opcode.0x3c9: the note is told with the friendship id of the sender's entry"

  // The sender's next login lists the entry with the note.
  game_client.close(game: sender)
  game_client.close(game: invitee)
  login_support.await_no_game_connection(started)
  let sender = in_select(started:, port:, account:)
  let #(listed, _) = plays(game: sender, character_id: sender_id)
  assert listed == [FriendshipEntry(..sender_entry, note: entry_note)]
    as "the 0x03BE of the next login holds the entry with the note"
  game_client.close(game: sender)
  login_support.stop(started)
}
