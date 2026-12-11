//// The items that start a quest (Item2 `quest2IdActivation`), and whether a drop may give one to
//// a player of a faction. The client's use of such an item, `UseQuestStartItem` 0x14039c8a0,
//// asks `CanAcceptQuest` 0x140552550 for the quest and, on a refusal, sends nothing and shows the
//// floater 99853; its faction check, 0x1405529c0, is Quest2 `questPlayerFactionEnum` (0 Exile
//// only, 1 Dominion only, 2 both, 3 or more none). A drop does not give an item its quest refuses
//// the player for that check, so the player never holds an item the client will not let them use.
////
//// - **The faction is judged:** `allows` is the quest's rule for the faction (`quest.allows_faction`,
////   the rule of check 14 of the quest's own accept).
//// - **The rest of `CanAcceptQuest` is not:** the level above 1, the prerequisite quests, the
////   prerequisiteId, the exclusions and the repeat period depend on the player's state, so a drop
////   still gives the item to a player whose state the quest refuses; `conditions` lists them for
////   the coverage measure, which counts those items.

import genesis_prime/character/quest/quest
import genesis_prime/data/table/id.{type Item2Id, Quest2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/unit/faction_level
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// What else the client's `CanAcceptQuest` asks of the quest of an item, which depends on the
/// player's state and is not judged.
pub type Condition {
  /// The player's level must reach `preq_level`, above 1.
  Level
  /// A prerequisite quest (`preq_quest0` to `preq_quest02`) must be done.
  PrerequisiteQuests
  /// An exclusion quest (`questIdExclusionPreq0` to `2`) must not be held.
  Exclusions
  /// A repeat period (`questRepeatPeriodEnum`) limits how often the quest is taken.
  Periodic
  /// A Prerequisite row (`prerequisiteId`) must hold.
  PrerequisiteId
}

const starts_key: table_store.DerivedKey(Dict(Int, Quest2)) =
  table_store.DerivedKey("QuestStartItems")

/// The quest-start items, as a value the tables' load builds once under the tables' key: each
/// item that sets `quest2IdActivation` with the row of its quest. A load whose Quest2 table lacks
/// the row fails (`requirements` names it first).
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: starts_key, build: fn(tables) {
    item2.all(tables)
    |> list.filter(fn(row) { row.quest2_id_activation != 0 })
    |> list.try_map(fn(row) {
      quest2.get(tables:, id: Quest2Id(row.quest2_id_activation))
      |> result.map(fn(started) { #(item2.id(row).value, started) })
      |> result.replace_error(
        "the table Quest2 has no row "
        <> int.to_string(row.quest2_id_activation)
        <> ", the quest item "
        <> int.to_string(item2.id(row).value)
        <> " starts",
      )
    })
    |> result.map(dict.from_list)
  })
}

/// The quest of each item that starts one that the Quest2 table lacks: a load that cannot judge
/// an item's faction must not start.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "Item2",
      column: "quest2IdActivation",
      to_table: "Quest2",
      missing: fn(tables) {
        item2.all(tables)
        |> list.map(fn(row) { row.quest2_id_activation })
        |> list.filter(fn(quest_id) { quest_id != 0 })
        |> list.unique
        |> list.filter(fn(quest_id) {
          result.is_error(quest2.get(tables:, id: Quest2Id(quest_id)))
        })
      },
    ),
  ]
}

/// Whether a drop may give the item to a player of this faction: any item that starts no quest,
/// and an item that starts one only when the quest's faction rule lets the faction take it.
pub fn allows(
  tables tables: table_store.Tables,
  faction faction: Int,
  item item: Item2Id,
) -> Bool {
  case dict.get(table_store.derived(tables:, key: starts_key), item.value) {
    Ok(started) -> quest.allows_faction(quest: started, faction:)
    Error(Nil) -> True
  }
}

/// The items a drop never gives to a player of this faction.
pub fn withheld_from(
  tables tables: table_store.Tables,
  faction faction: Int,
) -> Set(Int) {
  starts_where(tables:, holds: fn(started) {
    !quest.allows_faction(quest: started, faction:)
  })
}

/// The quest each quest-start item starts, by Item2 id.
pub fn quests(tables tables: table_store.Tables) -> Dict(Int, Quest2) {
  table_store.derived(tables:, key: starts_key)
}

/// The items whose quest both the Dominion and the Exile may take, which a drop gives to any
/// player.
pub fn open_to_either(tables tables: table_store.Tables) -> Set(Int) {
  starts_where(tables:, holds: fn(started) {
    quest.allows_faction(
      quest: started,
      faction: faction_level.dominion_faction,
    )
    && quest.allows_faction(
      quest: started,
      faction: faction_level.exile_faction,
    )
  })
}

/// The items whose quest holds the test.
fn starts_where(
  tables tables: table_store.Tables,
  holds holds: fn(Quest2) -> Bool,
) -> Set(Int) {
  table_store.derived(tables:, key: starts_key)
  |> dict.filter(fn(_, started) { holds(started) })
  |> dict.keys
  |> set.from_list
}

/// The conditions of the item's quest that depend on the player's state, which `allows` does not
/// judge; none for an item that starts no quest.
pub fn conditions(
  tables tables: table_store.Tables,
  item item: Item2Id,
) -> List(Condition) {
  case dict.get(table_store.derived(tables:, key: starts_key), item.value) {
    Ok(started) ->
      list.flatten([
        when(started.preq_level > 1, Level),
        when(
          started.preq_quest0 != 0
            || started.preq_quest01 != 0
            || started.preq_quest02 != 0,
          PrerequisiteQuests,
        ),
        when(
          started.quest_id_exclusion_preq0 != 0
            || started.quest_id_exclusion_preq1 != 0
            || started.quest_id_exclusion_preq2 != 0,
          Exclusions,
        ),
        when(started.quest_repeat_period_enum != 0, Periodic),
        when(started.prerequisite_id != 0, PrerequisiteId),
      ])
    Error(Nil) -> []
  }
}

fn when(holds: Bool, condition: Condition) -> List(Condition) {
  case holds {
    True -> [condition]
    False -> []
  }
}
