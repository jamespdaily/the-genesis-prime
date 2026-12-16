//// The achievements that list other achievements or items: the type 7 metas, the type 9 and 80
//// item checklists, the prerequisite types 193, 203 and 290 their gates read, and the
//// Spell4Effects effect 92 that advances a counter. Expected values come from these places.
//// - `ClassifyAchievementType` `0x1406428d0`: types 7, 9 and 80 are class 1 like the other
////   checklists, so `BuildAchievementRecords` `0x1406431b0` drops a row whose objectId is 0, keeps
////   a bit below 32 and the first row of a bit. `NameAchievementChecklistSlot` `0x14048c100`: a
////   type 7 slot names an Achievement row, a type 9 or type 80 slot an Item2 row.
//// - That a completed achievement ticks the meta that lists it, in the same batch, is a marked
////   guess of this server: the client holds no rule for what raises a checklist's progress. So is
////   that gaining an item ticks a type 9 slot and consuming one ticks a type 80 slot (the texts of
////   the rows are the lead: "owner", "collected", "consumed", "ate").
//// - `Prerequisite.prerequisiteTypeId.193` and `.203`: the evaluator's slots 0x2e0 and 0x348 are
////   the stub `0x140001ba0`, so no comparison ever passes. `.290`: the world prime level the
////   server tells the client in 0xF1 (0) against the value, by the six comparisons of
////   `0x1404a2090`.
//// - Spell4Effects effectType 92 is `AchievementAdvance` in the client's enum of effect types
////   (`Spell.CodeEnumSpellEffectType`, `0x140c34140`), and no reader of it is found: the effect
////   object's switch (`0x140718120`) gives it the plain object. What it does is the name's
////   meaning, a marked guess: dataBits00 is the Achievement, dataBits01 the count it advances.
//// - Fixtures: the achievements `achievement_support` adds; Item2 rows 13025 and 37649 are in
////   the committed rows.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/achievement_earn.{
  Achievement, Advanced, ItemGained, ItemUsed, Quest,
}
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_rule.{type Out}
import genesis_prime/character/message as character_message
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist.{type AchievementChecklist}
import genesis_prime/data/table/id.{AchievementId, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/player/achievement_book
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/item/item_charge_support as support_items
import support/achievement_support.{
  type Listed, AddedCondition, AddedPrerequisite, Listed,
}
import support/character_rule_driver_support as driver
import support/client_tables
import support/facts_support
import tools/owned_test
import unitest

// ---------------------------------------------------------------------------------------------
// Metas (type 7)
// ---------------------------------------------------------------------------------------------

const first_quest = 900_001

const second_quest = 900_002

const third_quest = 900_003

/// A checklist of two quests, a second of one, a meta of the first two, a meta of that meta and a
/// meta of a third checklist that one quest leaves part way.
fn the_metas() -> List(Listed) {
  [
    achievement_support.listing(id: 20_001, quests: [first_quest]),
    achievement_support.listing(id: 20_002, quests: [second_quest]),
    achievement_support.meta_listing(id: 20_003, achievements: [20_001, 20_002]),
    achievement_support.meta_listing(id: 20_004, achievements: [20_003]),
    achievement_support.listing(id: 20_005, quests: [third_quest, 900_004]),
    achievement_support.meta_listing(id: 20_006, achievements: [20_005]),
  ]
}

/// The entry of a one-slot achievement the batch of the test completed.
fn met(id id: Int) -> HeldAchievement {
  achievement_support.completed(id:, word_a: 1)
}

fn after(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
  subjects subjects: List(achievement_earn.Subject),
) -> List(HeldAchievement) {
  achievement_support.earn_by(
    tables:,
    held:,
    subjects:,
    asker: achievement_support.exile(level: 10),
  ).changes
}

/// A completed achievement ticks the meta that lists it in the batch that completed it, and that
/// meta, once complete, ticks the meta that lists it: the order the events come in changes
/// nothing, and an achievement that is already complete, or a bit already set, ticks no second
/// time.
pub fn an_earned_achievement_ticks_the_meta_that_lists_it_in_the_same_batch_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: the_metas())
  assert after(tables:, held: [], subjects: [Quest(first_quest)])
    == [
      met(id: 20_001),
      achievement_support.ticked(id: 20_003, word_a: 1),
    ]
    as "one quest completes its checklist and ticks the bit of the meta that lists it; the meta is part way"
  let both = [
    met(id: 20_001),
    met(id: 20_002),
    achievement_support.held(
      id: 20_003,
      word_a: 3,
      completed: achievement_support.now_filetime,
    ),
    met(id: 20_004),
  ]
  assert after(tables:, held: [], subjects: [
      Quest(first_quest),
      Quest(second_quest),
    ])
    == both
    as "two quests complete both checklists, the meta of both and the meta of that meta, in one batch"
  assert after(tables:, held: [], subjects: [
      Quest(second_quest),
      Quest(first_quest),
    ])
    == both
    as "the other order of the events gives the same changes"
  assert after(tables:, held: [], subjects: [Quest(third_quest)])
    == [achievement_support.ticked(id: 20_005, word_a: 1)]
    as "a checklist left part way ticks no meta"
  assert after(tables:, held: [met(id: 20_002)], subjects: [
      Quest(first_quest),
    ])
    == [
      met(id: 20_001),
      achievement_support.ticked(id: 20_003, word_a: 1),
    ]
    as "a checklist completed in an earlier batch ticked its meta then, not now: the meta holds the bit of the one that completes now"
  assert after(
      tables:,
      held: [
        met(id: 20_001),
        achievement_support.ticked(id: 20_003, word_a: 1),
      ],
      subjects: [Quest(first_quest)],
    )
    == []
    as "a listed achievement that is complete ticks nothing a second time, and so its meta"
  assert after(
      tables:,
      held: [achievement_support.ticked(id: 20_003, word_a: 1)],
      subjects: [Achievement(20_001)],
    )
    == []
    as "a bit the meta already holds is not ticked again"
  assert after(
      tables:,
      held: [
        met(id: 20_001),
        achievement_support.held(
          id: 20_003,
          word_a: 3,
          completed: achievement_support.now_filetime,
        ),
      ],
      subjects: [Achievement(20_002)],
    )
    == []
    as "a complete meta is never changed again"
}

/// The real rows of type 7: each is indexed under the Achievement it lists, and a listed
/// achievement that no character can complete (a guild's) is a gap.
pub fn the_real_type_7_rows_are_indexed_and_a_listed_achievement_that_cannot_complete_is_a_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let metas =
    achievement_support.rows_of_type(
      tables: real,
      type_id: achievement_support.meta_checklist_type,
    )
  assert list.length(metas) == 233 as "233 type 7 rows in the Achievement table"
  assert list.length(
      list.filter(metas, fn(row) { achievement_book.is_listed(row:) }),
    )
    == 229
    as "229 of them are not a guild's"
  let meta_ids = list.map(metas, fn(row) { row.id })
  let rows =
    list.filter(achievement_checklist.all(real), fn(row) {
      list.contains(meta_ids, row.achievement_id)
    })
  assert list.length(rows) == 1201 as "1,201 checklist rows of the type 7 rows"
  let named = list.filter(rows, fn(row) { row.object_id != 0 })
  assert list.length(named) == 1199
    as "1,199 have an objectId; the 2 of objectId 0 (Achievements 1813 and 1814) are dropped by the client as BuildAchievementRecords drops them"
  assert list.all(named, fn(row) {
    achievement.get(tables: real, id: AchievementId(row.object_id))
    |> result.is_ok
  })
    as "each of the 1,199 names an Achievement row"
  let listed_numbers = achievement_earn.indexed(tables: real, kind: Achievement)
  assert list.length(listed_numbers) == 1165
    as "the index holds 1,165 distinct achievements as listed by a slot"
  assert list.fold(listed_numbers, 0, fn(total, number) {
      total
      + list.length(achievement_earn.slots_of(
        tables: real,
        subject: Achievement(number),
      ))
    })
    == 1199
    as "and their 1,199 slots, each under the achievement it lists"
  let guild_listed =
    list.filter(named, fn(row) {
      case achievement.get(tables: real, id: AchievementId(row.object_id)) {
        Ok(listed) -> !achievement_book.is_listed(row: listed)
        Error(Nil) -> False
      }
    })
  assert list.length(guild_listed) == 41
    as "41 checklist rows list a guild's achievement"
  let that_cannot_finish =
    list.filter(metas, fn(row) {
      achievement_book.is_listed(row:)
      && list.any(guild_listed, fn(slot) { slot.achievement_id == row.id })
    })
  assert list.map(that_cannot_finish, fn(row) { row.id }) == [7194]
    as "only Achievement 7194 of the listed metas lists one, so only it can never complete"
  let printed = list.map(achievement_book.gaps(), fn(entry) { entry.missing })
  assert list.any(printed, fn(line) {
    string.contains(line, "type 7 progress of Achievement 7194")
    && string.contains(line, "lists 6 guild achievements")
  })
    as "a gap line names the one listed meta that can never complete and its 6 guild achievements"
  assert list.count(guild_listed, fn(slot) { slot.achievement_id == 7194 }) == 6
    as "Achievement 7194 lists 6 guild achievements"
  assert list.any(printed, fn(line) {
    string.contains(
      line,
      "type 7 progress of the 41 checklist rows of 5 achievements",
    )
  })
    as "a gap line states the 41 rows of 5 metas"
  assert list.any(printed, fn(line) {
    string.contains(
      line,
      "type 7 progress of the 2 checklist rows of objectId 0",
    )
  })
    as "a gap line states the 2 rows of objectId 0 the client drops"
}

// ---------------------------------------------------------------------------------------------
// The gate: prerequisite types 193, 203 and 290
// ---------------------------------------------------------------------------------------------

/// The world prime level the server tells every player (0xF1), which type 290 reads.
const world_prime_level = 0

/// A quest checklist behind a prerequisite of one condition, ticked by its quest for a character
/// that passes the gate.
fn behind(
  prerequisite_id prerequisite_id: Int,
  body body: fn(table_store.Tables) -> a,
  added added: achievement_support.Added,
) -> a {
  achievement_support.with_listed_and_added(
    added: [added],
    listed: [
      Listed(
        ..achievement_support.listing(id: 20_001, quests: [first_quest]),
        prerequisite_id:,
      ),
    ],
    body:,
  )
}

/// The gate reads types 193 and 203 as the client's stub that never passes (unmet, not unread),
/// type 290 against the world prime level the server tells (0) by the six comparisons, and a type
/// the server still cannot read stays reported as unread.
pub fn the_gate_reads_prerequisite_types_193_203_and_290_as_the_client_does_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([193, 203], fn(type_id) {
    list.each([1, 2, 3], fn(comparison) {
      use tables <- behind(
        prerequisite_id: 900_000,
        added: AddedCondition(
          prerequisite_id: 900_000,
          type_id:,
          comparison:,
          value: 0,
        ),
      )
      let earned =
        achievement_support.earn_by(
          tables:,
          held: [],
          subjects: [Quest(first_quest)],
          asker: achievement_support.exile(level: 10),
        )
      assert earned.changes == []
        as {
          "type "
          <> int.to_string(type_id)
          <> ", comparison "
          <> int.to_string(comparison)
          <> ": the client's slot never passes, so nothing ticks"
        }
      assert earned.unread == []
        as {
          "type "
          <> int.to_string(type_id)
          <> ": it is read, and unmet, not reported as unread"
        }
    })
  })
  // Comparisons of `ComparePrerequisiteValue` `0x1404a2090`: 1 equal, 2 not equal, 3 greater, 4 at
  // least, 5 less, 6 at most, the world prime level against the condition's value.
  list.each(
    [
      #(1, 0, True),
      #(1, 1, False),
      #(2, 0, False),
      #(2, 1, True),
      #(3, 0, False),
      #(4, 0, True),
      #(4, 1, False),
      #(5, 0, False),
      #(5, 1, True),
      #(6, 0, True),
      #(6, 1, True),
    ],
    fn(row) {
      let #(comparison, value, holds) = row
      use tables <- behind(
        prerequisite_id: 900_290,
        added: AddedCondition(
          prerequisite_id: 900_290,
          type_id: 290,
          comparison:,
          value:,
        ),
      )
      let earned =
        achievement_support.earn_by(
          tables:,
          held: [],
          subjects: [Quest(first_quest)],
          asker: achievement_support.exile(level: 10),
        )
      let why =
        "type 290, the world prime level "
        <> int.to_string(world_prime_level)
        <> " against comparison "
        <> int.to_string(comparison)
        <> " and value "
        <> int.to_string(value)
      assert earned.changes
        == case holds {
          True -> [met(id: 20_001)]
          False -> []
        }
        as { why <> ": ticks only when it holds" }
      assert earned.unread == [] as { why <> ": it is read" }
    },
  )
  // A type the server cannot read yet (5) is reported, not treated as unmet.
  use tables <- behind(
    prerequisite_id: 900_005,
    added: AddedPrerequisite(prerequisite_id: 900_005, type_id: 5),
  )
  let earned =
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [Quest(first_quest)],
      asker: achievement_support.exile(level: 10),
    )
  assert earned.changes == []
    as "a prerequisite of a type the server cannot read ticks nothing"
  assert list.map(earned.unread, fn(unread) {
      #(unread.achievement_id, unread.prerequisite_id)
    })
    == [#(20_001, 900_005)]
    as "and is reported as unread, as a type the server reads is not"
}

// ---------------------------------------------------------------------------------------------
// Items (types 9 and 80)
// ---------------------------------------------------------------------------------------------

/// The item the character holds and uses; Item2 13025, the recipe item of the schematic tests.
const used_item = 13_025

/// The item the character is given; Item2 37649.
const gained_item = 37_649

/// An item no slot below names.
const other_item = 36_230

const item_guid = 501

/// A player holding `used_item`, on these tables, with the development commands on.
fn holding_the_used_item(
  tables tables: table_store.Tables,
) -> #(State, character_rule.Rules, UnitAddress) {
  let held =
    support_items.held(
      guid: item_guid,
      item2: used_item,
      location: 1,
      bag_index: 0,
      count: 1,
      charges: 1,
    )
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(
      tables:,
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      items: [held],
    )
  let state = character.State(..played, items: [held], schematics: set.new())
  let rules =
    character_rule.Rules(
      ..world_entry_support.character_rules(character: played, tables:),
      dev_commands: True,
    )
  #(state, rules, entered.address)
}

/// The state after the character is given one of an item and the store answers: the new stack is
/// held.
fn given(
  state state: State,
  rules rules: character_rule.Rules,
  item2 item2: Int,
) -> State {
  let #(asking, _) =
    driver.steps(state:, rules:, messages: [
      character_message.ItemsGiven(
        facts: facts_support.none(),
        item2_id: Item2Id(item2),
        count: 1,
        logged_as: "dev command !item",
      ),
    ])
  let made =
    support_items.held(
      guid: 900 + item2,
      item2:,
      location: 1,
      bag_index: 1,
      count: 1,
      charges: 1,
    )
  let #(answered, _) =
    driver.steps(state: asking, rules:, messages: [
      loot.answered(store.Bought(amount: 0, made: [made])),
    ])
  answered
}

/// The state after the character uses up the held `used_item` and the store saves the spend.
fn spent(
  state state: State,
  rules rules: character_rule.Rules,
  address address: UnitAddress,
) -> State {
  let #(asking, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Spend(
        from: address,
        ref: 1,
        item_guid:,
        facts: facts_support.none(),
        teaches: [],
      ),
    ])
  let #(answered, _) =
    driver.steps(state: asking, rules:, messages: [
      loot.answered(store.ItemsSaved),
    ])
  answered
}

/// The ask of the end of the input after `state`, or none when there are no changes.
fn saves_for(
  state state: State,
  rules rules: character_rule.Rules,
  changes changes: List(HeldAchievement),
) -> List(Out) {
  case changes {
    [] -> []
    _ -> [driver.achievement_ask_for(state:, rules:, changes:)]
  }
}

fn drained(state state: State, rules rules: character_rule.Rules) -> List(Out) {
  let #(_, outs) = driver.steps(state:, rules:, messages: [loot.end_of_input()])
  driver.achievement_saves(outs:)
}

/// A gain of an item a type 9 row lists owes the gain, a consume of one a type 80 row lists owes
/// the use, each only to a slot of its own type, and the end of the input saves the tick in one
/// ask; an item no slot names owes nothing. The rule has no craft event, so a made item is a gap,
/// not a case.
pub fn an_item_event_a_checklist_row_lists_ticks_its_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.item_gain_listing(id: 20_011, items: [
      gained_item,
      used_item,
    ]),
    achievement_support.item_use_listing(id: 20_012, items: [
      used_item,
      gained_item,
    ]),
  ])
  let #(state, rules, address) = holding_the_used_item(tables:)
  // One gain: the type 9 row's bit of the gained item, and no type 80 row's.
  let gained = given(state:, rules:, item2: gained_item)
  assert gained.achievements_owed == [ItemGained(gained_item)]
    as "a gain of Item2 37649 owes the gain of it, not its use"
  assert drained(state: gained, rules:)
    == saves_for(state: gained, rules:, changes: [
      achievement_support.ticked(id: 20_011, word_a: 1),
    ])
    as "the end of the input saves bit 0 of the type 9 row alone, in one ask"
  // One consume: the type 80 row's bit of the used item, and no type 9 row's.
  let consumed = spent(state:, rules:, address:)
  assert consumed.achievements_owed == [ItemUsed(used_item)]
    as "the saved spend of Item2 13025 owes the use of it, not the gain"
  assert drained(state: consumed, rules:)
    == saves_for(state: consumed, rules:, changes: [
      achievement_support.ticked(id: 20_012, word_a: 1),
    ])
    as "the end of the input saves bit 0 of the type 80 row alone, in one ask"
  // A spend the store did not save consumed nothing.
  let #(asking, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Spend(
        from: address,
        ref: 1,
        item_guid:,
        facts: facts_support.none(),
        teaches: [],
      ),
    ])
  let #(refused, _) =
    driver.steps(state: asking, rules:, messages: [
      loot.answered(store.ItemsNotSaved),
    ])
  assert refused.achievements_owed == []
    as "a spend the store did not save owes nothing"
  // An item no slot names.
  let other = given(state:, rules:, item2: other_item)
  assert other.achievements_owed == []
    as "a gain of an item no slot names owes nothing"
  assert drained(state: other, rules:) == []
    as "and the end of the input asks nothing"
  assert option.is_none(other.asking) as "no ask is open"
  let _ = None
  let _ = Some(0)
  Nil
}

/// Each real type 9 and type 80 checklist row is exactly one of: ticked by an event of its type,
/// or in the gaps (a row the client drops, a row that names no Item2 row); the classes sum to the
/// rows, and the counts are those the gap lines state.
pub fn every_real_type_9_and_80_checklist_row_is_ticked_by_an_event_or_in_the_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let all = achievement_checklist.all(real)
  let rows_of = fn(type_id) {
    let ids =
      list.map(
        achievement_support.rows_of_type(tables: real, type_id:),
        fn(row) { row.id },
      )
    list.filter(all, fn(row) { list.contains(ids, row.achievement_id) })
  }
  let crafted =
    list.map(tradeskill_schematic2.all(real), fn(row) { row.item2_id_output })
  let classify = fn(rows: List(AchievementChecklist), subject_of) {
    list.fold(rows, #(0, 0, 0, 0), fn(counts, row) {
      let #(ticked, dropped, no_row, made) = counts
      case row.object_id == 0 {
        True -> #(ticked, dropped + 1, no_row, made)
        False ->
          case item2.get(tables: real, id: Item2Id(row.object_id)) {
            Error(Nil) -> #(ticked, dropped, no_row + 1, made)
            Ok(_) -> {
              let slots =
                achievement_earn.slots_of(
                  tables: real,
                  subject: subject_of(row.object_id),
                )
              assert list.any(slots, fn(slot) {
                slot.achievement_id == row.achievement_id && slot.bit == row.bit
              })
                as {
                  "the row "
                  <> int.to_string(row.id)
                  <> " is a slot of an item event"
                }
              #(
                ticked + 1,
                dropped,
                no_row,
                made
                  + case list.contains(crafted, row.object_id) {
                  True -> 1
                  False -> 0
                },
              )
            }
          }
      }
    })
  }
  let type_9 = rows_of(achievement_support.item_gain_checklist_type)
  let type_80 = rows_of(achievement_support.item_use_checklist_type)
  assert list.length(type_9) == 184 as "184 type 9 checklist rows"
  assert list.length(type_80) == 179 as "179 type 80 checklist rows"
  assert classify(type_9, ItemGained) == #(183, 0, 1, 0)
    as "type 9: 183 ticked by a gain, 1 names no Item2 row, none is made by a recipe"
  assert classify(type_80, ItemUsed) == #(175, 4, 0, 44)
    as "type 80: 175 ticked by a use (44 of those items are a recipe's output), 4 of objectId 0 dropped by the client"
  assert 183 + 1 + 175 + 4 == list.length(type_9) + list.length(type_80)
    as "every row is in a class: none is dropped from the account"
  let printed = list.map(achievement_book.gaps(), fn(entry) { entry.missing })
  list.each(
    [
      "type 9 progress of the 1 row that names no Item2 row",
      "type 80 progress of the 4 rows of objectId 0",
      "type 80 progress of the 44 items a recipe makes",
    ],
    fn(subject) {
      assert list.any(printed, fn(line) { string.contains(line, subject) })
        as { "a gap line states the class: " <> subject }
    },
  )
}

// ---------------------------------------------------------------------------------------------
// Effect 92
// ---------------------------------------------------------------------------------------------

/// An advance of a type 12 counter adds its count to word A up to its value, and the entry
/// completes when it reaches it; an advance of 0, a counter of another type and an achievement
/// with no row change nothing. Over the real rows: of the 48 Spell4Effects rows of effect 92, 30
/// name a type 12 counter and advance it, and the rest are in the gaps.
pub fn effect_92_does_what_the_clients_reader_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.advanced_listing(id: 20_001, value: 3),
    achievement_support.advanced_listing(id: 20_002, value: 0),
    Listed(
      ..achievement_support.advanced_listing(id: 20_003, value: 1),
      achievement_type_id: 66,
    ),
  ])
  assert after(tables:, held: [], subjects: [Advanced(20_001, 2)])
    == [achievement_support.ticked(id: 20_001, word_a: 2)]
    as "an advance of 2 on a counter of 3 is part way"
  assert after(
      tables:,
      held: [achievement_support.ticked(id: 20_001, word_a: 2)],
      subjects: [Advanced(20_001, 1)],
    )
    == [achievement_support.completed(id: 20_001, word_a: 3)]
    as "one more completes it"
  assert after(tables:, held: [], subjects: [Advanced(20_001, 5)])
    == [achievement_support.completed(id: 20_001, word_a: 3)]
    as "an advance past the value stops at it"
  assert after(tables:, held: [], subjects: [
      Advanced(20_001, 1),
      Advanced(20_001, 1),
    ])
    == [achievement_support.ticked(id: 20_001, word_a: 2)]
    as "two advances of one batch count both, in one change"
  assert after(tables:, held: [], subjects: [Advanced(20_001, 0)]) == []
    as "an advance of 0 changes nothing"
  assert after(tables:, held: [], subjects: [Advanced(20_002, 1)])
    == [achievement_support.completed(id: 20_002, word_a: 1)]
    as "a counter whose value is 0 needs one, as the kill counters do"
  assert after(tables:, held: [], subjects: [Advanced(20_003, 1)]) == []
    as "a type 66 row is the client's state, not word A: no change"
  assert after(tables:, held: [], subjects: [Advanced(29_999, 1)]) == []
    as "an achievement with no row changes nothing"
  use <- unitest.tags(["registry", "coverage", "gaps"])
  use <- unitest.guard(client_tables.present())
  let real = client_tables.shared()
  let effects =
    list.filter(spell4_effects.all(real), fn(row) { row.effect_type == 92 })
  assert list.length(effects) == 48 as "48 Spell4Effects rows of effect 92"
  let named =
    list.filter(effects, fn(row) {
      achievement_earn.names(
        tables: real,
        subject: Advanced(row.data_bits00, row.data_bits01),
      )
    })
  assert list.length(named) == 30
    as "30 name a listed type 12 counter and an advance of at least 1"
  assert list.all(named, fn(row) {
    case achievement.get(tables: real, id: AchievementId(row.data_bits00)) {
      Ok(found) -> found.achievement_type_id == 12 && row.data_bits01 >= 1
      Error(Nil) -> False
    }
  })
    as "and each of them is type 12"
  let printed = list.map(achievement_book.gaps(), fn(entry) { entry.missing })
  assert list.any(printed, fn(line) {
    string.contains(line, "effect 92")
    && string.contains(line, "no cast plays it")
  })
    as "a gap line says no cast plays the effect, and what the 18 others name"
}
