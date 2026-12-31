//// Who receives a quest at its receiver circle, and which of them a player sees at the turn-in:
//// what `genesis_prime/map/objective_spawn` chooses a receiver stand from.
////
////   Creature2 `questIdReceive` -> `receivers_by_quest` -> `quests_with_receivers` -> `Receiving`
////     `hidden_receivers` -> `hides_in` -> `shown_receivers` -> `receiving_fewest`

import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{PrerequisiteId, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/world_location2.{type WorldLocation2}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/quest/prerequisite
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/set.{type Set}

/// A quest a creature receives whose `WorldLocation2IdReceiver` has a WorldLocation2 row, with
/// that circle and the creatures that receive it.
pub type Receiving =
  #(Quest2, WorldLocation2, List(Creature2))

/// Every `Receiving`, `receivers` being the creatures that receive each quest
/// (`receivers_by_quest`). A placement reads it once and hands it down, since it takes a walk of
/// every creature.
pub fn quests_with_receivers(
  tables tables: table_store.Tables,
  receivers receivers: Dict(Int, List(Creature2)),
) -> List(Receiving) {
  quest2.all(tables)
  |> list.filter_map(fn(quest) {
    use circle <- result.try(world_location2.get(
      tables:,
      id: WorldLocation2Id(quest.world_location2_id_receiver),
    ))
    use candidates <- result.map(dict.get(receivers, quest.id))
    #(quest, circle, candidates)
  })
}

/// The candidates `hides` does not hide from the player handing the quest in; all of them when
/// it hides every one, since none is then a better choice than another.
pub fn shown_receivers(
  quest_id quest_id: Int,
  candidates candidates: List(Creature2),
  hides hides: Hides,
) -> List(Creature2) {
  case list.filter(candidates, fn(one) { !hides(quest_id, one) }) {
    [] -> candidates
    shown -> shown
  }
}

/// Whether the player handing the quest of this Quest2 id in cannot see the creature.
pub type Hides =
  fn(Int, Creature2) -> Bool

/// The `Hides` under which every creature is seen, as the ranks are dealt (`objective_spawn`).
pub fn hides_none(_quest_id: Int, _creature: Creature2) -> Bool {
  False
}

/// The (Quest2 id, Creature2 id) of each receiver a player cannot see at the turn-in: its
/// visibility prerequisite fails when only the quest's being achieved is known
/// (`prerequisite.of_achieved_quest`), so a condition the check cannot read, or one that names
/// another quest, hides nothing.
pub fn hidden_receivers(
  tables tables: table_store.Tables,
  receiving receiving: List(Receiving),
) -> Set(#(Int, Int)) {
  let lookups = prerequisite.lookups_of(tables:)
  list.flat_map(receiving, fn(entry) {
    let #(quest, _, candidates) = entry
    let quest_id = quest.id
    let subject = prerequisite.of_achieved_quest(quest_id:)
    list.filter_map(candidates, fn(creature) {
      use <- bool.guard(
        when: creature.prerequisite_id_visibility == 0,
        return: Error(Nil),
      )
      let id = PrerequisiteId(creature.prerequisite_id_visibility)
      let fails = case prerequisite.load(id:, lookups:) {
        Ok(found) ->
          prerequisite.check_for_visibility(prerequisite: found, subject:)
          == prerequisite.Fails
        // The client fails an id with no row (0x1404a1ca0); any other row the server
        // cannot load is unread, and hides nothing.
        Error(error) -> error == prerequisite.NoPrerequisiteRow(id:)
      }
      case fails {
        True -> Ok(#(quest_id, creature.id))
        False -> Error(Nil)
      }
    })
  })
  |> set.from_list
}

/// `hidden_receivers` as the `Hides` the pairs ask.
pub fn hides_in(hidden hidden: Set(#(Int, Int))) -> Hides {
  fn(quest_id, creature: Creature2) {
    set.contains(hidden, #(quest_id, creature.id))
  }
}

/// The creatures that receive each quest (Creature2 `questIdReceive00` to 24), by quest id.
pub fn receivers_by_quest(
  tables tables: table_store.Tables,
) -> Dict(Int, List(Creature2)) {
  creature_quest.creatures_by_quest(
    creatures: creature2.all(tables),
    listed: creature_quest.distinct_received_quest_ids,
    held: fn(creature) { creature },
  )
}

/// The candidate that receives the fewest quests, the lowest id on a tie.
pub fn receiving_fewest(
  candidates candidates: List(Creature2),
) -> Result(Creature2, Nil) {
  let received = fn(creature) {
    list.length(creature_quest.distinct_received_quest_ids(creature))
  }
  candidates
  |> list.sort(fn(a, b) {
    int.compare(received(a), received(b))
    |> order.break_tie(int.compare(a.id, b.id))
  })
  |> list.first
}
