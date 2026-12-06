//// The tradeskills a character holds reach the quest turn-in's refusal of a fixed tradeskill
//// experience reward (`character_rule`, through `quest_turn_in`). The decision itself is
//// tested in `quest_turn_in_reward_test` with the book passed by hand; this file follows the
//// book from the character's state to both entries of the rule. Expected values come from
//// these places.
//// - `0x140557000`: the client refuses a fixed Quest2Reward row of type 4 when its list holds no
////   active entry of the tradeskill the row's TradeskillTier row names. The refusal is a turn-in
////   the server declines with one warning; the server's own completion of a quest no creature
////   receives (the client never sends 0x35D for it) leaves the quest Achieved.
//// - The committed rows: Quest2Reward 2471 is quest 5084's fixed type 4 row (TradeskillTier 1,
////   which names tradeskill 1) and 2486 its fixed item row. No creature receives quest 5084, so
////   the server completes it; the edit of Creature2 74812 (Dorian Walker) has him receive it for
////   the client's turn-in.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/list
import gleam/option.{None}
import gleam/string
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/quest_walker_support
import tools/owned_test

const quest_id = 5084

/// What the rule shows of the quest it took: the quest's stored state (2 is Achieved), the
/// kinds of the store's asks it made, and the warnings it logged.
type Result {
  Result(
    stored_state: Int,
    asked: List(character_ask.Kind),
    warnings: List(String),
  )
}

fn held(
  tradeskill_id tradeskill_id: Int,
  active active: Bool,
) -> List(store.HeldTradeskill) {
  [HeldTradeskill(tradeskill_id:, experience: 0, active:)]
}

/// A player with the quest Achieved on these tables, holding these tradeskills.
fn a_player_holding(
  tables tables: table_store.Tables,
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_in(tables:, level: 3, quests: [
      support.achieved(quest_id:),
    ])
  #(State(..player.character, tradeskills:), rules)
}

/// What the rule did with the client's 0x35D turn-in of the quest to Dorian Walker, who
/// receives it on these tables, for a player holding these tradeskills.
fn client_turn_in(
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> Result {
  use tables <- support.with_changes(changes: [support.receiving(quest_id)])
  let #(state, rules) = a_player_holding(tables:, tradeskills:)
  let facts =
    facts_support.at(
      picture: quest_walker_support.walker(
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    )
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: character_intent_support.turn_in_of(quest_id:),
        facts:,
      ),
    ])
  let #(after, outs) = after_drawing(state: after, rules:, outs:)
  result_of(state: after, outs:)
}

/// What the rule did with the server's completion of the quest, which no creature receives on
/// the committed rows, for a player holding these tradeskills.
fn server_completion(
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> Result {
  use tables <- support.with_changes(changes: [])
  let #(state, rules) = a_player_holding(tables:, tradeskills:)
  let #(after, outs) =
    driver.steps(
      state: State(..state, completing: [quest_id]),
      rules:,
      messages: [character_message.Completing(facts: facts_support.none())],
    )
  let #(after, outs) = after_drawing(state: after, rules:, outs:)
  result_of(state: after, outs:)
}

/// The values a turn-in's rewards need are drawn from the connection's stream: answer them
/// with zeros, as the rule's other tests do, when the rule asks.
fn after_drawing(
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> #(State, List(Out)) {
  case outs {
    [character_rule.Draw(count:)] ->
      driver.steps(state:, rules:, messages: [
        character_message.Drawn(
          entropy: list.fold(list.repeat(0, count), <<>>, fn(bytes, byte) {
            <<bytes:bits, byte>>
          }),
        ),
      ])
    _ -> #(state, outs)
  }
}

fn result_of(state state: State, outs outs: List(Out)) -> Result {
  Result(
    stored_state: quest_log.stored_state(log: state.quests, quest_id:),
    asked: list.filter_map(outs, fn(out) {
      case out {
        character_rule.Ask(kind:, ..) -> Ok(kind)
        _ -> Error(Nil)
      }
    }),
    warnings: driver.warnings(outs:),
  )
}

pub fn a_character_that_holds_the_tradeskill_is_not_refused_a_fixed_experience_turn_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let active_1 = held(tradeskill_id: 1, active: True)
  // The client's turn-in with no tradeskill: declined, nothing asked, the quest stays Achieved.
  let declined = client_turn_in(tradeskills: [])
  assert declined.asked == []
    as "a character with no tradeskill is refused: the store is not asked"
  assert declined.stored_state == 2 as "the quest stays Achieved"
  let assert [line] = declined.warnings as "the refusal is logged once"
  assert string.contains(line, "fixed tradeskill experience reward")
    as "the line names the reward"
  // The same message from a character holding tradeskill 1 active: the store is asked.
  let accepted = client_turn_in(tradeskills: active_1)
  assert list.length(accepted.asked) == 1
    as "a character holding the tier row's tradeskill is not refused: the store is asked to save"
  assert accepted.warnings
    == [
      "quest 5084 has a tradeskill reward the server does not give; the turn-in goes on without it",
    ]
    as "the tradeskill reward is left out with its line, and that is the only warning"
  // The server's completion of a quest no creature receives.
  let refused = server_completion(tradeskills: [])
  assert refused.asked == []
    as "the server's completion with no tradeskill asks nothing"
  assert refused.stored_state == 2
    as "the quest stays Achieved, as the client's check would leave it"
  let completed = server_completion(tradeskills: active_1)
  let assert [character_ask.TurningIn(seq: None, ..)] = completed.asked
    as "the server's completion for a character holding tradeskill 1 asks the store, as a turn-in does"
  Nil
}
