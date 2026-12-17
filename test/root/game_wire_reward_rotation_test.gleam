//// The quest reward window's rotation essence on the whole server: a real connection, database and
//// listener play a level 50 character and answer its request. Expected values come from these places.
//// - `opcode.0x7ca.lifetime`: the client's reward object is new at a play, so a play at a level
////   whose pool is open sends the rotation after the Good contracts 0x252.
//// - `opcode.0x7cc`: the client sends the seven content types 0 to 6 together at each opening of
////   the reward window; type 2 is the one with an answer, the same four entries the play sent.
//// - The one layer that shows the hop from the connection to the character and out to the
////   socket, in order after the play's own frames, is a real connection.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/good_contracts
import genesis_prime/data/message/reward_rotation
import genesis_prime/data/message/reward_tracks_reload
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/driven_time
import support/game_wire_support.{new_player_at_level, send_play}
import support/login_support
import tools/owned_test

fn rotations_of(frames: List(Frame)) -> List(reward_rotation.RewardRotation) {
  list.filter(frames, fn(frame) {
    frame.message_id == reward_rotation.message_id
  })
  |> list.map(fn(frame) {
    let assert Ok(told) = reward_rotation.decode(frame.body)
      as "the 0x07CA decodes"
    told
  })
}

// Whole server: the rotation essence 0x07CA after the Good contracts and the answer to a type 2 ask show in order after the play's own frames only on a real connection
pub fn the_whole_server_sends_the_rotation_at_a_play_and_answers_a_type_2_ask_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 50,
    )
  send_play(game:, character_id: character)
  let #(frames, rest) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.drop_while(ids, fn(id) { id != 0x035F })
    |> list.drop(1)
    |> list.take(3)
    == [
      reward_tracks_reload.message_id,
      good_contracts.message_id,
      reward_rotation.message_id,
    ]
    as "a level 50 play sends 0x7D3, 0x252 and 0x7CA in that order after the quest log 0x35F"
  let assert [played] = rotations_of(frames) as "the play sends one rotation"
  assert list.map(played.entries, fn(entry) { entry.content_id })
    == [41, 42, 43, 44]
    as "one entry for each content of type 2"
  assert list.all(played.entries, fn(entry) { entry.kind == 2 })
    as "each entry is a RewardRotationEssence row"
  assert list.length(
      list.unique(list.map(played.entries, fn(entry) { entry.entry_id })),
    )
    == 1
    as "the four entries share one id"
  game_client.send_worlds(
    game:,
    messages: list.map([0, 1, 2, 3, 4, 5, 6], fn(content_type) {
      #(0x07CC, <<content_type:size(32)-little>>)
    }),
  )
  let #(answered, _) =
    game_client.read_until(game:, have: rest, found: fn(frames) {
      list.any(frames, fn(frame) {
        frame.message_id == reward_rotation.message_id
      })
    })
  let assert [asked] = rotations_of(answered)
    as "seven asks, types 0 to 6, give one more 0x07CA: the type 2 one"
  // The days are the time left at the instant of the frame, so only the rest is the same.
  let shape = fn(told: reward_rotation.RewardRotation) {
    list.map(told.entries, fn(entry) {
      #(entry.entry_id, entry.content_id, entry.kind, entry.row_id)
    })
  }
  assert shape(asked) == shape(played)
    as "the answer lists the same four entries the play sent"
  login_support.stop(started)
}
