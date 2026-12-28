//// What the tests of the quest requests share: the asker, the player, the body of an accept and
//// the accept of a quest from its giver as the unit forwards it.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest.{type Asker, Asker}
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reputation_standing
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/table/id.{RaceId}
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/prerequisite.{Factions}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_facts
import gleam/string
import shared/quest/prerequisite_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/game_connection_support as connection_support
import support/quest_support
import support/quest_walker_support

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

/// The client's 0x35B accept of the quest from the creature that gives it, standing in reach, as
/// the unit forwards it: the state after it and the outs of the step.
pub fn accepted_from(
  state state: State,
  rules rules: Rules,
  quest_id quest_id: Int,
  creature_id creature_id: Int,
) -> #(State, List(Out)) {
  let facts =
    facts_support.at(
      picture: quest_walker_support.creature(
        creature_id:,
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    )
  driver.steps(state:, rules:, messages: [accepting(quest_id:, facts:)])
}

/// The client's 0x35B accept of this quest with no item of its giver, as the unit forwards it
/// with `facts`.
pub fn accepting(
  quest_id quest_id: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.Quest(asked: character_intent_support.quest(
      message_id: quest_accept.message_id,
      body: accept_body(location: 300, bag_index: 4_294_967_295, quest_id:),
    )),
    facts:,
  )
}

/// `accepted_from` as the test of an accept reads it: whether the character took the quest, and
/// the warnings the step logged.
pub fn accepts(
  state state: State,
  rules rules: Rules,
  quest_id quest_id: Int,
  creature_id creature_id: Int,
) -> #(Bool, List(String)) {
  let #(after, outs) = accepted_from(state:, rules:, quest_id:, creature_id:)
  #(
    quest_log.stored_state(log: after.quests, quest_id:) == 1,
    driver.warnings(outs),
  )
}

/// Whether the one warning of a refused accept is the client's check 12, the prerequisite.
pub fn refused_by_the_prerequisite(
  accepted accepted: #(Bool, List(String)),
) -> Bool {
  case accepted {
    #(False, [line]) -> string.contains(line, "refuses with code 12")
    _ -> False
  }
}
