//// Chat on the whole server: say, yell, emote, whisper and zone lines reach the right
//// players, a target that camped or a connection that ends, and the bot numbering its chat
//// message ids.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/whisper_failed
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/socket/registry
import gleam/erlang/process
import gleam/list
import root/ask_support
import support/driven_time
import support/event_wait
import support/game_wire_support.{
  type Seat, Seat, new_player, read_settled, send_play, wait_for_frame,
}
import support/login_support
import tools/owned_test

/// Four players of four accounts enter one map, each reports the zone the
/// client's own terrain gives (0xF2 once, as the client does while the world
/// loads): the first three stand in zone 6009, the fourth in zone 648. The
/// zones are the planted WorldZone rows, whose top zones are 4961 and 35. Every
/// seat has read the other three players' units, so no player's entry is still
/// on its way to another seat. The server runs on the driven clock `time`.
fn four_players(
  time time: driven_time.Time,
) -> #(login_support.Started, List(Seat)) {
  let started = login_support.start(time:)
  let seats =
    list.map(
      [#(1, "Zed Qu"), #(2, "Ann Qu"), #(3, "Bob Qu"), #(4, "Cat Qu")],
      fn(player) {
        let #(number, character_name) = player
        let #(game, character) = new_player(started:, number:, character_name:)
        send_play(game:, character_id: character)
        let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
        let zone_channel = game_client.zone_channel_in(frames: burst)
        assert zone_channel == 1
          as "chat.zone_channel_id: the burst gives Zone the fixed id 1 in every seat"
        Seat(game:, have:, zone_channel:)
      },
    )
  #(started, list.map(seats, told_of_the_others))
}

/// Reads until the seat has been told of the three other players' units (0x262).
/// Each of their connections writes its own unit to this one after its own
/// burst, so no ping to this connection settles them: a pong comes after only
/// what this connection took before the ping.
fn told_of_the_others(seat: Seat) -> Seat {
  let seat = wait_for_frame(seat:, message_id: 0x0262).1
  let seat = wait_for_frame(seat:, message_id: 0x0262).1
  wait_for_frame(seat:, message_id: 0x0262).1
}

/// Sends the zone the client's terrain gives (0xF2) and settles the seat. The connection
/// hands 0xF2 to the unit's own process, which tells it the zone later, so a pong comes
/// before the player's zone is known and its channel joined; the quiet comes after.
fn reported(
  time time: driven_time.Time,
  seat seat: Seat,
  zone zone: Int,
) -> Seat {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: zone))
  game_client.send_world(game: seat.game, message_id: 0x00F2, body:)
  settled(time:, seat:).1
}

/// The frames the server wrote to the seat until nothing more can happen before the driven
/// clock moves.
fn settled(
  time time: driven_time.Time,
  seat seat: Seat,
) -> #(List(Frame), Seat) {
  let #(frames, have) = read_settled(time:, game: seat.game, have: seat.have)
  #(frames, Seat(..seat, have:))
}

fn seat_at(seats: List(Seat), index: Int) -> Seat {
  let assert Ok(seat) = list.first(list.drop(seats, index))
    as "the seat is at the table"
  seat
}

fn chat_lines(frames: List(Frame)) -> List(game_client.HeardLine) {
  list.filter_map(frames, fn(frame) { game_client.heard_line(frame:) })
}

/// Reads until the seat has been given `count` chat lines, and gives every
/// frame read. The map writes a say to a viewer's connection from its own
/// process, which no ping to that connection orders, so the wait is for the
/// lines themselves.
fn heard_lines(seat seat: Seat, count count: Int) -> #(List(Frame), Seat) {
  let #(frames, have) =
    game_client.read_until(game: seat.game, have: seat.have, found: fn(frames) {
      list.length(chat_lines(frames)) >= count
    })
  #(frames, Seat(..seat, have:))
}

// Whole server: the chat channels reach the right players across the registry, the map and the connections under a listener, which no layer below holds
pub fn say_yell_emote_whisper_and_zone_reach_the_right_players_on_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, seats) = four_players(time:)
  let speaker = seat_at(seats, 0)
  let neighbour = seat_at(seats, 1)
  let far = seat_at(seats, 2)
  let other_zone = seat_at(seats, 3)
  // Each client reports its zone, the third walks out of sight, which the
  // speaker learns by the unit's removal.
  let speaker = reported(time:, seat: speaker, zone: 6009)
  let neighbour = reported(time:, seat: neighbour, zone: 6009)
  let far = reported(time:, seat: far, zone: 6009)
  let other_zone = reported(time:, seat: other_zone, zone: 648)
  let away =
    game_client.moves_body(client_clock: 0, commands: [
      game_client.position_command(x: 5000.0, y: 0.0, z: 0.0),
    ])
  game_client.send_world(game: far.game, message_id: 0x0637, body: away)
  let #(_, speaker) = wait_for_frame(seat: speaker, message_id: 0x0355)
  let speaker = settled(time:, seat: speaker).1
  let neighbour = settled(time:, seat: neighbour).1
  let far = settled(time:, seat: far).1
  let other_zone = settled(time:, seat: other_zone).1

  // Say, yell and emote reach the player in sight and no one else.
  let speaker =
    list.fold(
      [#(4, "says"), #(5, "yells"), #(8, "emotes")],
      speaker,
      fn(speaker, line) {
        let #(channel_type, text) = line
        game_client.send_line(
          game: speaker.game,
          channel_type:,
          channel_id: 0,
          text:,
          chat_message_id: channel_type,
        )
        let #(accept, have) =
          game_client.read_accepted(
            game: speaker.game,
            have: speaker.have,
            chat_message_id: channel_type,
          )
        assert accept.name == "Zed Qu"
          as "the speaker sees its own line by the accept"
        Seat(..speaker, have:)
      },
    )
  let speaker = settled(time:, seat: speaker).1
  let #(heard, neighbour) = heard_lines(seat: neighbour, count: 3)
  assert chat_lines(heard)
    == [
      game_client.HeardLine(
        channel_type: 4,
        channel_id: 0,
        sender: "Zed Qu",
        text: "says",
      ),
      game_client.HeardLine(
        channel_type: 5,
        channel_id: 0,
        sender: "Zed Qu",
        text: "yells",
      ),
      game_client.HeardLine(
        channel_type: 8,
        channel_id: 0,
        sender: "Zed Qu",
        text: "emotes",
      ),
    ]
    as "the player in sight reads the say, the yell and the emote, each on its own channel (the server's choice)"
  let #(far_heard, far) = settled(time:, seat: far)
  assert chat_lines(far_heard) == []
    as "a player out of sight, under the same top zone, hears no say"
  let #(other_heard, other_zone) = heard_lines(seat: other_zone, count: 3)
  assert chat_lines(other_heard) == chat_lines(heard)
    as "a player in sight hears the say, the yell and the emote whatever top zone it stands under: say reaches the players who see the speaker"

  // A whisper reaches the character named, wherever it stands.
  game_client.whisper(
    game: speaker.game,
    target: "bOb qU",
    text: "psst",
    chat_message_id: 6,
  )
  let #(accept, speaker_have) =
    game_client.read_accepted(
      game: speaker.game,
      have: speaker.have,
      chat_message_id: 6,
    )
  let speaker = Seat(..speaker, have: speaker_have)
  assert accept.name == "Bob Qu"
    as "the speaker sees 'To Bob Qu', the target's own name, though it typed another case"
  let #(far_heard, far) = heard_lines(seat: far, count: 1)
  assert chat_lines(far_heard)
    == [
      game_client.HeardLine(
        channel_type: 6,
        channel_id: 0,
        sender: "Zed Qu",
        text: "psst",
      ),
    ]
    as "the target reads one whisper on (6, 0), though it is out of sight"
  game_client.whisper(
    game: speaker.game,
    target: "No One",
    text: "hello?",
    chat_message_id: 7,
  )
  let #(failed, speaker) = wait_for_frame(seat: speaker, message_id: 0x01D9)
  let assert Ok(failure) = whisper_failed.decode(failed.body)
  assert failure.target_name == bit_stream.utf16_units("No One")
    && failure.chat_message_id == 7

  // A zone line reaches every player under the speaker's top zone in its run,
  // in sight or not, and no one under another top zone.
  game_client.send_line(
    game: speaker.game,
    channel_type: 9,
    channel_id: speaker.zone_channel,
    text: "zone",
    chat_message_id: 8,
  )
  let #(_, speaker_have) =
    game_client.read_accepted(
      game: speaker.game,
      have: speaker.have,
      chat_message_id: 8,
    )
  let speaker = Seat(..speaker, have: speaker_have)
  let speaker = settled(time:, seat: speaker).1
  let #(neighbour_heard, _) = heard_lines(seat: neighbour, count: 1)
  let #(far_heard, _) = heard_lines(seat: far, count: 1)
  let zone_line = fn(frames) {
    list.filter(chat_lines(frames), fn(line) { line.channel_type == 9 })
  }
  let expected = [
    game_client.HeardLine(
      channel_type: 9,
      channel_id: speaker.zone_channel,
      sender: "Zed Qu",
      text: "zone",
    ),
  ]
  assert zone_line(neighbour_heard) == expected
    as "the player in sight under the same top zone hears the zone line (the server's choice)"
  assert zone_line(far_heard) == expected
    as "and so does the one out of sight: zone reach is the top zone, not sight"
  let #(other_heard, _) = settled(time:, seat: other_zone)
  assert zone_line(other_heard) == []
    as "a player under another top zone, though in sight, hears no zone line"
  list.each(seats, fn(seat) { game_client.close(game: seat.game) })
  login_support.stop(started)
}

// Whole server: the chat channels reach the right players across the registry, the map and the connections under a listener, which no layer below holds
pub fn a_member_whose_connection_crashes_leaves_its_groups_and_later_lines_reach_the_others_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, seats) = four_players(time:)
  let speaker = reported(time:, seat: seat_at(seats, 0), zone: 6009)
  let doomed = reported(time:, seat: seat_at(seats, 1), zone: 6009)
  assert doomed.zone_channel == speaker.zone_channel
    as "the member that will crash shares the speaker's zone channel"
  let survivor = reported(time:, seat: seat_at(seats, 2), zone: 6009)
  let speaker = settled(time:, seat: speaker).1
  let survivor = settled(time:, seat: survivor).1
  let assert Ok(pid) = registry.find_named(started.settings.registry, "ann qu")
    as "the member is in its name group"
  let gone = process.monitor(pid)
  process.kill(pid)
  let _reason =
    ask_support.ended(watched: gone, what: "the killed member to end")
  event_wait.until("the scope noticed the crash by itself", fn() {
    registry.find_named(started.settings.registry, "ann qu") == Error(Nil)
  })
  game_client.send_line(
    game: speaker.game,
    channel_type: 9,
    channel_id: speaker.zone_channel,
    text: "still here",
    chat_message_id: 1,
  )
  let #(_, _) =
    game_client.read_accepted(
      game: speaker.game,
      have: speaker.have,
      chat_message_id: 1,
    )
  // The speaker's accept is written before the line is told to the group, so
  // the survivor's line is waited for, not a pong after the accept.
  let #(heard, _) = wait_for_frame(seat: survivor, message_id: 0x01C8)
  let assert Ok(line) = game_client.heard_line(frame: heard)
  assert line.text == "still here"
    as "the design's failure table: a later line goes to the others, and the dead member is no longer in the group"
  list.each(seats, fn(seat) { game_client.close(game: seat.game) })
  login_support.stop(started)
}
