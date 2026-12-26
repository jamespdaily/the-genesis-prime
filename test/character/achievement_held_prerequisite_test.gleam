//// What the character's rules decide from the achievements the character holds: prerequisite
//// types 7 (`Achievement`, completed) and 201 (`Achievement object`, a checklist bit) read through
//// the entries the client holds. Expected values come from these places.
//// - `0x14049f770` (type 7, case 7 of `0x1404a2100`): an Achievement measures 1 when its entry is
////   held with a completion time that is not 0, else 0; comparison 1 passes when the measured
////   number equals the value and comparison 2 when it differs.
//// - `opcode.0xae`: the client's tree holds the entries the server sent in the 0x00AE list and
////   the 0x00AF updates, never a guild's (`Achievement.flags` bit 4) and never an id with no
////   Achievement row, so an Achievement not sent measures 0.
//// - `Achievement.prerequisiteId` (the player's column) and `prerequisiteIdServer` (a column no
////   client file reads) are rules over the character, and the AchievementChecklist's own
////   `prerequisiteId` is one for its slot.
//// - The client's rows, as `gleam run -m tools/table_rows -- <Table> <id>` prints them:
////   Prerequisite 22591 nests 22592 to 22594, each three conditions `7, comparison 1, value 0`
////   on Achievements 1151, 1172, 1270 / 1273, 1470, 1531 / 3543, 3544, 3545; Quest2 9019, 9024
////   (Dominion, `questPlayerFactionEnum` 1) and 9022, 9023 (Exile) of level 10 hold prerequisite
////   22591; Quest2 3300 (Dominion, level 6) holds 7455, `7, 1, 1126, 1`; Quest2 5863 names the
////   alternate receivers' prerequisites 19462 (`7, 1, 1523, 1`), 31616 (type 68 on quest 5868
////   objective 0, and `7, 1, 1523, 0`) and 19198; Item2 83637 holds 39293 (`7, 2, 6756, 1`);
////   Item2 49969 holds ItemSpecial 8742 (spell4IdOnActivate 67476) whose prerequisite is 36150
////   (`7, 1, 5694, 0`); Achievements 5421 and 5422 are type 6 rows of 14 slots whose
////   `prerequisiteId` is 38928 (`faction 167`, `7, 1, 5421, 1`) and 38929 (`faction 166`,
////   `7, 1, 5422, 1`), and 6769 and 6770 are type 6 rows of 5 slots whose `prerequisiteId` is
////   38926 (`faction 167`, `7, 2, 5421, 1`) and 38927 (`faction 166`, `7, 2, 5421, 1`); the
////   quests 10498 (slot 0 of 5421 and 6769) and 10499 (slot 0 of 5422 and 6770).
//// - The server's choices: the rule of an achievement's own `prerequisiteId` counts that
////   achievement as earned (its rows 38928 and 38929 ask for the achievement they belong to, which
////   would hold nothing back otherwise and tick nothing ever), and every gate of one completion
////   reads the entries held before the completion's changes.

import character/item/equip_requirement_support
import character/quest/dorian_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character_rule.{type Out, Ask, Log}
import genesis_prime/character/interaction
import genesis_prime/character/item/equip_requirement
import genesis_prime/character/quest/quest.{type Asker, Asker}
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Item2Id, Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/player/achievement_book
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import support/achievement_support.{Listed}
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

/// The mask that asks check 12, the prerequisite, alone (bit 10).
const prerequisite_check = 0x400

/// The words of a checklist of 14 slots with every slot set, and with every slot set but the first.
const every_slot = 0x3FFF

const all_but_first = 0x3FFE

/// The nine Achievements Prerequisite 22591 reads, in its three nested rows.
const nine = [1151, 1172, 1270, 1273, 1470, 1531, 3543, 3544, 3545]

/// The FILETIME of the moment of the tests' turn-ins, a time that is not 0.
fn done() -> Int {
  achievement_support.now_filetime
}

fn accept(
  quest_id quest_id: Int,
  asker asker: Asker,
  mask mask: Int,
) -> quest.Verdict {
  let tables = fixture_tables.shared()
  let assert Ok(target) = quest2.get(tables:, id: Quest2Id(quest_id))
    as "the quest is a root of the fixture"
  let assert Ok(verdict) =
    quest.can_accept(tables:, quest: target, asker:, mask:)
    as "the quest's rows are in the tables"
  verdict
}

/// What a creature that gives only this quest shows this asker: the Creature2 26263, which holds
/// no quest, with `questIdGiven00` set to the quest.
fn offer_of(quest_id quest_id: Int, asker asker: Asker) -> interaction.Offer {
  use tables <- fixture_tables.changed(
    table: "Creature2",
    id: fixture_tables.root(table: "Creature2", id: 26_263),
    with: [#("questIdGiven00", Integer(quest_id))],
  )
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(26_263))
    as "the creature is a root of the fixture"
  quest.offers(tables:, asker:, creature:)
}

/// The asker of the quest's faction (`Quest2.questPlayerFactionEnum`: 1 Dominion for 9019 and
/// 9024, 0 Exile for 9022 and 9023) at level 10, holding these entries.
fn family_asker(
  quest_id quest_id: Int,
  held held: List(HeldAchievement),
) -> Asker {
  case quest_id {
    9019 | 9024 -> achievement_support.dominion(level: 10)
    _ -> achievement_support.exile(level: 10)
  }
  |> achievement_support.holding(tables: fixture_tables.shared(), held:)
}

const family = [9019, 9022, 9023, 9024]

/// What the completion of a quest earns a character of this faction that holds these entries,
/// asked with the entries held before the completion.
fn earn(
  asker asker: Asker,
  held held: List(HeldAchievement),
  quest_id quest_id: Int,
) -> achievement_earn.Earned {
  achievement_earn.earned(
    tables: fixture_tables.shared(),
    held:,
    quest_id:,
    asker: achievement_support.holding(
      asker,
      tables: fixture_tables.shared(),
      held:,
    ),
    now_filetime: achievement_support.now_filetime,
  )
}

// ---------------------------------------------------------------------------------------------
// The view
// ---------------------------------------------------------------------------------------------

pub fn the_view_holds_what_the_list_sends_test() -> Nil {
  use <- owned_test.run(60_000)
  // Achievement 1126 made a guild's row (flags bit 4); 32000 is an id no Achievement row holds.
  use tables <- fixture_tables.changed(
    table: "Achievement",
    id: fixture_tables.root(table: "Achievement", id: 1126),
    with: [#("flags", Integer(4))],
  )
  let held = [
    achievement_support.completed(id: 6769, word_a: 31),
    achievement_support.completed(id: 1126, word_a: 0),
    achievement_support.ticked(id: 5421, word_a: 3),
    achievement_support.completed(id: 32_000, word_a: 0),
    achievement_support.completed(id: 5422, word_a: every_slot),
  ]
  let view = achievement_book.view(tables:, held:)
  assert list.sort(dict.keys(view), int.compare) == [5421, 5422, 6769]
    as "the complete and the partial entries of a known, non-guild Achievement are held; the guild's row and the id with no row are not"
  assert dict.get(view, 5421)
    == Ok(AchievementEntry(
      achievement_id: 5421,
      word_a: 3,
      word_b: 0,
      completed_filetime: 0,
    ))
    as "a partial entry is held with its words and no completion time"
  assert dict.get(view, 5422)
    == Ok(AchievementEntry(
      achievement_id: 5422,
      word_a: every_slot,
      word_b: 0,
      completed_filetime: done(),
    ))
    as "a complete entry is held with its completion time"
  assert list.sort(dict.keys(view), int.compare)
    == list.map(achievement_book.list(tables:, held:).entries, fn(entry) {
      entry.achievement_id
    })
    as "the ids are the ones the 0x00AE list sends, in the list's order"
}

pub fn asker_of_carries_the_held_entries_test() -> Nil {
  use <- owned_test.run(60_000)
  // The character's rule asks its gates with the entries `state.achievements` holds: Achievement
  // 20001 names Dorian's quest 10520 and the prerequisite 38926 (an Exile who does not hold
  // Achievement 5421 complete), and the turn-in of quest 10520 is the Exile's.
  use tables <- achievement_support.with_listed(listed: [gated_listing()])
  assert changes_of(outs: turn_in_outs(tables:, held: []))
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a character that holds nothing passes a gate that asks for 5421 not to be held"
  assert changes_of(
      outs: turn_in_outs(tables:, held: [
        achievement_support.ticked(id: 5421, word_a: all_but_first),
      ]),
    )
    == [achievement_support.ticked(id: 20_001, word_a: 1)]
    as "a partial entry of 5421 is not complete, so the gate still passes"
  assert changes_of(
      outs: turn_in_outs(tables:, held: [
        achievement_support.completed(id: 5421, word_a: every_slot),
      ]),
    )
    == []
    as "a character that holds 5421 complete fails it: the rule reads the entries the character holds"
}

/// The type 6 achievement of the turn-in tests: slots for Dorian's quest 10520 and another, and
/// the player's prerequisite 38926.
fn gated_listing() -> achievement_support.Listed {
  Listed(
    ..achievement_support.listing(id: 20_001, quests: [10_520, 900_002]),
    prerequisite_id: 38_926,
  )
}

/// The outs of Dorian's turn-in of quest 10520 taken from the Exile of `dorian_support` that
/// holds these achievement entries, up to the ask of the store.
fn turn_in_outs(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
) -> List(Out) {
  let #(entered, rules, facts) =
    dorian_support.a_player_holding_at_dorian(tables:, held:)
  let #(_, outs) = dorian_support.turn_in_asked(entered:, rules:, facts:)
  outs
}

/// The achievement changes the ask of the store carries.
fn changes_of(outs outs: List(Out)) -> List(HeldAchievement) {
  let assert [changes] =
    list.filter_map(outs, fn(out) {
      case out {
        Ask(request: store.Items(store.TurnInQuest(achievements:, ..)), ..) ->
          Ok(achievements)
        _ -> Error(Nil)
      }
    })
    as "an accepted turn-in asks the store once"
  changes
}

// ---------------------------------------------------------------------------------------------
// Quests
// ---------------------------------------------------------------------------------------------

pub fn quest_9019_family_is_offered_with_nothing_held_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(family, fn(quest_id) {
    let label = "quest " <> int.to_string(quest_id)
    let nothing = family_asker(quest_id:, held: [])
    assert accept(quest_id:, asker: nothing, mask: quest.every_check)
      == quest.Acceptable
      as {
        label
        <> " passes every check of a character that holds none of the nine"
      }
    assert offer_of(quest_id:, asker: nothing) == interaction.Offered
      as { label <> " is offered by its giver" }
    // An unfinished entry measures 0 (`0x14049f770`: no completion time), so it holds nothing back.
    let unfinished =
      family_asker(
        quest_id:,
        held: list.map(nine, fn(id) {
          achievement_support.ticked(id:, word_a: 1)
        }),
      )
    assert accept(quest_id:, asker: unfinished, mask: quest.every_check)
      == quest.Acceptable
      as {
        label <> " is still acceptable with every one of the nine unfinished"
      }
  })
}

pub fn quest_9019_is_refused_when_one_of_its_achievements_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each of the nine, complete, fails its nested row, so the prerequisite 22591 fails: code 12.
  list.each(nine, fn(id) {
    let asker =
      family_asker(quest_id: 9019, held: [
        achievement_support.completed(id:, word_a: 0),
      ])
    assert accept(quest_id: 9019, asker:, mask: prerequisite_check)
      == quest.Refused(code: 12)
      as {
        "quest 9019 is refused by its prerequisite when Achievement "
        <> int.to_string(id)
        <> " is complete"
      }
  })
  list.each(family, fn(quest_id) {
    let asker =
      family_asker(quest_id:, held: [
        achievement_support.completed(id: 1172, word_a: 0),
      ])
    assert accept(quest_id:, asker:, mask: prerequisite_check)
      == quest.Refused(code: 12)
      as { "quest " <> int.to_string(quest_id) <> " is refused the same way" }
    assert offer_of(quest_id:, asker:) == interaction.NothingToOffer
      as {
        "and its giver shows nothing: a refusal hides the quest, which is not what 'not read' does"
      }
  })
}

pub fn a_quest_wanting_an_achievement_held_is_refused_unmet_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3300's prerequisite 7455 asks for Achievement 1126 complete.
  let dominion = achievement_support.dominion(level: 6)
  assert accept(
      quest_id: 3300,
      asker: achievement_support.holding(
        dominion,
        tables: fixture_tables.shared(),
        held: [],
      ),
      mask: prerequisite_check,
    )
    == quest.Refused(code: 12)
    as "a character without 1126 is refused by the prerequisite, which is decided and not 'not read'"
  assert accept(
      quest_id: 3300,
      asker: achievement_support.holding(
        dominion,
        tables: fixture_tables.shared(),
        held: [
          achievement_support.ticked(id: 1126, word_a: 1),
        ],
      ),
      mask: prerequisite_check,
    )
    == quest.Refused(code: 12)
    as "an entry of 1126 with no completion time is refused too"
  assert accept(
      quest_id: 3300,
      asker: achievement_support.holding(
        dominion,
        tables: fixture_tables.shared(),
        held: [
          achievement_support.completed(id: 1126, word_a: 0),
        ],
      ),
      mask: prerequisite_check,
    )
    == quest.Acceptable
    as "a character with 1126 complete passes the prerequisite"
}

pub fn an_alternate_receiver_gate_decides_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Quest 5863 names three alternate receivers' prerequisites; the rows are asked as the client
  // asks them (`quest.prerequisite_holds`).
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(5863))
    as "the quest is a root of the fixture"
  assert [
      row.prerequisite_id_alt_receiver00,
      row.prerequisite_id_alt_receiver01,
      row.prerequisite_id_alt_receiver02,
    ]
    == [19_462, 31_616, 19_198]
    as "the quest names the three prerequisites"
  let holds = fn(prerequisite_id, asker) {
    quest.prerequisite_holds(tables:, prerequisite_id:, asker:)
  }
  let base = achievement_support.dominion(level: 5)
  let with_objective =
    Asker(
      ..base,
      log: quest_support.log_of(rows: [
        quest_support.active(
          quest_id: 5868,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask: 1,
          progress: [1, 0, 0],
        ),
      ]),
    )
  let holding = fn(asker, held) {
    achievement_support.holding(asker, tables:, held:)
  }
  assert holds(19_462, holding(base, [])) == Error(quest.PrerequisiteUnmet)
    as "19462 wants Achievement 1523 complete: not held fails"
  assert holds(
      19_462,
      holding(base, [achievement_support.completed(id: 1523, word_a: 0)]),
    )
    == Ok(Nil)
    as "and complete passes"
  assert holds(
      19_462,
      holding(base, [achievement_support.ticked(id: 1523, word_a: 1)]),
    )
    == Error(quest.PrerequisiteUnmet)
    as "an unfinished entry fails it"
  assert holds(31_616, holding(with_objective, [])) == Ok(Nil)
    as "31616 wants objective 0 of quest 5868 done and 1523 not complete: both hold"
  assert holds(
      31_616,
      holding(with_objective, [
        achievement_support.completed(id: 1523, word_a: 0),
      ]),
    )
    == Error(quest.PrerequisiteUnmet)
    as "1523 complete fails it"
  assert holds(31_616, holding(base, [])) == Error(quest.PrerequisiteUnmet)
    as "an objective not done fails it"
}

// ---------------------------------------------------------------------------------------------
// Items
// ---------------------------------------------------------------------------------------------

fn wear(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  entries entries: List(#(Int, Int, Int, Int)),
) -> equip_requirement.Verdict {
  let assert Ok(verdict) =
    equip_requirement.check(
      tables:,
      item2_id: Item2Id(item2_id),
      crafted: None,
      wearer: equip_requirement_support.holding_achievements(
        equip_requirement_support.engineer(),
        entries:,
      ),
    )
    as "the item's rows are in the tables"
  verdict
}

pub fn an_item_wanting_an_achievement_not_held_is_worn_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Item2 83637's prerequisite 39293 is `7, comparison 2, 6756, value 1`: Achievement 6756 not
  // complete.
  assert wear(tables:, item2_id: 83_637, entries: [])
    == equip_requirement.Wearable
    as "a wearer that does not hold 6756 wears it"
  assert wear(tables:, item2_id: 83_637, entries: [#(6756, 1, 0, 0)])
    == equip_requirement.Wearable
    as "an unfinished entry of 6756 is not complete"
  assert wear(tables:, item2_id: 83_637, entries: [#(6756, 0, 0, done())])
    == equip_requirement.Refused(code: 144)
    as "a wearer that holds 6756 complete is refused with Item_EquipPrereqFailed"
}

pub fn an_itemspecial_gate_decides_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Item2 49969 names ItemSpecial 8742, which names the prerequisite 36150 (`7, comparison 1,
  // 5694, value 0`: 5694 not complete) and a spell to cast on activation, which is what makes the
  // client ask it.
  assert wear(tables:, item2_id: 49_969, entries: [])
    == equip_requirement.Wearable
    as "a wearer that does not hold 5694 passes the ItemSpecial's prerequisite"
  assert wear(tables:, item2_id: 49_969, entries: [#(5694, 0, 0, done())])
    == equip_requirement.Refused(code: 144)
    as "a wearer that holds 5694 complete fails it"
  use no_spell <- fixture_tables.changed(
    table: "ItemSpecial",
    id: fixture_tables.root(table: "ItemSpecial", id: 8742),
    with: [#("spell4IdOnActivate", Integer(0))],
  )
  assert wear(tables: no_spell, item2_id: 49_969, entries: [
      #(5694, 0, 0, done()),
    ])
    == equip_requirement.Wearable
    as "an ItemSpecial with no spell on activation holds no prerequisite back"
}

// ---------------------------------------------------------------------------------------------
// The earn gate
// ---------------------------------------------------------------------------------------------

pub fn rows_5421_and_5422_tick_when_every_slot_is_set_test() -> Nil {
  use <- owned_test.run(60_000)
  let exile = achievement_support.exile(level: 50)
  let dominion = achievement_support.dominion(level: 50)
  // Row 5421's own prerequisite 38928 asks for 5421 complete: the rule of an achievement's own
  // column counts it earned, so the tick that completes it passes.
  let first = earn(asker: exile, held: [], quest_id: 10_498)
  assert first.unread == [] as "5421's gate is read"
  assert list.filter(first.changes, fn(entry) { entry.achievement_id == 5421 })
    == [achievement_support.ticked(id: 5421, word_a: 1)]
    as "the first slot of 5421 ticks for an Exile that holds nothing"
  let last =
    earn(
      asker: exile,
      held: [achievement_support.ticked(id: 5421, word_a: all_but_first)],
      quest_id: 10_498,
    )
  assert list.filter(last.changes, fn(entry) { entry.achievement_id == 5421 })
    == [achievement_support.completed(id: 5421, word_a: every_slot)]
    as "the last slot completes it, with the moment of the turn-in"
  let dominion_last =
    earn(
      asker: dominion,
      held: [achievement_support.ticked(id: 5422, word_a: all_but_first)],
      quest_id: 10_499,
    )
  assert dominion_last.unread == [] as "5422's gate is read"
  assert list.filter(dominion_last.changes, fn(entry) {
      entry.achievement_id == 5422
    })
    == [achievement_support.completed(id: 5422, word_a: every_slot)]
    as "5422 completes for a Dominion in the same way"
  assert earn(asker: exile, held: [], quest_id: 10_499).changes == []
    as "an Exile earns neither 5422 nor 6770, which name the Dominion's faction"
  assert earn(asker: dominion, held: [], quest_id: 10_498).changes == []
    as "a Dominion earns neither 5421 nor 6769, which name the Exile's"
}

pub fn rows_6769_and_6770_tick_only_while_5421_is_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  // 6769's prerequisite 38926 and 6770's 38927 are `7, comparison 2, 5421, value 1`: 5421 not
  // complete, with the faction of the row.
  let exile = achievement_support.exile(level: 50)
  let dominion = achievement_support.dominion(level: 50)
  let finished = [achievement_support.completed(id: 5421, word_a: every_slot)]
  let held = earn(asker: exile, held: finished, quest_id: 10_498)
  assert held.unread == []
    as "a prerequisite that is not met is not reported as one the server cannot read"
  assert held.changes == []
    as "an Exile that holds 5421 complete earns nothing: 5421 is finished and 6769 is refused"
  let dominion_held = earn(asker: dominion, held: finished, quest_id: 10_499)
  assert dominion_held.unread == [] as "the same for the Dominion's rows"
  assert dominion_held.changes
    == [achievement_support.ticked(id: 5422, word_a: 1)]
    as "a Dominion that holds 5421 complete ticks 5422 and not 6770"
  let free = earn(asker: dominion, held: [], quest_id: 10_499)
  assert free.changes
    == [
      achievement_support.ticked(id: 5422, word_a: 1),
      achievement_support.ticked(id: 6770, word_a: 1),
    ]
    as "a Dominion that does not hold 5421 ticks both"
}

pub fn the_gate_reads_the_entries_held_before_this_turn_in_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 10498 is slot 0 of 5421 and of 6769. The entry 5421 reaches in this turn-in is not
  // read by 6769's gate (a marked choice of the server: every gate of one completion reads the
  // entries held before it), so both tick.
  let earned =
    earn(
      asker: achievement_support.exile(level: 50),
      held: [achievement_support.ticked(id: 5421, word_a: all_but_first)],
      quest_id: 10_498,
    )
  assert earned.unread == [] as "both gates are read"
  assert earned.changes
    == [
      achievement_support.completed(id: 5421, word_a: every_slot),
      achievement_support.ticked(id: 6769, word_a: 1),
    ]
    as "5421 completes and 6769 ticks in the same turn-in"
}

pub fn an_unmet_achievement_gate_is_not_reported_as_unread_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [gated_listing()])
  let outs =
    turn_in_outs(tables:, held: [
      achievement_support.completed(id: 5421, word_a: every_slot),
    ])
  assert changes_of(outs:) == [] as "a gate that fails ticks nothing"
  assert list.filter(outs, fn(out) {
      case out {
        Log(..) -> True
        _ -> False
      }
    })
    == []
    as "and writes no line: a gate the server decided is not one it could not read"
}
