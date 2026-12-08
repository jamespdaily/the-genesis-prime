//// The rule that ticks the type 6 achievements (checklists of quests) a completed quest names
//// (`achievement_earn`). Expected values come from these places.
//// - `Achievement.type6.checklist` and `BuildAchievementRecords` 0x1406431b0: a type 6 row's slots
////   are the AchievementChecklist rows of its id whose bit is below 32 and whose objectId is not 0,
////   one to a bit; the client's needed count is the number of those slots, not the value column
////   (0x14048c320).
//// - `opcode.0xae`, `opcode.0xaf` and the handler 0x140611f20: the client replaces word A, word B
////   and the time of an entry whole, tests no earlier state, and raises AchievementGranted and adds
////   the points again for each entry whose time is not 0. So a change holds every bit set so far,
////   and a complete entry is never sent again.
//// - `Achievement.prerequisiteId`: 18 is a Dominion check and 19 an Exile check; the column 6232
////   (a level below 1) is one no player passes. The server column `prerequisiteIdServer` is read
////   by no client file, so the rule reads both and ticks only when both hold.
//// - Added achievements and slots stand in no client row (`achievement_support`): synthetic ids
////   below 32768, quests no Quest2 row holds. The real-data parts follow the fixture's in each test
////   and are skipped where the client's files are absent.

import genesis_prime/character/achievement_earn
import genesis_prime/character/quest/quest.{type Asker}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/quest/prerequisite
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import support/achievement_support.{Listed, Slot}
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
    now_unix_ms: achievement_support.now_unix_ms,
  )
}

/// The ids of the entries that changed.
fn changed_ids(earned earned: achievement_earn.Earned) -> List(Int) {
  achievement_support.ids(entries: earned.changes)
}

/// The slots of every type 6 row as the client builds them from the checklist rows
/// (`BuildAchievementRecords` 0x1406431b0): a bit below 32, an objectId that is not 0, the first
/// row of a bit. A slot is the achievement id, its bit and its quest, in ascending id and bit.
fn client_slots(tables tables: table_store.Tables) -> List(#(Int, Int, Int)) {
  let type_6 =
    achievement.all(tables)
    |> list.filter(fn(row) { row.achievement_type_id == 6 })
    |> list.map(fn(row) { row.id })
  let kept =
    achievement_checklist.all(tables)
    |> list.filter(fn(row) {
      list.contains(type_6, row.achievement_id)
      && row.bit >= 0
      && row.bit < 32
      && row.object_id != 0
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

/// The quests of one achievement's slots in bit order, from the client's slots.
fn quests_of(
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

/// The slots among `expected` that the by-quest index of `tables` does not hold.
fn missing_from_index(
  expected expected: List(#(Int, Int, Int)),
  tables tables: table_store.Tables,
) -> List(#(Int, Int, Int)) {
  list.filter(expected, fn(slot) {
    !list.any(achievement_earn.slots_of(tables:, quest_id: slot.2), fn(held) {
      held.achievement_id == slot.0 && held.bit == slot.1
    })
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
  let slots = client_slots(tables: real)
  let rows =
    achievement.all(real)
    |> list.filter(fn(row) { row.achievement_type_id == 6 })
  assert list.length(rows) == 436 as "the client's table has 436 type 6 rows"
  assert list.length(slots) == 1741
    as "they name 1,741 slots under the client's drop rules"
  let counts =
    list.map(rows, fn(row) {
      #(row.id, list.length(quests_of(slots:, achievement_id: row.id)))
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
  let expected = client_slots(tables:)
  assert list.length(expected) == 48
    as "the fixture's six slots of 1059, the 38 of 5421, 5422, 6769 and 6770, and the four added ones"
  assert missing_from_index(expected:, tables:) == []
    as "every slot the client builds is in the index"
  assert achievement_earn.indexed_quests(tables:)
    == [
      5039, 5040, 5041, 5044, 5045, 5162, 9474, 9478, 9480, 9481, 9485, 9488,
      9489, 9490, 9491, 9492, 9497, 9499, 9500, 9501, 9502, 9503, 9504, 9558,
      9559, 9560, 10_498, 10_499, 900_001, 900_002, 900_003,
    ]
    as "the index names each quest once, in ascending order"
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let expected = client_slots(tables: real)
  assert list.length(expected) == 1741 as "the client builds 1,741 slots"
  assert missing_from_index(expected:, tables: real) == []
    as "every one of them is in the index"
  assert list.length(achievement_earn.indexed_quests(tables: real)) == 1597
    as "the index holds 1,597 distinct quests"
}

pub fn type_6_index_check_can_fail_test() -> Nil {
  use <- owned_test.run(60_000)
  let unedited = fixture_tables.shared()
  let expected = client_slots(tables: unedited)
  assert list.length(expected) == 44
    as "the fixture's type 6 rows have 44 slots: six of 1059 and 38 of 5421, 5422, 6769 and 6770"
  assert missing_from_index(expected:, tables: unedited) == []
    as "the unedited index holds every slot, so the check passes when nothing is missing"
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "AchievementChecklist",
      id: 939,
    )
  use edited <- fixture_tables.on_rows(rows:, reaching: [])
  assert missing_from_index(expected:, tables: edited) == [#(1059, 4, 5041)]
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
  assert achievement_support.filetime_of(unix_ms: 1_700_000_000_000)
    == 133_444_736_000_000_000
    as "the FILETIME of the moment is the ticks of 100 ns since 1601"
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
    achievement_earn.indexed_quests(tables: real)
    |> list.flat_map(fn(quest_id) {
      list.flat_map(
        [
          achievement_support.dominion(level: 50),
          achievement_support.exile(level: 50),
        ],
        fn(asker) {
          changed_ids(earned: earn(tables: real, held: [], quest_id:, asker:))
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
  assert changed_ids(earned: earn(
      tables:,
      held: [],
      quest_id: 900_001,
      asker: dominion,
    ))
    == [20_001]
    as "a Dominion character ticks the Dominion's row of a shared quest only"
  assert changed_ids(earned: earn(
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
    changed_ids(earned: earn(tables: real, held: [], quest_id:, asker:))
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
      Slot(quest_id: 900_001, prerequisite_id: achievement_support.exile_only),
      Slot(quest_id: 900_002, prerequisite_id: 0),
    ]),
  ])
  let dominion = achievement_support.dominion(level: 10)
  let exile = achievement_support.exile(level: 10)
  assert changed_ids(earned: earn(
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
  assert changed_ids(earned: earn(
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
  assert changed_ids(earned: earn(
      tables: real,
      held: [],
      quest_id: 6780,
      asker: human(1),
    ))
    |> list.contains(3509)
    as "row 4341 names Prerequisite 20289 (race 1 of the Dominion), so a Dominion human ticks achievement 3509 with quest 6780"
  assert !list.contains(
    changed_ids(earned: earn(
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
  let slots = client_slots(tables: real)
  let above =
    achievement.all(real)
    |> list.filter(fn(row) {
      row.achievement_type_id == 6
      && row.value > list.length(quests_of(slots:, achievement_id: row.id))
      && quests_of(slots:, achievement_id: row.id) != []
    })
  assert list.length(above) == 29
    as "29 rows with slots have a value above the slot count"
  list.each(above, fn(row) {
    let quests = quests_of(slots:, achievement_id: row.id)
    assert last_slot_earns(tables: real, row:, quests:)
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
  let slots = client_slots(tables: real)
  let five = [#(2352, 3), #(2353, 3), #(2354, 3), #(2355, 3), #(3490, 5)]
  list.each(five, fn(row) {
    let assert Ok(real_row) =
      achievement.get(tables: real, id: AchievementId(row.0))
    let quests = quests_of(slots:, achievement_id: row.0)
    assert list.length(quests) == row.1 as "the row's slot count"
    assert real_row.value < row.1 && real_row.value >= 2
      as "its value is between 2 and one less than the slot count"
    assert last_slot_earns(tables: real, row: real_row, quests:)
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

/// What the last slot's quest earns for the row, for a character that holds every other slot's
/// bit: the change of the row, if it is among the changes.
fn last_slot_earns(
  tables tables: table_store.Tables,
  row row: achievement.Achievement,
  quests quests: List(Int),
) -> Option(HeldAchievement) {
  let assert Ok(last) = list.last(quests)
  let held = [
    achievement_support.ticked(
      id: row.id,
      word_a: set_bits(count: list.length(quests) - 1),
    ),
  ]
  earn(tables:, held:, quest_id: last, asker: asker_of_row(row:)).changes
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
    assert changed_ids(earned:) == [20_002]
      as "the row of the same slots with no prerequisite ticks, and the row on Prerequisite 6232 (a level below 1) never does"
    assert earned.unread == [] as "a level condition is read, not unreadable"
  })
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let slots = client_slots(tables: real)
  list.each(level_below_one, fn(achievement_id) {
    let assert Ok(row) =
      achievement.get(tables: real, id: AchievementId(achievement_id))
    assert row.prerequisite_id == 6232 as "the row names Prerequisite 6232"
    list.each(quests_of(slots:, achievement_id:), fn(quest_id) {
      list.each(askers, fn(asker) {
        assert !list.contains(
          changed_ids(earned: earn(tables: real, held: [], quest_id:, asker:)),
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
  assert changed_ids(earned: earn(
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
  assert changed_ids(earned: earn(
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
  assert changed_ids(earned: earn(
      tables:,
      held:,
      quest_id: 900_002,
      asker: dominion,
    ))
    == [20_001]
    as "when the gate holds again the entry goes on from the bit it kept"
}
