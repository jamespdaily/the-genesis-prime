//// What the client lets a player do with an item before it sends 0x943
//// (`genesis_prime/unit/spell/item_use`). Expected values come from these places.
//// - UseItem `0x1403998e0` and StartItemUseCast `0x140398cc0`: the item's spell is
////   ItemSpecial.spell4IdOnActivate of Item2.itemSpecialId00; the checks run in the
////   order the prerequisite of Item2.prerequisiteId (17, UseItem), level (26, CheckCastCaster `0x1403afb10`), charges (25),
////   second place (always {300, 0xffffffff} unless the spell's targetType is 6; a second place the client never sends ends the connection
////   first, whatever else fails), then the quest checks when Item2.quest2IdActivationRequired is
////   set: a whole quest (objective -1) gives 29 in state 2 or 3 and 28 unless the
////   state is 1; a named objective gives 29 when done and 28 when not open; a
////   checklist objective tested at a unit that is not the player gives 28 when the
////   unit's checklist index is -1 or its bit is counted (`0x140551730`).
//// - `ItemSpecial.prerequisiteIdGeneric00`: only the client's equip check reads it. The server
////   reads a mount licence's at a use (`cast_item_use_test`).
////
//// The client's rows in the fixture:
//// - Item2 12444 -> ItemSpecial 4363 -> Spell4 26663 (Spell4Base 13157, target
////   mechanic 5, targetType 1); quest2IdActivationRequired 4743, objective -1.
//// - Item2 12402 -> ItemSpecial 4350 -> Spell4 1545; names no quest.
//// - Item2 21966 -> ItemSpecial 5410 -> Spell4 41914 (target mechanic 1, targetType 0);
////   quest 7833, objective index 1, which is QuestObjective 14327 (type 14, a
////   checklist of TargetGroup 4902, count 3).

import genesis_prime/data/message/cast_result.{
  ItemCharges, ItemObjectiveComplete, ItemQuestRequirementsNotMet,
  ItemTooHighLevel, SpellPreRequisites,
}
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/table/id.{
  type Item2Id, type Spell4Id, Item2Id, ItemSpecialId, Spell4Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/unit/spell/item_use.{
  Declined, NoItemSpell, NotSentByClient, UnreadPrerequisite,
}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test
import unitest

const grenade = 12_444

const generic_item = 12_402

/// Item2 2509: maxCharges 99, ItemSpecial 2769 -> Spell4 1274.
const charged_item = 2509

const objective_item = 21_966

/// Item2 30510 "DEP": the one Item2 of type 127 (UnlockInlaidAugment) that is not a proxy;
/// ItemSpecial 6026 -> Spell4 51674 (`Spell4Effects.effectType.127.items`).
const dep_item = 30_510

/// Item2 30462: a proxy (flags 0x4000) whose own ItemSpecial 5995 names Spell4 51515, an
/// AMP unlock (`Spell4Effects.effectType.127.items`).
const proxy_amp_item = 30_462

const grenade_quest = 4743

const security_quest = 7833

/// The second place the client always sends unless the spell is an item on item
/// (`local_138 = 0xffffffff0000012c` in StartItemUseCast).
fn no_second_item() -> ItemPlace {
  ItemPlace(location: 300, bag_index: 0xffffffff)
}

fn grenade_quest_accepted() -> QuestView {
  quest_support.view_of(rows: [
    quest_support.accepted(quest_id: grenade_quest, progress: [0, 0, 0, 0]),
  ])
}

/// The log of quest 7833 accepted with these progress values for its two objectives
/// and this mask of done objectives. Its objective 1 (QuestObjective 14327, flags 3) is
/// reachable once objective 0 (QuestObjective 14647, flags 0) is done (`0x140553790`).
fn security_log(
  done_mask done_mask: Int,
  progress progress: List(Int),
) -> QuestView {
  quest_support.view_of(rows: [
    quest_support.active(
      quest_id: security_quest,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask:,
      progress:,
    ),
  ])
}

/// The client's checks of an item in its order, as the cast rule runs them: the item's own
/// (`check`), then, the rest of the spell's press check being the cast rule's, the level
/// (`level_refusal`, which that check makes), then the late ones (`late_check`).
fn checked_in_full(
  tables tables: table_store.Tables,
  item item: Item2Id,
  charges charges: Int,
  player_level player_level: Int,
  quests quests: QuestView,
  second_item second_item: ItemPlace,
  target_checklist_index target_checklist_index: option.Option(Int),
  prerequisite prerequisite: fn(Int) -> prerequisite.Verdict,
) -> Result(id.Spell4Id, item_use.Refusal) {
  use checked <- result.try(item_use.check(
    tables:,
    item:,
    second_item:,
    prerequisite:,
  ))
  let spell4_id = checked.spell4_id
  case item_use.level_refusal(checked:, player_level:) {
    Some(result) -> Error(item_use.Declined(spell4_id:, result:))
    None ->
      item_use.late_check(
        tables:,
        checked:,
        charges:,
        quests:,
        target_checklist_index:,
      )
      |> result.map(fn(_) { spell4_id })
      |> result.map_error(fn(result) { item_use.Declined(spell4_id:, result:) })
  }
}

fn used(
  tables tables: table_store.Tables,
  item item: Int,
  level level: Int,
  quests quests: QuestView,
  target target: option.Option(Int),
) -> Result(id.Spell4Id, item_use.Refusal) {
  checked_in_full(
    tables:,
    item: Item2Id(item),
    charges: 0,
    player_level: level,
    quests:,
    second_item: no_second_item(),
    target_checklist_index: target,
    prerequisite: passes,
  )
}

/// A prerequisite evaluator that passes every row.
fn passes(_prerequisite_id: Int) -> prerequisite.Verdict {
  prerequisite.Passes
}

pub fn an_item_casts_the_spell_its_item_special_names_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  assert used(
      tables:,
      item: grenade,
      level: 20,
      quests: grenade_quest_accepted(),
      target: Some(0),
    )
    == Ok(Spell4Id(26_663))
    as "item 12444 casts ItemSpecial 4363's spell"
  assert used(
      tables:,
      item: generic_item,
      level: 20,
      quests: quest_support.view_of(rows: []),
      target: Some(0),
    )
    == Ok(Spell4Id(1545))
    as "item 12402 casts ItemSpecial 4350's spell"
}

pub fn a_non_proxy_item_still_casts_its_own_spell_test() -> Nil {
  use <- owned_test.run(10_000)
  assert checked_in_full(
      tables: character_tables.shared(),
      item: Item2Id(dep_item),
      charges: 1,
      player_level: 50,
      quests: quest_support.view_of(rows: []),
      second_item: no_second_item(),
      target_checklist_index: None,
      prerequisite: passes,
    )
    == Ok(Spell4Id(51_674))
    as "item 30510 (maxCharges 1, holding 1) is no proxy, so it casts ItemSpecial 6026's spell 51674"
}

pub fn a_proxy_item_has_no_spell_and_its_use_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let assert Ok(row) = item2.get(tables:, id: Item2Id(proxy_amp_item))
    as "the fixture holds Item2 30462"
  assert row.flags == 0x4000 as "Item2 30462 is a proxy"
  assert item_special.get(tables:, id: ItemSpecialId(row.item_special_id00))
    |> result.map(fn(special) { special.spell4_id_on_activate })
    == Ok(51_515)
    as "its own ItemSpecial names a spell, which the client never reads"
  assert item_use.spell_of(tables:, row:) == Error(NoItemSpell)
    as "the client reads itemSpecialId00 from Item2 74201, which is 0 (0x1404445d0.proxy)"
  assert used(
      tables:,
      item: proxy_amp_item,
      level: 50,
      quests: quest_support.view_of(rows: []),
      target: None,
    )
    == Error(NoItemSpell)
    as "UseItem returns 23 and sends no 0x943, so a use of it is a body the client never sends"
}

pub fn every_proxy_row_with_an_own_spell_has_no_spell_for_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert list.all(item2.all(tables), fn(row) {
    let own_spell =
      item_special.get(tables:, id: ItemSpecialId(row.item_special_id00))
      |> result.map(fn(special) { special.spell4_id_on_activate })
      |> result.try(fn(spell4_id) {
        case spell4_id {
          0 -> Error(Nil)
          spell4_id -> Ok(Spell4Id(spell4_id))
        }
      })
    case int.bitwise_and(row.flags, 0x4000) != 0, own_spell {
      True, _ -> item_use.spell_of(tables:, row:) == Error(NoItemSpell)
      False, Ok(spell4_id) -> item_use.spell_of(tables:, row:) == Ok(spell4_id)
      False, Error(Nil) ->
        item_use.spell_of(tables:, row:) == Error(NoItemSpell)
    }
  })
    as "a proxy row (flags 0x4000) has no spell for the client, any other row its own ItemSpecial's"
}

pub fn the_grenade_is_used_while_its_quest_is_accepted_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: grenade,
      level: 20,
      quests: grenade_quest_accepted(),
      target: Some(0),
    )
    == Ok(Spell4Id(26_663))
    as "quest 4743 is in state 1, which the item's whole-quest check takes"
}

pub fn the_grenade_is_refused_29_once_its_quest_is_achieved_or_completed_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let achieved =
    quest_support.view_of(rows: [
      quest_support.active(
        quest_id: grenade_quest,
        state: 2,
        placeholder: 0,
        tracked: False,
        done_mask: 0b1111,
        progress: [7, 1, 1, 1],
      ),
    ])
  assert quest_view.state(
      view: achieved,
      quest: quest_of(tables:, id: grenade_quest),
    )
    == 2
    as "the log holds the quest in state 2"
  assert used(
      tables:,
      item: grenade,
      level: 20,
      quests: achieved,
      target: Some(0),
    )
    == Error(Declined(
      spell4_id: Spell4Id(26_663),
      result: ItemObjectiveComplete,
    ))
    as "state 2 gives 29"
  let completed =
    quest_support.view_of(rows: [
      quest_support.completed(quest_id: grenade_quest, at: 1000),
    ])
  assert used(
      tables:,
      item: grenade,
      level: 20,
      quests: completed,
      target: Some(0),
    )
    == Error(Declined(
      spell4_id: Spell4Id(26_663),
      result: ItemObjectiveComplete,
    ))
    as "state 3 gives 29"
}

fn quest_of(tables tables: table_store.Tables, id id: Int) -> quest_row.Quest {
  let assert Ok(quest) = quest_row.quest_of(tables:, id:)
    as "the fixture holds the quest"
  quest
}

pub fn the_grenade_is_refused_28_when_its_quest_is_not_active_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: grenade,
      level: 20,
      quests: quest_support.view_of(rows: []),
      target: Some(0),
    )
    == Error(Declined(
      spell4_id: Spell4Id(26_663),
      result: ItemQuestRequirementsNotMet,
    ))
    as "a quest not in the log is in no state 1"
}

pub fn an_objective_item_is_refused_29_when_its_objective_is_done_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: objective_item,
      level: 50,
      quests: security_log(done_mask: 0b10, progress: [0, 0b111]),
      target: None,
    )
    == Error(Declined(
      spell4_id: Spell4Id(41_914),
      result: ItemObjectiveComplete,
    ))
    as "objective index 1 of quest 7833 is done"
}

pub fn an_objective_item_is_refused_28_when_its_objective_is_not_open_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: objective_item,
      level: 50,
      quests: quest_support.view_of(rows: []),
      target: None,
    )
    == Error(Declined(
      spell4_id: Spell4Id(41_914),
      result: ItemQuestRequirementsNotMet,
    ))
    as "an objective of a quest not in the log is not open"
}

pub fn an_objective_item_with_a_self_spell_tests_no_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: objective_item,
      level: 50,
      quests: security_log(done_mask: 0b1, progress: [1, 0]),
      target: Some(-1),
    )
    == Ok(Spell4Id(41_914))
    as "spell 41914 is targetType 0: the unit is the player and is not tested"
}

pub fn an_item_that_names_no_quest_makes_no_quest_check_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: generic_item,
      level: 19,
      quests: quest_support.view_of(rows: []),
      target: Some(-1),
    )
    == Ok(Spell4Id(1545))
    as "Item2 12402 names no quest, and its ItemSpecial's prerequisite does not gate use"
}

pub fn an_objective_item_is_refused_28_at_a_target_with_no_checklist_index_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item 21966 given the grenade's ItemSpecial, so its spell is the type 1 spell 26663.
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: objective_item,
    with: [#("itemSpecialId00", Integer(4363))],
  )
  let log = security_log(done_mask: 0b1, progress: [1, 0])
  assert used(
      tables:,
      item: objective_item,
      level: 50,
      quests: log,
      target: Some(-1),
    )
    == Error(Declined(
      spell4_id: Spell4Id(26_663),
      result: ItemQuestRequirementsNotMet,
    ))
    as "a target of checklist index -1 is in no checklist"
  assert used(
      tables:,
      item: objective_item,
      level: 50,
      quests: log,
      target: Some(2),
    )
    == Ok(Spell4Id(26_663))
    as "a target of index 2 whose bit is clear is taken"
}

pub fn an_objective_item_is_refused_28_at_a_target_already_counted_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(
    table: "Item2",
    id: objective_item,
    with: [#("itemSpecialId00", Integer(4363))],
  )
  assert used(
      tables:,
      item: objective_item,
      level: 50,
      quests: security_log(done_mask: 0b1, progress: [1, 0b100]),
      target: Some(2),
    )
    == Error(Declined(
      spell4_id: Spell4Id(26_663),
      result: ItemQuestRequirementsNotMet,
    ))
    as "bit 2 of objective 14327's mask is counted"
}

pub fn an_item_above_the_players_level_is_refused_26_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(table: "Item2", id: grenade, with: [
    #("requiredLevel", Integer(10)),
  ])
  assert used(
      tables:,
      item: grenade,
      level: 9,
      quests: grenade_quest_accepted(),
      target: Some(0),
    )
    == Error(Declined(spell4_id: Spell4Id(26_663), result: ItemTooHighLevel))
    as "level 9 is below the item's level 10"
  assert used(
      tables:,
      item: grenade,
      level: 10,
      quests: grenade_quest_accepted(),
      target: Some(0),
    )
    == Ok(Spell4Id(26_663))
    as "level 10 meets it"
}

pub fn a_second_item_place_is_sent_only_for_an_item_on_item_spell_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let check = fn(second_item) {
    checked_in_full(
      tables:,
      item: Item2Id(grenade),
      charges: 0,
      player_level: 20,
      quests: grenade_quest_accepted(),
      second_item:,
      target_checklist_index: Some(0),
      prerequisite: passes,
    )
  }
  assert check(no_second_item()) == Ok(Spell4Id(26_663))
    as "the client's own second place is taken"
  assert check(ItemPlace(location: 1, bag_index: 2)) == Error(NotSentByClient)
    as "spell 26663 is targetType 1, so the client never sends a second item"
}

/// One case of the charge check: the row's changed columns, what the player holds, and
/// what the check answers.
type ChargeRow {
  ChargeRow(
    flags: Option(Int),
    max_charges: Int,
    charges: Int,
    level: Int,
    prerequisite: prerequisite.Verdict,
    expected: Result(Spell4Id, item_use.Refusal),
    why: String,
  )
}

pub fn a_charged_item_is_refused_25_only_at_0_charges_test() -> Nil {
  use <- owned_test.run(10_000)
  let refused = fn(result) {
    Error(Declined(spell4_id: Spell4Id(1274), result:))
  }
  list.each(
    [
      ChargeRow(
        None,
        99,
        0,
        50,
        prerequisite.Passes,
        refused(ItemCharges),
        "maxCharges 99 holding 0: StartItemUseCast (0x140398cc0 lines 37-44) answers 25",
      ),
      ChargeRow(
        None,
        99,
        99,
        50,
        prerequisite.Passes,
        Ok(Spell4Id(1274)),
        "maxCharges 99 holding 99 is used",
      ),
      ChargeRow(
        None,
        0,
        0,
        50,
        prerequisite.Passes,
        Ok(Spell4Id(1274)),
        "maxCharges 0 holding 0: the client tests only an item whose maxCharges is set",
      ),
      ChargeRow(
        Some(0x4000),
        5,
        0,
        50,
        prerequisite.Passes,
        Error(NoItemSpell),
        "a proxy row has no spell (its source row, Item2 74201, names none), so no charge check is reached (`0x1404445d0.proxy`)",
      ),
      ChargeRow(
        None,
        99,
        0,
        1,
        prerequisite.Passes,
        refused(ItemTooHighLevel),
        "the level (26) is refused in the spell's press check, before the charges (25): the row's level is 50 and the player's 1",
      ),
      ChargeRow(
        None,
        99,
        0,
        50,
        prerequisite.Fails,
        refused(SpellPreRequisites),
        "UseItem judges the prerequisite (17) before StartItemUseCast's charges",
      ),
    ],
    fn(row) {
      use tables <- fixture_tables.changed(
        table: "Item2",
        id: charged_item,
        with: list.flatten([
          [
            #("maxCharges", Integer(row.max_charges)),
            #("requiredLevel", Integer(50)),
            #("prerequisiteId", Integer(624)),
          ],
          case row.flags {
            Some(flags) -> [#("flags", Integer(flags))]
            None -> []
          },
        ]),
      )
      assert checked_in_full(
          tables:,
          item: Item2Id(charged_item),
          charges: row.charges,
          player_level: row.level,
          quests: quest_support.view_of(rows: []),
          second_item: no_second_item(),
          target_checklist_index: None,
          prerequisite: fn(_) { row.prerequisite },
        )
        == row.expected
        as row.why
    },
  )
}

pub fn an_item_with_no_charges_is_not_refused_for_them_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      tables: character_tables.shared(),
      item: generic_item,
      level: 20,
      quests: quest_support.view_of(rows: []),
      target: None,
    )
    == Ok(Spell4Id(1545))
    as "Item2 12402's maxCharges is 0"
}

pub fn an_item_prerequisite_is_judged_before_the_level_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(table: "Item2", id: grenade, with: [
    #("prerequisiteId", Integer(624)),
    #("requiredLevel", Integer(10)),
  ])
  let used_with = fn(verdict) {
    checked_in_full(
      tables:,
      item: Item2Id(grenade),
      charges: 0,
      player_level: 9,
      quests: grenade_quest_accepted(),
      second_item: no_second_item(),
      target_checklist_index: Some(0),
      prerequisite: fn(prerequisite_id) {
        case prerequisite_id {
          624 -> verdict
          _ -> prerequisite.Passes
        }
      },
    )
  }
  assert used_with(prerequisite.Fails)
    == Error(Declined(spell4_id: Spell4Id(26_663), result: SpellPreRequisites))
    as "UseItem (0x1403998e0) judges Item2.prerequisiteId 624 first: a failed one is SpellPreRequisites (17), not the level's 26"
  assert used_with(prerequisite.Passes)
    == Error(Declined(spell4_id: Spell4Id(26_663), result: ItemTooHighLevel))
    as "a passed one leaves the level check, which refuses level 9"
  assert used_with(prerequisite.NotRead(prerequisite_type: 7))
    == Error(UnreadPrerequisite(
      spell4_id: Spell4Id(26_663),
      prerequisite_type: 7,
    ))
    as "a prerequisite the server cannot judge is not decided"
}

pub fn an_item_with_no_prerequisite_is_not_judged_test() -> Nil {
  use <- owned_test.run(10_000)
  assert checked_in_full(
      tables: character_tables.shared(),
      item: Item2Id(generic_item),
      charges: 0,
      player_level: 20,
      quests: quest_support.view_of(rows: []),
      second_item: no_second_item(),
      target_checklist_index: None,
      prerequisite: fn(_) { prerequisite.Fails },
    )
    == Ok(Spell4Id(1545))
    as "Item2 12402's prerequisiteId is 0: UseItem has nothing to evaluate"
}

pub fn a_second_item_place_the_client_never_sends_is_refused_whatever_the_level_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(table: "Item2", id: grenade, with: [
    #("requiredLevel", Integer(10)),
  ])
  assert checked_in_full(
      tables:,
      item: Item2Id(grenade),
      charges: 0,
      player_level: 9,
      quests: grenade_quest_accepted(),
      second_item: ItemPlace(location: 1, bag_index: 2),
      target_checklist_index: Some(0),
      prerequisite: passes,
    )
    == Error(NotSentByClient)
    as "a player below the item's level 10 is still sent no second place by the client: the body is not the client's"
}

/// The grenade with the charges and the quest that StartItemUseCast (`0x140398cc0`) tests after
/// the spell's press check: the late checks refuse 25 for an item holding no charge, then the
/// quest's 28. The level's 26 is not one of them: the spell's press check refuses it
/// (`level_refusal`, CheckCastCaster `0x1403afb10`).
pub fn the_late_checks_refuse_charges_25_before_level_26_before_the_quest_28_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(table: "Item2", id: grenade, with: [
    #("maxCharges", Integer(99)),
    #("requiredLevel", Integer(10)),
  ])
  let assert Ok(checked) =
    item_use.check(
      tables:,
      item: Item2Id(grenade),
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      prerequisite: fn(_) { prerequisite.Passes },
    )
    as "the grenade passes the item's own checks"
  let late = fn(charges) {
    item_use.late_check(
      tables:,
      checked:,
      charges:,
      quests: quest_support.view_of(rows: []),
      target_checklist_index: Some(0),
    )
  }
  assert late(0) == Error(ItemCharges)
    as "no charge left is 25 before the quest's 28"
  assert late(1) == Error(ItemQuestRequirementsNotMet)
    as "a charge left gives the quest's 28 (quest 4743 is not held), at any level"
  assert item_use.level_refusal(checked:, player_level: 9)
    == Some(ItemTooHighLevel)
    as "a player below the item's level 10 is refused 26 by the spell's press check"
  assert item_use.level_refusal(checked:, player_level: 10) == None
    as "the level met refuses nothing"
  assert item_use.late_check(
      tables:,
      checked:,
      charges: 1,
      quests: grenade_quest_accepted(),
      target_checklist_index: Some(0),
    )
    == Ok(Nil)
    as "the quest held, nothing refuses"
}
