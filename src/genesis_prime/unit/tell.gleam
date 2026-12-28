//// The requests the unit tells the run of its map, each built from the unit's own state
//// (genesis_prime/unit/out `TellMap`): the news of its own unit for the map to relay, what its
//// cast lands on another player, and what it tells a creature. The map admits each by its own
//// checks, and relays it in the order this unit told it (genesis_prime/map/map).

import genesis_prime/map/message.{type Inbound, type Landing} as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore,
} as _
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{
  type Request, AskFriends, AskMap, AskMapRun, AskPresence, AskRunning,
  AskTrades, ReadWho, TellChannels, TellChat, TellFriend, TellGroupPeer,
  TellGroups, TellGuildPeer, TellGuilds, TellMap, TellMove, TellTrader,
  TellTrades, TellUnit, TellWhoIndex,
}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// The tell of `news` about the unit's own unit, which the map relays to each player whose
/// relation with this one relays, in the map's order (genesis_prime/map/map
/// `PlayerBroadcast`): the owner tells no viewer itself.
pub fn broadcast(
  entered entered: unit_state.State,
  news news: unit_news.News,
) -> Out {
  to_the_map(told: map_message.PlayerBroadcast(
    from: entered.address,
    news: unit_news.PeerNews(unit_id: entered.unit_id, news:),
  ))
}

/// The tell of `news` about the unit `unit_id`, a bot of this player, which the map relays
/// as the player's own news and keeps the bot by (genesis_prime/map/map `OwnedNews`).
pub fn owned(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  news news: unit_news.News,
) -> Out {
  to_the_map(told: map_message.OwnedNews(
    from: entered.address,
    news: unit_news.PeerNews(unit_id:, news:),
  ))
}

/// The tell of `landing` for the unit `to`: what the player's cast lands on that player, or its
/// answer to one. The map admits it by the kind's checks and relays it to `to`
/// (genesis_prime/map/map `TellLanding`).
pub fn landing(
  entered entered: unit_state.State,
  to to: UnitAddress,
  landing landing: Landing,
) -> Out {
  to_the_map(told: map_message.TellLanding(from: entered.address, to:, landing:))
}

/// The tell of `payload` to the creature `unit_id` of life `life`, sent to the run of the
/// player's map with the unit address the player entered as, for the map to admit and pass on
/// to the creature (genesis_prime/map/map `TellCreature`): a creature hears about a
/// player from one sender in one order.
pub fn creature(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  life life: Int,
  payload payload: Inbound,
) -> Out {
  to_the_map(told: map_message.TellCreature(
    from: entered.address,
    unit_id:,
    life:,
    payload:,
  ))
}

/// What the unit does to tell the run of its map `told`: the one way a tell of the unit
/// becomes an `Out` (genesis_prime/unit/out `TellMap`), whatever the tell is.
pub fn to_the_map(told told: map_message.Told) -> Out {
  out.TellMap(request: AskGame(TellMap(told:)))
}

/// The tell a map takes a `Tell` effect's request as, or `Error(Nil)` for a request that is
/// no tell of a map: an ask, or a tell to a connection or a unit.
pub fn told_to_the_map(
  request request: Request,
) -> Result(map_message.Told, Nil) {
  case request {
    AskGame(TellMap(told:)) -> Ok(told)
    AskGame(TellMove(..))
    | AskGame(TellChat(..))
    | AskGame(TellFriend(..))
    | AskGame(TellGroups(..))
    | AskGame(TellGuilds(..))
    | AskGame(TellChannels(..))
    | AskGame(TellGroupPeer(..))
    | AskGame(TellGuildPeer(..))
    | AskGame(TellTrades(..))
    | AskGame(TellTrader(..))
    | AskGame(TellUnit(..))
    | AskGame(TellWhoIndex(..))
    | AskGame(ReadWho(..))
    | AskStore(..)
    | AskHandOff(..)
    | AskSessions(..)
    | AskGame(AskMap(..))
    | AskGame(AskMapRun(..))
    | AskGame(AskRunning(..))
    | AskGame(AskPresence(..))
    | AskGame(AskFriends(..))
    | AskGame(AskTrades(..))
    | AskGame(exchange.AskGuilds(..)) -> Error(Nil)
  }
}
