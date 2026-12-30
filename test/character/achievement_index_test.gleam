//// The index of the rows an event can touch (`achievement_earn`), over every row of the client's
//// tables. Expected values come from these places.
//// - The slots of a checklist as the client builds them (`BuildAchievementRecords` 0x1406431b0,
////   `NameAchievementChecklistSlot` 0x14048c100), and the need of a counter, `Achievement.value`
////   (0x14048c320).
//// - `0x140644e10`: a type 37 row's objectId is the TradeskillTier it is the achievement of.
//// - TradeskillAchievementReward: the recipes a completed achievement rewards, by achievement id.
//// The tests read the client's real tables and are skipped where its files are absent.

import genesis_prime/character/achievement_earn
import genesis_prime/character/quest/quest
import genesis_prime/character/taxi_unlock
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist
import genesis_prime/data/table/creature2
import genesis_prime/data/table/emotes
import genesis_prime/data/table/id.{
  Creature2Id, EmotesId, Item2Id, PublicEventId, Quest2Id, TaxiNodeId,
  TradeskillSchematic2Id, TradeskillTierId, WorldZoneId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/quest2
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store
import genesis_prime/shared/player/achievement_book
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import support/achievement_support
import support/client_tables
import support/quest_plan_support
import tools/owned_test
import unitest

/// The types whose rows are checklists of slots that the server counted before the reshape.
const slot_types = [5, 6, 7, 8, 9, 16, 44, 80]

/// The rows of a type that are a player's, not a guild's.
fn listed(
  tables tables: table_store.Tables,
  type_id type_id: Int,
) -> List(achievement.Achievement) {
  achievement_support.rows_of_type(tables:, type_id:)
  |> list.filter(fn(row) { achievement_book.is_listed(row:) })
}

/// The checklist rows of each achievement, in bit order, one to a bit.
fn checklists(
  tables tables: table_store.Tables,
) -> Dict(Int, List(achievement_checklist.AchievementChecklist)) {
  achievement_checklist.all(tables)
  |> list.group(fn(row) { row.achievement_id })
  |> dict.map_values(fn(_, rows) {
    list.sort(list.reverse(rows), fn(a, b) { int.compare(a.bit, b.bit) })
  })
}

/// What names a slot of an achievement of a slot type, when the object is a row that names it.
fn subject_of(
  tables tables: table_store.Tables,
  type_id type_id: Int,
  object object: Int,
) -> Result(achievement_earn.Subject, Nil) {
  let row = fn(found: Result(a, Nil), subject) {
    result.replace(found, subject)
  }
  case type_id {
    5 ->
      row(
        creature2.get(tables:, id: Creature2Id(object)),
        achievement_earn.Creature(object),
      )
    16 ->
      row(
        creature2.get(tables:, id: Creature2Id(object)),
        achievement_earn.UsedCreature(object),
      )
    6 -> Ok(achievement_earn.Quest(object))
    7 -> Ok(achievement_earn.Achievement(object))
    8 ->
      row(
        world_zone.get(tables:, id: WorldZoneId(object)),
        achievement_earn.Zone(object),
      )
    9 ->
      row(
        item2.get(tables:, id: Item2Id(object)),
        achievement_earn.ItemGained(object),
      )
    44 ->
      row(
        tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(object)),
        achievement_earn.Schematic(object),
      )
    80 ->
      row(
        item2.get(tables:, id: Item2Id(object)),
        achievement_earn.ItemUsed(object),
      )
    _ -> Error(Nil)
  }
}

/// A unit the TargetGroup row holds: a creature it lists, else a creature of one of its
/// creature sets. A group of factions or races alone gives none here.
fn unit_of_group(
  tables tables: table_store.Tables,
  group group: Int,
) -> Result(target_group.Unit, Nil) {
  let listed =
    target_group.listed_creatures(tables:, group:)
    |> list.filter(fn(creature) {
      result.is_ok(creature2.get(tables:, id: Creature2Id(creature)))
    })
    |> list.map(fn(creature) { quest_plan_support.unit_of(tables:, creature:) })
  let of_sets =
    target_group.set_words_of(tables:, group:)
    |> list.map(fn(set_id) {
      target_group.Unit(
        ..quest_plan_support.unit_of(tables:, creature: 73_464),
        creature_id: Creature2Id(0),
        set_id:,
      )
    })
  list.find(list.append(listed, of_sets), fn(unit) {
    target_group.contains(tables:, group:, unit:)
  })
}

/// The events that complete a row by itself, and the word A the complete entry holds: none for a
/// row no event of this test can name.
fn completing_events(
  tables tables: table_store.Tables,
  row row: achievement.Achievement,
  checklists checklists: Dict(
    Int,
    List(achievement_checklist.AchievementChecklist),
  ),
) -> Result(#(List(achievement_earn.Subject), Int), Nil) {
  let type_id = row.achievement_type_id
  let need = int.max(row.value, 1)
  case type_id {
    1 ->
      creature2.get(tables:, id: Creature2Id(row.object_id))
      |> result.map(fn(_) {
        #(
          list.repeat(achievement_earn.Creature(row.object_id), need),
          case row.value > 1 {
            True -> need
            False -> 1
          },
        )
      })
    2 ->
      unit_of_group(tables:, group: row.object_id)
      |> result.map(fn(unit) {
        #(list.repeat(achievement_earn.KilledUnit(unit:), need), need)
      })
    54 -> Ok(#([achievement_earn.LevelReached(row.value)], 1))
    42 ->
      Ok(#(
        [
          achievement_earn.ReputationLevel(
            faction2_id: row.object_id,
            level: row.object_id_alt,
          ),
        ],
        1,
      ))
    _ -> {
      let slots =
        result.unwrap(dict.get(checklists, row.id), [])
        |> list.filter(fn(slot) {
          slot.bit >= 0
          && slot.bit < 32
          && { slot.object_id != 0 || type_id == 44 }
        })
        |> list.fold(#([], []), fn(held, slot) {
          let #(bits, found) = held
          case list.contains(bits, slot.bit) {
            True -> held
            False -> #([slot.bit, ..bits], [slot, ..found])
          }
        })
      let named =
        list.filter_map(slots.1, fn(slot) {
          use subject <- result.map(subject_of(
            tables:,
            type_id:,
            object: slot.object_id,
          ))
          #(subject, slot.bit, slot.prerequisite_id)
        })
      case named == [] || list.any(named, fn(slot) { slot.2 != 0 }) {
        True -> Error(Nil)
        False ->
          Ok(#(
            list.map(named, fn(slot) { slot.0 }),
            list.fold(named, 0, fn(word, slot) {
              int.bitwise_or(word, int.bitwise_shift_left(1, slot.1))
            }),
          ))
      }
    }
  }
}

/// Every row of the twelve types counted before the reshape that asks no prerequisite but a
/// faction's is completed by its own events into one whole entry: words and time.
pub fn every_row_counted_today_is_ticked_the_same_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let lists = checklists(tables:)
  let compared =
    list.map([1, 2, 42, 54, ..slot_types], fn(type_id) {
      let rows =
        listed(tables:, type_id:)
        |> list.filter_map(fn(row) {
          let faction_only = fn(id) { id == 0 || id == 18 || id == 19 }
          case
            faction_only(row.prerequisite_id)
            && faction_only(row.prerequisite_id_server)
          {
            False -> Error(Nil)
            True ->
              completing_events(tables:, row:, checklists: lists)
              |> result.map(fn(found) { #(row, found.0, found.1) })
          }
        })
      list.each(rows, fn(found) {
        let #(row, subjects, word_a) = found
        let asker = case
          row.prerequisite_id == 18 || row.prerequisite_id_server == 18
        {
          True -> achievement_support.dominion(level: 50)
          False -> achievement_support.exile(level: 50)
        }
        let entry =
          achievement_support.earn_by(tables:, held: [], subjects:, asker:).changes
          |> list.filter(fn(change) { change.achievement_id == row.id })
        assert entry
          == [
            store.HeldAchievement(
              achievement_id: row.id,
              word_a:,
              word_b: 0,
              completed_filetime: achievement_support.now_filetime,
            ),
          ]
          as {
            "the type "
            <> int.to_string(type_id)
            <> " achievement "
            <> int.to_string(row.id)
            <> " is completed by its own events into this whole entry"
          }
      })
      #(type_id, list.length(rows))
    })
  assert compared
    == [
      #(1, 96),
      #(2, 77),
      #(42, 26),
      #(54, 20),
      #(5, 56),
      #(6, 401),
      #(7, 213),
      #(8, 7),
      #(9, 85),
      #(16, 20),
      #(44, 32),
      #(80, 112),
    ]
    as "the rows each type gave this comparison, so none drops out unseen"
}

/// Each row of a type this step counts names a row the client can show: a TradeskillTier for type
/// 37, an Item2 or a Creature2 for the others, and each reward recipe is a TradeskillSchematic2.
pub fn every_counted_type_names_a_row_the_client_can_show_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert achievement_earn.counted_types()
    == [
      1, 2, 3, 5, 6, 7, 8, 9, 15, 16, 35, 37, 40, 42, 44, 45, 54, 57, 62, 63, 72,
      76, 80, 82, 101, 104, 106, 107, 108, 109, 113, 130, 131, 133,
    ]
    as "the types the rules count"
  let earnable = fn(type_id) {
    listed(tables:, type_id:)
    |> list.filter(fn(row) {
      achievement_earn.is_counted(tables:, achievement_id: row.id)
      || achievement_earn.needed(tables:, achievement_id: row.id) > 0
    })
    |> list.length
  }
  assert list.map(
      [57, 62, 63, 72, 101, 104, 106, 107, 108, 109, 113, 130, 131, 133],
      earnable,
    )
    == [95, 12, 47, 4, 2, 12, 2, 1, 1, 1, 4, 2, 2, 7]
    as "the rows of each of these types that the rules count, met in play or not: 4 of the 99 type 57 rows are left out, two that name no PublicEvent and two of a medal over 1 in an event that is no dungeon. Type 106's two rows are the guild's and the circle's. Type 109 is counted since a first neighbour earns it, and its one row is 4887"
  assert list.all(listed(tables:, type_id: 57), fn(row) {
    !achievement_earn.is_counted(tables:, achievement_id: row.id)
    || result.is_ok(public_event.get(tables:, id: PublicEventId(row.object_id)))
  })
    as "each counted type 57 row names a PublicEvent"
  let slots_of_type = fn(type_id) {
    let lists = checklists(tables:)
    listed(tables:, type_id:)
    |> list.flat_map(fn(row) { result.unwrap(dict.get(lists, row.id), []) })
  }
  assert list.all(slots_of_type(101), fn(slot) {
    result.is_ok(taxi_node.get(tables:, id: TaxiNodeId(slot.object_id)))
  })
    as "each type 101 slot names a TaxiNode"
  // The level alone opens every node of both rows, the last at 39 (`Achievement.type101.slots`).
  let by_level = fn(asker: quest.Asker) {
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: slots_of_type(101)
        |> list.filter(fn(slot) {
          let assert Ok(node) =
            taxi_node.get(tables:, id: TaxiNodeId(slot.object_id))
            as "the node is a row"
          taxi_unlock.is_open(node:, level: asker.player.level, held: [])
        })
        |> list.map(fn(slot) { achievement_earn.TaxiNodeOpen(slot.object_id) }),
      asker:,
    ).changes
    |> list.map(fn(change) {
      #(change.achievement_id, change.completed_filetime != 0)
    })
  }
  assert by_level(achievement_support.exile(level: 38)) == [#(4714, False)]
    && by_level(achievement_support.dominion(level: 38)) == [#(4715, False)]
    as "level 38 leaves a node of each row closed"
  assert by_level(achievement_support.exile(level: 39)) == [#(4714, True)]
    && by_level(achievement_support.dominion(level: 39)) == [#(4715, True)]
    as "level 39 completes the row of the player's side with no node unlocked"
  // No rule of the server reads the Emotes table, so the server's tables do not hold it.
  let every = client_tables.every_table()
  assert list.all(slots_of_type(104), fn(slot) {
    result.is_ok(creature2.get(tables:, id: Creature2Id(slot.object_id)))
    && result.is_ok(emotes.get(tables: every, id: EmotesId(slot.object_id_alt)))
  })
    as "each type 104 slot names a Creature2 and an Emotes row"
  assert list.all(listed(tables:, type_id: 37), fn(row) {
    achievement_earn.is_counted(tables:, achievement_id: row.id)
    && result.is_ok(tradeskill_tier.get(
      tables:,
      id: TradeskillTierId(row.object_id),
    ))
  })
    as "each type 37 row is counted and names a TradeskillTier"
  let uncounted = fn(type_id) {
    listed(tables:, type_id:)
    |> list.filter(fn(row) {
      !achievement_earn.is_counted(tables:, achievement_id: row.id)
    })
    |> list.length
  }
  assert list.map([3, 15, 35, 45, 76, 82], uncounted) == [0, 0, 25, 0, 0, 0]
    as "every counted row is counted but the 25 type 35 rows that name no item"
  assert list.all(listed(tables:, type_id: 35), fn(row) {
    row.object_id == 0
    || result.is_ok(item2.get(tables:, id: Item2Id(row.object_id)))
  })
    as "each type 35 row that names an object names an Item2"
  let lists = checklists(tables:)
  let slot_objects = fn(type_id) {
    listed(tables:, type_id:)
    |> list.flat_map(fn(row) { result.unwrap(dict.get(lists, row.id), []) })
    |> list.map(fn(slot) { slot.object_id })
    |> list.unique
  }
  assert list.all(list.append(slot_objects(40), slot_objects(76)), fn(object) {
    result.is_ok(item2.get(tables:, id: Item2Id(object)))
  })
    as "each slot of a type 40 or 76 row names an Item2"
  assert list.all(listed(tables:, type_id: 45), fn(row) {
    result.unwrap(dict.get(lists, row.id), [])
    |> list.filter(fn(slot) {
      result.is_ok(quest2.get(tables:, id: Quest2Id(slot.object_id)))
    })
    |> list.length
    >= row.value
  })
    as "each type 45 row lists as many Quest2 rows as its value: four slots of two rows name none"
  assert list.all(listed(tables:, type_id: 40), fn(row) {
    achievement_earn.needed(tables:, achievement_id: row.id) > 0
  })
    as "each type 40 row needs a slot"
  let rewards =
    achievement.all(tables)
    |> list.filter(fn(row) { achievement_book.is_listed(row:) })
    |> list.flat_map(fn(row) {
      achievement_earn.reward_recipes(tables:, achievement_id: row.id)
    })
    |> list.unique
  assert achievement_earn.reward_recipes(tables:, achievement_id: 1471)
    == [2954]
    as "reward row 162: achievement 1471 rewards recipe 2954"
  assert list.all(rewards, fn(recipe) {
    result.is_ok(tradeskill_schematic2.get(
      tables:,
      id: TradeskillSchematic2Id(recipe),
    ))
  })
    as "each reward recipe is a TradeskillSchematic2 row: the two the table holds no row for are left out"
}

/// The achievement types of the rows the index holds under a subject.
fn types_looked_up(
  tables tables: table_store.Tables,
  subjects subjects: List(achievement_earn.Subject),
) -> List(Int) {
  let types =
    achievement.all(tables)
    |> list.map(fn(row) { #(row.id, row.achievement_type_id) })
    |> dict.from_list
  list.flat_map(subjects, fn(subject) {
    achievement_earn.looked_up(tables:, subject:)
  })
  |> list.unique
  |> list.filter_map(fn(id) { dict.get(types, id) })
  |> list.unique
  |> list.sort(int.compare)
}

/// A kill reads the TargetGroup rows and the counters of its creature only: no craft, use or
/// quest row. Each other kind of event reads its own rows only.
pub fn a_kill_looks_up_no_row_of_another_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let creatures =
    listed(tables:, type_id: 1) |> list.map(fn(row) { row.object_id })
  let unit = quest_plan_support.unit_of(tables:, creature: 73_464)
  assert types_looked_up(tables:, subjects: [
      achievement_earn.KilledUnit(unit:),
      ..list.map(creatures, achievement_earn.Creature)
    ])
    == [1, 2]
    as "a kill reads the type 1 and type 2 rows and no other"
  let crafted =
    list.flat_map([35, 76], fn(type_id) {
      listed(tables:, type_id:) |> list.map(fn(row) { row.object_id })
    })
    |> list.append(
      achievement_checklist.all(tables) |> list.map(fn(row) { row.object_id }),
    )
  assert types_looked_up(
      tables:,
      subjects: list.map(crafted, achievement_earn.ItemCrafted),
    )
    == [35, 76]
    as "a craft reads the type 35 and type 76 rows and no other"
  let used =
    list.flat_map([15, 82], fn(type_id) {
      listed(tables:, type_id:) |> list.map(fn(row) { row.object_id })
    })
  assert types_looked_up(
      tables:,
      subjects: list.map(used, achievement_earn.UsedCreature),
    )
    == [15, 82]
    as "a use reads the type 15 and type 82 rows and no other"
  assert types_looked_up(tables:, subjects: [achievement_earn.Quest(10_520)])
    == [3]
    as "a quest no zone lists reads the type 3 rows and no other"
}
