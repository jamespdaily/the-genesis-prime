//// A quest behind a tradeskill tier is offered once the character's book holds that tier.
//// Expected values come from these places.
//// - `0x14049f0f0` (prerequisite type 19): the condition compares the tier the player holds in the
////   TradeskillTier row's tradeskill with that row's tier, by the condition's comparison (1 is
////   equal, 4 is at least); a player with no active entry of the tradeskill holds tier 0.
//// - `0x1405e52f0` and `0x1405e4cd0`: the tier is counted from the entry's experience, as the
////   number of leading TradeskillTier rows whose required experience is at most it, so an entry
////   learned with no experience holds tier 1 and the experience of the tier 2 row holds tier 2.
//// - The Tradeskill table has a row for every tradeskill a TradeskillTier row names: with no row
////   the client stops at a 0x0860 and raises no event (`0x1405e52f0`).
//// The rows come from the client's whole tables: the first quest whose own Prerequisite row holds
//// one type 19 condition on a tier of a tradeskill that a trainer teaches, and whose giver the
//// tables name. The rows pick it, and the rule is then asserted to accept it when the character
//// holds the tier. No quest or tradeskill id is written here.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest as quest_rules
import genesis_prime/character/quest/quest_log
import genesis_prime/character/tradeskill/tradeskill_book.{Learned}
import genesis_prime/data/message/quest_accept
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  PrerequisiteId, TradeskillId, TradeskillTierId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/quest2
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/store/store.{HeldTradeskill}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/quest/prerequisite
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/client_tables
import support/facts_support
import support/quest_request_support
import support/quest_walker_support
import support/tradeskill_learn_support as learning
import tools/owned_test
import unitest

const equal = 1

const at_least = 4

/// A quest whose one condition compares a tier of a tradeskill, the creature that gives it, and
/// the experience that reaches the tier.
type Candidate {
  Candidate(
    quest_id: Int,
    creature_id: Int,
    tradeskill_id: Int,
    tier_experience: Int,
  )
}

/// The first creature (in id order) that gives each quest, by quest id.
fn givers(tables tables: table_store.Tables) -> Dict(Int, Int) {
  list.fold(creature2.all(tables), dict.new(), fn(found, creature) {
    list.fold(
      creature_quest.given_quest_ids(creature),
      found,
      fn(found, quest_id) {
        case quest_id == 0 || dict.has_key(found, quest_id) {
          True -> found
          False -> dict.insert(found, quest_id, creature2.id(creature).value)
        }
      },
    )
  })
}

/// The tradeskills the rule lets a character learn from an empty book.
fn trainable(tables tables: table_store.Tables) -> List(Int) {
  list.filter_map(tradeskill.all(tables), fn(row) {
    case
      tradeskill_book.learn(
        book: [],
        tables:,
        tradeskill_id: row.id,
        replaced_id: 0,
      )
    {
      Learned(..) -> Ok(row.id)
      _ -> Error(Nil)
    }
  })
}

/// The quests whose own Prerequisite row holds exactly one condition, a type 19 on a tier row of
/// this tier of a trainable tradeskill with one of these comparisons, that a creature gives and
/// whose `questPlayerFactionEnum` lets the player's faction take it.
fn behind_tier(
  tables tables: table_store.Tables,
  tier tier: Int,
  comparisons comparisons: List(Int),
) -> List(Candidate) {
  let givers = givers(tables:)
  let trainable = trainable(tables:)
  list.filter_map(quest2.all(tables), fn(target) {
    let quest_id = quest2.id(target).value
    use <- bool.guard(
      !list.contains(
        quest_rules.allowed_factions(quest: target),
        driver.player_faction,
      ),
      Error(Nil),
    )
    use row <- result.try(prerequisite_table.get(
      tables:,
      id: PrerequisiteId(target.prerequisite_id),
    ))
    use creature_id <- result.try(dict.get(givers, quest_id))
    case prerequisite.kept_conditions(row:) {
      [#(19, comparison, tier_id, _)] -> {
        use row <- result.try(tradeskill_tier.get(
          tables:,
          id: TradeskillTierId(tier_id),
        ))
        case
          row.tier == tier
          && list.contains(comparisons, comparison)
          && list.contains(trainable, row.trade_skill_id)
        {
          True ->
            Ok(Candidate(
              quest_id:,
              creature_id:,
              tradeskill_id: row.trade_skill_id,
              tier_experience: row.required_xp,
            ))
          False -> Error(Nil)
        }
      }
      _ -> Error(Nil)
    }
  })
}

/// The client's 0x35B accept of the quest from its giver, standing in reach, as the unit forwards
/// it: whether the character took it, and the warnings the step logged.
fn accepts(
  state state: State,
  rules rules: Rules,
  candidate candidate: Candidate,
) -> #(Bool, List(String)) {
  let facts =
    facts_support.at(
      picture: quest_walker_support.creature(
        creature_id: candidate.creature_id,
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
        intent: intent_character.Quest(asked: character_intent_support.quest(
          message_id: quest_accept.message_id,
          body: quest_request_support.accept_body(
            location: 300,
            bag_index: 4_294_967_295,
            quest_id: candidate.quest_id,
          ),
        )),
        facts:,
      ),
    ])
  #(
    quest_log.stored_state(log: after.quests, quest_id: candidate.quest_id) == 1,
    driver.warnings(outs),
  )
}

/// Whether the one warning of a refused accept is the client's check 12, the prerequisite.
fn refused_by_the_prerequisite(
  accepted accepted: #(Bool, List(String)),
) -> Bool {
  case accepted {
    #(False, [line]) -> string.contains(line, "refuses with code 12")
    _ -> False
  }
}

/// The character after a swap that drops `dropped`: it learns two other tradeskills, the second
/// in place of `dropped`. The book of `state` holds `dropped` as its one active entry.
fn after_a_swap_dropping(
  state state: State,
  rules rules: Rules,
  tables tables: table_store.Tables,
  dropped dropped: Int,
) -> State {
  let assert [other, third, ..] =
    list.filter(trainable(tables:), fn(id) { id != dropped })
    as "three tradeskills can be learned"
  let two = learning.learned(state:, rules:, learn_id: other, replaced_id: 0)
  learning.learned(state: two, rules:, learn_id: third, replaced_id: dropped)
}

pub fn a_quest_behind_a_tradeskill_tier_is_offered_once_the_character_holds_that_tier_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let named =
    list.unique(
      list.map(tradeskill_tier.all(tables), fn(row) { row.trade_skill_id }),
    )
  assert list.length(named) == 13
    as "the TradeskillTier table names 13 tradeskills"
  list.each(named, fn(id) {
    assert result.is_ok(tradeskill.get(tables:, id: TradeskillId(id)))
      as { "tradeskill " <> int.to_string(id) <> " has a Tradeskill row" }
  })
  let #(player, rules) = driver.a_player_in(tables:, level: 50, quests: [])
  let none = player.character
  // Tier 1: the first quest the tables put behind tier 1 of a tradeskill a trainer teaches, picked
  // by the rows alone, not by what the rule answers.
  let learned_for = fn(candidate: Candidate) {
    learning.learned(
      state: none,
      rules:,
      learn_id: candidate.tradeskill_id,
      replaced_id: 0,
    )
  }
  let assert [first, ..] =
    behind_tier(tables:, tier: 1, comparisons: [equal, at_least])
    as "the tables hold a quest behind tier 1 of a tradeskill a trainer teaches"
  assert refused_by_the_prerequisite(accepted: accepts(
    state: none,
    rules:,
    candidate: first,
  ))
    as "with no tradeskill the same quest is refused by check 12"
  assert accepts(state: learned_for(first), rules:, candidate: first)
    == #(True, [])
    as "after the learn, the tier 1 quest is offered"
  assert refused_by_the_prerequisite(accepted: accepts(
    state: after_a_swap_dropping(
      state: learned_for(first),
      rules:,
      tables:,
      dropped: first.tradeskill_id,
    ),
    rules:,
    candidate: first,
  ))
    as "after a swap that drops the tradeskill, the tier 1 quest is refused again"
  // Tier 2 with "at least": the first such quest by the rows. The experience of the tier 2 row
  // holds it, a learn alone does not.
  let held_at = fn(candidate: Candidate) {
    State(..none, tradeskills: [
      HeldTradeskill(
        tradeskill_id: candidate.tradeskill_id,
        experience: candidate.tier_experience,
        active: True,
      ),
    ])
  }
  let assert [second, ..] =
    behind_tier(tables:, tier: 2, comparisons: [at_least])
    as "the tables hold a quest behind tier 2 of a tradeskill a trainer teaches"
  assert refused_by_the_prerequisite(accepted: accepts(
    state: none,
    rules:,
    candidate: second,
  ))
    as "with no tradeskill the tier 2 quest is refused by check 12"
  assert refused_by_the_prerequisite(accepted: accepts(
    state: learning.learned(
      state: none,
      rules:,
      learn_id: second.tradeskill_id,
      replaced_id: 0,
    ),
    rules:,
    candidate: second,
  ))
    as "a learn with no experience holds tier 1, so the tier 2 quest is refused"
  assert accepts(state: held_at(second), rules:, candidate: second)
    == #(True, [])
    as "the experience of the tier 2 row holds tier 2: the quest is offered"
  assert refused_by_the_prerequisite(accepted: accepts(
    state: after_a_swap_dropping(
      state: held_at(second),
      rules:,
      tables:,
      dropped: second.tradeskill_id,
    ),
    rules:,
    candidate: second,
  ))
    as "after a swap that drops the tradeskill, the tier 2 quest is refused again"
}
