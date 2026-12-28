//// The achievements that list other achievements or items: the type 7 metas, the type 9 and 80
//// item checklists and the prerequisite types 193, 203 and 290 their gates read. Expected values
//// come from these places.
//// - `ClassifyAchievementType` `0x1406428d0`: types 7, 9 and 80 are class 1 like the other
////   checklists, so `BuildAchievementRecords` `0x1406431b0` drops a row whose objectId is 0, keeps
////   a bit below 32 and the first row of a bit. `NameAchievementChecklistSlot` `0x14048c100`: a
////   type 7 slot names an Achievement row. A type 9 or type 80 slot is named here by an Item2
////   row, which is an open question: the client first looks the item up in its item cache
////   (`FUN_140444550`, filled by the loader `0x1404422f0`), and which rows the loader leaves out
////   is not read.
//// - That a completed achievement ticks the meta that lists it, in the same batch, is a marked
////   guess of this server: the client holds no rule for what raises a checklist's progress. So is
////   that gaining an item ticks a type 9 slot and consuming one ticks a type 80 slot (the texts of
////   the rows are the lead: "owner", "collected", "consumed", "ate").
//// - `Prerequisite.prerequisiteTypeId.193` and `.203`: the evaluator's slots 0x2e0 and 0x348 are
////   the stub `0x140001ba0`, so no comparison ever passes. `.290`: the world prime level the
////   server tells the client in 0xF1 (0) against the value, by the six comparisons of
////   `0x1404a2090`.
//// - Fixtures: the achievements `achievement_support` adds; Item2 rows 13025 and 37649 are in
////   the committed rows.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/achievement_earn.{
  Achievement, ItemGained, ItemUsed, Quest,
}
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/achievement_checklist.{type AchievementChecklist}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/gossip_entry
import genesis_prime/data/table/id.{AchievementId, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/quest2
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/player/achievement_book
import gleam/int
import gleam/list
import gleam/option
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
  assert list.count(guild_listed, fn(slot) { slot.achievement_id == 7194 }) == 6
    as "Achievement 7194 lists 6 guild achievements"
  assert list.any(printed, fn(line) {
    string.contains(
      line,
      "type 7 progress of the 41 checklist rows of 5 achievements",
    )
    && string.contains(line, "Achievement 7194, is a listed meta")
    && string.contains(line, "lists 6 guild achievements")
  })
    as "one gap line states the 41 rows of 5 metas, and names the one listed meta that can never complete with its 6 guild achievements"
  assert !list.any(printed, fn(line) {
    string.contains(
      line,
      "type 7 progress of the achievements a character completed before the earn rule",
    )
  })
    as "no gap line says a meta does not read an achievement completed earlier: a play judges it"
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

/// One case of the gate: the one condition of its Prerequisite row, given the row's id, and the
/// check of what the quest earned, given the case's number.
type GateCase {
  GateCase(
    condition: fn(Int) -> achievement_support.Added,
    check: fn(Int, achievement_earn.Earned) -> Nil,
  )
}

/// The achievement of the gate's case `number`, and the quest and the prerequisite row of its own.
fn case_achievement(number: Int) -> Int {
  20_000 + number
}

fn case_quest(number: Int) -> Int {
  910_000 + number
}

fn case_prerequisite(number: Int) -> Int {
  900_000 + number
}

/// The gate reads types 193 and 203 as the client's stub that never passes (unmet, not unread),
/// type 290 against the world prime level the server tells (0) by the six comparisons, and a type
/// the server cannot read stays reported as unread. The tables are built once: each case is a
/// quest checklist of its own, behind a prerequisite of one condition and ticked by its own quest.
pub fn the_gate_reads_prerequisite_types_193_203_and_290_as_the_client_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let never_passes =
    list.flat_map([193, 203], fn(type_id) {
      list.map([1, 2, 3], fn(comparison) {
        GateCase(
          condition: AddedCondition(
            prerequisite_id: _,
            type_id:,
            comparison:,
            value: 0,
          ),
          check: fn(_number, earned) {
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
          },
        )
      })
    })
  // Comparisons of `ComparePrerequisiteValue` `0x1404a2090`: 1 equal, 2 not equal, 3 greater, 4 at
  // least, 5 less, 6 at most, the world prime level against the condition's value.
  let by_level =
    list.map(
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
        GateCase(
          condition: AddedCondition(
            prerequisite_id: _,
            type_id: 290,
            comparison:,
            value:,
          ),
          check: fn(number, earned) {
            let why =
              "type 290, the world prime level "
              <> int.to_string(world_prime_level)
              <> " against comparison "
              <> int.to_string(comparison)
              <> " and value "
              <> int.to_string(value)
            assert earned.changes
              == case holds {
                True -> [met(id: case_achievement(number))]
                False -> []
              }
              as { why <> ": ticks only when it holds" }
            assert earned.unread == [] as { why <> ": it is read" }
          },
        )
      },
    )
  // A type the server cannot read yet (5) is reported, not treated as unmet.
  let unreadable =
    GateCase(
      condition: AddedPrerequisite(prerequisite_id: _, type_id: 5),
      check: fn(number, earned) {
        assert earned.changes == []
          as "a prerequisite of a type the server cannot read ticks nothing"
        assert list.map(earned.unread, fn(unread) {
            #(unread.achievement_id, unread.prerequisite_id)
          })
          == [#(case_achievement(number), case_prerequisite(number))]
          as "and is reported as unread, as a type the server reads is not"
      },
    )
  let cases =
    list.flatten([never_passes, by_level, [unreadable]])
    |> list.index_map(fn(gate_case, at) { #(at + 1, gate_case) })
  use tables <- achievement_support.with_listed_and_added(
    added: list.map(cases, fn(one) {
      { one.1 }.condition(case_prerequisite(one.0))
    }),
    listed: list.map(cases, fn(one) {
      Listed(
        ..achievement_support.listing(id: case_achievement(one.0), quests: [
          case_quest(one.0),
        ]),
        prerequisite_id: case_prerequisite(one.0),
      )
    }),
  )
  list.each(cases, fn(one) {
    let #(number, gate_case) = one
    let earned =
      achievement_support.earn_by(
        tables:,
        held: [],
        subjects: [Quest(case_quest(number))],
        asker: achievement_support.exile(level: 10),
      )
    gate_case.check(number, earned)
  })
}

/// The 23 Prerequisite rows that hold a condition of type 193, 203 or 290 are named by Achievement
/// rows alone among the tables whose rows the server reads for a prerequisite: no quest, gossip
/// entry, creature (its visibility) or spell, effect or Spell4Base row names one, so the gate's
/// reading of the three types changes nothing for a quest, a cast, a gossip entry or a creature's
/// visibility. (Of the 23 rows, 14 are named by an Achievement row and 9 by no row.)
pub fn no_quest_spell_gossip_or_creature_row_names_a_193_203_or_290_prerequisite_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage"])
  use <- unitest.guard(client_tables.present())
  let real = client_tables.every_table()
  let rows =
    list.filter(prerequisite.all(real), fn(row) {
      list.any(
        [
          row.prerequisite_type_id0,
          row.prerequisite_type_id1,
          row.prerequisite_type_id2,
        ],
        fn(type_id) { list.contains([193, 203, 290], type_id) },
      )
    })
  assert list.length(rows) == 23
    as "23 Prerequisite rows hold a condition of type 193, 203 or 290"
  let ids = list.map(rows, fn(row) { row.id })
  let named = fn(columns: List(Int)) {
    list.any(columns, fn(column) { list.contains(ids, column) })
  }
  assert list.filter(quest2.all(real), fn(row) {
      named([
        row.prerequisite_id,
        row.prerequisite_id_alt_receiver00,
        row.prerequisite_id_alt_receiver01,
        row.prerequisite_id_alt_receiver02,
      ])
    })
    == []
    as "no quest names one"
  assert list.filter(gossip_entry.all(real), fn(row) {
      named([row.prerequisite_id])
    })
    == []
    as "no gossip entry names one"
  assert list.filter(creature2.all(real), fn(row) {
      named([
        row.prerequisite_id_visibility,
        row.prerequisite_id_activate_spell00,
        row.prerequisite_id_activate_spell01,
        row.prerequisite_id_activate_spell02,
        row.prerequisite_id_activate_spell03,
      ])
    })
    == []
    as "no creature names one for its visibility or its activate spells"
  assert list.filter(item2.all(real), fn(row) { named([row.prerequisite_id]) })
    == []
    as "no item names one"
  assert list.filter(spell4_base.all(real), fn(row) {
      named([row.spell4_prerequisite_id])
    })
    == []
    as "no Spell4Base row names one"
  assert list.filter(spell4.all(real), fn(row) {
      named([
        row.prerequisite_id_caster_cast,
        row.prerequisite_id_target_cast,
        row.prerequisite_id_caster_persistence,
        row.prerequisite_id_target_persistence,
        row.prerequisite_id_aoe_target,
        row.prerequisite_id_aoe_preferred_target,
        row.prerequisite_id_runner00,
        row.prerequisite_id_runner01,
      ])
    })
    == []
    as "no Spell4 row names one"
  assert list.filter(spell4_effects.all(real), fn(row) {
      named([
        row.prerequisite_id_caster_apply,
        row.prerequisite_id_target_apply,
        row.prerequisite_id_caster_persistence,
        row.prerequisite_id_target_persistence,
        row.prerequisite_id_target_suspend,
      ])
    })
    == []
    as "no Spell4Effects row names one"
  let by_achievements =
    list.filter(ids, fn(id) {
      list.any(achievement.all(real), fn(row) {
        row.prerequisite_id == id || row.prerequisite_id_server == id
      })
    })
  assert list.length(by_achievements) == 14
    as "14 of the 23 are named by an Achievement row"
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

/// The dye a generic unlock uses up: Item2 29004, set 101, one in a stack.
const dye_item = 29_004

const dye_guid = 502

const item_guid = 501

/// A player holding `used_item`, on these tables, with the development commands on.
fn holding_the_used_item(
  tables tables: table_store.Tables,
) -> #(State, character_settings.Rules, UnitAddress) {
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
  let state =
    character.State(..played, items: [held], schematics: set.new())
    |> world_entry_support.judged
  let rules =
    character_settings.Rules(
      ..world_entry_support.character_rules(character: played, tables:),
      dev_commands: True,
    )
  #(state, rules, entered.address)
}

/// The state after the character is given one of an item and the store answers: the new stack is
/// held.
fn given(
  state state: State,
  rules rules: character_settings.Rules,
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
  rules rules: character_settings.Rules,
  address address: UnitAddress,
) -> State {
  let #(asking, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Spend(
        from: address,
        ref: 1,
        item_guid:,
        facts: facts_support.none(),
        gives: item_gives.nothing,
      ),
    ])
  let #(answered, _) =
    driver.steps(state: asking, rules:, messages: [
      loot.answered(store.ItemsSaved),
    ])
  answered
}

fn drained(
  state state: State,
  rules rules: character_settings.Rules,
) -> List(Out) {
  let #(_, outs) = driver.steps(state:, rules:, messages: [loot.end_of_input()])
  driver.achievement_saves(outs:)
}

/// A gain of an item a type 9 row lists owes the gain, a consume of one a type 80 row lists owes
/// the use (a saved spend or a saved generic unlock), each only to a slot of its own type, and the
/// end of the input saves the tick in one ask; a move of a held stack between bags and an item no
/// slot names owe nothing. A made item is a gain like any, owed at the end of the craft's answer.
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
    achievement_support.item_use_listing(id: 20_013, items: [dye_item]),
  ])
  let #(state, rules, address) = holding_the_used_item(tables:)
  // One gain: the type 9 row's bit of the gained item, and no type 80 row's.
  let gained = given(state:, rules:, item2: gained_item)
  assert gained.achievements_owed == [ItemGained(gained_item)]
    as "a gain of Item2 37649 owes the gain of it, not its use"
  assert drained(state: gained, rules:)
    == driver.achievement_saves_for(state: gained, rules:, changes: [
      achievement_support.ticked(id: 20_011, word_a: 1),
    ])
    as "the end of the input saves bit 0 of the type 9 row alone, in one ask"
  // One consume: the type 80 row's bit of the used item, and no type 9 row's.
  let consumed = spent(state:, rules:, address:)
  assert consumed.achievements_owed == [ItemUsed(used_item)]
    as "the saved spend of Item2 13025 owes the use of it, not the gain"
  assert drained(state: consumed, rules:)
    == driver.achievement_saves_for(state: consumed, rules:, changes: [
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
        gives: item_gives.nothing,
      ),
    ])
  let #(refused, _) =
    driver.steps(state: asking, rules:, messages: [
      loot.answered(store.ItemsNotSaved),
    ])
  assert refused.achievements_owed == []
    as "a spend the store did not save owes nothing"
  // A generic unlock saved by the store uses the item up: the use of it, as a spend owes.
  let dye =
    support_items.held(
      guid: dye_guid,
      item2: dye_item,
      location: 1,
      bag_index: 2,
      count: 1,
      charges: 1,
    )
  let #(requested, _) =
    driver.steps(
      state: character.State(..state, items: [dye, ..state.items]),
      rules:,
      messages: [
        character_message.GenericUnlockRequested(
          request: GenericUnlockRequest(place: ItemPlace(
            location: 1,
            bag_index: 2,
          )),
        ),
      ],
    )
  let #(unlocked, _) =
    driver.steps(state: requested, rules:, messages: [
      loot.answered(store.ItemsSaved),
    ])
  assert unlocked.achievements_owed == [ItemUsed(dye_item)]
    as "the saved generic unlock of Item2 29004 owes the use of it, not the gain"
  // A move between bags changes where a stack is held, not what is held: nothing is owed.
  let #(moving, _) =
    driver.steps(state:, rules:, messages: [
      character_message.Forwarded(
        seq: 1,
        intent: intent_character.Inventory(
          asked: inventory.MoveRequested(request: item_move.ItemMove(
            from: ItemPlace(location: 1, bag_index: 0),
            to: ItemPlace(location: 1, bag_index: 3),
          )),
        ),
        facts: facts_support.none(),
      ),
    ])
  let #(moved, _) =
    driver.steps(state: moving, rules:, messages: [
      loot.answered(store.ItemsSaved),
    ])
  assert list.map(moved.items, fn(item) { item.bag_index }) == [3]
    as "the held stack moved to bag index 3"
  assert moved.achievements_owed == []
    as "a move of a held stack between bags owes no gain"
  // An item no slot names.
  let other = given(state:, rules:, item2: other_item)
  assert other.achievements_owed == []
    as "a gain of an item no slot names owes nothing"
  assert drained(state: other, rules:) == []
    as "and the end of the input asks nothing"
  assert option.is_none(other.asking) as "no ask is open"
}

/// Each real type 9 and type 80 checklist row is exactly one of: ticked by an event of its type,
/// or in the gaps (a row the client drops, a row that names no Item2 row); the classes sum to the
/// rows, and the counts are those the gap lines state. A slot is taken to name an Item2 row alone,
/// which is an open question (the client's item cache may hold fewer items), so the 358 rows that
/// name an Item2 row are the server's count, not the client's, and a gap line says so.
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
    as "type 9: 183 rows ticked by a gain, 1 names no Item2 row, none names a recipe's output"
  assert classify(type_80, ItemUsed) == #(175, 4, 0, 44)
    as "type 80: 175 rows ticked by a use (44 of those rows name a recipe's output), 4 of objectId 0 dropped by the client"
  assert 183 + 1 + 175 + 4 == list.length(type_9) + list.length(type_80)
    as "every row is in a class: none is dropped from the account"
  let printed = list.map(achievement_book.gaps(), fn(entry) { entry.missing })
  list.each(
    [
      "type 9 progress of the 1 row that names no Item2 row",
      "type 80 progress of the 4 rows of objectId 0",
      "type 80 progress of an item given away, sold or deleted",
      "type 9 and type 80 slots that the client's item cache leaves out",
      "for the 358 checklist rows that name an Item2 row (183 of type 9, 175 of type 80)",
    ],
    fn(subject) {
      assert list.any(printed, fn(line) { string.contains(line, subject) })
        as { "a gap line states the class: " <> subject }
    },
  )
}
