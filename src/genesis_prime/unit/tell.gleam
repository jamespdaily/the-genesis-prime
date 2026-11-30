//// The requests the unit tells the run of its map, each built from the unit's own state
//// (genesis_prime/unit/out `TellMap`): the news of its own unit for the map to relay, what its
//// cast lands on another player, and what it tells a creature. The map admits each by its own
//// checks, and relays it in the order this unit told it (genesis_prime/world_map/map).

import genesis_prime/connection/exchange as connection_exchange
import genesis_prime/map/message.{type Inbound, type Landing}
import genesis_prime/shared/unit_news
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// The tell of `news` about the unit's own unit, which the map relays to each player whose
/// relation with this one relays, in the map's order (genesis_prime/world_map/map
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
/// (genesis_prime/world_map/map `TellLanding`).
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
/// to the creature (genesis_prime/world_map/map `TellCreature`): a creature hears about a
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
