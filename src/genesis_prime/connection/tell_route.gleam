//// Which message a `Tell` effect's request becomes, for the process the directory
//// sends it to: a map's message, a connection's message, or the tell a relayed
//// landing is delivered as (genesis_prime/root/server holds the directory; the game's
//// connection host sends its map tells the same way).

import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore,
} as _
import genesis_prime/platform/step/step.{type Address, type Now}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/chat_tell.{type Tell as ChatTell}
import genesis_prime/shared/chat/who.{type WhoPlayer}
import genesis_prime/shared/friendship/friend_tell.{type Tell as FriendTell}
import genesis_prime/shared/group/group_tell.{type Tell as GroupTell}
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/trade/trade_tell
import genesis_prime/unit/exchange.{
  type Message, type PlayerTell, type Request, Answer, AskFriends, AskMap,
  AskMapRun, AskPresence, AskTrades, Change, Event, FoeAnswer, FoeStrike,
  ReadWho, SentByChat, SentByFriend, SentByGroupPeer, SentByGuildPeer,
  SentByTrader, Strike, TellChannels, TellChat, TellFriend, TellGroupPeer,
  TellGroups, TellGuildPeer, TellGuilds, TellMap, TellMove, TellTrader,
  TellTrades, TellUnit, TellWhoIndex,
}
import genesis_prime/unit/mail.{type Mail}
import genesis_prime/unit/message.{type HostTold}
import gleam/option.{type Option, None, Some}

/// What a request is to the routes that carry a `Tell` effect: a chat tell, the tell of a
/// connection to its own player's unit, a join asked of a map, or any other request. The one
/// place that lists every `Request` variant by hand, so a new variant is placed once.
pub type RequestKind {
  ChatTellKind(tell: ChatTell)
  FriendTellKind(tell: FriendTell)
  GroupPeerTellKind(tell: GroupTell)
  GroupsTellKind(message: groups_rule.Message)
  GuildsTellKind(message: guilds_rule.Message)
  ChannelsTellKind(message: channels_rule.Message)
  GuildPeerTellKind(tell: guild_tell.Tell)
  TradesTellKind(message: trades_rule.Message)
  TraderTellKind(tell: trade_tell.Tell)
  UnitTellKind(told: HostTold, stamp: Now)
  MapJoinKind(map: MapId, join: map_message.Message)
  WhoIndexTellKind(message: who_index.Message(WhoPlayer))
  WhoReadKind(
    asker: WhoPlayer,
    request: WhoRequest,
    conditions: List(List(who_index.Condition)),
  )
  OtherKind
}

/// The kind of a request.
pub fn kind_of(request request: Request) -> RequestKind {
  case request {
    AskGame(TellChat(tell:)) -> ChatTellKind(tell:)
    AskGame(TellFriend(tell:)) -> FriendTellKind(tell:)
    AskGame(TellGroupPeer(tell:)) -> GroupPeerTellKind(tell:)
    AskGame(TellGroups(message:)) -> GroupsTellKind(message:)
    AskGame(TellGuilds(message:)) -> GuildsTellKind(message:)
    AskGame(TellChannels(message:)) -> ChannelsTellKind(message:)
    AskGame(TellGuildPeer(tell:)) -> GuildPeerTellKind(tell:)
    AskGame(TellTrades(message:)) -> TradesTellKind(message:)
    AskGame(TellTrader(tell:)) -> TraderTellKind(tell:)
    AskGame(TellUnit(told:, stamp:, ..)) -> UnitTellKind(told:, stamp:)
    AskGame(TellWhoIndex(message:)) -> WhoIndexTellKind(message:)
    AskGame(ReadWho(asker:, request:, conditions:)) ->
      WhoReadKind(asker:, request:, conditions:)
    AskGame(AskMap(map:, message: map_message.Join(..) as join)) ->
      MapJoinKind(map:, join:)
    AskGame(AskMap(..))
    | AskGame(AskMapRun(..))
    | AskGame(exchange.AskRunning(..))
    | AskGame(AskPresence(..))
    | AskGame(AskFriends(..))
    | AskGame(AskTrades(..))
    | AskGame(exchange.AskGuilds(..))
    | AskGame(TellMap(..))
    | AskGame(TellMove(..))
    | AskStore(..)
    | AskHandOff(..)
    | AskSessions(..) -> OtherKind
  }
}

/// The message a connection takes a `Tell` effect's request as, told to the address `to`,
/// or `Error(Nil)` for a request that is no tell to a connection: an ask, a tell to a map, a
/// tell to a unit (`told_to_a_unit`), a move, which a unit tells a viewer's unit
/// itself, or a tell to the groups, guilds, channels or trades service.
pub fn told_to_a_connection(
  to _to: Address,
  request request: Request,
) -> Result(Message, Nil) {
  case kind_of(request:) {
    ChatTellKind(tell:) -> Ok(SentByChat(tell:))
    FriendTellKind(tell:) -> Ok(SentByFriend(tell:))
    GroupPeerTellKind(tell:) -> Ok(SentByGroupPeer(tell:))
    GuildPeerTellKind(tell:) -> Ok(SentByGuildPeer(tell:))
    GroupsTellKind(..)
    | GuildsTellKind(..)
    | ChannelsTellKind(..)
    | TradesTellKind(..)
    | TraderTellKind(..)
    | UnitTellKind(..)
    | MapJoinKind(..)
    | WhoIndexTellKind(..)
    | WhoReadKind(..)
    | OtherKind -> Error(Nil)
  }
}

/// The mail a connection's `Tell` of the request to a unit is, or `Error(Nil)` for any other
/// request: what its host tells its own player's unit, with the time of the input that made it,
/// or a trade tell to another player's unit, which carries no time of that input.
pub fn told_to_a_unit(
  request request: Request,
) -> Result(#(Mail, Option(Now)), Nil) {
  case kind_of(request:) {
    UnitTellKind(told:, stamp:) -> Ok(#(mail.FromHost(told:), Some(stamp)))
    TraderTellKind(tell:) -> Ok(#(mail.StaySent(SentByTrader(tell:)), None))
    ChatTellKind(..)
    | FriendTellKind(..)
    | GroupPeerTellKind(..)
    | GuildPeerTellKind(..)
    | GroupsTellKind(..)
    | GuildsTellKind(..)
    | ChannelsTellKind(..)
    | TradesTellKind(..)
    | MapJoinKind(..)
    | WhoIndexTellKind(..)
    | WhoReadKind(..)
    | OtherKind -> Error(Nil)
  }
}

/// The tell a landing is delivered to the told player's connection as, when the map relays
/// it (`Relayed(Landed)`).
pub fn player_tell_of(landing landing: map_message.Landing) -> PlayerTell {
  case landing {
    map_message.HealStrike(strike:) -> Strike(strike:)
    map_message.HealAnswer(answered:) -> Answer(answered:)
    map_message.ChangeStart(change:)
    | map_message.ChangeEnd(change:)
    | map_message.CastWent(change:) -> Change(change:)
    map_message.AllyEvent(event:) -> Event(event:)
    map_message.FoeStrike(tell:) -> FoeStrike(tell:)
    map_message.FoeAnswer(answered:) -> FoeAnswer(answered:)
  }
}
