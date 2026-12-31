//// What one game connection tells another about chat, with no answer awaited
//// (genesis_prime/platform/step/step `Tell`): a line to the members of a zone, a whisper's two
//// replies, and the notice of a mail saved for a player. Every send of chat between characters
//// is one of these, so two players who whisper each other at once never wait on each other. A line of local chat
//// (`Said`) is no tell between characters: the speaker tells it to its map, which
//// relays it to the players that see the speaker (genesis_prime/map/map `Say`).
//// The connection rule (genesis_prime/connection/connection) sends and takes them; the chat
//// feature (genesis_prime/character/chat/chat) decides what each does.
////
//// ```
//// speaker conn ── Said ──▶ map ── Relayed(viewer's stay, Said) ──▶ each viewer conn
//// speaker conn ── ZoneLine ─────────────▶ each member conn of ZoneChannel(run, top)
//// speaker conn ── Whisper ──────────────▶ the target's conn (CharacterNamed, through a watch)
//// sender conn  ── MailWaiting ──────────▶ the recipient's conn (CharacterNamed, through a watch)
//// target conn  ── Heard | NotHeard ─────▶ the speaker's conn (Connection)
//// ```

import genesis_prime/data/message/auction_item.{type AuctionItem}
import genesis_prime/data/message/chat_format.{type ChatFormat}
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/step/step.{type ConnectionId}
import genesis_prime/shared/chat/chat_channel.{type ChannelType}
import gleam/option.{type Option}

/// Who speaks, as a reader's 0x1c8 shows the speaker, and where: the run of the
/// map the speaker is in, so a reader in another run or map drops the line
/// (the unit id there may name another unit).
pub type Speaker {
  Speaker(
    realm_id: Int,
    character_id: Int,
    name: String,
    faction_id: Int,
    unit_id: Int,
    map: MapId,
    incarnation: Int,
    /// The speaker's own presence state, which marks the speaker's lines.
    presence: FriendshipPresence,
  )
}

/// The line an away or busy player answers a whisper with by itself: who it is from, as the
/// target speaks, the text in UTF-16 units and the channel the target was shown the whisper on,
/// which the answer takes too.
pub type AutoReply {
  AutoReply(speaker: Speaker, text: List(Int), channel_type: ChannelType)
}

/// A line as the speaker's client sent it and the rule accepted it: the channel
/// it was sent on, its text, in UTF-16 units as the client sent them, and its
/// formats unchanged (the server adds no format and refuses no line for its
/// words, `0x140c45f50`).
pub type Line {
  Line(
    channel_type: ChannelType,
    channel_id: Int,
    text: List(Int),
    formats: List(ChatFormat),
  )
}

/// A line of local chat, a Say, Yell or Emote, that the speaker's connection tells its map
/// for the players that see the speaker. The map relays it to each viewer for that viewer's
/// stay, so that a line queued across a re-entry of the same run is dropped by the stay
/// fence.
pub type Said {
  Said(speaker: Speaker, line: Line)
}

/// A tell from one game connection to another.
pub type Tell {
  /// A Zone line, to every member of the zone channel of the speaker's run and
  /// top zone `top_zone_id`. A member whose own run or top zone is another by
  /// now drops it, and so does the speaker's own connection.
  ZoneLine(speaker: Speaker, top_zone_id: Int, line: Line)
  /// A line on a realm-wide channel, to every member of the channel's
  /// `RealmChannel` group, in any map or run. The speaker's own connection drops
  /// it.
  RealmLine(speaker: Speaker, line: Line)
  /// A guild, officer or circle line, to every member of the `GuildChannel` group of the guild or
  /// circle, whose id is the line's channel id. The speaker's own connection drops it.
  GuildLine(speaker: Speaker, line: Line)
  /// A whisper, to the connection whose player is named: `whisper` is the
  /// speaker's own number of it, which the replies carry, and `from` the
  /// speaker's connection, which they go to.
  Whisper(whisper: Int, speaker: Speaker, from: ConnectionId, line: Line)
  /// The whisper reached the target's client: `name` is the target's own name,
  /// which the speaker's 0x1c2 shows, and `reply` what the target answered by itself.
  Heard(whisper: Int, name: String, reply: Option(AutoReply))
  /// The named connection holds no player in the world, or its player hides from the
  /// speaker (an ignore or invisible), so the whisper reached no one. The speaker cannot
  /// tell the two apart.
  NotHeard(whisper: Int)
  /// A mail was saved for the player named: the recipient's character lists its mail again
  /// (genesis_prime/character/mail/mail). It carries nothing, so the store is the one source of
  /// what a mail holds, and one that is lost or doubled changes nothing.
  MailWaiting
  /// Another player's order traded `filled` items of the player's waiting commodity order,
  /// which stands as `order`, its count 0 when the trade took it whole
  /// (genesis_prime/character/market/commodity).
  OrderFilled(order: CommodityOrder, filled: Int)
  /// What another player's bid or buyout does to an auction of the receiver's
  /// (genesis_prime/character/market/auction).
  Auctioned(push: AuctionPush, auction: AuctionItem)
}

/// What the receiver of an auction's tell learns of it.
pub type AuctionPush {
  /// Its auction has a higher bid.
  BidPosted
  /// Its bid is no longer the highest.
  Outbid
  /// Its auction is sold, or it has won one.
  Won
}
