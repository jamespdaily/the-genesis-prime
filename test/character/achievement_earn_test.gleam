//// The rule that ticks the type 6 achievements (checklists of quests) a completed quest names,
//// the type 5 achievements (checklists of creatures) a batch of creatures names, the type 8
//// achievements (checklists of zones) a batch of zones names, the type 16 achievements
//// (checklists of creatures used) a batch of used creatures names and the type 44 achievements
//// (checklists of schematics) a batch of schematics learned names (`achievement_earn`). Expected
//// values come from these places.
//// - `Achievement.type6.checklist` and `BuildAchievementRecords` 0x1406431b0: a type 6 row's slots
////   are the AchievementChecklist rows of its id whose bit is below 32 and whose objectId is not 0,
////   one to a bit; the client's needed count is the number of those slots, not the value column
////   (0x14048c320). A type 5 row's slots are the rows whose bit is below 32, one to a bit, whose
////   objectId names a Creature2 row (`NameAchievementChecklistSlot` 0x14048c100), and its needed
////   count is the number of those slots in the same way. A type 8 slot names the WorldZone row of
////   its objectId and a type 16 slot the Creature2 row (0x14048c100 names a slot of either through
////   its row), and both types are class 1 like 5 and 6 (0x1406428d0). A type 44 slot names the
////   TradeskillSchematic2 row of its objectId (`Achievement.type44.checklist`, 0x14048c100); type
////   44 is class 5, which keeps a checklist row of objectId 0 (it takes its bit and names
////   nothing), where class 1 drops it (0x1406431b0).
//// - `opcode.0xae`, `opcode.0xaf` and the handler 0x140611f20: the client replaces word A, word B
////   and the time of an entry whole, tests no earlier state, and raises AchievementGranted and adds
////   the points again for each entry whose time is not 0. So a change holds every bit set so far,
////   and a complete entry is never sent again.
//// - `Achievement.prerequisiteId`: 18 is a Dominion check and 19 an Exile check; the column 6232
////   (a level below 1) is one no player passes. The server column `prerequisiteIdServer` is read
////   by no client file, so the rule reads both and ticks only when both hold.
//// - What a type 5 slot means (a kill of the creature), a type 8 slot (entering the zone), a
////   type 16 slot (using the creature) and a type 44 slot (learning the schematic) are guesses of
////   the server, so the tests hand the rule the subject the slot names and read nothing of how it
////   was met.
//// - Added achievements and slots stand in no client row (`achievement_support`): synthetic ids
////   below 32768, quests no Quest2 row holds and creatures the fixture's roots hold. The real-data parts follow the fixture's in each test
////   and are skipped where the client's files are absent.

import genesis_prime/character/achievement_earn
import genesis_prime/character/quest/quest.{type Asker}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  AchievementId, Creature2Id, Quest2Id, TradeskillSchematic2Id, WorldZoneId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/quest2
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/world_zone
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/quest/prerequisite
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result
import gleam/string
import support/achievement_support.{type Listed, AddedCreature, Listed, Slot}
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// The achievements of the client's table that name no slot (`Achievement.type6.checklist`).
const slotless = [1971, 1972, 1975, 1976, 1997, 1998, 2017, 2018]

/// The type 6 rows whose prerequisiteId is 6232, a level below 1.
const level_below_one = [
  1722, 1723, 1725, 2017, 2018, 2607, 2620, 2625, 2626, 2628, 2629, 2630, 5650,
  5651, 5652,
]

/// What the completion of a quest earns, with the moment of a turn-in.
fn earn(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
  quest_id quest_id: Int,
  asker asker: Asker,
) -> achievement_earn.Earned {
  achievement_earn.earned(
    tables:,
    held:,
    quest_id:,
    asker:,
    now_filetime: achievement_support.now_filetime,
  )
}

/// The slots of every row of an Achievement type as the client builds them from the checklist
/// rows (`BuildAchievementRecords` 0x1406431b0): a bit below 32, an objectId that is not 0 (types
/// 5, 6, 8 and 16 are class 1; only class 5, which holds type 44, keeps objectId 0), and the first
/// row of a bit. A slot is the achievement id, its bit and its object, in ascending id and bit.
fn client_slots(
  tables tables: table_store.Tables,
  type_id type_id: Int,
) -> List(#(Int, Int, Int)) {
  let of_type =
    achievement.all(tables)
    |> list.filter(fn(row) { row.achievement_type_id == type_id })
    |> list.map(fn(row) { row.id })
  let kept =
    achievement_checklist.all(tables)
    |> list.filter(fn(row) {
      list.contains(of_type, row.achievement_id)
      && row.bit >= 0
      && row.bit < 32
      && {
        row.object_id != 0
        || type_id == achievement_support.schematic_checklist_type
      }
    })
  list.fold(kept, dict.new(), fn(slots: Dict(#(Int, Int), Int), row) {
    case dict.has_key(slots, #(row.achievement_id, row.bit)) {
      True -> slots
      False -> dict.insert(slots, #(row.achievement_id, row.bit), row.object_id)
    }
  })
  |> dict.to_list
  |> list.sort(fn(a, b) { int.compare(a.0.0 * 64 + a.0.1, b.0.0 * 64 + b.0.1) })
  |> list.map(fn(slot) { #(slot.0.0, slot.0.1, slot.1) })
}

/// The slots whose object a row of the type's own table holds, as the client names them
/// (`NameAchievementChecklistSlot` 0x14048c100): a Creature2 row for a type 5 or type 16 slot, a
/// WorldZone row for a type 8 slot, a Quest2 row for a type 6 slot, a TradeskillSchematic2 row
/// for a type 44 slot.
fn named_by_a_row(
  tables tables: table_store.Tables,
  type_id type_id: Int,
  slots slots: List(#(Int, Int, Int)),
) -> List(#(Int, Int, Int)) {
  list.filter(slots, fn(slot) {
    case
      type_id == achievement_support.quest_checklist_type,
      type_id == achievement_support.zone_checklist_type,
      type_id == achievement_support.schematic_checklist_type
    {
      True, _, _ -> result.is_ok(quest2.get(tables:, id: Quest2Id(slot.2)))
      _, True, _ ->
        result.is_ok(world_zone.get(tables:, id: WorldZoneId(slot.2)))
      _, _, True ->
        result.is_ok(tradeskill_schematic2.get(
          tables:,
          id: TradeskillSchematic2Id(slot.2),
        ))
      _, _, _ -> result.is_ok(creature2.get(tables:, id: Creature2Id(slot.2)))
    }
  })
}

/// The objects (quests or creatures) of one achievement's slots in bit order, from the client's
/// slots.
fn objects_of(
  slots slots: List(#(Int, Int, Int)),
  achievement_id achievement_id: Int,
) -> List(Int) {
  list.filter_map(slots, fn(slot) {
    case slot.0 == achievement_id {
      True -> Ok(slot.2)
      False -> Error(Nil)
    }
  })
}

/// The slots among `expected` that the index of `tables` does not hold under the subject that
/// `subject` makes of the slot's object.
fn missing_from_index(
  expected expected: List(#(Int, Int, Int)),
  tables tables: table_store.Tables,
  subject subject: fn(Int) -> achievement_earn.Subject,
) -> List(#(Int, Int, Int)) {
  list.filter(expected, fn(slot) {
    !list.any(
      achievement_earn.slots_of(tables:, subject: subject(slot.2)),
      fn(held) { held.achievement_id == slot.0 && held.bit == slot.1 },
    )
  })
}

/// The faction asker whose prerequisites a real row names: a Dominion for the 18, else an Exile.
fn asker_of_row(row row: achievement.Achievement) -> Asker {
  case row.prerequisite_id == 18 || row.prerequisite_id_server == 18 {
    True -> achievement_support.dominion(level: 20)
    False -> achievement_support.exile(level: 20)
  }
}

// ---------------------------------------------------------------------------------------------
// The type 6 table
// ---------------------------------------------------------------------------------------------

pub fn type_6_needed_is_the_named_slot_count_test() -> Nil {
  use <- owned_test.run(60_000)
  // The rows the client drops: a slot of objectId 0, and a slot at a bit of 32 or more.
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002, 900_003]),
    achievement_support.listing(id: 20_002, quests: [900_001, 0, 900_003]),
    achievement_support.listing(
      id: 20_003,
      quests: list.index_map(list.repeat(0, 33), fn(_, index) {
        900_001 + index
      }),
    ),
    achievement_support.listing(id: 20_004, quests: []),
  ])
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 3
    as "three slots name three quests, whatever the value column says"
  assert achievement_earn.needed(tables:, achievement_id: 20_002) == 2
    as "a slot of objectId 0 is dropped, so two slots count"
  assert achievement_earn.needed(tables:, achievement_id: 20_003) == 32
    as "a slot at bit 32 or more is dropped, so 32 slots count of 33"
  assert achievement_earn.needed(tables:, achievement_id: 20_004) == 0
    as "a row with no slot needs none"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 6)
  let rows =
    achievement.all(real)
    |> list.filter(fn(row) { row.achievement_type_id == 6 })
  assert list.length(rows) == 436 as "the client's table has 436 type 6 rows"
  assert list.length(slots) == 1741
    as "they name 1,741 slots under the client's drop rules"
  let counts =
    list.map(rows, fn(row) {
      #(row.id, list.length(objects_of(slots:, achievement_id: row.id)))
    })
  assert list.filter_map(counts, fn(count) {
      case count.1 {
        0 -> Ok(count.0)
        _ -> Error(Nil)
      }
    })
    == slotless
    as "8 rows have no slot"
  assert list.fold(counts, 0, fn(most, count) { int.max(most, count.1) }) == 15
    as "no row has more than 15 slots"
  list.each(counts, fn(count) {
    assert achievement_earn.needed(tables: real, achievement_id: count.0)
      == count.1
      as "needed is the row's named slot count"
  })
}

pub fn every_type_6_slot_is_in_the_by_quest_index_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
    achievement_support.listing(id: 20_002, quests: [900_002, 900_003]),
  ])
  let expected = client_slots(tables:, type_id: 6)
  assert list.length(expected) == 48
    as "the fixture's six slots of 1059, the 38 of 5421, 5422, 6769 and 6770, and the four added ones"
  assert missing_from_index(expected:, tables:, subject: achievement_earn.Quest)
    == []
    as "every slot the client builds is in the index"
  assert achievement_earn.indexed(tables:, kind: achievement_earn.Quest)
    == [
      5039, 5040, 5041, 5044, 5045, 5162, 9474, 9478, 9480, 9481, 9485, 9488,
      9489, 9490, 9491, 9492, 9497, 9499, 9500, 9501, 9502, 9503, 9504, 9558,
      9559, 9560, 10_498, 10_499, 900_001, 900_002, 900_003,
    ]
    as "the index names each quest once, in ascending order"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let expected = client_slots(tables: real, type_id: 6)
  assert list.length(expected) == 1741 as "the client builds 1,741 slots"
  assert missing_from_index(
      expected:,
      tables: real,
      subject: achievement_earn.Quest,
    )
    == []
    as "every one of them is in the index"
  assert list.length(achievement_earn.indexed(
      tables: real,
      kind: achievement_earn.Quest,
    ))
    == 1597
    as "the index holds 1,597 distinct quests"
}

pub fn type_6_index_check_can_fail_test() -> Nil {
  use <- owned_test.run(60_000)
  let unedited = fixture_tables.shared()
  let expected = client_slots(tables: unedited, type_id: 6)
  assert list.length(expected) == 44
    as "the fixture's type 6 rows have 44 slots: six of 1059 and 38 of 5421, 5422, 6769 and 6770"
  assert missing_from_index(
      expected:,
      tables: unedited,
      subject: achievement_earn.Quest,
    )
    == []
    as "the unedited index holds every slot, so the check passes when nothing is missing"
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "AchievementChecklist",
      id: 939,
    )
  use edited <- fixture_tables.on_rows(rows:, reaching: [])
  assert missing_from_index(
      expected:,
      tables: edited,
      subject: achievement_earn.Quest,
    )
    == [#(1059, 4, 5041)]
    as "with the slot of checklist row 939 removed, the check names it"
}

// ---------------------------------------------------------------------------------------------
// The earn rule
// ---------------------------------------------------------------------------------------------

pub fn a_quest_ticks_every_slot_named_for_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002, 900_003]),
    achievement_support.listing(id: 20_002, quests: [900_010, 900_001]),
    achievement_support.listing(id: 20_003, quests: [900_001, 900_030]),
    achievement_support.listing(id: 20_004, quests: [900_020, 900_021]),
  ])
  let held = [achievement_support.ticked(id: 20_004, word_a: 1)]
  let asker = achievement_support.exile(level: 10)
  let in_three = earn(tables:, held:, quest_id: 900_001, asker:)
  assert in_three.changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 1),
      achievement_support.ticked(id: 20_002, word_a: 2),
      achievement_support.ticked(id: 20_003, word_a: 1),
    ]
    as "a quest in three achievements ticks its own bit of each, once, in ascending id; the held entry of 20004 stays out"
  assert in_three.unread == [] as "nothing was unreadable"
  let in_one = earn(tables:, held:, quest_id: 900_010, asker:)
  assert in_one.changes == [achievement_support.ticked(id: 20_002, word_a: 1)]
    as "a quest in one achievement ticks that one"
  let held_two = [
    achievement_support.ticked(id: 20_001, word_a: 4),
    achievement_support.ticked(id: 20_002, word_a: 1),
  ]
  assert earn(tables:, held: held_two, quest_id: 900_002, asker:).changes
    == [achievement_support.ticked(id: 20_001, word_a: 6)]
    as "the change holds the bits set so far with the new one"
}

pub fn a_quest_in_no_type_6_achievement_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert earn(tables:, held: [], quest_id: 900_001, asker:).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a quest the row names ticks it, so the table does read"
  let none = earn(tables:, held: [], quest_id: 900_500, asker:)
  assert none.changes == [] as "a quest no slot names changes nothing"
  assert none.unread == [] as "and reports nothing"
}

pub fn the_last_slot_completes_the_entry_and_sets_the_filetime_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002, 900_003]),
    achievement_support.listing(id: 20_002, quests: [
      900_010,
      900_011,
      900_012,
      900_013,
      900_014,
    ]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert earn(tables:, held: [], quest_id: 900_003, asker:).changes
    == [achievement_support.ticked(id: 20_001, word_a: 4)]
    as "the first slot of three does not complete it: the time stays 0"
  let held = [
    achievement_support.ticked(id: 20_001, word_a: 3),
    achievement_support.ticked(id: 20_002, word_a: 27),
  ]
  assert earn(tables:, held:, quest_id: 900_003, asker:).changes
    == [achievement_support.completed(id: 20_001, word_a: 7)]
    as "the third slot completes the entry: word A holds all three bits, word B stays 0, and the time is the FILETIME of the moment"
  assert earn(tables:, held:, quest_id: 900_012, asker:).changes
    == [achievement_support.completed(id: 20_002, word_a: 31)]
    as "the last of five slots, which sets bit 2 of 0b11011, completes it with all five bits"
}

pub fn a_slot_already_set_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002, 900_003]),
  ])
  let asker = achievement_support.exile(level: 10)
  let held = [achievement_support.ticked(id: 20_001, word_a: 1)]
  assert earn(tables:, held:, quest_id: 900_002, asker:).changes
    == [achievement_support.ticked(id: 20_001, word_a: 3)]
    as "a quest of a slot not yet set ticks it"
  let repeat = earn(tables:, held:, quest_id: 900_001, asker:)
  assert repeat.changes == []
    as "a repeat of the quest of a set slot changes nothing"
  assert repeat.unread == [] as "and reports nothing"
}

pub fn a_complete_entry_is_left_as_it_is_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
    achievement_support.listing(id: 20_002, quests: [900_001, 900_009]),
  ])
  let asker = achievement_support.exile(level: 10)
  let held = [achievement_support.completed(id: 20_001, word_a: 3)]
  assert earn(tables:, held:, quest_id: 900_001, asker:).changes
    == [achievement_support.ticked(id: 20_002, word_a: 1)]
    as "a complete entry is not in the changes, since a second time would raise the toast and add the points again; the other row ticks"
  assert earn(
      tables:,
      held: [achievement_support.completed(id: 20_001, word_a: 1)],
      quest_id: 900_002,
      asker:,
    ).changes
    == []
    as "an entry that is complete with a bit missing is left as it is too"
}

pub fn a_row_with_no_slots_never_completes_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: []),
      value: 5,
      flags: 2,
    ),
    achievement_support.listing(id: 20_002, quests: [900_001]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 0
    as "the row has no slot"
  assert earn(tables:, held: [], quest_id: 900_001, asker:).changes
    == [achievement_support.completed(id: 20_002, word_a: 1)]
    as "a quest completes the row it names, and never the row of value 5 with no slot"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let ticked_ids =
    achievement_earn.indexed(tables: real, kind: achievement_earn.Quest)
    |> list.flat_map(fn(quest_id) {
      list.flat_map(
        [
          achievement_support.dominion(level: 50),
          achievement_support.exile(level: 50),
        ],
        fn(asker) {
          achievement_support.changed_ids(earned: earn(
            tables: real,
            held: [],
            quest_id:,
            asker:,
          ))
        },
      )
    })
  assert ticked_ids != [] as "the quests of the client's table do tick rows"
  list.each(slotless, fn(achievement_id) {
    assert achievement_earn.needed(tables: real, achievement_id:) == 0
      as "the row has no slot"
    assert !list.contains(ticked_ids, achievement_id)
      as "no quest ticks or completes a row with no slot"
  })
}

pub fn a_hidden_row_ticks_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
      flags: 2,
    ),
  ])
  let asker = achievement_support.exile(level: 10)
  assert earn(tables:, held: [], quest_id: 900_001, asker:).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a row whose flags have bit 2 (a row the client's lists hide) still ticks: the client adds its points whatever the flags say"
}

pub fn a_guild_row_is_refused_by_the_earn_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let asker = achievement_support.exile(level: 10)
  let tables = fixture_tables.shared()
  assert earn(tables:, held: [], quest_id: 5040, asker:).changes
    == [achievement_support.ticked(id: 1059, word_a: 4)]
    as "the fixture's row 1059 ticks for an Exile at quest 5040, bit 2"
  use guild <- fixture_tables.changed(table: "Achievement", id: 1059, with: [
    #("flags", Integer(4)),
  ])
  let none = earn(tables: guild, held: [], quest_id: 5040, asker:)
  assert none.changes == []
    as "the same row with the flags bit 4 (a guild's achievement, whose points the client adds to the guild's) ticks nothing"
  assert none.unread == [] as "a guild row is refused, not unreadable"
}

pub fn a_shared_quest_ticks_only_the_askers_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
      prerequisite_id: achievement_support.dominion_only,
      prerequisite_id_server: achievement_support.dominion_only,
    ),
    Listed(
      ..achievement_support.listing(id: 20_002, quests: [900_001, 900_002]),
      prerequisite_id: achievement_support.exile_only,
      prerequisite_id_server: achievement_support.exile_only,
    ),
  ])
  let dominion = achievement_support.dominion(level: 10)
  let exile = achievement_support.exile(level: 10)
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 900_001,
      asker: dominion,
    ))
    == [20_001]
    as "a Dominion character ticks the Dominion's row of a shared quest only"
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 900_001,
      asker: exile,
    ))
    == [20_002]
    as "an Exile ticks the Exile's row only"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let ids_for = fn(quest_id, asker) {
    achievement_support.changed_ids(earned: earn(
      tables: real,
      held: [],
      quest_id:,
      asker:,
    ))
  }
  assert ids_for(8583, dominion) == [4131] as "quest 8583 of the Dominion"
  assert ids_for(8583, exile) == [4130] as "quest 8583 of the Exile"
  assert ids_for(9437, dominion) == [5280, 5281, 5286, 6032]
    as "quest 9437 of the Dominion: three shared rows and the Dominion's own"
  assert ids_for(9437, exile) == [5280, 5281, 5286, 6033]
    as "quest 9437 of the Exile: three shared rows and the Exile's own"
}

pub fn a_checklist_row_with_its_own_prerequisite_is_held_back_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(..achievement_support.listing(id: 20_001, quests: []), slots: [
      Slot(
        object_id: 900_001,
        object_id_alt: 0,
        prerequisite_id: achievement_support.exile_only,
      ),
      Slot(object_id: 900_002, object_id_alt: 0, prerequisite_id: 0),
    ]),
  ])
  let dominion = achievement_support.dominion(level: 10)
  let exile = achievement_support.exile(level: 10)
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 900_001,
      asker: exile,
    ))
    == [20_001]
    as "an Exile meets the slot's own prerequisite, so the slot ticks"
  assert earn(tables:, held: [], quest_id: 900_001, asker: dominion).changes
    == []
    as "a Dominion character does not, so the slot stays unset"
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 900_002,
      asker: dominion,
    ))
    == [20_001]
    as "the slot with no prerequisite ticks for the same character"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let human = fn(race_id) {
    let asker = achievement_support.dominion(level: 20)
    quest.Asker(..asker, player: prerequisite.Player(..asker.player, race_id:))
  }
  assert achievement_support.changed_ids(earned: earn(
      tables: real,
      held: [],
      quest_id: 6780,
      asker: human(1),
    ))
    |> list.contains(3509)
    as "row 4341 names Prerequisite 20289 (race 1 of the Dominion), so a Dominion human ticks achievement 3509 with quest 6780"
  assert !list.contains(
    achievement_support.changed_ids(earned: earn(
      tables: real,
      held: [],
      quest_id: 6780,
      asker: human(2),
    )),
    3509,
  )
    as "a Dominion character of another race is held back"
}

pub fn a_value_above_the_slot_count_still_completes_at_the_slot_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
      value: 9,
    ),
  ])
  let asker = achievement_support.exile(level: 10)
  assert earn(
      tables:,
      held: [achievement_support.ticked(id: 20_001, word_a: 1)],
      quest_id: 900_002,
      asker:,
    ).changes
    == [achievement_support.completed(id: 20_001, word_a: 3)]
    as "a row of value 9 and two slots completes at the second slot"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 6)
  let above =
    achievement.all(real)
    |> list.filter(fn(row) {
      row.achievement_type_id == 6
      && row.value > list.length(objects_of(slots:, achievement_id: row.id))
      && objects_of(slots:, achievement_id: row.id) != []
    })
  assert list.length(above) == 29
    as "29 rows with slots have a value above the slot count"
  list.each(above, fn(row) {
    let quests = objects_of(slots:, achievement_id: row.id)
    assert last_slot_earns(
        tables: real,
        row:,
        objects: quests,
        subject: achievement_earn.Quest,
      )
      == Some(achievement_support.completed(
        id: row.id,
        word_a: set_bits(count: list.length(quests)),
      ))
      as "the row completes at its slot count"
  })
}

pub fn the_five_value_between_rows_complete_at_the_slot_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: [
        900_001,
        900_002,
        900_003,
      ]),
      value: 2,
    ),
  ])
  let asker = achievement_support.exile(level: 10)
  assert earn(
      tables:,
      held: [achievement_support.ticked(id: 20_001, word_a: 3)],
      quest_id: 900_003,
      asker:,
    ).changes
    == [achievement_support.completed(id: 20_001, word_a: 7)]
    as "a row of value 2 and three slots completes at the third slot, as the client's needed count says"
  assert earn(
      tables:,
      held: [achievement_support.ticked(id: 20_001, word_a: 1)],
      quest_id: 900_002,
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_001, word_a: 3)]
    as "and not at the second"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 6)
  let five = [#(2352, 3), #(2353, 3), #(2354, 3), #(2355, 3), #(3490, 5)]
  list.each(five, fn(row) {
    let assert Ok(real_row) =
      achievement.get(tables: real, id: AchievementId(row.0))
    let quests = objects_of(slots:, achievement_id: row.0)
    assert list.length(quests) == row.1 as "the row's slot count"
    assert real_row.value < row.1 && real_row.value >= 2
      as "its value is between 2 and one less than the slot count"
    assert last_slot_earns(
        tables: real,
        row: real_row,
        objects: quests,
        subject: achievement_earn.Quest,
      )
      == Some(achievement_support.completed(
        id: row.0,
        word_a: set_bits(count: row.1),
      ))
      as "it completes at the slot count"
  })
}

/// The word A of an entry whose first `count` bits are set.
fn set_bits(count count: Int) -> Int {
  int.bitwise_shift_left(1, count) - 1
}

/// What the last slot's object earns for the row, for a character that holds every other slot's
/// bit: the change of the row, if it is among the changes. A quest is earned through the quest's
/// own entry point, a creature through the batch's.
fn last_slot_earns(
  tables tables: table_store.Tables,
  row row: achievement.Achievement,
  objects objects: List(Int),
  subject subject: fn(Int) -> achievement_earn.Subject,
) -> Option(HeldAchievement) {
  let assert Ok(last) = list.last(objects)
  let held = [
    achievement_support.ticked(
      id: row.id,
      word_a: set_bits(count: list.length(objects) - 1),
    ),
  ]
  let asker = asker_of_row(row:)
  let earned = case subject(last) {
    achievement_earn.Quest(quest_id:) -> earn(tables:, held:, quest_id:, asker:)
    creature ->
      achievement_support.earn_by(tables:, held:, subjects: [creature], asker:)
  }
  earned.changes
  |> list.find(fn(change) { change.achievement_id == row.id })
  |> option.from_result
}

// ---------------------------------------------------------------------------------------------
// The prerequisites of the achievement
// ---------------------------------------------------------------------------------------------

pub fn an_achievement_on_prerequisite_6232_never_ticks_for_a_player_level_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: [900_001, 900_002]),
      prerequisite_id: 6232,
    ),
    achievement_support.listing(id: 20_002, quests: [900_001, 900_002]),
  ])
  let levels = [1, 25, 50]
  let askers =
    list.flat_map(levels, fn(level) {
      [
        achievement_support.dominion(level:),
        achievement_support.exile(level:),
      ]
    })
  list.each(askers, fn(asker) {
    let earned = earn(tables:, held: [], quest_id: 900_001, asker:)
    assert achievement_support.changed_ids(earned:) == [20_002]
      as "the row of the same slots with no prerequisite ticks, and the row on Prerequisite 6232 (a level below 1) never does"
    assert earned.unread == [] as "a level condition is read, not unreadable"
  })
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 6)
  list.each(level_below_one, fn(achievement_id) {
    let assert Ok(row) =
      achievement.get(tables: real, id: AchievementId(achievement_id))
    assert row.prerequisite_id == 6232 as "the row names Prerequisite 6232"
    list.each(objects_of(slots:, achievement_id:), fn(quest_id) {
      list.each(askers, fn(asker) {
        assert !list.contains(
          achievement_support.changed_ids(earned: earn(
            tables: real,
            held: [],
            quest_id:,
            asker:,
          )),
          achievement_id,
        )
          as "no quest ticks it for a player of level 1, 25 or 50"
      })
    })
  })
}

pub fn a_prerequisite_id_server_alone_gates_the_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let exile = achievement_support.exile(level: 10)
  let tables = fixture_tables.shared()
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 5040,
      asker: exile,
    ))
    == [1059]
    as "the fixture's row 1059 names the Exile's prerequisite in both columns, so an Exile ticks it"
  use gated <- fixture_tables.changed(table: "Achievement", id: 1059, with: [
    #("prerequisiteIdServer", Integer(achievement_support.dominion_only)),
  ])
  let earned = earn(tables: gated, held: [], quest_id: 5040, asker: exile)
  assert earned.changes == []
    as "with only the server column naming the Dominion, the Exile's tick is refused, though prerequisiteId alone would pass"
  assert earned.unread == [] as "an unmet condition is not an unreadable one"
}

pub fn an_unreadable_prerequisite_ticks_nothing_and_is_reported_not_unmet_test() -> Nil {
  use <- owned_test.run(60_000)
  let exile = achievement_support.exile(level: 10)
  let tables = fixture_tables.shared()
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 5040,
      asker: exile,
    ))
    == [1059]
    as "the unchanged row ticks"
  use missing <- fixture_tables.changed(table: "Achievement", id: 1059, with: [
    #("prerequisiteIdServer", Integer(99_999)),
  ])
  let no_row = earn(tables: missing, held: [], quest_id: 5040, asker: exile)
  assert no_row.changes == [] as "a prerequisite with no row ticks nothing"
  assert no_row.unread
    == [
      achievement_earn.Unread(
        achievement_id: 1059,
        achievement_type_id: 6,
        prerequisite_id: 99_999,
        failure: quest.PrerequisiteBroken(error: quest.PrerequisiteNotLoaded(
          id: 99_999,
          error: prerequisite.NoPrerequisiteRow(id: id.PrerequisiteId(99_999)),
        )),
      ),
    ]
    as "and is reported as a row that did not load, which is not an unmet condition"
  use unread <- fixture_tables.changed(table: "Achievement", id: 1059, with: [
    #("prerequisiteIdServer", Integer(2287)),
  ])
  let unread_condition =
    earn(tables: unread, held: [], quest_id: 5040, asker: exile)
  assert unread_condition.changes == []
    as "a prerequisite whose condition the server cannot read (type 40, a vital percent) ticks nothing"
  assert unread_condition.unread
    == [
      achievement_earn.Unread(
        achievement_id: 1059,
        achievement_type_id: 6,
        prerequisite_id: 2287,
        failure: quest.PrerequisiteUnread(gap: quest.PrerequisiteType(
          prerequisite_type: 40,
        )),
      ),
    ]
    as "and is reported with the condition's type"
  use unmet <- fixture_tables.changed(table: "Achievement", id: 1059, with: [
    #("prerequisiteIdServer", Integer(achievement_support.dominion_only)),
  ])
  let ordinary = earn(tables: unmet, held: [], quest_id: 5040, asker: exile)
  assert ordinary.changes == []
  assert ordinary.unread == []
    as "an ordinary unmet condition is not reported as unread"
}

pub fn an_earned_bit_is_kept_when_a_gate_later_fails_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.listing(id: 20_001, quests: [
        900_001,
        900_002,
        900_003,
      ]),
      prerequisite_id: achievement_support.dominion_only,
    ),
  ])
  let dominion = achievement_support.dominion(level: 10)
  let exile = achievement_support.exile(level: 10)
  let first = earn(tables:, held: [], quest_id: 900_001, asker: dominion)
  assert first.changes == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the bit is earned while the gate holds"
  let held = first.changes
  let later = earn(tables:, held:, quest_id: 900_002, asker: exile)
  assert later.changes == []
    as "a later quest whose gate fails changes nothing: the held entry is not cleared, and no change removes it"
  assert held == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the held entry keeps its bit"
  assert achievement_support.changed_ids(earned: earn(
      tables:,
      held:,
      quest_id: 900_002,
      asker: dominion,
    ))
    == [20_001]
    as "when the gate holds again the entry goes on from the bit it kept"
}

// ---------------------------------------------------------------------------------------------
// The type 5 table
// ---------------------------------------------------------------------------------------------

/// Creature2 rows the fixture holds (roots): the slots of the added type 5 rows name them.
const beast = 73_464

const dagun = 73_465

const bot = 24_099

const bruiser = 12_516

const protector = 11_388

const ranged = 11_950

/// A number no Creature2 row holds.
const no_creature = 990_001

/// Whether a Prerequisite that the row names, in either column, holds a condition of one of
/// these types in its three condition columns.
fn behind(
  tables tables: table_store.Tables,
  row row: achievement.Achievement,
  types types: List(Int),
) -> Bool {
  list.any(
    [row.prerequisite_id, row.prerequisite_id_server],
    fn(prerequisite_id) {
      case
        prerequisite_table.get(tables:, id: id.PrerequisiteId(prerequisite_id))
      {
        Ok(found) ->
          list.any(
            [
              found.prerequisite_type_id0,
              found.prerequisite_type_id1,
              found.prerequisite_type_id2,
            ],
            list.contains(types, _),
          )
        Error(Nil) -> False
      }
    },
  )
}

/// Whether the row names this prerequisite in either column.
fn on_prerequisite(
  row row: achievement.Achievement,
  prerequisite_id prerequisite_id: Int,
) -> Bool {
  row.prerequisite_id == prerequisite_id
  || row.prerequisite_id_server == prerequisite_id
}

/// The type 5 rows of the client's table that are not a guild's and name no prerequisite.
fn unrestricted_rows(
  tables tables: table_store.Tables,
) -> List(achievement.Achievement) {
  achievement_support.rows_of_type(
    tables:,
    type_id: achievement_support.creature_checklist_type,
  )
  |> list.filter(fn(row) {
    achievement_book.is_listed(row:)
    && row.prerequisite_id == 0
    && row.prerequisite_id_server == 0
  })
}

/// What the creatures of a row's slots, met in one batch, earn a character that holds nothing.
fn batch_of_row(
  tables tables: table_store.Tables,
  slots slots: List(#(Int, Int, Int)),
  row row: achievement.Achievement,
  asker asker: Asker,
) -> achievement_earn.Earned {
  achievement_support.earn_by(
    tables:,
    held: [],
    subjects: list.map(
      objects_of(slots:, achievement_id: row.id),
      achievement_earn.Creature,
    ),
    asker:,
  )
}

/// The number of slots the index holds under a creature, for each creature it holds.
fn slots_per_creature(tables tables: table_store.Tables) -> List(#(Int, Int)) {
  list.map(
    achievement_earn.indexed(tables:, kind: achievement_earn.Creature),
    fn(creature_id) {
      #(
        creature_id,
        list.length(achievement_earn.slots_of(
          tables:,
          subject: achievement_earn.Creature(creature_id),
        )),
      )
    },
  )
}

pub fn a_slot_is_named_only_by_a_row_of_its_types_table_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [
      beast,
      no_creature,
      dagun,
    ]),
    achievement_support.listing(id: 20_002, quests: [900_001, 900_002]),
  ])
  let creature_slots = client_slots(tables:, type_id: 5)
  assert creature_slots
    == [#(20_001, 0, beast), #(20_001, 1, no_creature), #(20_001, 2, dagun)]
    as "the client builds the three type 5 slots of the added row"
  assert named_by_a_row(tables:, type_id: 5, slots: creature_slots)
    == [#(20_001, 0, beast), #(20_001, 2, dagun)]
    as "a type 5 slot re-pointed at a missing Creature2 row is not named"
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 2
    as "so the row needs two slots, not three"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Creature(no_creature),
    )
    == []
    as "and the creature that has no row names no slot"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Creature(dagun),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 2, prerequisite_id: 0),
    ]
    as "the slot after it keeps its own bit"
  assert result.is_error(quest2.get(tables:, id: Quest2Id(900_001)))
    as "the type 6 row's quests are numbers no Quest2 row holds"
  assert achievement_earn.needed(tables:, achievement_id: 20_002) == 2
    as "a type 6 slot is named as before: by an objectId that is not 0"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Quest(900_001),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_002, bit: 0, prerequisite_id: 0),
    ]
    as "and the quest names it"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let creature_slots = client_slots(tables: real, type_id: 5)
  assert list.length(creature_slots) == 539
    as "the client builds 539 type 5 slots"
  assert list.length(named_by_a_row(
      tables: real,
      type_id: 5,
      slots: creature_slots,
    ))
    == 539
    as "all 539 name a Creature2 row"
  let quest_slots = client_slots(tables: real, type_id: 6)
  assert list.length(quest_slots) == 1741
    as "the client builds 1,741 type 6 slots"
  assert list.length(named_by_a_row(
      tables: real,
      type_id: 6,
      slots: quest_slots,
    ))
    == 1741
    as "all 1,741 name a Quest2 row, so naming a type 6 slot through Quest2 would drop none"
}

pub fn type_5_needed_is_the_named_slot_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.creature_listing(id: 20_001, creatures: [
        beast,
        dagun,
        bot,
      ]),
      value: 9,
    ),
    achievement_support.creature_listing(id: 20_002, creatures: [beast, 0, bot]),
    achievement_support.creature_listing(
      id: 20_003,
      creatures: list.repeat(beast, 33),
    ),
    achievement_support.creature_listing(id: 20_004, creatures: []),
  ])
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 3
    as "three slots name three creatures, whatever the value column says"
  assert achievement_earn.needed(tables:, achievement_id: 20_002) == 2
    as "a slot of objectId 0 names no Creature2 row, so two slots count"
  assert achievement_earn.needed(tables:, achievement_id: 20_003) == 32
    as "a slot at bit 32 or more is dropped, so 32 slots count of 33"
  assert achievement_earn.needed(tables:, achievement_id: 20_004) == 0
    as "a row with no slot needs none"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let rows = achievement_support.rows_of_type(tables: real, type_id: 5)
  let slots = client_slots(tables: real, type_id: 5)
  assert list.length(rows) == 135 as "the client's table has 135 type 5 rows"
  assert list.length(slots) == 539 as "they name 539 slots"
  let counts =
    list.map(rows, fn(row) {
      #(row.id, list.length(objects_of(slots:, achievement_id: row.id)))
    })
  assert list.all(counts, fn(count) { count.1 > 0 }) as "no row is empty"
  assert list.fold(counts, 0, fn(most, count) { int.max(most, count.1) }) == 22
    as "no row has more than 22 slots"
  list.each(counts, fn(count) {
    assert achievement_earn.needed(tables: real, achievement_id: count.0)
      == count.1
      as "needed is the row's named slot count"
  })
  let #(guild, others) =
    list.partition(rows, fn(row) { !achievement_book.is_listed(row:) })
  let behind_unread =
    list.filter(others, behind(tables: real, row: _, types: [193, 290]))
  let on_6232 =
    list.filter(others, on_prerequisite(row: _, prerequisite_id: 6232))
  assert list.length(guild) == 28 as "28 rows are a guild's (flags bit 4)"
  assert list.length(behind_unread) == 42
    as "42 of the others sit behind prerequisite type 193 or 290"
  assert list.length(on_6232) == 8 as "8 are on prerequisite 6232"
  assert list.length(
      list.filter(others, fn(row) {
        !list.contains(behind_unread, row) && !list.contains(on_6232, row)
      }),
    )
    == 57
    as "which leaves 57 rows that are none of the three"
}

pub fn every_type_5_slot_is_in_the_by_creature_index_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [beast, dagun]),
    achievement_support.creature_listing(id: 20_002, creatures: [dagun, bot]),
  ])
  let expected = client_slots(tables:, type_id: 5)
  assert list.length(expected) == 4
    as "the fixture holds no type 5 row, so the slots are the four added ones"
  assert missing_from_index(
      expected:,
      tables:,
      subject: achievement_earn.Creature,
    )
    == []
    as "every slot the client builds is in the index"
  assert achievement_earn.indexed(tables:, kind: achievement_earn.Creature)
    == [bot, beast, dagun]
    as "the index names each creature once, in ascending order"
  assert slots_per_creature(tables:) == [#(bot, 1), #(beast, 1), #(dagun, 2)]
    as "dagun is in two slots"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let expected = client_slots(tables: real, type_id: 5)
  assert list.length(expected) == 539 as "the client builds 539 slots"
  assert missing_from_index(
      expected:,
      tables: real,
      subject: achievement_earn.Creature,
    )
    == []
    as "every one of them is in the index"
  let per_creature = slots_per_creature(tables: real)
  assert list.length(per_creature) == 428
    as "the index holds 428 distinct creatures"
  assert list.fold(per_creature, 0, fn(total, creature) { total + creature.1 })
    == 539
    as "and no slot more than the client builds"
  assert list.length(list.filter(per_creature, fn(creature) { creature.1 > 1 }))
    == 53
    as "53 creatures are in more than one slot"
  assert list.fold(per_creature, 0, fn(most, creature) {
      int.max(most, creature.1)
    })
    == 4
    as "none is in more than 4"
}

pub fn a_type_5_row_of_object_0_does_not_take_its_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  // Type 5 is class 1 in `ClassifyAchievementType` 0x1406428d0, so `BuildAchievementRecords`
  // 0x1406431b0 drops its objectId 0 row before it tests whether the bit is taken: the later row
  // on bit 0, which names a creature, takes the bit.
  let rows =
    achievement_support.listed_rows(rows: fixture_tables.rows(), listed: [
      achievement_support.creature_listing(id: 20_001, creatures: [0, dagun]),
    ])
  let assert Ok(rows) =
    fixture_tables.add(
      rows:,
      table: "AchievementChecklist",
      copy_of: achievement_support.first_checklist_id,
      id: achievement_support.first_checklist_id + 50,
      with: [
        #("achievementId", Integer(20_001)),
        #("bit", Integer(0)),
        #("objectId", Integer(beast)),
      ],
    )
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 2
    as "the objectId 0 row is dropped, so the row on bit 0 that names a creature and the row on bit 1 both name one"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker: achievement_support.exile(level: 10),
    ).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "and that creature ticks bit 0"
}

pub fn the_index_checks_can_fail_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    achievement_support.listed_rows(rows: fixture_tables.rows(), listed: [
      achievement_support.creature_listing(id: 20_001, creatures: [
        beast,
        dagun,
        bot,
      ]),
    ])
  let second_slot = achievement_support.first_checklist_id + 1
  use whole <- fixture_tables.on_rows(rows:, reaching: [])
  let expected = client_slots(tables: whole, type_id: 5)
  assert list.length(expected) == 3 as "the added row has three slots"
  assert missing_from_index(
      expected:,
      tables: whole,
      subject: achievement_earn.Creature,
    )
    == []
    as "the unedited index holds every slot, so the check passes when nothing is missing"
  assert list.length(named_by_a_row(tables: whole, type_id: 5, slots: expected))
    == 3
    as "and all three name a Creature2 row"
  let assert Ok(removed) =
    fixture_tables.remove(rows:, table: "AchievementChecklist", id: second_slot)
  use without <- fixture_tables.on_rows(rows: removed, reaching: [])
  assert missing_from_index(
      expected:,
      tables: without,
      subject: achievement_earn.Creature,
    )
    == [#(20_001, 1, dagun)]
    as "with the second slot's checklist row removed, the check names it"
  let assert Ok(repointed) =
    fixture_tables.change(
      rows:,
      table: "AchievementChecklist",
      id: second_slot,
      with: [#("objectId", Integer(no_creature))],
    )
  use missing <- fixture_tables.on_rows(rows: repointed, reaching: [])
  assert list.length(named_by_a_row(
      tables: missing,
      type_id: 5,
      slots: client_slots(tables: missing, type_id: 5),
    ))
    == 2
    as "with the second slot re-pointed at a missing Creature2 row, the count of named slots falls by one"
  assert achievement_earn.needed(tables: missing, achievement_id: 20_001) == 2
    as "and so does the row's needed count"
}

pub fn a_creature_id_equal_to_a_quest_id_ticks_only_its_own_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [beast, dagun]),
    achievement_support.listing(id: 20_002, quests: [beast, 900_002]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "the creature ticks the type 5 slot of the number, not the type 6 slot"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Quest(beast)],
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_002, word_a: 1)]
    as "the quest ticks the type 6 slot of the same number, not the type 5 slot"
  assert earn(tables:, held: [], quest_id: beast, asker:).changes
    == [achievement_support.ticked(id: 20_002, word_a: 1)]
    as "the quest entry point reads the same"
  assert achievement_support.changed_ids(earned: achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [
        achievement_earn.Creature(beast),
        achievement_earn.Quest(beast),
      ],
      asker:,
    ))
    == [20_001, 20_002]
    as "both in one batch tick both"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [
        achievement_earn.Quest(dagun),
        achievement_earn.Creature(900_002),
      ],
      asker:,
    ).changes
    == []
    as "a quest numbered as a creature's slot, and a creature numbered as a quest's slot, name nothing"
}

// ---------------------------------------------------------------------------------------------
// The type 5 earn rule
// ---------------------------------------------------------------------------------------------

pub fn a_creature_ticks_every_type_5_slot_naming_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [bruiser, beast]),
    achievement_support.creature_listing(id: 20_002, creatures: [dagun, bruiser]),
    achievement_support.creature_listing(id: 20_003, creatures: [
      bruiser,
      bot,
      ranged,
    ]),
    achievement_support.creature_listing(id: 20_004, creatures: [
      protector,
      bruiser,
    ]),
    achievement_support.creature_listing(id: 20_005, creatures: [ranged, ranged]),
  ])
  let asker = achievement_support.exile(level: 10)
  let by = fn(creature_id) {
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(creature_id)],
      asker:,
    )
  }
  assert by(protector).changes
    == [achievement_support.ticked(id: 20_004, word_a: 1)]
    as "a creature in one slot ticks its bit of that achievement"
  assert by(bruiser).changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 1),
      achievement_support.ticked(id: 20_002, word_a: 2),
      achievement_support.ticked(id: 20_003, word_a: 1),
      achievement_support.ticked(id: 20_004, word_a: 2),
    ]
    as "a creature in four slots ticks its own bit of each of the four, once, in ascending id"
  assert by(ranged).changes
    == [
      achievement_support.ticked(id: 20_003, word_a: 4),
      achievement_support.completed(id: 20_005, word_a: 3),
    ]
    as "a creature in two slots of one achievement ticks both bits in one change"
  assert by(bruiser).unread == [] as "nothing was unreadable"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  // A kill of a creature that a type 1 row of one kill names also completes that row, which is
  // no slot of the creature: 67 creatures are named by both a type 5 slot and such a row.
  let one_kill_rows =
    list.filter(
      achievement_support.rows_of_type(
        tables: real,
        type_id: achievement_support.kill_counter_type,
      ),
      fn(row) { row.value <= 1 },
    )
  let ticked =
    list.flat_map(
      achievement_earn.indexed(tables: real, kind: achievement_earn.Creature),
      fn(creature_id) {
        list.flat_map(
          [
            achievement_support.dominion(level: 50),
            achievement_support.exile(level: 50),
          ],
          fn(asker) {
            let ids =
              achievement_support.changed_ids(
                earned: achievement_support.earn_by(
                  tables: real,
                  held: [],
                  subjects: [achievement_earn.Creature(creature_id)],
                  asker:,
                ),
              )
            assert ids == list.unique(list.sort(ids, int.compare))
              as "each achievement is emitted once, in ascending id"
            list.each(ids, fn(achievement_id) {
              let in_a_slot =
                list.any(
                  achievement_earn.slots_of(
                    tables: real,
                    subject: achievement_earn.Creature(creature_id),
                  ),
                  fn(slot) { slot.achievement_id == achievement_id },
                )
              let in_a_counter =
                list.any(one_kill_rows, fn(row) {
                  row.id == achievement_id && row.object_id == creature_id
                })
              let in_a_meta =
                list.any(ids, fn(listed_id) {
                  list.any(
                    achievement_earn.slots_of(
                      tables: real,
                      subject: achievement_earn.Achievement(listed_id),
                    ),
                    fn(slot) { slot.achievement_id == achievement_id },
                  )
                })
              assert in_a_slot || in_a_counter || in_a_meta
                as "and a slot of it names the creature, or a type 1 row of one kill does, or it is a meta that lists an achievement the kill completed"
            })
            ids
          },
        )
      },
    )
  assert ticked != [] as "the creatures of the client's table do tick rows"
}

pub fn a_creature_in_no_slot_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [beast, dagun]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a creature the row names ticks it, so the table does read"
  let none =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [
        achievement_earn.Creature(protector),
        achievement_earn.Creature(no_creature),
        achievement_earn.Creature(0),
      ],
      asker:,
    )
  assert none.changes == [] as "creatures no slot names change nothing"
  assert none.unread == [] as "and report nothing"
  let empty =
    achievement_support.earn_by(tables:, held: [], subjects: [], asker:)
  assert empty.changes == [] as "an empty batch changes nothing"
  assert empty.unread == [] as "and reports nothing"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let outside =
    creature2.all(real)
    |> list.filter(fn(row) {
      !achievement_earn.names(
        tables: real,
        subject: achievement_earn.Creature(row.id),
      )
    })
    |> list.take(50)
  assert list.length(outside) == 50
    as "the client's Creature2 table holds creatures that no slot or counter names"
  let subjects =
    list.map(outside, fn(row) { achievement_earn.Creature(row.id) })
  let dominion = achievement_support.dominion(level: 50)
  let for_none =
    achievement_support.earn_by(
      tables: real,
      held: [],
      subjects:,
      asker: dominion,
    )
  assert for_none.changes == [] as "none of them changes anything"
  assert for_none.unread == [] as "or is reported"
  let slots = client_slots(tables: real, type_id: 5)
  let assert [row, ..] = unrestricted_rows(tables: real)
  assert achievement_support.changed_ids(earned: batch_of_row(
      tables: real,
      slots:,
      row:,
      asker: dominion,
    ))
    == [row.id]
    as "while the creatures of a row with no prerequisite tick it"
}

pub fn the_last_creature_completes_the_entry_with_the_given_filetime_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [
      beast,
      dagun,
      bot,
    ]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(bot)],
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_001, word_a: 4)]
    as "the first creature of three does not complete it: the time stays 0"
  let held = [achievement_support.ticked(id: 20_001, word_a: 3)]
  assert achievement_support.earn_by(
      tables:,
      held:,
      subjects: [achievement_earn.Creature(bot)],
      asker:,
    ).changes
    == [achievement_support.completed(id: 20_001, word_a: 7)]
    as "the third creature completes the entry: word A holds all three bits, word B stays 0, and the time is the FILETIME of the moment"
  let given = 134_410_736_000_000_000
  assert achievement_earn.earned_by(
      tables:,
      held:,
      subjects: [achievement_earn.Creature(bot)],
      asker:,
      now_filetime: given,
    ).changes
    == [achievement_support.held(id: 20_001, word_a: 7, completed: given)]
    as "the time is the FILETIME the caller passed, not a converted Unix time"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let rows = unrestricted_rows(tables: real)
  assert list.length(rows) == 42
    as "42 type 5 rows have no guild flag and no prerequisite"
  list.each(rows, fn(row) {
    let creatures = objects_of(slots:, achievement_id: row.id)
    assert last_slot_earns(
        tables: real,
        row:,
        objects: creatures,
        subject: achievement_earn.Creature,
      )
      == Some(achievement_support.completed(
        id: row.id,
        word_a: set_bits(count: list.length(creatures)),
      ))
      as "the last creature of the row completes it with every bit set and the given time"
  })
}

pub fn a_set_slot_or_a_complete_entry_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [
      beast,
      dagun,
      bot,
    ]),
    achievement_support.creature_listing(id: 20_002, creatures: [beast, ranged]),
  ])
  let asker = achievement_support.exile(level: 10)
  let by = fn(held, creature_id) {
    achievement_support.earn_by(
      tables:,
      held:,
      subjects: [achievement_earn.Creature(creature_id)],
      asker:,
    )
  }
  assert by([achievement_support.ticked(id: 20_001, word_a: 1)], dagun).changes
    == [achievement_support.ticked(id: 20_001, word_a: 3)]
    as "a creature of a slot not yet set ticks it"
  let repeat =
    by(
      [
        achievement_support.ticked(id: 20_001, word_a: 1),
        achievement_support.ticked(id: 20_002, word_a: 1),
      ],
      beast,
    )
  assert repeat.changes == []
    as "a repeat of the creature of a set slot changes nothing"
  assert repeat.unread == [] as "and reports nothing"
  assert by([achievement_support.ticked(id: 20_001, word_a: 3)], bot).changes
    == [achievement_support.completed(id: 20_001, word_a: 7)]
    as "the last creature of an open entry completes it"
  assert by([achievement_support.completed(id: 20_001, word_a: 7)], bot).changes
    == []
    as "a creature after completion changes nothing, since a second time would raise the toast and add the points again"
  assert by([achievement_support.completed(id: 20_001, word_a: 1)], dagun).changes
    == []
    as "an entry that is complete with a bit missing is left as it is too"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let dominion = achievement_support.dominion(level: 20)
  list.each(unrestricted_rows(tables: real), fn(row) {
    let creatures = objects_of(slots:, achievement_id: row.id)
    let all_bits = set_bits(count: list.length(creatures))
    let subjects = list.map(creatures, achievement_earn.Creature)
    assert achievement_support.changed_ids(earned: achievement_support.earn_by(
        tables: real,
        held: [],
        subjects:,
        asker: dominion,
      ))
      |> list.contains(row.id)
      as "the creatures of the row tick it when it is not held"
    assert !list.contains(
      achievement_support.changed_ids(earned: achievement_support.earn_by(
        tables: real,
        held: [achievement_support.completed(id: row.id, word_a: all_bits)],
        subjects:,
        asker: dominion,
      )),
      row.id,
    )
      as "and nothing once it is complete"
    assert !list.contains(
      achievement_support.changed_ids(earned: achievement_support.earn_by(
        tables: real,
        held: [achievement_support.ticked(id: row.id, word_a: all_bits)],
        subjects:,
        asker: dominion,
      )),
      row.id,
    )
      as "or when every slot is set"
  })
}

pub fn a_type_5_guild_row_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.creature_listing(id: 20_001, creatures: [
        beast,
        dagun,
      ]),
      flags: 4,
    ),
    achievement_support.creature_listing(id: 20_002, creatures: [beast]),
  ])
  let asker = achievement_support.exile(level: 10)
  let by_beast =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker:,
    )
  assert by_beast.changes
    == [achievement_support.completed(id: 20_002, word_a: 1)]
    as "a creature in a guild row and an ordinary one ticks the ordinary one only"
  assert by_beast.unread == [] as "a guild row is refused, not unreadable"
  let by_dagun =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(dagun)],
      asker:,
    )
  assert by_dagun.changes == []
    as "a creature that only the guild row names ticks nothing: the row has the flags bit 4, a guild's achievement whose points the client adds to the guild's"
  assert by_dagun.unread == [] as "and reports nothing"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let guild =
    achievement_support.rows_of_type(tables: real, type_id: 5)
    |> list.filter(fn(row) { !achievement_book.is_listed(row:) })
  assert list.length(guild) == 28
    as "the client's table has 28 type 5 guild rows"
  let askers = [
    achievement_support.dominion(level: 50),
    achievement_support.exile(level: 50),
  ]
  list.each(guild, fn(row) {
    list.each(askers, fn(asker) {
      let earned = batch_of_row(tables: real, slots:, row:, asker:)
      assert !list.contains(achievement_support.changed_ids(earned:), row.id)
        as "no creature of a guild row ticks it"
      assert list.all(earned.unread, fn(unread) {
        unread.achievement_id != row.id
      })
        as "and it is refused, not reported"
    })
  })
  let assert [open, ..] = unrestricted_rows(tables: real)
  assert achievement_support.changed_ids(earned: batch_of_row(
      tables: real,
      slots:,
      row: open,
      asker: achievement_support.dominion(level: 50),
    ))
    == [open.id]
    as "while a row that is not a guild's ticks"
}

pub fn a_row_on_prerequisite_6232_never_ticks_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.creature_listing(id: 20_001, creatures: [
        beast,
        dagun,
      ]),
      prerequisite_id: 6232,
    ),
    achievement_support.creature_listing(id: 20_002, creatures: [beast, dagun]),
  ])
  let askers =
    list.flat_map([1, 25, 50], fn(level) {
      [
        achievement_support.dominion(level:),
        achievement_support.exile(level:),
      ]
    })
  list.each(askers, fn(asker) {
    let earned =
      achievement_support.earn_by(
        tables:,
        held: [],
        subjects: [achievement_earn.Creature(beast)],
        asker:,
      )
    assert achievement_support.changed_ids(earned:) == [20_002]
      as "the row of the same slots with no prerequisite ticks, and the row on Prerequisite 6232 (a level below 1) never does"
    assert earned.unread == [] as "a level condition is read, not unreadable"
  })
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let on_6232 =
    achievement_support.rows_of_type(tables: real, type_id: 5)
    |> list.filter(fn(row) {
      achievement_book.is_listed(row:)
      && on_prerequisite(row:, prerequisite_id: 6232)
    })
  assert list.length(on_6232) == 8
    as "the client's table has 8 type 5 rows on 6232 that are not a guild's"
  list.each(on_6232, fn(row) {
    list.each(askers, fn(asker) {
      let earned = batch_of_row(tables: real, slots:, row:, asker:)
      assert !list.contains(achievement_support.changed_ids(earned:), row.id)
        as "no creature ticks it for a player of level 1, 25 or 50"
      assert list.all(earned.unread, fn(unread) {
        unread.achievement_id != row.id
      })
        as "and the level condition is read"
    })
  })
  let assert [open, ..] = unrestricted_rows(tables: real)
  assert achievement_support.changed_ids(earned: batch_of_row(
      tables: real,
      slots:,
      row: open,
      asker: achievement_support.dominion(level: 1),
    ))
    == [open.id]
    as "while a row with no prerequisite ticks at level 1"
}

pub fn a_row_behind_an_unread_prerequisite_type_ticks_only_where_an_other_condition_holds_and_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    achievement_support.prerequisite_of_type(
      rows: fixture_tables.rows(),
      id: 900_005,
      type_id: 5,
    )
  let rows =
    achievement_support.prerequisite_of_type(rows:, id: 900_006, type_id: 5)
  let rows =
    achievement_support.listed_rows(rows:, listed: [
      Listed(
        ..achievement_support.creature_listing(id: 20_001, creatures: [
          beast,
          dagun,
        ]),
        prerequisite_id_server: 900_005,
      ),
      Listed(
        ..achievement_support.creature_listing(id: 20_002, creatures: [
          beast,
          dagun,
        ]),
        prerequisite_id_server: 900_006,
      ),
      achievement_support.creature_listing(id: 20_003, creatures: [beast]),
    ])
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let earned =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker: achievement_support.exile(level: 10),
    )
  assert earned.changes
    == [achievement_support.completed(id: 20_003, word_a: 1)]
    as "the rows behind a type 5 prerequisite tick nothing; the row with no prerequisite ticks"
  let unread_of = fn(achievement_id, prerequisite_id, prerequisite_type) {
    achievement_earn.Unread(
      achievement_id:,
      achievement_type_id: 5,
      prerequisite_id:,
      failure: quest.PrerequisiteUnread(gap: quest.PrerequisiteType(
        prerequisite_type:,
      )),
    )
  }
  assert earned.unread
    == [unread_of(20_001, 900_005, 5), unread_of(20_002, 900_006, 5)]
    as "each is reported with the type the server cannot read, which is not an unmet condition"
  let assert [first, ..] = earned.unread
  assert string.contains(
    achievement_earn.describe(unread: first),
    "type 5 achievement 20001",
  )
    as "the sentence names the achievement's type"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let behind_unread =
    achievement_support.rows_of_type(tables: real, type_id: 5)
    |> list.filter(fn(row) {
      achievement_book.is_listed(row:)
      && behind(tables: real, row:, types: [193, 290])
    })
  assert list.length(behind_unread) == 42
    as "the client's table has 42 such rows"
  assert list.length(
      list.filter(behind_unread, behind(tables: real, row: _, types: [193])),
    )
    == 32
    as "32 of them behind type 193"
  // Level 10 is outside every level the 193 rows' other condition holds at: the windows 17 to 23,
  // 22 to 28, 32 to 38 and 38 to 42, and level 50. Both types are read: the 193 never holds (an
  // empty check in the client), and 290 reads the world prime level the server tells (0).
  let asker = achievement_support.exile(level: 10)
  let ticked_at_10 =
    list.filter(behind_unread, fn(row) {
      let earned = batch_of_row(tables: real, slots:, row:, asker:)
      assert earned.unread == [] as "neither type is reported as unread"
      list.contains(achievement_support.changed_ids(earned:), row.id)
    })
  assert list.map(ticked_at_10, fn(row) { row.id })
    == [4738, 4739, 4740, 4741, 4743]
    as "at level 10 only the 5 rows behind type 290 at most the level 0 tick"
  assert list.all(ticked_at_10, behind(tables: real, row: _, types: [290]))
    as "and they are behind type 290"
  let levels = list.index_map(list.repeat(Nil, 50), fn(_, index) { index + 1 })
  let ticks_at_some_level = fn(row: achievement.Achievement) {
    list.any(levels, fn(level) {
      list.any(
        [
          achievement_support.exile(level:),
          achievement_support.dominion(level:),
        ],
        fn(asker) {
          list.contains(
            achievement_support.changed_ids(earned: batch_of_row(
              tables: real,
              slots:,
              row:,
              asker:,
            )),
            row.id,
          )
        },
      )
    })
  }
  let can_tick = list.filter(behind_unread, ticks_at_some_level)
  assert list.length(can_tick) == 37
    as "37 of the 42 tick at some level from 1 to 50: the 32 whose or holds by its other condition, and the 5 at most level 0"
  let never =
    list.filter(behind_unread, fn(row) { !list.contains(can_tick, row) })
  assert list.map(never, fn(row) { row.id }) == [7181, 7182, 7183, 7184, 7186]
    as "the other 5 tick at no level from 1 to 50: they ask the world prime level to be 1"
  assert list.all(never, behind(tables: real, row: _, types: [290]))
    as "they are behind type 290"
  let in_window =
    list.filter(behind_unread, on_prerequisite(row: _, prerequisite_id: 18_938))
  assert list.length(in_window) == 2
    as "2 of them ask for type 193 or the level window 17 to 23"
  list.each(in_window, fn(row) {
    let earned =
      batch_of_row(
        tables: real,
        slots:,
        row:,
        asker: achievement_support.exile(level: 20),
      )
    assert list.contains(achievement_support.changed_ids(earned:), row.id)
      as "inside the window the other condition holds, so the row ticks"
    assert earned.unread == [] as "and nothing is reported as unread"
  })
}

pub fn a_faction_row_ticks_only_the_askers_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.creature_listing(id: 20_001, creatures: [
        beast,
        dagun,
      ]),
      prerequisite_id: achievement_support.dominion_only,
      prerequisite_id_server: achievement_support.dominion_only,
    ),
    Listed(
      ..achievement_support.creature_listing(id: 20_002, creatures: [
        beast,
        dagun,
      ]),
      prerequisite_id: achievement_support.exile_only,
      prerequisite_id_server: achievement_support.exile_only,
    ),
  ])
  let by_beast = fn(asker) {
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker:,
    )
  }
  let dominion = by_beast(achievement_support.dominion(level: 10))
  assert achievement_support.changed_ids(earned: dominion) == [20_001]
    as "a Dominion character ticks the Dominion's row of a shared creature only"
  assert dominion.unread == []
    as "the Exile's row is not met, which is not reported"
  let exile = by_beast(achievement_support.exile(level: 10))
  assert achievement_support.changed_ids(earned: exile) == [20_002]
    as "an Exile ticks the Exile's row only"
  assert exile.unread == [] as "and the Dominion's row is not reported"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let on_faction = fn(prerequisite_id) {
    achievement_support.rows_of_type(tables: real, type_id: 5)
    |> list.filter(fn(row) {
      achievement_book.is_listed(row:)
      && row.prerequisite_id == prerequisite_id
      && row.prerequisite_id_server == prerequisite_id
    })
  }
  let dominion_rows = on_faction(achievement_support.dominion_only)
  let exile_rows = on_faction(achievement_support.exile_only)
  assert list.length(dominion_rows) == 6
    as "6 type 5 rows ask for the Dominion in both columns"
  assert list.length(exile_rows) == 8 as "and 8 ask for the Exile"
  let ids_of = fn(rows, asker) {
    list.flat_map(rows, fn(row) {
      achievement_support.changed_ids(earned: batch_of_row(
        tables: real,
        slots:,
        row:,
        asker:,
      ))
      |> list.filter(fn(id) { id == row.id })
    })
  }
  let dominion_asker = achievement_support.dominion(level: 20)
  let exile_asker = achievement_support.exile(level: 20)
  assert ids_of(dominion_rows, dominion_asker)
    == list.map(dominion_rows, fn(row) { row.id })
    as "a Dominion character ticks each of the Dominion's rows"
  assert ids_of(dominion_rows, exile_asker) == [] as "and an Exile none of them"
  assert ids_of(exile_rows, exile_asker)
    == list.map(exile_rows, fn(row) { row.id })
    as "an Exile ticks each of the Exile's rows"
  assert ids_of(exile_rows, dominion_asker) == []
    as "and a Dominion character none of them"
}

// ---------------------------------------------------------------------------------------------
// The batch
// ---------------------------------------------------------------------------------------------

pub fn a_batch_folds_into_one_change_per_achievement_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [
      beast,
      dagun,
      bot,
    ]),
    achievement_support.creature_listing(id: 20_002, creatures: [dagun, beast]),
    achievement_support.creature_listing(id: 20_003, creatures: [bot, ranged]),
    achievement_support.listing(id: 20_004, quests: [900_001, 900_002]),
  ])
  let asker = achievement_support.exile(level: 10)
  let two =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [
        achievement_earn.Creature(dagun),
        achievement_earn.Creature(beast),
      ],
      asker:,
    )
  assert two.changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 3),
      achievement_support.completed(id: 20_002, word_a: 3),
    ]
    as "two creatures on one achievement give one change with both bits"
  assert two.unread == [] as "nothing was unreadable"
  let mixed =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [
        achievement_earn.Quest(900_002),
        achievement_earn.Creature(bot),
        achievement_earn.Creature(beast),
        achievement_earn.Creature(bot),
      ],
      asker:,
    )
  assert mixed.changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 5),
      achievement_support.ticked(id: 20_002, word_a: 2),
      achievement_support.ticked(id: 20_003, word_a: 1),
      achievement_support.ticked(id: 20_004, word_a: 2),
    ]
    as "a batch of a quest and creatures, one a repeat, gives one change per achievement in ascending id, whatever the order of the subjects"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Quest(900_001)],
      asker:,
    )
    == earn(tables:, held: [], quest_id: 900_001, asker:)
    as "a batch of one quest equals the quest's own result"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(bot)],
      asker:,
    ).changes
    == [
      achievement_support.ticked(id: 20_001, word_a: 4),
      achievement_support.ticked(id: 20_003, word_a: 1),
    ]
    as "and a batch of one creature is the creature's own result"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 5)
  let rows = unrestricted_rows(tables: real)
  let subjects =
    list.flat_map(rows, fn(row) { objects_of(slots:, achievement_id: row.id) })
    |> list.reverse
    |> list.map(achievement_earn.Creature)
  let earned =
    achievement_support.earn_by(
      tables: real,
      held: [],
      subjects:,
      asker: achievement_support.dominion(level: 50),
    )
  let ids = achievement_support.changed_ids(earned:)
  assert ids == list.unique(list.sort(ids, int.compare))
    as "the batch of every creature of 42 rows gives one change per achievement, in ascending id"
  list.each(rows, fn(row) {
    assert list.contains(
      earned.changes,
      achievement_support.completed(
        id: row.id,
        word_a: set_bits(
          count: list.length(objects_of(slots:, achievement_id: row.id)),
        ),
      ),
    )
      as "and each of the 42 rows is complete in it"
  })
}

pub fn a_batch_gate_reads_the_entries_held_before_the_batch_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 7455 is type 7 on an Achievement (comparison 1, value 1): that one is complete.
  // Pointed at the added row 20001, it holds once 20001 is complete.
  use tables <- achievement_support.with_listed_after(
    changes: [#("Prerequisite", 7455, [#("objectId0", Integer(20_001))])],
    listed: [
      achievement_support.creature_listing(id: 20_001, creatures: [beast]),
      Listed(
        ..achievement_support.creature_listing(id: 20_002, creatures: [dagun]),
        prerequisite_id_server: 7455,
      ),
    ],
  )
  let asker_holding = fn(held) {
    achievement_support.holding(
      asker: achievement_support.exile(level: 10),
      tables:,
      held:,
    )
  }
  let both = [
    achievement_earn.Creature(beast),
    achievement_earn.Creature(dagun),
  ]
  let before =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: both,
      asker: asker_holding([]),
    )
  assert before.changes
    == [achievement_support.completed(id: 20_001, word_a: 1)]
    as "the first creature completes 20001, and the second's row, which asks for 20001 complete, does not tick in the same batch"
  assert before.unread == [] as "the unmet condition is not reported"
  let after =
    achievement_support.earn_by(
      tables:,
      held: before.changes,
      subjects: [achievement_earn.Creature(dagun)],
      asker: asker_holding(before.changes),
    )
  assert after.changes == [achievement_support.completed(id: 20_002, word_a: 1)]
    as "the next batch, which holds 20001 complete, ticks the second row"
  let reversed =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: list.reverse(both),
      asker: asker_holding([]),
    )
  assert reversed.changes == before.changes
    as "the order of the subjects does not change what the batch earns"
}

// ---------------------------------------------------------------------------------------------
// Types 8 and 16
// ---------------------------------------------------------------------------------------------

/// The number of slots the index holds under these ids, taken as the subject `subject` makes of
/// each.
fn slot_total(
  tables tables: table_store.Tables,
  ids ids: List(Int),
  subject subject: fn(Int) -> achievement_earn.Subject,
) -> Int {
  list.fold(ids, 0, fn(total, id) {
    total
    + list.length(achievement_earn.slots_of(tables:, subject: subject(id)))
  })
}

/// The row with this prerequisite in both columns.
fn requiring(
  listed listed: Listed,
  prerequisite_id prerequisite_id: Int,
) -> Listed {
  Listed(..listed, prerequisite_id:, prerequisite_id_server: prerequisite_id)
}

pub fn a_type_8_slot_names_a_world_zone_and_a_type_16_slot_a_used_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 1220 is added, so a creature and a zone hold one number and only the kind of the
  // subject tells them apart.
  use tables <- achievement_support.with_listed_and_added(
    added: [AddedCreature(creature_id: 1220)],
    listed: [
      achievement_support.zone_listing(id: 20_001, zones: [1220, 1348]),
      achievement_support.use_listing(id: 20_002, creatures: [1220, beast]),
    ],
  )
  assert achievement_earn.indexed(tables:, kind: achievement_earn.Zone)
    == [1220, 1321, 1348]
    as "the two zones of the added row and the zone of the fixture's Achievement 1386, in ascending order"
  assert achievement_earn.indexed(tables:, kind: achievement_earn.UsedCreature)
    == [1220, beast]
    as "the two creatures of the added row, in ascending order"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Zone(1220),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 0, prerequisite_id: 0),
    ]
    as "a zone is found under its own kind"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Zone(1348),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 1, prerequisite_id: 0),
    ]
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.UsedCreature(1220),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_002, bit: 0, prerequisite_id: 0),
    ]
    as "and a used creature under its own"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.UsedCreature(beast),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_002, bit: 1, prerequisite_id: 0),
    ]
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Creature(1220),
    )
    == []
    as "a killed creature numbered as a used one names no type 16 slot"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Quest(1220),
    )
    == []
    as "nor does a quest of the number"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Zone(beast),
    )
    == []
    as "a zone numbered as a creature of a type 16 slot names none"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.UsedCreature(1348),
    )
    == []
    as "nor a used creature numbered as a zone of a type 8 slot"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  assert achievement_earn.indexed(tables: real, kind: achievement_earn.Zone)
    == [271, 1220, 1301, 1321, 1327, 1329, 1348]
    as "the client's type 8 rows name 7 zones"
  let used =
    achievement_earn.indexed(tables: real, kind: achievement_earn.UsedCreature)
  assert list.length(used) == 75 as "and its type 16 rows name 75 creatures"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.Zone(1321),
    )
    == [achievement_earn.Slot(achievement_id: 1386, bit: 0, prerequisite_id: 0)]
    as "zone 1321 is the slot of Achievement 1386"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.UsedCreature(35_455),
    )
    == [achievement_earn.Slot(achievement_id: 2441, bit: 0, prerequisite_id: 0)]
    as "creature 35455 is the slot of Achievement 2441"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.Zone(35_455),
    )
    == []
    as "a creature's number names no zone"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.Creature(35_455),
    )
    == []
    as "and no type 5 slot"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.Quest(35_455),
    )
    == []
    as "and no type 6 slot"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.UsedCreature(1321),
    )
    == []
    as "a zone's number names no used creature"
  assert list.all(used, fn(creature_id) {
    achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.Creature(creature_id),
    )
    == []
  })
    as "no used creature is also a type 5 slot's"
}

pub fn every_slot_of_a_type_8_or_16_achievement_is_indexed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Zone 999990 holds no WorldZone row and creature 990001 no Creature2 row, so the client names
  // no slot with either (`NameAchievementChecklistSlot` 0x14048c100).
  use tables <- achievement_support.with_listed_and_added(
    added: [AddedCreature(creature_id: 1220)],
    listed: [
      achievement_support.zone_listing(id: 20_001, zones: [1220, 999_990]),
      achievement_support.use_listing(id: 20_002, creatures: [
        beast,
        no_creature,
        1220,
      ]),
    ],
  )
  let zones = client_slots(tables:, type_id: 8)
  assert list.length(zones) == 3
    as "the two added slots and the fixture's Achievement 1386"
  let named_zones = named_by_a_row(tables:, type_id: 8, slots: zones)
  assert list.length(named_zones) == 2
    as "the slot of a zone with no row is dropped"
  assert missing_from_index(
      expected: named_zones,
      tables:,
      subject: achievement_earn.Zone,
    )
    == []
    as "every type 8 slot the client names is in the index"
  assert missing_from_index(
      expected: zones,
      tables:,
      subject: achievement_earn.Zone,
    )
    == [#(20_001, 1, 999_990)]
    as "and the check can fail: it reports the slot the index does not hold"
  assert achievement_earn.indexed(tables:, kind: achievement_earn.Zone)
    == [1220, 1321]
    as "the index names no zone that has no row"
  let uses = client_slots(tables:, type_id: 16)
  assert list.length(uses) == 3 as "the three added type 16 slots"
  let named_uses = named_by_a_row(tables:, type_id: 16, slots: uses)
  assert list.length(named_uses) == 2
    as "the slot of a creature with no row is dropped"
  assert missing_from_index(
      expected: named_uses,
      tables:,
      subject: achievement_earn.UsedCreature,
    )
    == []
    as "every type 16 slot the client names is in the index"
  assert missing_from_index(
      expected: uses,
      tables:,
      subject: achievement_earn.UsedCreature,
    )
    == [#(20_002, 1, no_creature)]
    as "and the check can fail here too"
  assert achievement_earn.indexed(tables:, kind: achievement_earn.UsedCreature)
    == [1220, beast]
    as "the index names no creature that has no row"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let zones = client_slots(tables: real, type_id: 8)
  assert list.length(zones) == 7 as "the client builds 7 type 8 slots"
  assert named_by_a_row(tables: real, type_id: 8, slots: zones) == zones
    as "each names a WorldZone row"
  assert missing_from_index(
      expected: zones,
      tables: real,
      subject: achievement_earn.Zone,
    )
    == []
    as "every one of them is in the index"
  assert slot_total(
      tables: real,
      ids: achievement_earn.indexed(tables: real, kind: achievement_earn.Zone),
      subject: achievement_earn.Zone,
    )
    == 7
    as "and the index holds no slot more than the client builds"
  let uses = client_slots(tables: real, type_id: 16)
  assert list.length(uses) == 75 as "the client builds 75 type 16 slots"
  assert named_by_a_row(tables: real, type_id: 16, slots: uses) == uses
    as "each names a Creature2 row"
  assert missing_from_index(
      expected: uses,
      tables: real,
      subject: achievement_earn.UsedCreature,
    )
    == []
    as "every one of them is in the index"
  assert slot_total(
      tables: real,
      ids: achievement_earn.indexed(
        tables: real,
        kind: achievement_earn.UsedCreature,
      ),
      subject: achievement_earn.UsedCreature,
    )
    == 75
    as "and the index holds no slot more than the client builds"
}

pub fn a_kill_never_ticks_a_type_16_slot_and_a_use_never_ticks_a_type_5_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  // One creature numbered by a type 5 slot (killed) and a type 16 slot (used); the rows hold a
  // second slot, so a tick leaves each entry incomplete.
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.creature_listing(id: 20_001, creatures: [beast, dagun]),
    achievement_support.use_listing(id: 20_002, creatures: [beast, dagun]),
  ])
  let asker = achievement_support.exile(level: 10)
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(beast)],
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a kill of the creature ticks the type 5 slot and not the type 16 slot"
  assert achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.UsedCreature(beast)],
      asker:,
    ).changes
    == [achievement_support.ticked(id: 20_002, word_a: 1)]
    as "a use of the creature ticks the type 16 slot and not the type 5 slot"
  assert achievement_support.changed_ids(earned: achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [
        achievement_earn.Creature(beast),
        achievement_earn.UsedCreature(beast),
      ],
      asker:,
    ))
    == [20_001, 20_002]
    as "both in one batch tick both"
}

pub fn a_type_8_or_16_row_ticks_only_for_the_faction_its_prerequisite_names_and_never_on_6232_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    Listed(
      ..achievement_support.use_listing(id: 20_001, creatures: [beast, dagun]),
      prerequisite_id: 6232,
    ),
    requiring(
      listed: achievement_support.use_listing(id: 20_002, creatures: [
        beast,
        dagun,
      ]),
      prerequisite_id: achievement_support.dominion_only,
    ),
    requiring(
      listed: achievement_support.use_listing(id: 20_003, creatures: [
        beast,
        dagun,
      ]),
      prerequisite_id: achievement_support.exile_only,
    ),
    Listed(
      ..achievement_support.zone_listing(id: 20_004, zones: [1348]),
      prerequisite_id: 6232,
    ),
    requiring(
      listed: achievement_support.zone_listing(id: 20_005, zones: [1321, 1348]),
      prerequisite_id: achievement_support.exile_only,
    ),
  ])
  // The fixture holds Achievement 1386, a Dominion row on zone 1321.
  list.each([1, 25, 50], fn(level) {
    let dominion = achievement_support.dominion(level:)
    let exile = achievement_support.exile(level:)
    let used = fn(asker) {
      achievement_support.earn_by(
        tables:,
        held: [],
        subjects: [achievement_earn.UsedCreature(beast)],
        asker:,
      )
    }
    let entered = fn(subject, asker) {
      achievement_support.earn_by(
        tables:,
        held: [],
        subjects: [subject],
        asker:,
      )
    }
    assert achievement_support.changed_ids(earned: used(dominion)) == [20_002]
      as "a Dominion character ticks the Dominion's type 16 row and neither the Exile's nor the one on 6232"
    assert achievement_support.changed_ids(earned: used(exile)) == [20_003]
      as "an Exile ticks the Exile's type 16 row only"
    assert used(dominion).unread == [] && used(exile).unread == []
      as "a faction or level condition is read, not unreadable"
    assert achievement_support.changed_ids(earned: entered(
        achievement_earn.Zone(1321),
        dominion,
      ))
      == [1386]
      as "a Dominion character ticks the Dominion's type 8 row of the zone"
    assert achievement_support.changed_ids(earned: entered(
        achievement_earn.Zone(1321),
        exile,
      ))
      == [20_005]
      as "an Exile ticks the Exile's type 8 row of the zone"
    assert achievement_support.changed_ids(earned: entered(
        achievement_earn.Zone(1348),
        dominion,
      ))
      == []
      as "the zone of a row on 6232 and of a row for the Exile ticks nothing for a Dominion character"
    assert achievement_support.changed_ids(earned: entered(
        achievement_earn.Zone(1348),
        exile,
      ))
      == [20_005]
      as "and for an Exile only the row that is not on 6232"
  })
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real, type_id: 16)
  let of_2618 = objects_of(slots:, achievement_id: 2618)
  assert list.length(of_2618) == 6 as "Achievement 2618 names 6 creatures"
  list.each([1, 25, 50], fn(level) {
    list.each(
      [
        achievement_support.dominion(level:),
        achievement_support.exile(level:),
      ],
      fn(asker) {
        let one_by_one =
          list.map(of_2618, fn(creature_id) {
            achievement_support.earn_by(
              tables: real,
              held: [],
              subjects: [achievement_earn.UsedCreature(creature_id)],
              asker:,
            )
          })
        let together =
          achievement_support.earn_by(
            tables: real,
            held: [],
            subjects: list.map(of_2618, achievement_earn.UsedCreature),
            asker:,
          )
        list.each([together, ..one_by_one], fn(earned) {
          assert !list.contains(achievement_support.changed_ids(earned:), 2618)
            as "no use of its creatures ticks Achievement 2618, whose prerequisite is 6232"
          assert list.all(earned.unread, fn(unread) {
            unread.achievement_id != 2618
          })
            as "and its prerequisite is read"
        })
      },
    )
  })
  let dominion = achievement_support.dominion(level: 20)
  let exile = achievement_support.exile(level: 20)
  let zone_1321 = fn(asker) {
    achievement_support.earn_by(
      tables: real,
      held: [],
      subjects: [achievement_earn.Zone(1321)],
      asker:,
    )
  }
  assert achievement_support.changed_ids(earned: zone_1321(dominion)) == [1386]
    as "zone 1321 ticks Achievement 1386 for a Dominion character"
  assert achievement_support.changed_ids(earned: zone_1321(exile)) == []
    as "and not for an Exile"
  let creature_35_455 = fn(asker) {
    achievement_support.earn_by(
      tables: real,
      held: [],
      subjects: [achievement_earn.UsedCreature(35_455)],
      asker:,
    )
  }
  assert achievement_support.changed_ids(earned: creature_35_455(exile))
    == [2441]
    as "creature 35455 ticks Achievement 2441 for an Exile"
  assert achievement_support.changed_ids(earned: creature_35_455(dominion))
    == []
    as "and not for a Dominion character"
}

// ---------------------------------------------------------------------------------------------
// The type 44 table
// ---------------------------------------------------------------------------------------------

/// TradeskillSchematic2 rows the fixture holds: the slots of the added type 44 rows name them.
/// 374 and 982 have a name text; 270 and 277 have none (`localizedTextIdName` 0).
const named_recipe = 374

const second_recipe = 982

const unnamed_recipe = 270

const second_unnamed_recipe = 277

/// A number no TradeskillSchematic2 row holds.
const no_schematic = 990_001

/// The changes of one entry among the changes of a batch.
fn entry_of(
  earned earned: achievement_earn.Earned,
  achievement_id achievement_id: Int,
) -> List(HeldAchievement) {
  list.filter(earned.changes, fn(change) {
    change.achievement_id == achievement_id
  })
}

/// What these schematics, learned in one batch, earn the asker who holds nothing.
fn learned(
  tables tables: table_store.Tables,
  schematics schematics: List(Int),
  asker asker: Asker,
) -> achievement_earn.Earned {
  achievement_support.earn_by(
    tables:,
    held: [],
    subjects: list.map(schematics, achievement_earn.Schematic),
    asker:,
  )
}

pub fn a_type_44_slot_names_a_tradeskill_schematic_and_types_5_and_6_are_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 374 is added, so a creature and a schematic hold one number and only the kind of
  // the subject tells them apart.
  use tables <- achievement_support.with_listed_and_added(
    added: [AddedCreature(creature_id: named_recipe)],
    listed: [
      achievement_support.schematic_listing(id: 20_001, schematics: [
        named_recipe,
        second_recipe,
      ]),
      achievement_support.creature_listing(id: 20_002, creatures: [
        named_recipe,
        beast,
      ]),
      achievement_support.listing(id: 20_003, quests: [900_001]),
    ],
  )
  // The fixture's own type 44 rows, which a talent's bonus names, list schematics too.
  let held =
    achievement_earn.indexed(
      tables: character_tables.shared(),
      kind: achievement_earn.Schematic,
    )
  assert achievement_earn.indexed(tables:, kind: achievement_earn.Schematic)
    == list.sort([named_recipe, second_recipe, ..held], int.compare)
    as "the index gains the two schematics of the added type 44 row, in ascending order"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(named_recipe),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 0, prerequisite_id: 0),
    ]
    as "a schematic is found under its own kind, at the slot's own bit"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(second_recipe),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 1, prerequisite_id: 0),
    ]
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Creature(named_recipe),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_002, bit: 0, prerequisite_id: 0),
    ]
    as "a creature numbered as the schematic names only its type 5 slot"
  list.each(
    [
      achievement_earn.Quest(second_recipe),
      achievement_earn.Creature(second_recipe),
      achievement_earn.Zone(second_recipe),
      achievement_earn.UsedCreature(second_recipe),
    ],
    fn(subject) {
      assert achievement_earn.slots_of(tables:, subject:) == []
        as "a schematic's number names no slot of another kind"
    },
  )
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 2
    as "the type 44 row needs the two slots that name a schematic row"
  assert achievement_earn.needed(tables:, achievement_id: 20_002) == 2
    as "a type 5 row is named as before"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Quest(900_001),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_003, bit: 0, prerequisite_id: 0),
    ]
    as "and a type 6 row"
  let asker = achievement_support.exile(level: 10)
  assert achievement_support.changed_ids(earned: learned(
      tables:,
      schematics: [named_recipe],
      asker:,
    ))
    == [20_001]
    as "learning the schematic ticks the type 44 row alone"
  assert achievement_support.changed_ids(earned: achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [achievement_earn.Creature(named_recipe)],
      asker:,
    ))
    == [20_002]
    as "and killing the creature of that number ticks the type 5 row alone"
}

pub fn a_type_44_slot_with_no_schematic_row_no_object_or_a_bit_over_31_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Class 5, which holds type 44, keeps an objectId 0 row (`BuildAchievementRecords` 0x1406431b0):
  // it takes its bit and names nothing, so the later row on bit 0 of Achievement 20004, which
  // names a schematic, is dropped as a repeat of the bit.
  let rows =
    achievement_support.listed_rows(rows: fixture_tables.rows(), listed: [
      achievement_support.schematic_listing(id: 20_001, schematics: [
        named_recipe,
        no_schematic,
        second_recipe,
      ]),
      achievement_support.schematic_listing(id: 20_002, schematics: [
        named_recipe,
        0,
        second_recipe,
      ]),
      achievement_support.schematic_listing(
        id: 20_003,
        schematics: list.repeat(unnamed_recipe, 33),
      ),
      achievement_support.schematic_listing(id: 20_004, schematics: [
        0,
        second_recipe,
      ]),
    ])
  let assert Ok(rows) =
    fixture_tables.add(
      rows:,
      table: "AchievementChecklist",
      copy_of: achievement_support.first_checklist_id,
      id: achievement_support.first_checklist_id + 100,
      with: [
        #("achievementId", Integer(20_004)),
        #("bit", Integer(0)),
        #("objectId", Integer(named_recipe)),
      ],
    )
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let slots = client_slots(tables:, type_id: 44)
  assert objects_of(slots:, achievement_id: 20_001)
    == [named_recipe, no_schematic, second_recipe]
    as "the client keeps all three slots of the first row"
  assert objects_of(slots:, achievement_id: 20_004) == [0, second_recipe]
    as "and the objectId 0 row of bit 0, which takes the bit before the later row"
  assert list.length(objects_of(slots:, achievement_id: 20_003)) == 32
    as "a slot at bit 32 or more is dropped, so 32 slots count of 33"
  assert list.map(
      named_by_a_row(tables:, type_id: 44, slots:)
        |> list.filter(fn(slot) { slot.0 == 20_001 }),
      fn(slot) { slot.1 },
    )
    == [0, 2]
    as "the slot of an id with no schematic row is not named"
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 2
    as "so the row needs two slots, not three"
  assert achievement_earn.needed(tables:, achievement_id: 20_002) == 2
    as "a slot of objectId 0 names no schematic row, so two slots count"
  assert achievement_earn.needed(tables:, achievement_id: 20_003) == 32
    as "the row of 33 slots needs 32"
  assert achievement_earn.needed(tables:, achievement_id: 20_004) == 1
    as "the row whose bit 0 is an objectId 0 row needs the one slot that names a schematic"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(no_schematic),
    )
    == []
    as "the id with no row names no slot"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(0),
    )
    == []
    as "nor does the object 0"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(named_recipe),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 0, prerequisite_id: 0),
      achievement_earn.Slot(achievement_id: 20_002, bit: 0, prerequisite_id: 0),
    ]
    as "the schematic of the dropped later row is in the first two rows only"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(second_recipe),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 2, prerequisite_id: 0),
      achievement_earn.Slot(achievement_id: 20_002, bit: 2, prerequisite_id: 0),
      achievement_earn.Slot(achievement_id: 20_004, bit: 1, prerequisite_id: 0),
    ]
    as "a slot after a dropped one keeps its own bit"
  assert list.map(
      achievement_earn.slots_of(
        tables:,
        subject: achievement_earn.Schematic(unnamed_recipe),
      ),
      fn(slot) { slot.bit },
    )
    == list.index_map(list.repeat(Nil, 32), fn(_, bit) { bit })
    as "the 33 slots of one schematic hold bits 0 to 31"
  let asker = achievement_support.exile(level: 10)
  assert learned(tables:, schematics: [no_schematic, 0], asker:)
    == achievement_earn.Earned(changes: [], unread: [])
    as "a batch of the two numbers ticks nothing and does not crash"
  assert entry_of(
      earned: learned(tables:, schematics: [unnamed_recipe], asker:),
      achievement_id: 20_003,
    )
    == [achievement_support.completed(id: 20_003, word_a: 4_294_967_295)]
    as "the one schematic sets all 32 bits and completes the row"
}

pub fn the_real_tables_hold_161_type_44_rows_and_56_of_them_count_a_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let rows = achievement_support.rows_of_type(tables: real, type_id: 44)
  let slots = client_slots(tables: real, type_id: 44)
  let named = named_by_a_row(tables: real, type_id: 44, slots:)
  assert list.length(rows) == 161 as "the client's table has 161 type 44 rows"
  assert list.length(slots) == 715
    as "the client keeps all 715 of their checklist rows as slots: none has objectId 0 and none repeats a bit"
  assert list.length(named) == 354
    as "354 of the slots name a TradeskillSchematic2 row and count"
  let counts =
    list.map(rows, fn(row) {
      #(row.id, list.length(objects_of(slots: named, achievement_id: row.id)))
    })
  let #(counting, empty) = list.partition(counts, fn(count) { count.1 > 0 })
  assert list.length(counting) == 56 as "56 rows count at least one slot"
  assert list.length(empty) == 105 as "105 rows count no slot"
  list.each(counts, fn(count) {
    assert achievement_earn.needed(tables: real, achievement_id: count.0)
      == count.1
      as "needed is the row's named slot count"
  })
  let schematics =
    achievement_earn.indexed(tables: real, kind: achievement_earn.Schematic)
  assert list.length(schematics) == 337
    as "the index holds 337 distinct schematics"
  assert slot_total(
      tables: real,
      ids: schematics,
      subject: achievement_earn.Schematic,
    )
    == 354
    as "and the 354 slots the client counts, no more"
  assert missing_from_index(
      expected: named,
      tables: real,
      subject: achievement_earn.Schematic,
    )
    == []
    as "every slot the client counts is in the index"
  let empty_ids = list.map(empty, fn(count) { count.0 })
  assert list.all(schematics, fn(schematic_id) {
    list.all(
      achievement_earn.slots_of(
        tables: real,
        subject: achievement_earn.Schematic(schematic_id),
      ),
      fn(slot) { !list.contains(empty_ids, slot.achievement_id) },
    )
  })
    as "no schematic names a slot of the 105 rows that count none, so learning one owes them nothing"
  let counting_ids = list.map(counting, fn(count) { count.0 })
  assert list.length(
      list.filter(rows, fn(row) {
        list.contains(counting_ids, row.id)
        && on_prerequisite(row:, prerequisite_id: 1048)
      }),
    )
    == 24
    as "24 of the 56 are on prerequisite 1048"
}

pub fn the_real_type_44_rows_2316_5570_2547_and_3301_reach_the_words_their_checklists_give_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let exile = achievement_support.exile(level: 20)
  // Prerequisite 1048 (2547 and 3301) is tradeskill 2 at tier 1.
  let smith =
    achievement_support.at_tradeskill_tiers(asker: exile, tiers: [#(2, 1)])
  assert achievement_earn.needed(tables: real, achievement_id: 2316) == 1
    as "Achievement 2316 has one slot, the schematic 2940"
  assert entry_of(
      earned: learned(tables: real, schematics: [2940], asker: exile),
      achievement_id: 2316,
    )
    == [achievement_support.completed(id: 2316, word_a: 1)]
    as "learning it sets word A 1 and completes the entry with the input's time"
  assert achievement_earn.needed(tables: real, achievement_id: 5570) == 6
    as "Achievement 5570 has six slots"
  assert entry_of(
      earned: learned(tables: real, schematics: [3259], asker: exile),
      achievement_id: 5570,
    )
    == [achievement_support.ticked(id: 5570, word_a: 16)]
    as "the schematic 3259 is bit 4: word A 16, time 0"
  assert entry_of(
      earned: learned(
        tables: real,
        schematics: [3257, 3258, 3260, 3261, 3259, 3262],
        asker: exile,
      ),
      achievement_id: 5570,
    )
    == [achievement_support.completed(id: 5570, word_a: 63)]
    as "all six give the six bits and the time"
  let counted = [1177, 1178, 1180, 1182, 1184, 1186]
  let without_row = [1176, 1179, 1181, 1183, 1185]
  list.each(without_row, fn(schematic_id) {
    assert result.is_error(tradeskill_schematic2.get(
      tables: real,
      id: TradeskillSchematic2Id(schematic_id),
    ))
      as "bits 0, 3, 5, 7 and 9 of 2547 and 3301 name no schematic row"
  })
  list.each([2547, 3301], fn(achievement_id) {
    assert achievement_earn.needed(tables: real, achievement_id:) == 6
      as "the two rows count the six slots that name a row, of eleven"
    assert entry_of(
        earned: learned(tables: real, schematics: counted, asker: smith),
        achievement_id:,
      )
      == [achievement_support.completed(id: achievement_id, word_a: 1366)]
      as "the six give bits 1, 2, 4, 6, 8 and 10 (word A 1366) and the time"
    assert entry_of(
        earned: learned(tables: real, schematics: [1177], asker: smith),
        achievement_id:,
      )
      == [achievement_support.ticked(id: achievement_id, word_a: 2)]
      as "the schematic 1177 alone is bit 1: word A 2, time 0"
    assert entry_of(
        earned: learned(tables: real, schematics: without_row, asker: smith),
        achievement_id:,
      )
      == []
      as "the ids with no row tick nothing"
  })
}

pub fn a_type_44_slot_whose_schematic_has_no_name_text_still_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.schematic_listing(id: 20_001, schematics: [
      unnamed_recipe,
      named_recipe,
      second_unnamed_recipe,
    ]),
  ])
  list.each([unnamed_recipe, second_unnamed_recipe], fn(schematic_id) {
    let assert Ok(row) =
      tradeskill_schematic2.get(
        tables:,
        id: TradeskillSchematic2Id(schematic_id),
      )
    assert row.localized_text_id_name == 0
      as "the fixture's schematics 270 and 277 have no name text"
  })
  assert achievement_earn.needed(tables:, achievement_id: 20_001) == 3
    as "a slot whose schematic has no name text counts like the one with a text"
  assert achievement_earn.slots_of(
      tables:,
      subject: achievement_earn.Schematic(unnamed_recipe),
    )
    == [
      achievement_earn.Slot(achievement_id: 20_001, bit: 0, prerequisite_id: 0),
    ]
    as "and the index holds it"
  assert entry_of(
      earned: learned(
        tables:,
        schematics: [unnamed_recipe, named_recipe, second_unnamed_recipe],
        asker: achievement_support.exile(level: 10),
      ),
      achievement_id: 20_001,
    )
    == [achievement_support.completed(id: 20_001, word_a: 7)]
    as "so the row completes when the unnamed ones are learned"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let assert Ok(row) =
    tradeskill_schematic2.get(tables: real, id: TradeskillSchematic2Id(2940))
  assert row.localized_text_id_name == 0
    as "the schematic 2940, the one slot of Achievement 2316, has no name text"
  assert achievement_earn.slots_of(
      tables: real,
      subject: achievement_earn.Schematic(2940),
    )
    == [achievement_earn.Slot(achievement_id: 2316, bit: 0, prerequisite_id: 0)]
    as "and still names its slot"
  let nameless =
    named_by_a_row(
      tables: real,
      type_id: 44,
      slots: client_slots(tables: real, type_id: 44),
    )
    |> list.filter(fn(slot) {
      let assert Ok(schematic) =
        tradeskill_schematic2.get(
          tables: real,
          id: TradeskillSchematic2Id(slot.2),
        )
      schematic.localized_text_id_name == 0
    })
  assert list.length(nameless) == 41
    as "41 counted slots name a schematic with no name text"
  assert missing_from_index(
      expected: nameless,
      tables: real,
      subject: achievement_earn.Schematic,
    )
    == []
    as "and every one is in the index"
}

pub fn a_type_44_row_on_prerequisite_1048_ticks_only_at_tradeskill_tier_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // The fixture holds the client's Prerequisite 1048 (tradeskill 2, tier 1, comparison 1).
  let rows =
    achievement_support.listed_rows(rows: fixture_tables.rows(), listed: [
      requiring(
        achievement_support.schematic_listing(id: 20_001, schematics: [
          unnamed_recipe,
          second_unnamed_recipe,
        ]),
        prerequisite_id: achievement_support.tradeskill_tier_one,
      ),
    ])
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let exile = achievement_support.exile(level: 10)
  list.each(
    [
      #("tier 1 in tradeskill 2", [#(2, 1)], [
        achievement_support.ticked(id: 20_001, word_a: 1),
      ]),
      #("no tradeskill held", [], []),
      #("tier 2 in tradeskill 2", [#(2, 2)], []),
      #("tier 1 in another tradeskill", [#(3, 1)], []),
    ],
    fn(row) {
      let #(when, tiers, changes) = row
      let earned =
        learned(
          tables:,
          schematics: [unnamed_recipe],
          asker: achievement_support.at_tradeskill_tiers(asker: exile, tiers:),
        )
      assert earned.changes == changes
        as { when <> ": the row ticks only at tier exactly 1" }
      assert earned.unread == []
        as {
          when <> ": the condition is read, so a row held back is not reported"
        }
    },
  )
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  list.each(
    [
      #("tier 1", [#(2, 1)], [achievement_support.ticked(id: 2547, word_a: 2)]),
      #("no tradeskill held", [], []),
      #("tier 2", [#(2, 2)], []),
    ],
    fn(row) {
      let #(when, tiers, changes) = row
      let earned =
        learned(
          tables: real,
          schematics: [1177],
          asker: achievement_support.at_tradeskill_tiers(asker: exile, tiers:),
        )
      assert entry_of(earned:, achievement_id: 2547) == changes
        as { "Achievement 2547 at " <> when }
      assert list.all(earned.unread, fn(unread) {
        unread.achievement_id != 2547
      })
        as { "and its prerequisite 1048 is read at " <> when }
    },
  )
}
