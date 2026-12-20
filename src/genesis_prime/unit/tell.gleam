//// The requests the unit tells the run of its map, each built from the unit's own state
//// (genesis_prime/unit/out `TellMap`): the news of its own unit for the map to relay, what its
//// cast lands on another player, and what it tells a creature. The map admits each by its own
//// checks, and relays it in the order this unit told it (genesis_prime/map/map).

import genesis_prime/map/message.{type Inbound, type Landing} as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore,
} as connection_exchange
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{
  type Request, AskMap, AskMapRun, AskPresence, TellBroadcast, TellChat,
  TellClaimChair, TellCreature, TellFriend, TellLanding, TellLifeChanged,
  TellMove, TellMoved, TellReady, TellReleaseChair, TellReleased, TellSay,
  TellSnapshot, TellStealthChanged, TellUnit, TellVisibilityChanged,
}
import genesis_prime/unit/state as unit_state

/// The tell of `news` about the unit's own unit, which the map relays to each player whose
/// relation with this one relays, in the map's order (genesis_prime/map/map
/// `PlayerBroadcast`): the owner tells no viewer itself.
pub fn broadcast(
  entered entered: unit_state.State,
  news news: unit_news.News,
) -> Request {
  connection_exchange.AskGame(exchange.TellBroadcast(
    unit: entered.address,
    news: unit_news.PeerNews(unit_id: entered.unit_id, news:),
  ))
}

/// The tell of `landing` for the unit `to`: what the player's cast lands on that player, or its
/// answer to one. The map admits it by the kind's checks and relays it to `to`
/// (genesis_prime/map/map `TellLanding`).
pub fn landing(
  entered entered: unit_state.State,
  to to: UnitAddress,
  landing landing: Landing,
) -> Request {
  connection_exchange.AskGame(exchange.TellLanding(
    unit: entered.address,
    to:,
    landing:,
  ))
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
) -> Request {
  connection_exchange.AskGame(exchange.TellCreature(
    from: entered.address,
    unit_id:,
    life:,
    payload:,
  ))
}

/// The message a map takes a `Tell` effect's request as, or `Error(Nil)` for a request that is
/// no tell of a map: an ask, or a tell to a connection.
pub fn told_to_the_map(
  request request: Request,
) -> Result(map_message.Message, Nil) {
  case request {
    AskGame(TellMoved(unit:, place:, seq:)) ->
      Ok(map_message.Tells(map_message.Moved(unit:, place:, seq:)))
    AskGame(TellReady(unit:, seq:)) ->
      Ok(map_message.Tells(map_message.Ready(unit:, seq:)))
    AskGame(TellStealthChanged(unit:, stealthed:)) ->
      Ok(map_message.Tells(map_message.StealthChanged(unit:, stealthed:)))
    AskGame(TellVisibilityChanged(unit:, hidden:)) ->
      Ok(map_message.Tells(map_message.VisibilityChanged(unit:, hidden:)))
    AskGame(TellLifeChanged(unit:, alive:)) ->
      Ok(map_message.Tells(map_message.LifeChanged(unit:, alive:)))
    AskGame(TellReleased(unit_id:)) ->
      Ok(map_message.Tells(map_message.Released(unit_id:)))
    AskGame(TellClaimChair(unit:, chair_unit_id:)) ->
      Ok(map_message.Tells(map_message.ClaimChair(unit:, chair_unit_id:)))
    AskGame(TellReleaseChair(unit:, chair_unit_id:)) ->
      Ok(map_message.Tells(map_message.ReleaseChair(unit:, chair_unit_id:)))
    AskGame(TellCreature(from:, unit_id:, life:, payload:)) ->
      Ok(
        map_message.Tells(map_message.TellCreature(
          from:,
          unit_id:,
          life:,
          payload:,
        )),
      )
    AskGame(TellBroadcast(unit:, news:)) ->
      Ok(map_message.Tells(map_message.PlayerBroadcast(from: unit, news:)))
    AskGame(TellSnapshot(unit:, viewer:, generation:, burst:)) ->
      Ok(
        map_message.Tells(map_message.PlayerSnapshot(
          by: unit,
          viewer:,
          generation:,
          burst:,
        )),
      )
    AskGame(TellLanding(unit:, to:, landing:)) ->
      Ok(map_message.Tells(map_message.TellLanding(from: unit, to:, landing:)))
    AskGame(TellSay(unit:, said:)) ->
      Ok(map_message.Tells(map_message.Say(from: unit, said:)))
    AskGame(TellMove(..))
    | AskGame(TellChat(..))
    | AskGame(TellFriend(..))
    | AskGame(TellUnit(..))
    | AskStore(..)
    | AskHandOff(..)
    | AskSessions(..)
    | AskGame(AskMap(..))
    | AskGame(AskMapRun(..))
    | AskGame(AskPresence(..)) -> Error(Nil)
  }
}
