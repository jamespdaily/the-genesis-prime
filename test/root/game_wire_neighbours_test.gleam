//// Two players become neighbours on the whole server, over two real sockets and a real database,
//// and one of them finds the list at its next login. Expected values come from `opcode.0x507`,
//// `opcode.0x512`, `opcode.0x513`, `opcode.0x514`, `opcode.0x519` and
//// `opcode.0x536.neighbour`. Every wait is for bytes the server writes, with a deadline a passing
//// test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/housing_result
import genesis_prime/data/message/neighbour_change
import genesis_prime/data/message/neighbour_changed
import genesis_prime/data/message/neighbour_invite_answer.{NeighbourInviteAnswer}
import genesis_prime/data/message/neighbour_invite_request.{
  NeighbourInviteRequest,
}
import genesis_prime/data/message/neighbour_invited
import genesis_prime/data/message/neighbour_list
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/driven_time
import support/game_wire_support.{
  await_settled, connected_again, new_player_at_level, send_play,
}
import support/login_support
import tools/owned_test

/// A new player of the server holding a home: the connection and the character.
fn with_a_home(
  started started: login_support.Started,
  number number: Int,
  name name: String,
) -> #(Game, Int) {
  let #(game, character) =
    new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id: 4,
      level: 14,
    )
  let _residence =
    character_support.give_residence(
      pool: pog.named_connection(started.settings.pool.pool_name),
      character_id: character,
      housing_property_info_id: 35,
    )
  #(game, character)
}

/// The characters each 0x0507 among the frames lists.
fn lists_in(frames: List(Frame)) -> List(List(Int)) {
  bot_frames.decoded(frames, neighbour_list.message_id, neighbour_list.decode)
  |> list.map(fn(sent) {
    list.map(sent.neighbours, fn(entry) { entry.character_id })
  })
}

/// The 0x0536 codes and names among the frames.
fn results_in(frames: List(Frame)) -> List(#(Int, String)) {
  bot_frames.decoded(frames, housing_result.message_id, housing_result.decode)
  |> list.map(fn(sent) { #(sent.result, sent.name) })
}

/// The change and the character of each 0x0519 among the frames.
fn changes_in(
  frames: List(Frame),
) -> List(#(neighbour_change.NeighbourChange, Int)) {
  bot_frames.decoded(
    frames,
    neighbour_changed.message_id,
    neighbour_changed.decode,
  )
  |> list.map(fn(sent) { #(sent.change, sent.entry.character_id) })
}

// Whole server: the invite crosses both connections by the registry and a tell each way, the accept writes both rows and the other login reads them, which only the running tree with its two connections and store shows
pub fn game_wire_neighbours_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: login_support.with_dev_commands)
  let #(asker, asker_id) = with_a_home(started:, number: 1, name: "Ab Cd")
  let #(other, other_id) = with_a_home(started:, number: 2, name: "Zed Qu")

  send_play(game: asker, character_id: asker_id)
  let #(burst, asker_have) =
    game_client.read_entry_kept(game: asker, have: <<>>)
  assert lists_in(burst) == [[]] as "a play sends the list, empty here"
  send_play(game: other, character_id: other_id)
  let #(_, other_have) = game_client.read_entry_kept(game: other, have: <<>>)

  let assert Ok(invite) =
    neighbour_invite_request.encode(NeighbourInviteRequest(
      realm_id: 0,
      character_id: 0,
      name: "zed qu",
    ))
  game_client.send_worlds(game: asker, messages: [
    #(neighbour_invite_request.message_id, invite),
  ])
  let #(shown, other_have) =
    await_settled(
      time:,
      game: other,
      have: other_have,
      what: "the 0x0514 of the invite",
      found: fn(frames) {
        bot_frames.decoded(
          frames,
          neighbour_invited.message_id,
          neighbour_invited.decode,
        )
        != []
      },
    )
  let assert [invited] =
    bot_frames.decoded(
      shown,
      neighbour_invited.message_id,
      neighbour_invited.decode,
    )
  assert #(invited.character_id, invited.name) == #(asker_id, "Ab Cd")

  let assert Ok(accept) =
    neighbour_invite_answer.encode(NeighbourInviteAnswer(accept: 1))
  game_client.send_worlds(game: other, messages: [
    #(neighbour_invite_answer.message_id, accept),
  ])
  let #(accepted, _) =
    await_settled(
      time:,
      game: other,
      have: other_have,
      what: "the accepter's new neighbour",
      found: fn(frames) { changes_in(frames) != [] },
    )
  assert results_in(accepted) == [#(16, "")]
  assert changes_in(accepted) == [#(neighbour_change.Added, asker_id)]
  let #(told, _) =
    await_settled(
      time:,
      game: asker,
      have: asker_have,
      what: "the inviter's new neighbour",
      found: fn(frames) { changes_in(frames) != [] },
    )
  assert results_in(told) == [#(16, "Zed Qu")]
  assert changes_in(told) == [#(neighbour_change.Added, other_id)]

  // The other's next login reads the list from the store.
  game_client.close(game: asker)
  game_client.close(game: other)
  login_support.await_no_game_connection(started)
  let other =
    connected_again(
      started:,
      port: login_support.ports(started).game_port,
      number: 2,
      character_id: other_id,
    )
  send_play(game: other, character_id: other_id)
  let #(burst, _) = game_client.read_entry_kept(game: other, have: <<>>)
  assert lists_in(burst) == [[asker_id]]
  game_client.close(game: other)
  login_support.stop(started)
}
