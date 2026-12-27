//// An account friend's status on the whole server, over two real sockets and a real database:
//// the character, the store's load, the who index and its table with its account keys, the
//// account friends' round and its timer, and a whisper between the two connections. Expected
//// values come from `0x1405dcee0.offline`, `opcode.0x399`, `opcode.0x39a`, `opcode.0x3b1`,
//// `opcode.0x1d4.account` and `opcode.0x1c8`. The round's 5 s is the server's guess, so the test
//// moves the driven clock by it and waits for nothing on the node's own clock.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/account_friend_character.{
  type AccountFriendCharacter,
}
import genesis_prime/data/message/account_friend_character_offline
import genesis_prime/data/message/account_friend_characters_online
import genesis_prime/data/message/account_friend_last_online
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/data/message/whisper_failed
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/chat/chat_channel
import gleam/list
import pog
import support/account_friends_support
import support/character_support
import support/driven_time
import support/game_wire_support.{
  after_a_round, connected_again, new_player_at_level, read_settled, send_play,
}
import support/login_support
import support/path_unlock_support
import support/who_support
import tools/owned_test

/// What the frames tell of an account friend's characters and of when it was last online.
type News {
  LastOnline(account: Int, online: Bool)
  Online(account: Int, characters: List(AccountFriendCharacter))
  Offline(account: Int, character: Int)
}

fn news(frames: List(Frame)) -> List(News) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x03B1 -> {
        let assert Ok(sent) = account_friend_last_online.decode(frame.body)
        let assert <<days:float-size(32)>> = <<
          sent.days_since_online:size(32),
        >>
          as "a finite number"
        assert days == 0.0 || days <. 0.0
        Ok(LastOnline(sent.account_id, online: days == 0.0))
      }
      0x0399 -> {
        let assert Ok(sent) =
          account_friend_characters_online.decode(frame.body)
        Ok(Online(sent.account_id, sent.characters))
      }
      0x039A -> {
        let assert Ok(sent) =
          account_friend_character_offline.decode(frame.body)
        Ok(Offline(sent.account_id, sent.character_id))
      }
      _ -> Error(Nil)
    }
  })
}

/// Waits until the who table holds a row of the character, or holds none.
fn await_row(
  started started: login_support.Started,
  character_id character_id: Int,
  there there: Bool,
) -> Nil {
  who_support.await_row(
    table: started.settings.who.table,
    what: "the character's row, or its removal",
    character_id:,
    holds: fn(row) {
      case row {
        Ok(_) -> there
        Error(Nil) -> !there
      }
    },
  )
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

fn lines(frames: List(Frame)) -> List(#(Int, String)) {
  bot_frames.decoded(frames, chat_line.message_id, chat_line.decode)
  |> list.map(fn(line) { #(line.channel_type, line.sender_name) })
}

// Whole server: a row told by one connection read by another by account, and a whisper between them
pub fn game_wire_account_friend_status_test() -> Nil {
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
  let #(asker, asker_id) = new(2, "Ab Cd")
  let #(friend, friend_first) = new(3, "Zed Qu")
  let asker_account = path_unlock_support.account_of(pool:, character: asker_id)
  let friend_account =
    path_unlock_support.account_of(pool:, character: friend_first)
  let friend_second =
    character_support.insert(
      pool:,
      account: AccountId(friend_account),
      name: "Yan Ro",
      class_id: 1,
      path: 2,
    )
  let execute = fn(sql, ids) {
    let query =
      list.fold(ids, pog.query(sql), fn(query, id) {
        pog.parameter(query, pog.int(id))
      })
    let assert Ok(_) = pog.execute(query, pool) as "the statement ran"
    Nil
  }
  execute(
    "insert into account.account_friendship (account_id, friend_account_id) values ($1, $2), ($2, $1)",
    [asker_account, friend_account],
  )
  execute(
    "insert into account.account_social (account_id, display_name) values ($1, 'Robert')",
    [friend_account],
  )

  // The list names the friend by its nickname, offline.
  let #(entry, have) = plays(time:, game: asker, character_id: asker_id)
  let assert [listed] = account_friends_support.friends_framed(entry)
  assert listed.display_name == "Robert"
  assert listed.characters == []

  // It comes online: with its character's name, level and zone.
  let #(_, friend_have) = plays(time:, game: friend, character_id: friend_first)
  await_row(started:, character_id: friend_first, there: True)
  let #(frames, have) = after_a_round(time:, game: asker, have:)
  let assert [
    LastOnline(account, online: True),
    Online(online_account, [character]),
  ] = news(frames)
  assert account == friend_account && online_account == friend_account
  assert #(character.name, character.level, character.character_id)
    == #("Zed Qu", 14, friend_first)
  assert character.world_zone_id != 0

  // The window shows the nickname and the client sends the character's name with the account
  // bit: the friend reads it on the account whisper channel.
  let #(_, friend_have) = read_settled(time:, game: friend, have: friend_have)
  let assert Ok(body) =
    send_whisper.encode(SendWhisper(
      target_name: bit_stream.utf16_units("Zed Qu"),
      target_realm_name: [],
      text: bit_stream.utf16_units("hello"),
      formats: [],
      chat_message_id: 7,
      account: 1,
    ))
  game_client.send_worlds(game: asker, messages: [
    #(send_whisper.message_id, body),
  ])
  let #(sent, have) = read_settled(time:, game: asker, have:)
  assert bot_frames.decoded(
      sent,
      whisper_failed.message_id,
      whisper_failed.decode,
    )
    == []
  let #(heard, _) = read_settled(time:, game: friend, have: friend_have)
  assert lines(heard)
    == [#(chat_channel.id(chat_channel.AccountWhisper), "Ab Cd")]

  // It changes to another character inside one round.
  game_client.close(game: friend)
  await_row(started:, character_id: friend_first, there: False)
  let friend =
    connected_again(
      started:,
      port: login_support.ports(started).game_port,
      number: 3,
      character_id: friend_second,
    )
  let #(_, _) = plays(time:, game: friend, character_id: friend_second)
  await_row(started:, character_id: friend_second, there: True)
  let #(frames, have) = after_a_round(time:, game: asker, have:)
  let assert [Offline(_, gone), Online(_, [character])] = news(frames)
  assert gone == friend_first
  assert character.name == "Yan Ro"

  // It goes offline.
  game_client.close(game: friend)
  await_row(started:, character_id: friend_second, there: False)
  let #(frames, _) = after_a_round(time:, game: asker, have:)
  assert news(frames) == [LastOnline(friend_account, online: False)]

  game_client.close(game: asker)
  login_support.stop(started)
}
