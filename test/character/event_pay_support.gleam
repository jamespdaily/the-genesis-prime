//// What the tests of a won event's pay share: a player of a level in the world, the message
//// that tells its character an event it was in ended, and the ask of the store its pay makes.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/table/id.{PublicEventId}
import genesis_prime/data/world/event_medal.{type Kind, type Tier, Reward}
import genesis_prime/platform/store/store
import genesis_prime/unit/state as unit_state
import gleam/option.{None}
import support/character_rule_driver_support.{type Player} as driver
import support/character_tables
import support/facts_support

/// The player of level `level`, with no quest and nothing owed.
pub fn a_player(level level: Int) -> #(Player, Rules) {
  driver.a_player_in(tables: character_tables.shared(), level:, quests: [])
}

/// The unit tells the character that event 262 ended.
pub fn ended(
  unit unit: unit_state.State,
  won won: Bool,
  kind kind: Kind,
  tier tier: Tier,
) -> character_message.Message {
  ended_in(event_id: 262, unit:, won:, kind:, tier:)
}

/// The unit tells the character that the event `event_id` ended.
pub fn ended_in(
  event_id event_id: Int,
  unit unit: unit_state.State,
  won won: Bool,
  kind kind: Kind,
  tier tier: Tier,
) -> character_message.Message {
  character_message.Event(
    from: unit.address,
    facts: facts_support.none(),
    event: character_message.EventEnded(
      event_id: PublicEventId(event_id),
      won:,
      reward: Reward(kind:, tier:),
    ),
  )
}

/// The end of an input that has something to complete.
pub fn completing() -> character_message.Message {
  character_message.Completing(facts: facts_support.none())
}

/// The one request of the store among the outs.
pub fn asked(outs outs: List(Out)) -> store.ItemsRequest {
  let assert [
    Ask(
      request: store.Items(request),
      kind: character_ask.TurningIn(seq: None, ..),
    ),
  ] = outs
    as "a pay asks the store once, for no intent of the client's"
  request
}

/// The pay of one won event, from the event's end to the ask of the store.
pub fn paid(
  state state: State,
  rules rules: Rules,
  unit unit: unit_state.State,
  kind kind: Kind,
  tier tier: Tier,
) -> #(State, store.ItemsRequest) {
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      ended(unit:, won: True, kind:, tier:),
      completing(),
    ])
  #(state, asked(outs:))
}
