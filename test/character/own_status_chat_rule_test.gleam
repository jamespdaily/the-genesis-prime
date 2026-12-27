//// The player's presence on its chat lines and the automatic reply to a whisper, through the
//// chat rule and the character's rule. Expected values come from these places.
//// - `opcode.0x1c8`: a line's presence state is the speaker's and its auto response bit marks a
////   line the client prefixes as one; `opcode.0x1c2`: the speaker's answer to its own line.
//// - The chat window's marks: `<afk>` for a state of 1, `<dnd>` for 2, none for 3, which the
////   server writes as 0 (a marked reading of the client's ChatLog.lua).
//// - The automatic reply travels back with the answer to the whisper and nothing answers it, so
////   two busy players cannot answer each other without end (the server's choice). A sender the
////   target ignores gets none (a marked guess).

import genesis_prime/character/character
import genesis_prime/character/character_rule.{type Out}
import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/own_status
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/friendship_presence.{
  type FriendshipPresence, Available, Away, Busy, Invisible,
}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_frame
import genesis_prime/shared/chat/chat_tell.{
  type Speaker, AutoReply, Line, Speaker,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_rule_driver_support as driver
import support/chat_support
import support/friendship_support
import support/own_status_support as support
import tools/owned_test

/// The character that whispers.
fn sender() -> Speaker {
  Speaker(..chat_support.speaker(), character_id: 9, name: "Zed Other")
}

fn whisper(text: String) -> chat_tell.Tell {
  chat_tell.Whisper(
    whisper: 1,
    speaker: sender(),
    from: ConnectionId(8),
    line: Line(
      channel_type: chat_channel.Whisper,
      channel_id: 0,
      text: bit_stream.utf16_units(text),
      formats: [],
    ),
  )
}

/// The tells to other connections among the outs.
fn tells(outs: List(Out)) -> List(chat_tell.Tell) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.Chatted(effect: chat.Tell(tell:, ..)) -> Ok(tell)
      _ -> Error(Nil)
    }
  })
}

/// A character in the world with this presence, both replies typed.
fn target(presence: FriendshipPresence) -> #(character.State, _) {
  let #(state, rules, _) = driver.a_chatter()
  #(support.holding(state:, now: presence, stored: support.social()), rules)
}

/// What the target answers the whisper with by itself.
fn replied(
  state: character.State,
  rules: character_rule.Rules,
  tell: chat_tell.Tell,
) -> Option(chat_tell.AutoReply) {
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [character_message.Told(tell:)])
  let assert [chat_tell.Heard(whisper: 1, name: "Ab Cd", reply:)] = tells(outs)
    as "the whisper is heard once"
  reply
}

pub fn an_away_or_busy_player_answers_a_whisper_by_itself_test() -> Nil {
  use <- owned_test.run(10_000)
  let text_of = fn(reply: Option(chat_tell.AutoReply)) {
    option.map(reply, fn(reply) { reply.text })
  }
  [
    #("away", Away, "Hi", Some("Away")),
    #("busy", Busy, "Hi", Some("Later")),
    #("available", Available, "Hi", None),
    #("invisible", Invisible, "Hi", None),
    #("an empty whisper", Busy, "", None),
  ]
  |> list.each(fn(row) {
    let #(what, presence, text, expected) = row
    let #(state, rules) = target(presence)
    let reply = replied(state, rules, whisper(text))
    assert text_of(reply) == option.map(expected, bit_stream.utf16_units)
      as what
    case reply {
      Some(AutoReply(speaker:, ..)) -> {
        assert speaker.name == "Ab Cd" && speaker.presence == presence as what
      }
      None -> Nil
    }
  })

  // No text held, as after replies the server refused: no reply, and the mark stays.
  let #(state, rules) = target(Busy)
  let silent =
    character.State(
      ..state,
      status: own_status.State(..state.status, busy_reply: None),
    )
  assert replied(silent, rules, whisper("Hi")) == None

  // A sender the target ignores gets none.
  let ignoring =
    friendship_support.holding(state:, entries: [
      friendship_support.entry(id: 1, other: 9, number: 1, note: ""),
    ])
  assert replied(ignoring, rules, whisper("Hi")) == None

  // The whisperer writes its own 0x1c2 and then the reply as a 0x1c8 on the whisper channel
  // with the auto response bit, and tells nobody, though it is busy itself.
  let #(state, rules) = target(Busy)
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      driver.whispered_by_the_player("Cd Ef"),
    ])
  let reply =
    AutoReply(
      speaker: Speaker(..sender(), name: "Cd Ef", presence: Away),
      text: bit_stream.utf16_units("Gone"),
    )
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Told(tell: chat_tell.Heard(
        whisper: 1,
        name: "Cd Ef",
        reply: Some(reply),
      )),
    ])
  assert tells(outs) == []
  let assert [accepted, line] = driver.link_frames(outs:)
  assert accepted.message_id == chat_line_accepted.message_id
  assert line.message_id == chat_line.message_id
  let assert Ok(line) = chat_line.decode(line.body)
  assert line.channel_type == chat_channel.id(chat_channel.Whisper)
    && line.auto_response == 1
    && line.presence_state == 1
    && line.sender_name == "Cd Ef"
    && line.text == bit_stream.utf16_units("Gone")
}

/// The speakers of the lines a chat of this speaker sends on say, the zone, the guild and a
/// custom channel.
fn spoken(chat: chat.Chat) -> List(#(String, Speaker)) {
  let #(_, said) =
    chat_support.send(
      chat:,
      type_id: chat_channel.id(chat_channel.Say),
      channel_id: 0,
      text: "Hi",
      message_id: 1,
    )
  let #(_, zone) =
    chat_support.send(
      chat:,
      type_id: chat_channel.id(chat_channel.Zone),
      channel_id: 1,
      text: "Hi",
      message_id: 2,
    )
  let held = fn(channel_type) {
    chat.ChannelLine(
      chat_message_id: 3,
      items: [],
      line: Line(channel_type:, channel_id: 5, text: [72], formats: []),
    )
  }
  let guild =
    chat.guild_answered(chat:, line: held(chat_channel.Guild), verdict: Ok(Nil))
  let custom =
    chat.custom_answered(
      chat:,
      line: held(chat_channel.Custom),
      verdict: Ok(Nil),
    )
  let assert [said] = chat_support.said_to_the_map(said)
  let assert [#(_, chat_tell.ZoneLine(speaker: zone, ..))] =
    chat_support.tells_of(zone)
  let assert [#(_, chat_tell.GuildLine(speaker: guild, ..))] =
    chat_support.tells_of(guild)
  let assert [#(_, chat_tell.RealmLine(speaker: custom, ..))] =
    chat_support.tells_of(custom)
  [
    #("say", said.speaker),
    #("zone", zone),
    #("guild", guild),
    #("custom", custom),
  ]
}

/// The presence state of the 0x1c8 a reader is written for a line of this speaker.
fn mark(speaker: Speaker) -> Int {
  let frame =
    chat_frame.line_frame(
      own_faction_id: speaker.faction_id,
      speaker:,
      line: Line(
        channel_type: chat_channel.Say,
        channel_id: 0,
        text: [72],
        formats: [],
      ),
    )
  let assert Ok(line) = chat_line.decode(frame.body)
  assert line.auto_response == 0
  line.presence_state
}

pub fn a_line_carries_the_speakers_mark_test() -> Nil {
  use <- owned_test.run(10_000)
  [#(Away, 1), #(Busy, 2), #(Invisible, 0), #(Available, 0)]
  |> list.each(fn(row) {
    let #(presence, number) = row
    // A chat made for a player who holds the state, and one whose state changes.
    let joined =
      chat_support.entered(
        speaker: Speaker(..chat_support.speaker(), presence:),
        world_zone_id: chat_support.zone_6009,
      ).0
    let changed = chat.presence_set(chat: chat_support.in_zone(), presence:)
    list.each(list.append(spoken(joined), spoken(changed)), fn(line) {
      let #(channel, speaker) = line
      assert mark(speaker) == number as channel
    })
  })
}
