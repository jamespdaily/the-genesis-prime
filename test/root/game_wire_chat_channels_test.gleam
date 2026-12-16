//// Chat channels on the whole server: two bots enter one zone, each is joined to every
//// channel the server serves (0x1bc), and a Trade line of one reaches the other.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/chat/chat_channel
import gleam/list
import support/driven_time
import support/game_wire_support.{new_player, send_play, wait_for_frame}
import support/login_support
import tools/owned_test

/// The (channel type, channel id) of each 0x1bc among the frames, in order.
fn joins_in(frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == chat_channel_joined.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(joined) = chat_channel_joined.decode(frame.body)
        Ok(#(joined.channel_type, joined.channel_id))
      }
    }
  })
}

pub fn whole_server_chat_bots_world_channels_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let expected =
    list.map(chat_channel.joined(), fn(row) { #(chat_channel.id(row), 1) })
  assert expected == [#(9, 1), #(10, 1), #(11, 1), #(33, 1)]
    as "the rows the server joins: Zone, ZonePvP, Trade and Nexus, each with id 1"
  let seats =
    list.map([#(1, "Zed Qu"), #(2, "Ann Qu")], fn(player) {
      let #(number, character_name) = player
      let #(game, character) = new_player(started:, number:, character_name:)
      send_play(game:, character_id: character)
      let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
      assert joins_in(burst) == expected
        as "opcode.0x1bc: both bots are joined to every channel in the entry burst, one 0x1bc for each"
      // The client reports its zone once the terrain is loaded: the server joins the
      // channels again (the client forgets them while the world loads), and both stand
      // in zone 6009.
      let assert Ok(body) =
        terrain_loaded.encode(TerrainLoaded(world_zone_id: 6009))
      game_client.send_world(game:, message_id: 0x00F2, body:)
      let #(after, have) =
        game_client.read_until(game:, have:, found: fn(frames) {
          list.length(joins_in(frames)) >= list.length(expected)
        })
      assert joins_in(after) == expected
        as "the first 0xF2 of the stay joins the channels again"
      game_wire_support.Seat(game:, have:, zone_channel: 1)
    })
  let assert [speaker, reader] = seats
  game_client.send_line(
    game: speaker.game,
    channel_type: 11,
    channel_id: 1,
    text: "WTS",
    chat_message_id: 1,
  )
  let #(accept, _) =
    game_client.read_accepted(
      game: speaker.game,
      have: speaker.have,
      chat_message_id: 1,
    )
  assert accept.name == "Zed Qu"
    as "the speaker sees its own line by the accept"
  let #(heard, _) = wait_for_frame(seat: reader, message_id: 0x01C8)
  let assert Ok(line) = game_client.heard_line(frame: heard)
  assert line
    == game_client.HeardLine(
      channel_type: 11,
      channel_id: 1,
      sender: "Zed Qu",
      text: "WTS",
    )
    as "a Trade line of one player is read by the other, on Trade, with the speaker's name"
  list.each(seats, fn(seat) { game_client.close(game: seat.game) })
  login_support.stop(started)
}
