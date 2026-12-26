//// A friend's status on the real tree, over real sockets, between two bots: the character, the
//// store's load, the who index and its table, the round's timer and the connection. Expected
//// values come from `opcode.0x599`, `opcode.0x3ca`, `opcode.0x3c6`, `opcode.0x3bf` and
//// `opcode.0x3c0`. The round's 5 s is the server's guess, so the test moves the driven clock by
//// it and waits for nothing on the node's own clock.

import bots/bot_frames
import bots/friend_bot
import bots/game_client
import genesis_prime/data/message/character_info_request
import genesis_prime/data/message/friendship_level_changed
import genesis_prime/data/message/friendship_locations
import genesis_prime/data/message/friendship_locations_request.{
  FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_online_changed.{
  type FriendshipOnlineChanged,
}
import genesis_prime/data/message/group_identity.{GroupIdentity}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/who_table
import gleam/list
import gleam/result
import platform/store/account_store_support
import pog
import support/character_info_support as info_support
import support/driven_time
import support/event_wait
import support/game_wire_support
import support/login_support
import support/who_support
import tools/owned_test

/// Waits until the who table holds exactly this about the character `character_id`: its level and
/// world zone, or no row. The index writes a row after the player's step, so a round that runs
/// before it would not see it.
fn await_row(
  started started: login_support.Started,
  what what: String,
  character_id character_id: Int,
  holds holds: fn(Result(#(Int, Int), Nil)) -> Bool,
) -> Nil {
  event_wait.until(what, fn() {
    case who_support.rows(started.settings.who.table) {
      Error(who_table.TableGone) -> False
      Ok(rows) ->
        holds(
          list.find(rows, fn(row) { row.character_id == character_id })
          |> result.map(fn(row) {
            #(row.player.level, row.player.world_zone_id)
          }),
        )
    }
  })
}

/// The player's frames once the clock has moved past one round.
fn after_a_round(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  driven_time.wait_until_quiet(time)
  driven_time.advance(time:, ms: 5000)
  game_wire_support.read_settled(time:, game:, have:)
}

fn status_in(frames: List(Frame)) -> List(FriendshipOnlineChanged) {
  bot_frames.decoded(
    frames,
    friendship_online_changed.message_id,
    friendship_online_changed.decode,
  )
}

// Whole server: the friend's arrival, zone, level and leaving reach the other player's client, which only the running tree with its index, table, timers and two connections shows
pub fn game_wire_friend_status_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: login_support.with_dev_commands)
  let #(asker, asker_id) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 3,
    )
  let #(friend, friend_id) =
    game_wire_support.new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 3,
    )
  let assert Ok(_) =
    account_store_support.plant_friendship(
      pool: pog.named_connection(started.settings.pool.pool_name),
      character_id: asker_id,
      other_character_id: friend_id,
      friendship_type: 0,
      note: "",
    )
  // The asker plays and looks the friend up, as the client does for each friend it lists.
  game_wire_support.send_play(game: asker, character_id: asker_id)
  let #(burst, have) = game_client.read_entry_kept(game: asker, have: <<>>)
  let assert [entry] = friend_bot.listing_in(frames: burst)
  game_client.send_worlds(game: asker, messages: [
    #(
      character_info_request.message_id,
      info_support.body_of(request: info_support.request(
        // As a friend entry asks (`opcode.0x597`).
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
      what: "the 0x0599 of the friend that is not in the world",
      found: fn(frames) { info_support.answers_in(frames:) != [] },
    )
  let answer = info_support.the_answer_in(frames:)
  assert answer.offline_flag == 1 && info_support.days_of(answer:) <. 0.0

  // It comes.
  let friend_have =
    game_wire_support.plays(game: friend, character_id: friend_id)
  await_row(
    started:,
    what: "the friend's row",
    character_id: friend_id,
    holds: result.is_ok,
  )
  let #(frames, have) = after_a_round(time:, game: asker, have:)
  let assert [came] = status_in(frames)
  assert came.character_id == friend_id
  assert info_support.days(word: came.last_online_days) == 0.0

  // It moves to another zone, which the client asks about.
  game_client.say(
    game: friend,
    text: "!go 870 1227 -7700 -941 -659",
    chat_message_id: 1,
  )
  let #(_, friend_have) =
    game_wire_support.read_settled(time:, game: friend, have: friend_have)
  await_row(
    started:,
    what: "the friend's row in zone 1227",
    character_id: friend_id,
    holds: fn(row) { result.map(row, fn(row) { row.1 }) == Ok(1227) },
  )
  let assert Ok(body) =
    friendship_locations_request.encode(
      // As the client's window asks for a character friend: by the identity of its entry.
      FriendshipLocationsRequest(
        identities: [
          GroupIdentity(
            realm_id: entry.realm_id,
            character_id: entry.character_id,
          ),
        ],
        account_friendship_ids: [],
      ),
    )
  game_client.send_worlds(game: asker, messages: [
    #(friendship_locations_request.message_id, body),
  ])
  let #(frames, have) =
    game_wire_support.await_settled(
      time:,
      game: asker,
      have:,
      what: "the 0x03C0 of the friend's zone",
      found: fn(frames) { locations_in(frames) != [] },
    )
  assert locations_in(frames) == [#([entry.friendship_id], [1227])]

  // It gains levels.
  game_client.say(game: friend, text: "!level 10", chat_message_id: 2)
  let #(_, _) =
    game_wire_support.read_settled(time:, game: friend, have: friend_have)
  await_row(
    started:,
    what: "the friend's row at level 10",
    character_id: friend_id,
    holds: fn(row) { result.map(row, fn(row) { row.0 }) == Ok(10) },
  )
  let #(frames, have) = after_a_round(time:, game: asker, have:)
  let assert [grew] =
    bot_frames.decoded(
      frames,
      friendship_level_changed.message_id,
      friendship_level_changed.decode,
    )
  assert #(grew.character_id, grew.level) == #(friend_id, 10)

  // It leaves.
  game_client.close(game: friend)
  await_row(
    started:,
    what: "no row of the friend",
    character_id: friend_id,
    holds: result.is_error,
  )
  let #(frames, _) = after_a_round(time:, game: asker, have:)
  let assert [went] = status_in(frames)
  assert went.character_id == friend_id
  assert info_support.days(word: went.last_online_days) <. 0.0

  game_client.close(game: asker)
  login_support.stop(started)
}

fn locations_in(frames: List(Frame)) -> List(#(List(Int), List(Int))) {
  bot_frames.decoded(
    frames,
    friendship_locations.message_id,
    friendship_locations.decode,
  )
  |> list.map(fn(sent) { #(sent.friendship_ids, sent.world_zone_ids) })
}
