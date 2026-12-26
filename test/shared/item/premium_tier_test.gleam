//// The premium tier every message that carries one tells. The client's tier 1 is Signature
//// (`lua.AccountItemLib.GetPremiumTier.users`), the tier the server gives every account
//// (`reward_property.signature_tier`), so 0x97f, the player's 0x262 and each chat frame tell 1.

import genesis_prime/character/chat/chat
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/premium_tier.{PremiumTier}
import genesis_prime/link/character_select
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_frame
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/unit/player_unit
import gleam/list
import gleam/result
import support/character_support
import support/character_tables
import support/chat_support
import support/place_support
import support/unit_support
import tools/owned_test

/// The tier a 0x1c8 frame tells.
fn line_tier(frame: Frame) -> Int {
  let assert Ok(message) = chat_line.decode(frame.body) as "a 0x1c8"
  message.premium_tier
}

pub fn every_sender_tells_one_premium_tier_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x97f at character select.
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    character_select.listed(
      asking,
      [],
      filetime: 133_900_000_000_000_000,
      realm_id: 1,
      max_characters: 2,
      character_slots: 2,
      account_currencies: [],
      tables: character_tables.shared(),
    )
  let assert Ok(tier) =
    list.find_map(effects, fn(effect) {
      case effect {
        character_select.Send(frame:) if frame.message_id == 0x097F ->
          premium_tier.decode(frame.body) |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
    })
    as "0x97f is sent"
  assert tier == PremiumTier(tier: 1) as "0x97f"
  // 0x262 of a player's unit.
  let unit =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: character_support.character(1),
        place: place_support.live_character_place(),
        unit_id: 1,
        body: [],
      ),
      realm_id: 1,
    )
  assert unit.premium_tier == 1 as "0x262"
  // 0x1c2, the accept of the speaker's own line.
  let #(_, effects) =
    chat_support.send(
      chat: chat_support.a_chat(),
      type_id: 4,
      channel_id: 0,
      text: "Hello",
      message_id: 1,
    )
  assert chat_support.accepted(effects).premium_tier == 1 as "0x1c2"
  // 0x1c8, another player's line and the server's own.
  assert line_tier(chat_frame.line_frame(
      own_faction_id: 166,
      speaker: chat_support.speaker(),
      line: chat_tell.Line(
        channel_type: chat_channel.Say,
        channel_id: 0,
        text: bit_stream.utf16_units("Hello"),
        formats: [],
      ),
    ))
    == 1
    as "0x1c8 of a player's line"
  assert line_tier(chat.system_line_frame(text: "Hello")) == 1
    as "0x1c8 of a system line"
}
