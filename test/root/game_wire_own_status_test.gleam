//// A player's own status on the real tree, over real sockets, between two bots that are both in
//// the world: both connections, both characters and the store. Expected values come from these
//// places.
//// - `opcode.0x3b7`, `opcode.0x3a7`: the client's texts and state, the texts before the first
////   change of state (`0x1405df560`).
//// - `opcode.0x3aa`: the state is confirmed with the account id of the player.
//// - `opcode.0x1c8`: the automatic reply is a whisper line with the auto response bit and the
////   speaker's presence state; `opcode.0x1c2`: the whisperer's own line is accepted.
//// - `opcode.0x3a6`: the next login is told the state the account keeps.

import bots/game_client
import genesis_prime/data/message/account_presence
import genesis_prime/data/message/account_set_auto_replies.{
  AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_presence.{AccountSetPresence}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/create_result
import genesis_prime/data/message/friendship_presence.{Busy}
import genesis_prime/data/message/friendship_status
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import support/connection_rule_support as support
import support/driven_time
import support/game_wire_support.{
  connected_as, create_request, created_result, in_select, new_player, send_play,
  start,
}
import support/login_support
import support/path_unlock_support
import tools/owned_test

const reply = "Later"

/// The character plays: the frames of its entry burst and the bytes read beyond it.
fn plays(
  game game: game_client.Game,
  character_id character_id: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id:)
  game_client.read_entry_kept(game:, have: <<>>)
}

fn status_in(frames: List(Frame)) -> friendship_status.FriendshipStatus {
  let assert [frame] =
    list.filter(frames, fn(frame) {
      frame.message_id == friendship_status.message_id
    })
    as "the entry burst of a login holds one 0x3A6"
  let assert Ok(status) = friendship_status.decode(frame.body)
  status
}

/// The whisperer whispers the busy player, is answered and then reads the reply.
fn whispers_and_is_answered(
  whisperer whisperer: game_client.Game,
  have have: BitArray,
  chat_message_id chat_message_id: Int,
) -> BitArray {
  game_client.whisper(
    game: whisperer,
    target: "ab cd",
    text: "psst",
    chat_message_id:,
  )
  let #(_, have) =
    game_client.read_accepted(game: whisperer, have:, chat_message_id:)
  let #(frame, have) =
    game_client.read_message(
      game: whisperer,
      have:,
      message_id: chat_line.message_id,
    )
  let assert Ok(line) = chat_line.decode(frame.body)
  assert line.auto_response == 1
    && line.presence_state == 2
    && line.sender_name == "Ab Cd"
    && line.text == bit_stream.utf16_units(reply)
    as "opcode.0x1c8: the busy player's reply, marked as one and as busy"
  have
}

// Whole server: a bot goes busy, is whispered and answers by itself, and is still busy with its reply after a new login, over real sockets, both connections and the store, which no layer below holds together
pub fn whole_server_a_busy_player_answers_a_whisper_and_stays_busy_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let busy = in_select(started:, port:, account:)
  game_client.send_create(game: busy, body: create_request("Ab Cd"))
  let created = created_result(busy)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  let #(whisperer, whisperer_id) =
    new_player(started:, number: 2, character_name: "Zed Qu")
  let #(_, busy_have) = plays(game: busy, character_id: created.character_id)
  let #(_, whisperer_have) = plays(game: whisperer, character_id: whisperer_id)

  // The client sends its texts, then the state.
  let assert Ok(texts) =
    account_set_auto_replies.encode(AccountSetAutoReplies(
      away_reply: "Gone",
      busy_reply: reply,
    ))
  game_client.send_world(
    game: busy,
    message_id: account_set_auto_replies.message_id,
    body: texts,
  )
  let assert Ok(state) =
    account_set_presence.encode(AccountSetPresence(presence: Busy))
  game_client.send_world(
    game: busy,
    message_id: account_set_presence.message_id,
    body: state,
  )
  let #(frame, _) =
    game_client.read_message(
      game: busy,
      have: busy_have,
      message_id: account_presence.message_id,
    )
  let AccountId(number) = account
  assert account_presence.decode(frame.body)
    == Ok(account_presence.AccountPresence(account_id: number, presence: Busy))
    as "opcode.0x3aa: the state asked, of the player's own account"
  let whisperer_have =
    whispers_and_is_answered(
      whisperer:,
      have: whisperer_have,
      chat_message_id: 6,
    )

  // The next login is told it is busy, and it still answers with the text it had.
  let _ = whisperer_have
  game_client.close(game: busy)
  game_client.close(game: whisperer)
  login_support.await_no_game_connection(started)
  let busy = in_select(started:, port:, account:)
  let #(burst, _) = plays(game: busy, character_id: created.character_id)
  assert status_in(burst).presence == Busy
    as "opcode.0x3a6: the account is still busy"
  let whisperer =
    connected_as(
      started:,
      port:,
      account: AccountId(path_unlock_support.account_of(
        pool: pog.named_connection(started.settings.pool.pool_name),
        character: whisperer_id,
      )),
      login_name: "player2",
      game_account_id: support.guid_of(0x22),
      key: support.guid_of(2),
    )
  let #(_, whisperer_have) = plays(game: whisperer, character_id: whisperer_id)
  let _ =
    whispers_and_is_answered(
      whisperer:,
      have: whisperer_have,
      chat_message_id: 7,
    )
  game_client.close(game: whisperer)
  game_client.close(game: busy)
  login_support.stop(started)
}
