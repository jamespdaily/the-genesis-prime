//// Custom chat channels on the whole server: two players join a channel by name, talk in it,
//// list it and leave it, and a channel is still held under its id and number after a relog.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.
//// The tree, the logins and the players come from `game_wire_support`. Expected values come
//// from `client-facts.toml` ("opcode.0x1bc", "opcode.0x1bf", "opcode.0x1c0", "opcode.0x1c8").

import bots/game_client
import genesis_prime/data/message/chat_channel_joined.{
  type ChatChannelJoined, ChatChannelJoined,
}
import genesis_prime/data/message/chat_channel_left.{ChatChannelLeft}
import genesis_prime/data/message/chat_channel_members.{ChatChannelMembers}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/driven_time
import support/game_wire_support.{type Seat, Seat}
import support/login_support
import support/message_support
import tools/owned_test

/// A player in the world with its world loaded, which the channels service has answered.
fn entered(
  started started: login_support.Started,
  time time: driven_time.Time,
  number number: Int,
  character_name character_name: String,
) -> #(Seat, Int) {
  let #(game, character) =
    game_wire_support.new_player(started:, number:, character_name:)
  game_wire_support.send_play(game:, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game:, have: <<>>)
  // The settle of the entry is a timer of 0 ms on the driven clock.
  driven_time.advance(time, ms: 1)
  #(loaded(Seat(game:, have:, zone_channel: 1)), character)
}

/// The client's report that its terrain is loaded.
fn loaded(seat: Seat) -> Seat {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 6009))
    as "0x00F2 encodes"
  game_client.send_world(game: seat.game, message_id: 0x00F2, body:)
  seat
}

fn join(seat: Seat, name: String) -> #(ChatChannelJoined, Seat) {
  game_client.send_world(
    game: seat.game,
    message_id: 0x01BA,
    body: message_support.packed(
      list.flatten([
        [#(14, 18)],
        message_support.basic_text_bits(name),
        message_support.basic_text_bits(""),
        [#(32, 0)],
      ]),
    ),
  )
  custom_joined(seat)
}

fn custom_of(frames: List(Frame)) -> List(ChatChannelJoined) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == 0x01BC, chat_channel_joined.decode(frame.body) {
      True, Ok(joined) if joined.channel_type == 18 -> Ok(joined)
      _, _ -> Error(Nil)
    }
  })
}

/// Reads until the server joins the player to a custom channel.
fn custom_joined(seat: Seat) -> #(ChatChannelJoined, Seat) {
  let #(frames, have) =
    game_client.read_until(game: seat.game, have: seat.have, found: fn(frames) {
      custom_of(frames) != []
    })
  let assert [joined] = custom_of(frames) as "one custom channel"
  #(joined, Seat(..seat, have:))
}

/// Sends a leave (0x1be) or a list request (0x1d2) of the custom channel.
fn ask_of(seat: Seat, message_id: Int, channel_id: Int) -> Nil {
  game_client.send_world(
    game: seat.game,
    message_id:,
    body: message_support.packed([#(14, 18), #(64, channel_id)]),
  )
}

fn members_of(seat: Seat, channel_id: Int) -> #(List(#(String, Int)), Seat) {
  ask_of(seat, 0x01D2, channel_id)
  let #(frame, seat) =
    game_wire_support.wait_for_frame(seat:, message_id: 0x01C0)
  let assert Ok(ChatChannelMembers(names:, member_flags:, ..)) =
    chat_channel_members.decode(frame.body)
    as "the member list decodes"
  #(list.zip(names, member_flags), seat)
}

fn left(seat: Seat, channel_id: Int) -> Seat {
  ask_of(seat, 0x01BE, channel_id)
  let #(frame, seat) =
    game_wire_support.wait_for_frame(seat:, message_id: 0x01BF)
  assert chat_channel_left.decode(frame.body)
    == Ok(ChatChannelLeft(channel_type: 18, channel_id:, reason: 0))
  seat
}

/// The speaker says `text` on the channel and reads its own accept; then the reader's line.
fn say(
  speaker speaker: Seat,
  reader reader: Seat,
  channel_id channel_id: Int,
  text text: String,
  number number: Int,
) -> #(game_client.HeardLine, Seat, Seat) {
  game_client.send_line(
    game: speaker.game,
    channel_type: 18,
    channel_id:,
    text:,
    chat_message_id: number,
  )
  let #(_, have) =
    game_client.read_accepted(
      game: speaker.game,
      have: speaker.have,
      chat_message_id: number,
    )
  let #(frame, reader) =
    game_wire_support.wait_for_frame(seat: reader, message_id: 0x01C8)
  let assert Ok(line) = game_client.heard_line(frame:) as "the line decodes"
  #(line, Seat(..speaker, have:), reader)
}

// Whole server: two players' joins, lines, list and leaves are a new order across two connections, the channels service and Postgres, which no layer below holds
pub fn two_players_join_talk_list_and_leave_a_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, _) = entered(started:, time:, number: 1, character_name: "Zed Qu")
  let #(ann, _) = entered(started:, time:, number: 2, character_name: "Ann Qu")

  let #(first, zed) = join(zed, "Alpha")
  let id = first.channel_id
  assert first
    == ChatChannelJoined(
      channel_type: 18,
      channel_id: id,
      name: "Alpha",
      unread_4: 0,
      flags: 1,
      command_number: 1,
    )
  let #(second, ann) = join(ann, "alpha")
  assert second == ChatChannelJoined(..first, flags: 0)

  let #(line, zed, ann) =
    say(speaker: zed, reader: ann, channel_id: id, text: "hi", number: 1)
  assert line
    == game_client.HeardLine(
      channel_type: 18,
      channel_id: id,
      sender: "Zed Qu",
      text: "hi",
    )

  let #(members, ann) = members_of(ann, id)
  assert members == [#("Ann Qu", 0), #("Zed Qu", 1)]

  let ann = left(ann, id)
  let #(members, zed) = members_of(zed, id)
  assert members == [#("Zed Qu", 1)]
  let zed = left(zed, id)
  list.each([zed, ann], fn(seat) { game_client.close(game: seat.game) })
  login_support.stop(started)
}

// Whole server: the relog is the camp, the second entry, the service's settle and Postgres under one connection; the live check shows the client's /2
pub fn a_channel_keeps_its_id_and_number_over_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_character) =
    entered(started:, time:, number: 1, character_name: "Zed Qu")
  let #(ann, _) = entered(started:, time:, number: 2, character_name: "Ann Qu")
  let #(alpha, zed) = join(zed, "Alpha")
  let #(beta, zed) = join(zed, "Beta")
  assert #(alpha.command_number, beta.command_number) == #(1, 2)
  let #(_, ann) = join(ann, "Beta")
  let zed = left(zed, alpha.channel_id)

  let #(_, have) =
    game_client.camp_and_play(
      game: zed.game,
      have: zed.have,
      character_id: zed_character,
    )
  driven_time.advance(time, ms: 1)
  let zed = loaded(Seat(..zed, have:))
  let #(again, zed) = custom_joined(zed)
  assert again == beta

  let #(line, _ann, zed) =
    say(
      speaker: ann,
      reader: zed,
      channel_id: beta.channel_id,
      text: "back",
      number: 1,
    )
  assert line
    == game_client.HeardLine(
      channel_type: 18,
      channel_id: beta.channel_id,
      sender: "Ann Qu",
      text: "back",
    )
  game_client.close(game: zed.game)
  login_support.stop(started)
}
