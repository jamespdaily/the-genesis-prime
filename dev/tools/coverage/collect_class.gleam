//// The collect objectives of the client's quests (quest objective type 4), by where their item
//// comes from. Each objective a Quest2 slot names is placed in the first class that fits.
////
//// ```
//// objective ─▶ a creature row links it         ─▶ Linked   (the server gives the item on a use)
////           ─▶ its item has no Item2 row       ─▶ NoItemRow
////           ─▶ its reward pane lists creatures ─▶ Pane     (the server gives the item on a kill)
////           ─▶ its item is a harvest node's    ─▶ Harvest
////           ─▶ its item is a salvage result    ─▶ Salvage
////           ─▶ another quest's fixed reward    ─▶ QuestReward
////           ─▶ its item is in a retail record  ─▶ RetailRecord
////           ─▶ it has a marker circle          ─▶ Marked
////           ─▶ otherwise                       ─▶ NoSource
//// ```
////
//// - **Linked and Pane are the classes the server builds** (`collect_source`): the measure
////   asks `collect_source.source_of`, so it cannot disagree with the rule.
//// - **Harvest is built by the gather**: a Mining, Survivalist or Relic Hunter node gives its
////   materials to the satchel, which a collect objective counts. No node gives Iron Chunk
////   12542, the older id.
//// - **Salvage is built by the salvage of a quest item** (`salvage_yield.quest_yield`).
//// - **The other classes are listed, not built.** The client's tables hold no holder for them,
////   and Jim decided on 2026-12-03 that no creature is made up for them.
//// - **Harvest, salvage and retail record are by item id.** The client names no source for
////   these items: the harvest items are those the quests' texts send the player to a node for
////   (Iron Chunk 12542 and 81821, Knotted Heartwood 14700, Standard Omni-Plasm 14781); the
////   salvage items are the yields of the salvage quests 9035, 9044, 9048 and 9049 (Dusty Power
////   Core 32896, Experimental Component 32897); the retail items are those whose only holder
////   is a creature a Jabbithole page names (13567, 27373, 40490, 42569). Each id is a
////   reading of those texts and pages, not a column of a client table.

import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2_reward
import genesis_prime/map/objective_spawn.{type CollectGroup}
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// Where the item of a collect objective comes from.
pub type Class {
  Linked
  Pane
  NoItemRow
  Harvest
  Salvage
  QuestReward
  RetailRecord
  Marked
  NoSource
}

/// What the measure found: the objective ids of each class, in the order the classes are
/// placed.
pub type Report {
  Report(classes: List(#(Class, List(Int))))
}

/// The classes in the order an objective is placed in them.
const order = [
  Linked,
  NoItemRow,
  Pane,
  Harvest,
  Salvage,
  QuestReward,
  RetailRecord,
  Marked,
  NoSource,
]

/// The items a quest's text sends the player to a harvest node for.
const harvest_items = [12_542, 81_821, 14_700, 14_781]

/// The items the salvage quests' yields are.
const salvage_items = [32_896, 32_897]

/// The items whose only holder is a creature a retail record names.
const retail_items = [13_567, 27_373, 40_490, 42_569]

/// The class of the objective at `index` of the quest.
pub fn class_of(
  tables tables: store.Tables,
  quest_id quest_id: Int,
  index index: Int,
  objective objective: quest_row.Objective,
) -> Class {
  let item = objective_kind.collected_item(objective.kind)
  let has_row = case item {
    Ok(item2_id) -> result.is_ok(item2.get(tables:, id: item2_id))
    Error(Nil) -> False
  }
  let in = fn(items: List(Int)) {
    case item {
      Ok(item2_id) -> list.contains(items, item2_id.value)
      Error(Nil) -> False
    }
  }
  let harvested = in(harvest_items)
  let salvaged = in(salvage_items)
  let retail = in(retail_items)
  let rewarded = rewarded_by_another(tables:, quest_id:, item:)
  case collect_source.source_of(tables:, quest_id:, index:, objective:) {
    collect_source.Linked(..) -> Linked
    _ if !has_row -> NoItemRow
    collect_source.Pane(..) -> Pane
    _ if harvested -> Harvest
    _ if salvaged -> Salvage
    _ if rewarded -> QuestReward
    _ if retail -> RetailRecord
    _ if objective.marked -> Marked
    _ -> NoSource
  }
}

/// Whether a quest other than this one gives the item as a fixed reward (a Quest2Reward row
/// of type 1, flag 0).
fn rewarded_by_another(
  tables tables: store.Tables,
  quest_id quest_id: Int,
  item item: Result(Item2Id, Nil),
) -> Bool {
  case item {
    Error(Nil) -> False
    Ok(wanted) ->
      list.any(quest2_reward.all(tables), fn(row) {
        row.quest2_id != quest_id
        && row.flags == 0
        && quest_reward_kind.given_item(quest_reward_kind.of_row(row))
        == Ok(wanted)
      })
  }
}

/// The measure over the loaded tables.
pub fn measure(tables tables: store.Tables) -> Report {
  // An objective several quests list keeps its first place, so it has one class.
  let placed =
    quest_log.listed_objectives(tables)
    |> dict.values
    |> list.filter_map(list.last)
    |> list.filter(fn(found) {
      result.is_ok(objective_kind.collected_item({ found.2 }.kind))
    })
  Report(
    classes: list.map(order, fn(class) {
      #(
        class,
        list.filter_map(placed, fn(found) {
          let #(quest, index, objective) = found
          case
            class_of(tables:, quest_id: quest.id, index:, objective:) == class
          {
            True -> Ok(objective.objective_id)
            False -> Error(Nil)
          }
        })
          |> list.sort(int.compare),
      )
    }),
  )
}

/// The measure as the coverage output prints it.
pub fn render(report report: Report) -> String {
  let total =
    list.fold(report.classes, 0, fn(sum, entry) { sum + list.length(entry.1) })
  string.join(
    [
      "Collect objectives: "
        <> int.to_string(total)
        <> " objectives of type 4 in the quests; the server gives the item of a linked creature, a reward pane, a harvest node (not Iron Chunk 12542) and a salvaged quest item, the others have no holder it can name:",
      ..list.map(report.classes, fn(entry) {
        "- "
        <> label(entry.0)
        <> ": "
        <> int.to_string(list.length(entry.1))
        <> " objectives"
      })
    ],
    "\n",
  )
}

/// How many objectives are of this class.
pub fn count(report report: Report, class class: Class) -> Int {
  list.length(ids(report:, class:))
}

/// The plain name of a class, as the measure prints it.
pub fn label(class class: Class) -> String {
  case class {
    Linked -> "creature linked to the objective"
    Pane -> "creature in the reward pane"
    NoItemRow -> "item with no Item2 row"
    Harvest -> "harvest node"
    Salvage -> "salvage result"
    QuestReward -> "another quest's fixed reward"
    RetailRecord -> "creature only a retail record names"
    Marked -> "marker circle only"
    NoSource -> "nothing names a source"
  }
}

/// The objective ids of this class.
pub fn ids(report report: Report, class class: Class) -> List(Int) {
  list.key_find(report.classes, class) |> result.unwrap([])
}

/// What the placement does for the collect objectives a creature row links: the objective ids
/// of each group, in the order the groups are tried.
pub type Placement {
  Placement(groups: List(#(CollectGroup, List(Int))))
}

/// The groups in the order the coverage prints them.
const placement_order = [
  objective_spawn.CollectPlaced,
  objective_spawn.CollectServed,
  objective_spawn.CollectInEmptyWorld,
  objective_spawn.CollectStoredWithoutMarker,
  objective_spawn.CollectNoHolder,
]

/// The placement's outcome for each linked collect objective, given the stored rows: asks
/// `objective_spawn.collect_outcomes`, so it cannot disagree with the placement.
pub fn placement(
  tables tables: store.Tables,
  stored stored: List(Row),
) -> Placement {
  let outcomes = objective_spawn.collect_outcomes(tables:, stored:)
  Placement(
    groups: list.map(placement_order, fn(group) {
      #(
        group,
        list.filter_map(outcomes, fn(outcome) {
          case outcome.1 == group {
            True -> Ok(outcome.0)
            False -> Error(Nil)
          }
        })
          |> list.sort(int.compare),
      )
    }),
  )
}

/// The objective ids of this group.
pub fn placement_ids(
  placement placement: Placement,
  group group: CollectGroup,
) -> List(Int) {
  list.key_find(placement.groups, group) |> result.unwrap([])
}

/// The plain name of a group, as the coverage prints it.
pub fn group_label(group group: CollectGroup) -> String {
  case group {
    objective_spawn.CollectPlaced -> "a creature stands at a marker, placed"
    objective_spawn.CollectServed -> "a stored row serves a marker"
    objective_spawn.CollectInEmptyWorld ->
      "markers skipped (a world with no stored spawns, or no marker row), listed and not placed"
    objective_spawn.CollectStoredWithoutMarker ->
      "no marker, a stored row of the creature elsewhere"
    objective_spawn.CollectNoHolder ->
      "no marker and no stored row of the creature"
  }
}

/// The placement as the coverage output prints it.
pub fn render_placement(placement placement: Placement) -> String {
  let total =
    list.fold(placement.groups, 0, fn(sum, entry) { sum + list.length(entry.1) })
  string.join(
    [
      "Collect objectives a creature row links: "
        <> int.to_string(total)
        <> " objectives of type 4, by what the placement does for them:",
      ..list.map(placement.groups, fn(entry) {
        "- "
        <> group_label(entry.0)
        <> ": "
        <> int.to_string(list.length(entry.1))
        <> " objectives"
      })
    ],
    "\n",
  )
}
