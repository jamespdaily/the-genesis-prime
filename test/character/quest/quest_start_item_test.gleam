//// Whether a player of a faction may be given an item that starts a quest
//// (`genesis_prime/character/quest/quest_start_item`). Expected values come from these places.
//// - The client's use of such an item, `UseQuestStartItem` 0x14039c8a0, asks `CanAcceptQuest`
////   0x140552550 for the item's quest (Item2 `quest2IdActivation`) and, on a refusal, sends
////   nothing and shows the floater 99853. The faction check of `CanAcceptQuest` is 0x1405529c0:
////   Quest2 `questPlayerFactionEnum` 0 allows only the Exiles (faction 167), 1 only the Dominion
////   (166), 2 both, 3 or more refuses always. No other check reads a faction.
//// - Item2 6954 (Xenobreeder's Head) starts quest 3783, whose enum is 0: an Exile quest. Item2
////   4861 starts quest 2417, whose enum is 2.
//// - Measured on 2026-12-09 over the client's tables (`gleam run -m tools/table_rows`): 169 of
////   72,106 Item2 rows set quest2IdActivation, none naming a missing Quest2 row; their quests'
////   enums are 0 for 58 items, 1 for 62, 2 for 49 and none above. Of the 120 items of a locked
////   quest, the quests of 97 need a level above 1, of 5 a prerequisite quest, of 9 a
////   prerequisiteId, of 14 an exclusion and of 9 a repeat period, and 31 carry one of the last
////   four; those depend on the player's state, so they are counted as not judged. So are the
////   items of a quest for either faction: 13 of the 49 carry one of those four.
//// - The fixture holds all 120 locked items and three enum 2 items (4861, and 14251 and 40692,
////   which the hand-written drop lists name), the rows the real tables hold for them; the
////   real-table test holds the other 46.

import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_start_item.{
  type Condition, Exclusions, Level, Periodic, PrerequisiteId,
  PrerequisiteQuests,
}
import genesis_prime/data/table/id.{Item2Id, Quest2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2, Quest2}
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/shared/creature/creature_drop
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import tools/owned_test
import unitest

const dominion = 166

const exile = 167

/// The Head of quest 3783, an Exile quest.
const head = 6954

/// The activation item of quest 2417, a quest for either faction.
const either_item = 4861

/// An item that starts no quest.
const plain_item = 14_838

/// An activation item with its Quest2 row, as the tables hold them.
type Start {
  Start(item: Int, quest: Quest2)
}

/// The activation items the tables hold, read from Item2 and Quest2 here and not from the
/// derivation under test.
fn starts(tables tables: table_store.Tables) -> List(Start) {
  item2.all(tables)
  |> list.filter(fn(row) { row.quest2_id_activation != 0 })
  |> list.map(fn(row) {
    let assert Ok(quest) =
      quest2.get(tables:, id: Quest2Id(row.quest2_id_activation))
      as {
        "item "
        <> int.to_string(item2.id(row).value)
        <> " names a quest the table holds"
      }
    Start(item: item2.id(row).value, quest:)
  })
}

/// Whether the quest of the item takes one faction only: the items the faction rule can withhold.
fn locked(start start: Start) -> Bool {
  start.quest.quest_player_faction_enum == 0
  || start.quest.quest_player_faction_enum == 1
}

/// The client's faction check as the fact 0x1405529c0 states it, for a player of faction 166
/// or 167.
fn client_allows(enum enum: Int, faction faction: Int) -> Bool {
  case enum {
    0 -> faction == exile
    1 -> faction == dominion
    2 -> True
    _ -> False
  }
}

pub fn a_quest_start_item_is_allowed_by_the_clients_faction_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(3783))
    as "the fixture holds quest 3783"
  // enum, player faction, allowed: 0x1405529c0.
  list.each(
    [
      #(0, 167, True),
      #(0, 166, False),
      #(1, 166, True),
      #(1, 167, False),
      #(2, 166, True),
      #(2, 167, True),
      #(3, 166, False),
      #(3, 167, False),
      #(7, 166, False),
      #(0, 168, False),
      #(1, 168, False),
      #(0, 0, False),
      #(1, 0, False),
      #(2, 168, False),
      #(2, 0, False),
    ],
    fn(case_) {
      let #(enum, faction, allowed) = case_
      let quest = Quest2(..row, quest_player_faction_enum: enum)
      assert quest.allows_faction(quest:, faction:) == allowed
        as {
          "enum "
          <> int.to_string(enum)
          <> ", faction "
          <> int.to_string(faction)
        }
    },
  )
  // An item that starts no quest is never withheld.
  list.each([dominion, exile, 168, 0], fn(faction) {
    assert quest_start_item.allows(tables:, faction:, item: Item2Id(plain_item))
      as { "an item with no activation, faction " <> int.to_string(faction) }
  })
  // The Head's row: quest 3783, enum 0.
  let assert Ok(item) = item2.get(tables:, id: Item2Id(head))
  assert item.quest2_id_activation == 3783
  assert row.quest_player_faction_enum == 0
  assert quest_start_item.allows(tables:, faction: exile, item: Item2Id(head))
  assert !quest_start_item.allows(
    tables:,
    faction: dominion,
    item: Item2Id(head),
  )
  assert !quest_start_item.allows(tables:, faction: 168, item: Item2Id(head))
    as "a faction that is neither 166 nor 167 is refused for a locked quest"
  assert quest_start_item.allows(
      tables:,
      faction: dominion,
      item: Item2Id(either_item),
    )
    && quest_start_item.allows(
      tables:,
      faction: exile,
      item: Item2Id(either_item),
    )
    as "an item of a quest for either faction is allowed to both"
  assert !quest_start_item.allows(
    tables:,
    faction: 168,
    item: Item2Id(either_item),
  )
    as "and withheld from a faction that is neither 166 nor 167, as the client's check does"
}

pub fn a_player_of_the_other_side_is_not_given_the_start_item_of_a_hand_written_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let #(loaded, key) = content_support.load(database:)
  assert loaded == Ok(Nil) as "a migrated database loads"
  let tables = character_tables.content_tables()
  // creature, start item, whether the Dominion and the Exile may take its quest (the quest's
  // `questPlayerFactionEnum`); the lists are `priv/migrations/0183_quest_start_drops.sql`.
  list.each(
    [
      #(21_534, 12_523, False, True),
      #(24_878, 14_251, True, True),
      #(30_321, 17_621, False, True),
      #(35_991, 40_692, True, True),
      #(39_644, 21_417, True, False),
      #(25_989, 15_031, True, False),
      #(27_358, 15_521, True, False),
    ],
    fn(case_) {
      let #(creature, item, to_dominion, to_exile) = case_
      let assert Ok(drops) =
        creature_drop.get(
          lists: content_creature_drop.lists(key:),
          creature_id: creature,
        )
        as { "creature " <> int.to_string(creature) <> " has a list" }
      list.each([#(dominion, to_dominion), #(exile, to_exile)], fn(player) {
        let #(faction, given) = player
        let assert option.Some(own) =
          creature_drop.only(list: drops, keep: fn(id) {
            quest_start_item.allows(tables:, faction:, item: Item2Id(id))
          })
          as "the list keeps its other items"
        assert list.any(own.drops, fn(drop) { drop.item2_id == item }) == given
          as {
            "item "
            <> int.to_string(item)
            <> " for faction "
            <> int.to_string(faction)
          }
      })
    },
  )
}

pub fn a_fixture_load_with_the_quest_row_of_an_activation_item_removed_fails_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "Quest2",
      id: 3783,
    )
    as "the fixture holds Quest2 3783, the quest of the Head"
  assert fixture_tables.load(rows:)
    == Error(table_store.RowMissing(
      from_table: "Item2",
      column: "quest2IdActivation",
      to_table: "Quest2",
      id: 3783,
    ))
    as "a load whose Item2 row names a quest the table lacks fails"
}

pub fn the_withheld_set_equals_the_items_whose_quest_is_locked_to_one_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let held = starts(tables:)
  let of_enum = fn(enum) {
    list.filter(held, fn(start) {
      start.quest.quest_player_faction_enum == enum
    })
    |> list.map(fn(start) { start.item })
    |> set.from_list
  }
  let exile_only = of_enum(0)
  let dominion_only = of_enum(1)
  assert set.size(exile_only) == 58
    && set.size(dominion_only) == 62
    && of_enum(2) == set.from_list([either_item, 14_251, 40_692])
    && list.length(held) == 123
    as "the fixture holds 58 Exile items, 62 Dominion items and three for either, 123 in all"
  assert quest_start_item.withheld_from(tables:, faction: dominion)
    == exile_only
    as "a Dominion player is not given the Exile quests' items"
  assert quest_start_item.withheld_from(tables:, faction: exile)
    == dominion_only
    as "an Exile player is not given the Dominion quests' items"
  assert quest_start_item.withheld_from(tables:, faction: 168)
    == set.union(set.union(exile_only, dominion_only), of_enum(2))
    as "a player of another faction is given none, those for either faction included, as the client's check refuses"
}

/// What a sweep over the activation items found.
type Sweep {
  Sweep(
    activations: Int,
    locked: Int,
    either: Int,
    above_two: Int,
    disagreements: List(String),
    not_judged: List(#(Int, List(Condition))),
  )
}

/// Each activation item of the tables for each faction: the server's answer against the
/// client's rule read from the quest's enum, and the items, locked or for either faction, whose
/// quest also carries a condition of the player's state.
fn sweep(tables tables: table_store.Tables) -> Sweep {
  let held = starts(tables:)
  let disagreements =
    list.flat_map(held, fn(start) {
      list.filter_map([dominion, exile], fn(faction) {
        let enum = start.quest.quest_player_faction_enum
        let server =
          quest_start_item.allows(tables:, faction:, item: Item2Id(start.item))
        case server == client_allows(enum:, faction:) {
          True -> Error(Nil)
          False ->
            Ok(
              "item "
              <> int.to_string(start.item)
              <> " enum "
              <> int.to_string(enum)
              <> " faction "
              <> int.to_string(faction)
              <> ": the server says "
              <> case server {
                True -> "allowed"
                False -> "withheld"
              },
            )
        }
      })
    })
  let enum_is = fn(wanted) {
    list.count(held, fn(start) { wanted(start.quest.quest_player_faction_enum) })
  }
  let not_judged =
    list.filter_map(held, fn(start) {
      case quest_start_item.conditions(tables:, item: Item2Id(start.item)) {
        [] -> Error(Nil)
        conditions -> Ok(#(start.item, conditions))
      }
    })
  Sweep(
    activations: list.length(held),
    locked: list.count(held, locked),
    either: enum_is(fn(enum) { enum == 2 }),
    above_two: enum_is(fn(enum) { enum > 2 || enum < 0 }),
    disagreements:,
    not_judged:,
  )
}

/// The conditions of a quest that depend on the player's state besides the faction, read from
/// the Quest2 columns here and not from the module under test: level above 1, a prerequisite
/// quest, a prerequisiteId, an exclusion and a repeat period.
fn state_conditions(quest quest: Quest2) -> List(Condition) {
  list.flatten([
    case quest.preq_level > 1 {
      True -> [Level]
      False -> []
    },
    case
      quest.preq_quest0 != 0
      || quest.preq_quest01 != 0
      || quest.preq_quest02 != 0
    {
      True -> [PrerequisiteQuests]
      False -> []
    },
    case
      quest.quest_id_exclusion_preq0 != 0
      || quest.quest_id_exclusion_preq1 != 0
      || quest.quest_id_exclusion_preq2 != 0
    {
      True -> [Exclusions]
      False -> []
    },
    case quest.quest_repeat_period_enum != 0 {
      True -> [Periodic]
      False -> []
    },
    case quest.prerequisite_id != 0 {
      True -> [PrerequisiteId]
      False -> []
    },
  ])
}

/// The items of the sweep whose quest carries any condition but the level.
fn beyond_level(sweep sweep: Sweep) -> List(Int) {
  list.filter_map(sweep.not_judged, fn(found) {
    case list.any(found.1, fn(condition) { condition != Level }) {
      True -> Ok(found.0)
      False -> Error(Nil)
    }
  })
}

/// How many of the swept items carry the condition.
fn carrying(sweep sweep: Sweep, condition condition: Condition) -> Int {
  list.count(sweep.not_judged, fn(found) { list.contains(found.1, condition) })
}

pub fn every_locked_quest_start_item_is_withheld_from_the_other_faction_only_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let found = sweep(tables:)
  assert found.disagreements == []
    as "the server and the client's rule agree for every item and faction"
  assert #(found.activations, found.locked, found.either, found.above_two)
    == #(123, 120, 3, 0)
    as "the fixture holds the 120 locked items and three for either faction"
  // The items that need the player's state too are counted, never dropped from the count, the
  // locked ones and the one for either faction alike: each condition's count and the items with
  // any but the level. Quest 2417, of the one for either faction, needs level 9 only.
  assert carrying(sweep: found, condition: Level) == 100
  assert carrying(sweep: found, condition: PrerequisiteQuests) == 5
  assert carrying(sweep: found, condition: PrerequisiteId) == 9
  assert carrying(sweep: found, condition: Exclusions) == 15
  assert carrying(sweep: found, condition: Periodic) == 9
  assert list.length(beyond_level(sweep: found)) == 32
    as "32 of the 123 carry a condition besides the faction and the level"
  assert list.contains(found.not_judged, #(either_item, [Level]))
    as "the item for either faction is counted, with its level"
  assert list.sort(list.map(found.not_judged, fn(item) { item.0 }), int.compare)
    == list.sort(
      list.filter_map(starts(tables:), fn(start) {
        case state_conditions(quest: start.quest) {
          [] -> Error(Nil)
          _ -> Ok(start.item)
        }
      }),
      int.compare,
    )
    as "the not-judged list is the items, locked or for either faction, whose quest columns name a condition of state"
}

pub fn every_quest_start_item_in_the_real_tables_agrees_with_the_clients_faction_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let found = sweep(tables: client_tables.every_table())
  assert found.disagreements == []
    as "the server and the client's rule agree for every item and faction"
  assert #(found.activations, found.locked, found.either, found.above_two)
    == #(169, 120, 49, 0)
    as "the client's tables hold 169 activation items: 58 Exile, 62 Dominion, 49 for either"
  assert list.length(beyond_level(sweep: found)) == 44
    as "44 of the 169 items carry a condition besides the faction and the level: 31 of the 120 locked and 13 of the 49 for either faction"
}
