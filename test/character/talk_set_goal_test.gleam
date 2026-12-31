//// A talk goal by creature set as the character's rule counts it
//// (`genesis_prime/character/quest/quest_step`): the rule passes the creature sets on to the
//// talk, so each member talked to fills one bit of the goal's checklist. Expected values come
//// from these places.
//// - Quest2 5853 slot 1 is QuestObjective 8895: type 18, TargetGroup 2787 (type 9, set word
////   25575), count 3. Its text names Creature2 34846, the Calmwater chanter.
//// - `0x140611680`: a checklist goal holds one bit for each counted unit, the unit's
////   checklist index, so three chanters of indexes 0 to 2 fill the bits 1, 2 and 4.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/message as character_message
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/creature/creature_set
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/quest_support
import support/vendor_support
import tools/owned_test

const quest = 5853

/// The picture's unit of each chanter, with the checklist index its spawn holds.
const chanters = [#(40, 0), #(41, 1), #(42, 2)]

/// The facts of a picture that shows the three chanters ahead of the player.
fn facts() {
  let assert Ok(shown.ShownCreature(..) as walker) =
    dict.get(
      vendor_support.picture_with_walker(gap: 2.0),
      vendor_support.walker_unit,
    )
    as "the walker stands in the picture"
  facts_support.at(
    picture: list.map(chanters, fn(chanter) {
      let #(unit, checklist_index) = chanter
      #(
        unit,
        shown.ShownCreature(
          ..walker,
          creature_id: Creature2Id(34_846),
          checklist_index:,
        ),
      )
    })
      |> dict.from_list,
    now_ms: 1000,
  )
}

/// The character after a press of talk on the unit.
fn talked(
  state state: character.State,
  rules rules: character_settings.Rules,
  unit unit: Int,
) -> character.State {
  let #(state, _) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.Interaction(
          asked: interaction.RequestAsked(request: InteractionRequest(
            unit_id: unit,
            kind: 37,
          )),
        ),
        facts: facts(),
      ),
    )
  state
}

pub fn three_talks_to_three_chanters_complete_the_goal_and_a_second_talk_to_one_adds_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // 8895 is closed until the slot before it, five of TargetGroup 2788, is done.
  let #(player, rules) =
    driver.a_player_in(tables: character_tables.shared(), level: 28, quests: [
      quest_support.active(
        quest_id: quest,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 0b1,
        progress: [0b11111, 0, 0],
      ),
    ])
  let rules =
    character_settings.Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        creature_sets: creature_set.Sets(
          by_creature: dict.from_list([#(34_846, 25_575)]),
        ),
      ),
    )

  // Slot 1 of the quest is 8895.
  let #(_, seen) =
    list.map_fold([40, 40, 41, 42], player.character, fn(state, unit) {
      let state = talked(state:, rules:, unit:)
      let assert [_, progress, _] =
        quest_support.progress_of(log: state.quests, quest_id: quest)
        as "quest 5853 has three objectives"
      #(state, progress)
    })

  assert seen == [1, 1, 3, 7]
    as "each chanter fills its own bit, and the second talk to the first adds nothing"
}
