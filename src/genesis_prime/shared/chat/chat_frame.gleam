//// The 0x1c8 a line of another player is written as for the player's client: the one frame
//// the character's chat and the unit's relayed local line both write.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line.{ChatLine}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell.{type Line, type Said, type Speaker}
import genesis_prime/shared/item/reward_property
import gleam/option.{type Option, None, Some}

/// 0x1c8 for a line of another player, as this player's client shows it: the
/// design's fields, with bCrossFaction 1 when the factions differ
/// (opcode.0x1c8, chat.cross_faction).
pub fn line_frame(
  own_faction_id own_faction_id: Int,
  speaker speaker: Speaker,
  line line: Line,
) -> Frame {
  let body =
    bit_stream.must(
      ChatLine(
        channel_type: chat_channel.id(line.channel_type),
        channel_id: line.channel_id,
        gm: 0,
        from_self: 0,
        auto_response: 0,
        sender_realm_id: speaker.realm_id,
        sender_character_id: speaker.character_id,
        sender_name: speaker.name,
        sender_realm_name: "",
        presence_state: 0,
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
