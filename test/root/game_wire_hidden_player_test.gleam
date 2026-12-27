//// A player that hides from a friend, on the real tree, over real sockets, between two bots: both
//// connections and characters, the store, the who index and its table. Expected values come from
//// `opcode.0x3ca` (a time below 0 is offline), `opcode.0x599`, `opcode.0x95a`, `opcode.0x1d9`,
//// `opcode.0x3a7` (state 3 is invisible) and the step's decision: a player that ignores another,
//// or is invisible, reads as offline to it.

import bots/bot_frames
import bots/friend_bot
import bots/game_client
import bots/group_bot
import genesis_prime/data/message/account_set_presence.{AccountSetPresence}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_info_request
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/friendship_online_changed
import genesis_prime/data/message/friendship_presence.{Available, Invisible}
import genesis_prime/data/message/whisper_failed
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_response
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/who_index
import genesis_prime/platform/who_table
import gleam/dict
import gleam/list
import platform/store/account_store_support
import pog
import support/character_info_support as info_support
import support/driven_time
import support/event_wait
import support/game_wire_support
import support/login_support
import support/who_support
import tools/owned_test

/// Waits until the who table's row of the character hides what `hides` says: the index writes a
/// row after the player's step.
fn await_hides(
  started started: login_support.Started,
  what what: String,
  character_id character_id: Int,
  hides hides: who_index.Hides,
) -> Nil {
  event_wait.until(what, fn() {
    case who_support.rows(started.settings.who.table) {
      Error(who_table.TableGone) -> False
      Ok(rows) ->
        list.any(rows, fn(row) {
          row.character_id == character_id && row.hides == hides
        })
    }
  })
}

/// Whether each 0x03CA the player reads once the clock has moved past one round says online.
fn online_news_after_a_round(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Bool), BitArray) {
  driven_time.wait_until_quiet(time)
  driven_time.advance(time:, ms: 5000)
  let #(frames, have) = game_wire_support.read_settled(time:, game:, have:)
  let news =
    bot_frames.decoded(
      frames,
      friendship_online_changed.message_id,
      friendship_online_changed.decode,
    )
    |> list.map(fn(sent) {
      info_support.days(word: sent.last_online_days) == 0.0
    })
  #(news, have)
}

/// The names of the players a /who of "Zed" lists.
fn listed(
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(String), BitArray) {
  let assert Ok(body) =
    who_request.encode(
      WhoRequest(terms: [who_support.player_named("Zed")], group_values: []),
    )
    as "the request encodes"
  game_client.send_world(game:, message_id: who_request.message_id, body:)
  let #(answer, have) =
    group_bot.await(
      game:,
      have:,
      message_id: who_response.message_id,
      decode: who_response.decode,
    )
  #(list.map(answer.entries, fn(entry) { entry.name }), have)
}

fn set_presence(
  game game: game_client.Game,
  presence presence: friendship_presence.FriendshipPresence,
) -> Nil {
  let assert Ok(body) =
    account_set_presence.encode(AccountSetPresence(presence:))
    as "the state encodes"
  game_client.send_world(
    game:,
    message_id: account_set_presence.message_id,
    body:,
  )
}

// Whole server: the row's new part across two connections, the index and the table, so that a friend that ignores the player or goes invisible reads offline to its client, which no layer below holds together
pub fn game_wire_hidden_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: login_support.with_dev_commands)
  let #(asker, asker_id) =
    game_wire_support.new_player(started:, number: 1, character_name: "Ab Cd")
  let #(friend, friend_id) =
    game_wire_support.new_player(started:, number: 2, character_name: "Zed Qu")
  let assert Ok(_) =
    account_store_support.plant_friendship(
      pool: pog.named_connection(started.settings.pool.pool_name),
      character_id: asker_id,
      other_character_id: friend_id,
      friendship_type: 0,
      note: "",
    )
  let have = game_wire_support.plays(game: asker, character_id: asker_id)
  let friend_have =
    game_wire_support.plays(game: friend, character_id: friend_id)
  let shown = who_index.hides_nobody()
  await_hides(
    started:,
    what: "the friend's row",
    character_id: friend_id,
    hides: shown,
  )
  // The client asks about its friend, as it does for each one it lists, and is told it is online.
  let asks = fn(have) {
    game_client.send_worlds(game: asker, messages: [
      #(
        character_info_request.message_id,
        info_support.body_of(request: info_support.request(
          kind: 2,
          realm: started.settings.game.settings().realm_id,
          character_id: friend_id,
        )),
      ),
    ])
    let #(frames, have) =
      game_wire_support.await_settled(
        time:,
        game: asker,
        have:,
        what: "the 0x0599 of the friend",
        found: fn(frames) { info_support.answers_in(frames:) != [] },
      )
    #(info_support.the_answer_in(frames:).offline_flag == 0, have)
  }
  let #(online, have) = asks(have)
  assert online as "the friend is in the world"
  let #(names, have) = listed(game: asker, have:)
  assert names == ["Zed Qu"]

  // The friend ignores the player.
  let #(_, friend_have) =
    friend_bot.add(
      game: friend,
      have: friend_have,
      name: "Ab Cd",
      realm_name: "",
      friendship_type: 1,
      note: "",
    )
  await_hides(
    started:,
    what: "the friend's row to hide from the player",
    character_id: friend_id,
    hides: who_index.Hides(
      invisible: False,
      ignored: dict.from_list([#(asker_id, Nil)]),
    ),
  )
  let #(news, have) = online_news_after_a_round(time:, game: asker, have:)
  assert news == [False] as "opcode.0x3ca: the friend went"
  let #(online, have) = asks(have)
  assert !online as "opcode.0x599: and its character info says so"
  let #(names, have) = listed(game: asker, have:)
  assert names == [] as "opcode.0x95a: nobody is found"
  game_client.whisper(
    game: asker,
    target: "Zed Qu",
    text: "psst",
    chat_message_id: 3,
  )
  let #(failed, have) =
    game_client.read_message(
      game: asker,
      have:,
      message_id: whisper_failed.message_id,
    )
  let assert Ok(failure) = whisper_failed.decode(failed.body)
  assert failure.target_name == bit_stream.utf16_units("Zed Qu")
    && failure.chat_message_id == 3
  let #(seen, friend_have) =
    game_wire_support.read_settled(time:, game: friend, have: friend_have)
  assert !list.any(seen, fn(frame: Frame) {
    frame.message_id == chat_line.message_id
  })
    as "the friend is shown nothing"

  // The friend ignores it no more.
  let #(_, friend_have) =
    friend_bot.remove_by_name(
      game: friend,
      have: friend_have,
      name: "Ab Cd",
      realm_name: "",
      friendship_type: 1,
    )
  await_hides(
    started:,
    what: "the friend's row to hide from no one",
    character_id: friend_id,
    hides: shown,
  )
  let #(news, have) = online_news_after_a_round(time:, game: asker, have:)
  assert news == [True] as "opcode.0x3ca: the friend is online again"

  // The friend goes invisible, and visible again.
  set_presence(game: friend, presence: Invisible)
  let #(_, friend_have) =
    game_wire_support.read_settled(time:, game: friend, have: friend_have)
  await_hides(
    started:,
    what: "the friend's row to hide from everyone",
    character_id: friend_id,
    hides: who_index.Hides(invisible: True, ignored: dict.new()),
  )
  let #(news, have) = online_news_after_a_round(time:, game: asker, have:)
  assert news == [False] as "an invisible friend reads offline"
  let #(names, have) = listed(game: asker, have:)
  assert names == []
  set_presence(game: friend, presence: Available)
  let #(_, _) =
    game_wire_support.read_settled(time:, game: friend, have: friend_have)
  await_hides(
    started:,
    what: "the friend's row to show again",
    character_id: friend_id,
    hides: shown,
  )
  let #(news, _) = online_news_after_a_round(time:, game: asker, have:)
  assert news == [True]

  game_client.close(game: friend)
  game_client.close(game: asker)
  login_support.stop(started)
}
