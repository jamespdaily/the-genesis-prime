//// Two players become account friends on the whole server, over two real sockets and a real
//// database: one invites by email, the other accepts, both list each other after a login with
//// another character, and a removal empties both lists. Expected values come from
//// `opcode.0x397`, `opcode.0x39f`, `opcode.0x3a0`, `opcode.0x3a1`, `opcode.0x3a3`,
//// `opcode.0x3af`, `opcode.0x3b0` and `opcode.0x3c4`; the result 17 ("Friend invited.") is the
//// server's choice. The address is the made-up login name of the second account. Every wait is
//// for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/account_friend.{type AccountFriend}
import genesis_prime/data/message/account_friend_invite.{
  type AccountFriendInvite,
}
import genesis_prime/data/message/account_friend_invite_answer.{
  AccountFriendInviteAnswer,
}
import genesis_prime/data/message/account_friend_invite_by_email.{
  AccountFriendInviteByEmail,
}
import genesis_prime/data/message/account_friend_invite_removed
import genesis_prime/data/message/account_friend_invites_received
import genesis_prime/data/message/account_friend_remove.{AccountFriendRemove}
import genesis_prime/data/message/account_friend_removed
import genesis_prime/data/message/account_friends_received
import genesis_prime/data/message/friendship_result
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import support/character_support
import support/driven_time
import support/game_wire_support.{
  await_settled, connected_again, new_player_at_level, read_settled, send_play,
}
import support/login_support
import support/path_unlock_support
import tools/owned_test

fn friends_in(frames: List(Frame)) -> List(AccountFriend) {
  bot_frames.decoded(
    frames,
    account_friends_received.message_id,
    account_friends_received.decode,
  )
  |> list.flat_map(fn(sent) { sent.friends })
}

fn invites_in(frames: List(Frame)) -> List(AccountFriendInvite) {
  bot_frames.decoded(
    frames,
    account_friend_invites_received.message_id,
    account_friend_invites_received.decode,
  )
  |> list.flat_map(fn(sent) { sent.invites })
}

fn invites_gone(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    account_friend_invite_removed.message_id,
    account_friend_invite_removed.decode,
  )
  |> list.map(fn(sent) { sent.invite_id })
}

fn friends_gone(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    account_friend_removed.message_id,
    account_friend_removed.decode,
  )
  |> list.map(fn(sent) { sent.friendship_id })
}

/// The character plays: every frame of the entry and of what follows it until the server is
/// quiet.
fn plays(
  time time: driven_time.Time,
  game game: Game,
  character_id character_id: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id:)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(after, have) = read_settled(time:, game:, have:)
  #(list.append(burst, after), have)
}

/// The account's next login, on the character given.
fn plays_again(
  time time: driven_time.Time,
  started started: login_support.Started,
  number number: Int,
  character_id character_id: Int,
) -> #(Game, List(Frame), BitArray) {
  let game =
    connected_again(
      started:,
      port: login_support.ports(started).game_port,
      number:,
      character_id:,
    )
  let #(frames, have) = plays(time:, game:, character_id:)
  #(game, frames, have)
}

// Whole server: a tell between two connections, the store, and a login with another character
pub fn game_wire_account_friends_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: login_support.with_dev_commands)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let new = fn(number, character_name) {
    new_player_at_level(
      started:,
      number:,
      character_name:,
      class_id: 4,
      level: 14,
    )
  }
  let #(asker, asker_first) = new(2, "Ab Cd")
  let #(other, other_first) = new(3, "Zed Qu")
  let second = fn(character, name) {
    character_support.insert(
      pool:,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
      name:,
      class_id: 1,
      path: 2,
    )
  }
  let asker_second = second(asker_first, "Cd Ef")
  let other_second = second(other_first, "Yan Ro")

  let #(entry, asker_have) =
    plays(time:, game: asker, character_id: asker_first)
  assert friends_in(entry) == []
  let #(_, other_have) = plays(time:, game: other, character_id: other_first)

  // The invite by the other account's address.
  let assert Ok(invite) =
    account_friend_invite_by_email.encode(AccountFriendInviteByEmail(
      email: "PLAYER3",
      note: "hi",
    ))
  game_client.send_worlds(game: asker, messages: [
    #(account_friend_invite_by_email.message_id, invite),
  ])
  let #(answered, asker_have) =
    read_settled(time:, game: asker, have: asker_have)
  assert bot_frames.decoded(
      answered,
      friendship_result.message_id,
      friendship_result.decode,
    )
    |> list.map(fn(sent) { sent.result })
    == [17]
  let #(shown, other_have) =
    await_settled(
      time:,
      game: other,
      have: other_have,
      what: "the 0x039F of the invite",
      found: fn(frames) { invites_in(frames) != [] },
    )
  let assert [asking] = invites_in(shown)
  assert asking.note == "hi"

  // The accept: both lists show the other, and the invite is gone.
  let assert Ok(accept) =
    account_friend_invite_answer.encode(AccountFriendInviteAnswer(
      invite_id: asking.invite_id,
      accept: 1,
    ))
  game_client.send_worlds(game: other, messages: [
    #(account_friend_invite_answer.message_id, accept),
  ])
  let #(accepted, _) =
    await_settled(
      time:,
      game: other,
      have: other_have,
      what: "the 0x03A3 of the accepted invite",
      found: fn(frames) { friends_in(frames) != [] },
    )
  assert invites_gone(accepted) == [asking.invite_id]
  let #(listed, _) =
    await_settled(
      time:,
      game: asker,
      have: asker_have,
      what: "the inviter's 0x03A3",
      found: fn(frames) { friends_in(frames) != [] },
    )
  let assert [_] = friends_in(listed)

  // Both log in again with their other characters: each lists the other.
  game_client.close(game: asker)
  game_client.close(game: other)
  login_support.await_no_game_connection(started)
  let #(asker, entry, asker_have) =
    plays_again(time:, started:, number: 2, character_id: asker_second)
  let assert [of_asker] = friends_in(entry)
  let #(other, entry, other_have) =
    plays_again(time:, started:, number: 3, character_id: other_second)
  let assert [of_other] = friends_in(entry)
  assert of_asker.account_id
    == path_unlock_support.account_of(pool:, character: other_first)
  assert of_other.account_id
    == path_unlock_support.account_of(pool:, character: asker_first)

  // A removal empties both lists, and the next logins show none.
  let assert Ok(remove) =
    account_friend_remove.encode(AccountFriendRemove(
      friendship_id: of_asker.friendship_id,
    ))
  game_client.send_worlds(game: asker, messages: [
    #(account_friend_remove.message_id, remove),
  ])
  let #(removed, _) = read_settled(time:, game: asker, have: asker_have)
  assert friends_gone(removed) == [of_asker.friendship_id]
  let #(removed, _) =
    await_settled(
      time:,
      game: other,
      have: other_have,
      what: "the 0x03B0 of the removal",
      found: fn(frames) { friends_gone(frames) != [] },
    )
  assert friends_gone(removed) == [of_other.friendship_id]
  game_client.close(game: asker)
  game_client.close(game: other)
  login_support.await_no_game_connection(started)
  let #(asker, entry, _) =
    plays_again(time:, started:, number: 2, character_id: asker_first)
  assert friends_in(entry) == []
  let #(other, entry, _) =
    plays_again(time:, started:, number: 3, character_id: other_first)
  assert friends_in(entry) == []
  game_client.close(game: asker)
  game_client.close(game: other)
  login_support.stop(started)
}
