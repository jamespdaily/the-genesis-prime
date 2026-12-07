//// What the tests of the quest requests share: the asker, the player and the body of an
//// accept.

import genesis_prime/character/quest/quest.{type Asker, Asker}
import genesis_prime/character/reputation_standing
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/table/id.{RaceId}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/prerequisite.{Factions}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction
import shared/quest/prerequisite_support
import support/game_connection_support as connection_support
import support/quest_support

const exile = 167

/// A level 20 Exile of race 3, class 5 and path 1 whose log holds these rows.
pub fn asker(log log: List(QuestRow)) -> Asker {
  Asker(
    player: prerequisite_support.player(),
    factions: Factions(current: exile, base: exile),
    log: quest_support.log_of(rows: log),
    standings: reputation_standing.none(),
    checker: prerequisite_support.empty_checker(),
  )
}

/// The Exile of race 3 standing at the entry place.
pub fn standing() -> interaction_player.Player {
  interaction_player.Player(
    race_id: RaceId(3),
    faction: player_faction.Exile,
    place: connection_support.entry_place(),
    level: 1,
  )
}

/// The body of the client's accept of a quest from an item at a place.
pub fn accept_body(
  location location: Int,
  bag_index bag_index: Int,
  quest_id quest_id: Int,
) -> BitArray {
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location:, bag_index:),
      quest_id:,
    ))
    as "the request fits its fields"
  body
}
