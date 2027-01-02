//// Which of the two Marcel Vinos of Malgrave a player is shown, in each state of quest 7176
//// (`genesis_prime/shared/creature/quest_stand`). Expected values come from these places.
//// - Creature2 34746 gives the quest; its `prerequisiteIdVisibility` 16476 passes while
////   quest 7176 is neither achieved (state 2) nor completed (state 3).
//// - Creature2 41904 receives it (`questIdReceive00`). Its row's Prerequisite 16469 asks
////   that quests 7173 to 7175 are not completed, which the quest needs completed, so the
////   server gives the creature the opposite of the giver's gate instead.
//// - That 41904 stays after the hand-in is a guess.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type PrerequisiteId, Creature2Id}
import genesis_prime/shared/creature/quest_stand
import genesis_prime/shared/quest/prerequisite.{Subject}
import gleam/list
import gleam/option.{Some}
import shared/quest/prerequisite_support
import support/character_tables
import support/quest_support
import tools/owned_test

const quest = 7176

const giver = 34_746

const receiver = 41_904

pub fn the_giver_and_marcel_vinos_never_stand_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let lookups = quest_stand.lookups(prerequisite.lookups_of(tables:))
  let assert Ok(row) = creature2.get(tables, Creature2Id(giver))
    as "the fixture holds the giver"
  let assert Ok(vinos_gate) = quest_stand.gate_of(creature_id: receiver)
    as "the server gives the receiver a gate"
  let loaded = fn(id: PrerequisiteId) {
    let assert Ok(gate) = prerequisite.load(id:, lookups:) as "the gate loads"
    gate
  }
  let giver_gate = loaded(creature2.prerequisite_id_visibility(row))
  let receiver_gate = loaded(vinos_gate)
  let active = fn(state) {
    quest_support.active(
      quest_id: quest,
      state:,
      placeholder: 0,
      tracked: False,
      done_mask: 0,
      progress: [0, 0],
    )
  }
  let states = [
    #("never taken", [], #(True, False)),
    #("accepted", [active(1)], #(True, False)),
    #("achieved", [active(2)], #(False, True)),
    #(
      "completed",
      [quest_support.completed(quest_id: quest, at: 0)],
      #(False, True),
    ),
    #(
      "botched",
      [quest_support.known(quest_id: quest, state: 4)],
      #(True, False),
    ),
    #(
      "ignored",
      [quest_support.known(quest_id: quest, state: 5)],
      #(True, False),
    ),
    #(
      "mentioned",
      [quest_support.known(quest_id: quest, state: 6)],
      #(True, False),
    ),
  ]
  list.each(states, fn(state) {
    let #(name, rows, expected) = state
    let subject =
      Subject(
        ..prerequisite_support.holding(held: [], second_unit: option.None),
        quests: Some(quest_support.view_of(rows:)),
      )
    let shown = fn(gate) {
      prerequisite.check_for_visibility(prerequisite: gate, subject:)
      == prerequisite.Passes
    }
    assert #(shown(giver_gate), shown(receiver_gate)) == expected as name
  })
}
