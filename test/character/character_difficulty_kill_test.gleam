//// What the character's rule does with the kill of a creature for a type 46 objective, the
//// "kill a unit of this rank or higher" goal (`genesis_prime/character/character_rule`
//// `event_taken`, `objective.counts`). Expected values come from these places.
//// - `QuestObjectiveCountsUnit` (`0x140550c50`, case 0x2e) counts a unit whose disposition to
////   the player is Hostile and whose difficulty id is at least the objective's data
////   (`QuestObjective.type.46`).
//// - `GetUnitDispositionTo` (`0x14045a950`) reads a unit's faction level to the player's
////   faction (`GetFactionLevelTo`, `0x140787760`: a held standing, else the Faction2Relationship
////   row) and a unit with no faction is Neutral; levels 0 to 2 are Hostile (`0x140787830`).
//// - Creature2 23428 has Creature2Difficulty 6 and Creature2 9611 has 5. The player is
////   Dominion (Faction2 166), whose Faction2Relationship rows hold level 0 to Faction2 171
////   (685) and level 10 to Faction2 170 (770); Faction2 174 has no row.
//// - Objective 1890 (quest 1805, index 1) is edited into QuestObjective 18972 of quest 9940
////   "Prime Executioner": type 46, data 6, count 20, flags 1536, no reward pane. Flag 0x200
////   makes the progress the raw count.

import character/character_loot_support as loot
import genesis_prime/character/character.{State}
import genesis_prime/character/character_rule
import genesis_prime/character/reputation_standing
import genesis_prime/platform/store/store
import gleam/list
import support/character_rule_driver_support as driver
import support/message_support
import support/quest_support
import tools/owned_test

const prime_executioner = [
  #(1890, "type", 46),
  #(1890, "data", 6),
  #(1890, "count", 20),
  #(1890, "flags", 1536),
]

const prime_unit = 23_428

const lower_rank_unit = 9611

const dominion_enemy = 171

const dominion_friend = 170

const faction_with_no_row = 174

/// The frames of the objectives' progress and the quest's state the outs write.
fn quest_frames(outs outs: List(character_rule.Out)) -> List(#(Int, BitArray)) {
  loot.written(outs:)
  |> list.filter(fn(frame) { frame.message_id == 0x0361 })
  |> list.map(fn(frame) { #(frame.message_id, frame.body) })
}

pub fn a_kill_credit_reads_the_killed_creatures_rank_and_the_characters_standing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_objectives(edits: prime_executioner)
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 3, quests: [
      quest_support.accepted(quest_id: 1805, progress: [0, 0]),
    ])
  let killed = fn(character: character.State, creature: Int, faction: Int) -> List(
    #(Int, BitArray),
  ) {
    let #(_, outs) =
      driver.steps(state: character, rules:, messages: [
        driver.a_kill_of_a_unit_of(
          creature:,
          faction:,
          from: entered.unit.address,
        ),
      ])
    quest_frames(outs:)
  }
  let one_kill = [
    message_support.quest_progress_frame(quest: 1805, index: 1, progress: 1),
  ]
  let held = fn(faction2_id, value) {
    State(
      ..entered.character,
      standings: reputation_standing.from_held(held: [
        store.HeldReputation(faction2_id:, value:),
      ]),
    )
  }

  assert killed(entered.character, prime_unit, dominion_enemy) == one_kill
    as "a Prime unit of a faction the Dominion's Faction2Relationship row holds at level 0 (Hostile) counts for the type 46 objective of data 6"
  assert killed(entered.character, prime_unit, dominion_friend) == []
    as "a Prime unit of a faction held at level 10 (Friendly) counts nothing"
  assert killed(entered.character, prime_unit, faction_with_no_row) == []
    as "a Prime unit of a faction with no relationship row is not Hostile, so counts nothing"
  assert killed(entered.character, prime_unit, 0) == []
    as "a Prime unit with no faction is Neutral, so counts nothing"
  assert killed(entered.character, lower_rank_unit, dominion_enemy) == []
    as "a Hostile unit of difficulty 5 is below the objective's data 6, so counts nothing"
  assert killed(held(dominion_friend, -8000.0), prime_unit, dominion_friend)
    == one_kill
    as "a held standing of -8000 with a faction (a level at most 2) makes its Prime unit Hostile, though the relationship row says Friendly"
  assert killed(held(dominion_enemy, 32_000.0), prime_unit, dominion_enemy)
    == []
    as "a held standing of 32000 with a faction makes its Prime unit Friendly, though the relationship row says Hostile"
}
