//// The type 17 (visit a zone) objective of every quest slot of the client's tables, settled
//// with the zone it names (`genesis_prime/character/quest/objective`). Expected values come
//// from these places.
//// - `QuestObjective.type.17`, `Prerequisite.prerequisiteTypeId.26` (`0x1403c92e0`): the
////   data of a visit is a WorldZone id, and a zone matches when it is the player's zone or
////   one of its parents (`top_zone.chain_or_zone`, from WorldZone `parentZoneId`). Fairly
////   sure; gap: credit for standing in an inner area of the zone was not seen on the
////   original server.
//// - `QuestObjective.type.4.progress` (`0x1406115a0`): a visit is done when its value is at
////   least its count, so a count of 0 is done at value 0 wherever the player stands.
//// - `Quest2` slots `objective0`, `objective01` to `objective05`: a quest's objectives in
////   slot order, an empty slot (0) left out, which is the objective index
////   (`quest_row.objective_ids`).
//// - Measured with `table_rows QuestObjective type=17` and `Quest2`: 199 rows of type 17,
////   198 in a Quest2 slot (183 quests; row 6389, data 967, is in none). Row 6375 (quest
////   4647) has data 0 and count 0; the other 198 have count 1.

import genesis_prime/character/quest/objective as rule
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{QuestObjectiveId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/platform/store/store
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/list
import gleam/option.{None}
import gleam/set
import shared/creature/spawn_support
import support/client_tables
import support/place_support
import support/quest_support
import tools/owned_test
import unitest

/// A quest slot that holds a type 17 objective: the quest, the objective's index in the
/// quest and its row.
type Slot {
  Slot(quest_id: Int, index: Int, row: quest_objective.QuestObjective)
}

/// What one settle of a slot's quest left: whether the slot's objective is done, the
/// quest's stored state and the effects the settle gave.
type Visit {
  Visit(done: Bool, state: Int, effects: List(rule.Effect))
}

/// The state a quest whose objectives are all done is stored as: Achieved (lua QuestState 2).
const achieved = 2

/// The type 17 objectives of the quests' slots, read from the rows of Quest2 and
/// QuestObjective, never from the server's reading of the quest.
fn type_17_slots(tables tables: table_store.Tables) -> List(Slot) {
  list.flat_map(quest2.all(tables), fn(quest) {
    quest_row.objective_ids(quest:)
    |> list.index_map(fn(objective_id, index) {
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
        as "a slot of a quest names a QuestObjective row"
      Slot(quest_id: quest.id, index:, row:)
    })
    |> list.filter(fn(slot) { slot.row.type_ == 17 })
  })
}

/// The stacks the player holds so that every collect objective of the quest but the
/// slot's is at its count, for the settle counts those from the items held: none of
/// them is a visit, so the walk would otherwise lose them.
fn held_for(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  except index: Int,
) -> List(store.HeldItem) {
  list.index_map(quest.objectives, fn(objective, at) { #(at, objective) })
  |> list.filter_map(fn(pair) {
    let #(at, objective) = pair
    case at == index, rule.held_item(tables:, objective:) {
      False, Ok(item2_id) ->
        Ok(store.HeldItem(
          item_guid: at + 1,
          item2_id:,
          location: 0,
          bag_index: at,
          stack_count: objective.count,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
          ),
        ))
      _, _ -> Error(Nil)
    }
  })
}

/// The quest of the slot accepted with every other objective done and the slot's open,
/// settled for a player standing in these zones.
fn visit(
  tables tables: table_store.Tables,
  slot slot: Slot,
  zones zones: List(Int),
) -> Visit {
  let assert Ok(quest) = quest_row.quest_of(tables:, id: slot.quest_id)
    as "the tables hold the quest of the slot"
  let others =
    list.index_map(quest.objectives, fn(_, index) { index })
    |> list.filter(fn(index) { index != slot.index })
  let log = quest_support.logged(tables:, quest_id: slot.quest_id, done: others)
  let advanced =
    rule.settle(
      log:,
      tables:,
      items: held_for(tables:, quest:, except: slot.index),
      zones:,
      place: place_support.live_character_place(),
      standing: fn() { [] },
      now_ms: 0,
      numbers: spawn_support.numbers,
      arrival_objectives: set.new(),
      held_objectives: set.new(),
      unix_ms: 0,
      scripts: rule.no_rows(),
    )
  Visit(
    done: quest_view.objective_done(
      view: quest_log.view(log: advanced.log),
      quest:,
      index: slot.index,
    ),
    state: quest_log.stored_state(log: advanced.log, quest_id: slot.quest_id),
    effects: advanced.effects,
  )
}

pub fn every_type_17_objective_of_a_quest_is_done_by_standing_in_the_zone_it_names_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let slots = type_17_slots(tables:)
  assert list.length(slots) == 198 as "198 quest slots hold a type 17 objective"
  assert list.length(list.unique(list.map(slots, fn(slot) { slot.quest_id })))
    == 183
    as "the 198 slots are in 183 quests"
  let counted_anywhere =
    list.filter(slots, fn(slot) { slot.row.count == 0 })
    |> list.map(fn(slot) { slot.row.id })
  assert counted_anywhere == [6375]
    as "row 6375 is the only slot with a count of 0, which is done wherever the player stands"

  // The zone a player stands in: the chain of a zone, and none for data 0, which names no
  // zone.
  let chain = fn(zone) {
    case zone {
      0 -> []
      _ -> top_zone.chain_or_zone(tables:, world_zone_id: zone)
    }
  }
  let named_zones =
    list.map(slots, fn(slot) { slot.row.data })
    |> list.filter(fn(zone) { zone != 0 })
    |> list.unique

  let undone =
    list.filter(slots, fn(slot) {
      let visited = visit(tables:, slot:, zones: chain(slot.row.data))
      !{ visited.done && visited.state == achieved }
    })
    |> list.map(fn(slot) { #(slot.quest_id, slot.row.id) })
  assert undone == []
    as "standing in the zone a type 17 slot names (none for data 0) completes it and its quest; these (quest, objective) pairs do not"

  // Standing in the zone of another slot whose chain does not hold this slot's zone.
  let wrong_elsewhere =
    list.filter(slots, fn(slot) {
      let assert Ok(elsewhere) =
        list.find(named_zones, fn(zone) {
          !list.contains(chain(zone), slot.row.data)
        })
        as "some other slot names a zone whose chain does not hold this slot's zone"
      let visited = visit(tables:, slot:, zones: chain(elsewhere))
      case slot.row.count == 0 {
        True -> !{ visited.done && visited.state == achieved }
        False -> visited.done || visited.effects != []
      }
    })
    |> list.map(fn(slot) { #(slot.quest_id, slot.row.id) })
  assert wrong_elsewhere == []
    as "in a zone outside its chain a slot of count 1 stays open with nothing sent and row 6375 is done; these (quest, objective) pairs are not"
}
