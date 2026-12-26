//// Custom chat channels on the whole server: two players join a channel by name, talk in it,
//// list it and leave it, and a channel is still held under its id and number after a relog.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.
//// The tree, the logins and the players come from `game_wire_support`. Expected values come
//// from `client-facts.toml` ("opcode.0x1bc", "opcode.0x1bf", "opcode.0x1c0", "opcode.0x1c8").

import bots/channel_bot
import bots/game_client
import genesis_prime/data/message/chat_channel_action
import genesis_prime/data/message/chat_channel_action_taken.{
  ChatChannelActionTaken,
}
import genesis_prime/data/message/chat_channel_flags.{ChatChannelFlags}
import genesis_prime/data/message/chat_channel_joined.{
  type ChatChannelJoined, ChatChannelJoined,
}
import genesis_prime/data/message/chat_channel_left.{ChatChannelLeft}
import genesis_prime/data/message/chat_channel_members.{ChatChannelMembers}
import genesis_prime/data/message/chat_channel_result
import genesis_prime/data/message/chat_result.{ChatResult}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import gleam/list
import support/driven_time
import support/game_wire_support.{type Seat, Seat}
import support/login_support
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
  channel_bot.join(game: seat.game, name:, password: "", command_number: 0)
  custom_joined(seat)
}

/// Reads until the server joins the player to a custom channel.
fn custom_joined(seat: Seat) -> #(ChatChannelJoined, Seat) {
  let #(frames, have) =
    game_client.read_until(game: seat.game, have: seat.have, found: fn(frames) {
      channel_bot.joined_in(frames:) != []
    })
  let assert [joined] = channel_bot.joined_in(frames:) as "one custom channel"
  #(joined, Seat(..seat, have:))
}

fn members_of(seat: Seat, channel_id: Int) -> #(List(#(String, Int)), Seat) {
  channel_bot.list_members(game: seat.game, channel_id:)
  let #(frame, seat) =
    game_wire_support.wait_for_frame(seat:, message_id: 0x01C0)
  let assert Ok(ChatChannelMembers(names:, member_flags:, ..)) =
    chat_channel_members.decode(frame.body)
    as "the member list decodes"
  #(list.zip(names, member_flags), seat)
}

fn left(seat: Seat, channel_id: Int) -> Seat {
  channel_bot.leave(game: seat.game, channel_id:)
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

/// Reads the channel action the server tells the seat and then its own flag word.
fn standing(seat: Seat) -> #(Int, Int, Seat) {
  let #(acted, seat) =
    game_wire_support.wait_for_frame(seat:, message_id: 0x01B5)
  let assert Ok(ChatChannelActionTaken(action:, ..)) =
    chat_channel_action_taken.decode(acted.body)
    as "the action decodes"
  let #(flagged, seat) = flags_of(seat)
  #(chat_channel_action.to_value(action), flagged, seat)
}

fn flags_of(seat: Seat) -> #(Int, Seat) {
  let #(frame, seat) =
    game_wire_support.wait_for_frame(seat:, message_id: 0x01B7)
  let assert Ok(ChatChannelFlags(flags:, ..)) =
    chat_channel_flags.decode(frame.body)
    as "the flag word decodes"
  #(flags, seat)
}

// Whole server: a new client flow over two connections, the service and Postgres
pub fn an_owner_mutes_hands_on_and_is_kicked_from_a_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, _) = entered(started:, time:, number: 1, character_name: "Zed Qu")
  let #(ann, _) = entered(started:, time:, number: 2, character_name: "Ann Qu")
  let #(alpha, zed) = join(zed, "Alpha")
  let #(_, ann) = join(ann, "Alpha")
  let id = alpha.channel_id

  // Zed mutes Ann, whose line is then refused with 5, Muted (`opcode.0x1d3`).
  channel_bot.mute(game: zed.game, channel_id: id, name: "ann qu", on: True)
  let #(action, flags, ann) = standing(ann)
  assert #(action, flags) == #(4, 4)
  game_client.send_line(
    game: ann.game,
    channel_type: 18,
    channel_id: id,
    text: "hi",
    chat_message_id: 1,
  )
  let #(refused, ann) =
    game_wire_support.wait_for_frame(seat: ann, message_id: 0x01D3)
  let assert Ok(ChatResult(result: chat_channel_result.Muted, ..)) =
    chat_result.decode(refused.body)
    as "the muted line is refused"
  channel_bot.mute(game: zed.game, channel_id: id, name: "ann qu", on: False)
  let #(action, flags, ann) = standing(ann)
  assert #(action, flags) == #(5, 0)

  // Zed passes the ownership on: Ann is the owner and Zed a plain member.
  channel_bot.pass_owner(game: zed.game, channel_id: id, name: "ANN QU")
  let #(action, flags, ann) = standing(ann)
  assert #(action, flags) == #(1, 1)
  let #(zed_flags, zed) = flags_of(zed)
  assert zed_flags == 0

  // Ann kicks Zed, who reads the line and then loses the channel, and may join again.
  channel_bot.kick(game: ann.game, channel_id: id, name: "zed qu")
  let #(gone, zed) =
    game_wire_support.wait_for_frame(seat: zed, message_id: 0x01BF)
  assert chat_channel_left.decode(gone.body)
    == Ok(ChatChannelLeft(channel_type: 18, channel_id: id, reason: 1))
  let #(again, zed) = join(zed, "Alpha")
  assert #(again.channel_id, again.flags) == #(id, 0)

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
