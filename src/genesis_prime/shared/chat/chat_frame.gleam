//// The 0x1c8 a line of another player is written as for the player's client: the one frame
//// the character's chat and the unit's relayed local line both write.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line.{ChatLine}
import genesis_prime/data/message/friendship_presence.{
  type FriendshipPresence, Available, Away, Busy, Invisible, Other,
}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/chat/chat_channel.{type ChannelType}
import genesis_prime/shared/chat/chat_tell.{
  type Line, type Said, type Speaker, Line,
}
import genesis_prime/shared/item/reward_property
import gleam/option.{type Option, None, Some}

/// 0x1c8 for a line of another player, as this player's client shows it: the
/// design's fields, with bCrossFaction 1 when the factions differ
/// (opcode.0x1c8, chat.cross_faction) and the speaker's state as its mark.
pub fn line_frame(
  own_faction_id own_faction_id: Int,
  speaker speaker: Speaker,
  line line: Line,
) -> Frame {
  frame_of(own_faction_id:, speaker:, line:, auto_response: 0)
}

/// The 0x1c8 of the line an away or busy player answered a whisper with by itself: a line on the
/// channel the whisper was shown on with the auto response bit, which the client's chat window
/// prefixes (opcode.0x1c8).
pub fn reply_frame(
  own_faction_id own_faction_id: Int,
  channel_type channel_type: ChannelType,
  speaker speaker: Speaker,
  text text: List(Int),
) -> Frame {
  frame_of(
    own_faction_id:,
    speaker:,
    line: Line(channel_type:, channel_id: 0, text:, formats: []),
    auto_response: 1,
  )
}

fn frame_of(
  own_faction_id own_faction_id: Int,
  speaker speaker: Speaker,
  line line: Line,
  auto_response auto_response: Int,
) -> Frame {
  let body =
    bit_stream.must(
      ChatLine(
        channel_type: chat_channel.id(line.channel_type),
        channel_id: line.channel_id,
        gm: 0,
        from_self: 0,
        auto_response:,
        sender_realm_id: speaker.realm_id,
        sender_character_id: speaker.character_id,
        sender_name: speaker.name,
        sender_realm_name: "",
        presence_state: mark(speaker.presence),
        text: line.text,
        formats: line.formats,
        cross_faction: case speaker.faction_id == own_faction_id {
          True -> 0
          False -> 1
        },
        field_14: 0,
        unit_id: speaker.unit_id,
        premium_tier: reward_property.signature_tier,
      ),
      chat_line.encode,
    )
  Frame(message_id: chat_line.message_id, body:)
}

/// The presence state a line is marked with: the client's chat window marks away and busy
/// alone, and an invisible speaker's line is written as an available one's.
fn mark(presence: FriendshipPresence) -> Int {
  case presence {
    Away | Busy -> friendship_presence.to_value(presence)
    Available | Invisible | Other(_) -> friendship_presence.to_value(Available)
  }
}

/// The 0x1c8 a line of local chat the map relayed is written as for the player in the world,
/// when the line is for this player's run, and none otherwise.
pub fn said_frame(
  own_faction_id own_faction_id: Int,
  map map: MapId,
  incarnation incarnation: Int,
  said said: Said,
) -> Option(Frame) {
  let chat_tell.Said(speaker:, line:) = said
  case speaker.map == map && speaker.incarnation == incarnation {
    True -> Some(line_frame(own_faction_id:, speaker:, line:))
    False -> None
  }
}
