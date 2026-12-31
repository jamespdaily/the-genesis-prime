//// What the client lets a player do with an item before it sends 0x943 (StartItemUseCast
//// `0x140398cc0`, reached from UseItem `0x1403998e0`), as a pure check on the client's
//// tables and the player's quest log.
////
//// ```
//// item ─▶ Item2.itemSpecialId00 ─▶ ItemSpecial.spell4IdOnActivate   no spell: NoItemSpell
////   second place other than {300, 0xffffffff}, spell not type 6    ─▶ NotSentByClient
////   Item2.prerequisiteId (UseItem) fails                           ─▶ 17
////                                      is of a type not read       ─▶ UnreadPrerequisite
////   a mount licence while one runs (the server's check, `check`)   ─▶ 17
////   the spell's own press check (CheckItemSpellCast `0x14056a070`: 13, 14, 15, the costs,
////     then CheckCastCaster's level test, player level below Item2.requiredLevel ─▶ 26
////     (`level_refusal`), then 91, 89, 105, 106, the caster's prerequisite 151 and the
////     target's 281) is made by the cast rule, between the two parts of this module
////     (`check`, `late_check`)
////   effective maxCharges above 0 and the item holds none           ─▶ 25
////   Item2.quest2IdActivationRequired set:
////     objective -1 (the quest): state 2 or 3                       ─▶ 29
////                               state other than 1                 ─▶ 28
////     an objective:             done                               ─▶ 29
////                               not open                           ─▶ 28
////                               a checklist and the target unit    ─▶ 28 when its checklist
////                                 (a Targeted target mechanic)        index is -1 or is counted
//// ```
////
//// - **The spell** is ItemSpecial.spell4IdOnActivate of Item2.itemSpecialId00; an item with
////   none never sends 0x943 (the client answers 0x35b or 0x17), so a use of one is not the
////   client's. A proxy item (Item2.flags 0x4000) takes itemSpecialId00 from its source row,
////   Item2 74201, which has none (`0x1404445d0.proxy`).
////   In the client `ItemSpecial.prerequisiteIdGeneric00` gates only the equip check.
//// - **The second place** is always {300, 0xffffffff} unless the spell is an item on item
////   (targetType 6).
//// - **The unit** the checklist test reads is the player for a Caster target mechanic
////   (targetType 0, 2, 6 and 7), which the client does not test, and the player's target
////   for a Targeted one (1, 3, 5 and 8; `0x140551730`).
////
//// - **The order** is the client's (UseItem's prerequisite, then the spell's press check,
////   then StartItemUseCast's charges and quest checks) except that the second place comes
////   first: a body the client never sends ends the connection whatever else would refuse it.
////   The level (26) is refused inside the spell's press check, in CheckCastCaster
////   `0x1403afb10` (with an item it tests only the level), after the
////   cooldown and the costs and before CheckCastTarget `0x1403b0880` (89, 105) and the
////   prerequisites 151 and 281, so it is not part of `late_check`. The charges (25) and the
////   quest (28, 29) are refused after the spell's press check.
////
//// - **The charges** are those the server holds for the item (`HeldItem.words.charges`); the
////   client's maxCharges is the row's own, or a proxy row's source row's
////   (`item_property.max_charges`, `Item2.maxCharges.proxy`).
////
//// The objective check of a castMethod 3 quest item, whose unit the client reads from the
//// quest record's word 0x18, is not made.

import genesis_prime/data/gap
import genesis_prime/data/message/cast_result.{
  type CastResult, ItemCharges, ItemObjectiveComplete,
  ItemQuestRequirementsNotMet, ItemTooHighLevel, SpellPreRequisites,
}
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/table/id.{
  type Item2Id, type Spell4Id, ItemSpecialId, Spell4Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/mount_rental
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/unit/spell/shortcut_spell
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// Why an item is not cast.
pub type Refusal {
  /// The item has no spell, so the client never sends 0x943 for it: the connection ends.
  NoItemSpell
  /// The second place is not the one the client sends for this spell: the connection ends.
  NotSentByClient
  /// The client refuses the use with this result, naming the item's spell.
  Declined(spell4_id: Spell4Id, result: CastResult)
  /// The item's prerequisite is of a type the server does not read.
  UnreadPrerequisite(spell4_id: Spell4Id, prerequisite_type: Int)
}

/// An item that passed `check`: its spell and what `late_check` reads of the tables.
pub type Checked {
  Checked(
    spell4_id: Spell4Id,
    row: item2.Item2,
    max_charges: Int,
    takes_target: Bool,
  )
}

/// The place the client sends as the second item unless the spell is an item on item
/// (`local_138 = 0xffffffff0000012c` in StartItemUseCast).
const no_second_item = ItemPlace(location: 300, bag_index: 0xffffffff)

/// The spell's targetType of an item on item. It stays a number because target type 6 is
/// one of the Caster kind's four numbers, so the kind cannot tell an item on item.
const item_on_item = 6

/// The spell the item casts when the checks that come before the spell's own let the player
/// use it: the item's own prerequisite (UseItem, `0x1403998e0`). The rest of the client's
/// checks follow the spell's press check (`late_check`). The licence of a rented mount has one
/// more, which the client does not make at a use, so the server does: no licence runs
/// (`mount_rental.no_licence_runs`). That it is refused with 17 too is a guess.
pub fn check(
  tables tables: table_store.Tables,
  item item: Item2Id,
  second_item second_item: ItemPlace,
  prerequisite prerequisite: fn(Int) -> prerequisite.Verdict,
) -> Result(Checked, Refusal) {
  use row <- result.try(
    item2.get(tables:, id: item) |> result.replace_error(NoItemSpell),
  )
  use spell4_id <- result.try(spell_of(tables:, row:))
  use target_type <- result.try(
    spell4.get(tables:, id: spell4_id)
    |> result.replace_error(NoItemSpell)
    |> result.try(fn(spell) {
      shortcut_spell.target_type_of(tables:, row: spell)
      |> result.replace_error(NoItemSpell)
    }),
  )
  use max_charges <- result.try(
    item_property.max_charges(tables:, item2_id: item.value)
    |> result.replace_error(NoItemSpell),
  )
  let declined = fn(result) { Declined(spell4_id:, result:) }
  use <- bool.guard(
    when: second_item != no_second_item && target_type != item_on_item,
    return: Error(NotSentByClient),
  )
  use Nil <- result.try(
    list.try_each(
      [row.prerequisite_id, licence_condition(tables:, row:)],
      fn(prerequisite_id) {
        use <- bool.guard(when: prerequisite_id == 0, return: Ok(Nil))
        case prerequisite(prerequisite_id) {
          prerequisite.Passes -> Ok(Nil)
          prerequisite.Fails -> Error(declined(SpellPreRequisites))
          prerequisite.NotRead(prerequisite_type:) ->
            Error(UnreadPrerequisite(spell4_id:, prerequisite_type:))
        }
      },
    ),
  )
  Ok(Checked(
    spell4_id:,
    row:,
    max_charges:,
    takes_target: target_mechanic.takes_target(target_mechanic.kind_of(
      target_type:,
    )),
  ))
}

/// The condition of the item's ItemSpecial row when it is the mount licences', else 0: no other
/// item's is read at a use (`gaps`).
fn licence_condition(
  tables tables: table_store.Tables,
  row row: item2.Item2,
) -> Int {
  case item_special.get(tables:, id: ItemSpecialId(row.item_special_id00)) {
    Ok(special)
      if special.prerequisite_id_generic00 == mount_rental.no_licence_runs
    -> special.prerequisite_id_generic00
    Ok(_) | Error(Nil) -> 0
  }
}

/// The result the spell's press check refuses an item's use with when the player's level is
/// below Item2.requiredLevel (26): CheckCastCaster `0x1403afb10`, after the cooldown and the
/// costs and before the target checks, 151 and 281.
pub fn level_refusal(
  checked checked: Checked,
  player_level player_level: Int,
) -> Option(CastResult) {
  case player_level < checked.row.required_level {
    True -> Some(ItemTooHighLevel)
    False -> None
  }
}

/// The checks StartItemUseCast makes once the spell's own press check has passed: the charges
/// (25) and the quest (28, 29), in that order. `charges` are the charges the
/// player's item has left. The unit tested for a checklist objective is the checklist index of
/// the player's target, or `None` when the target is no unit that has one (nothing is tested
/// then).
pub fn late_check(
  tables tables: table_store.Tables,
  checked checked: Checked,
  charges charges: Int,
  quests quests: QuestView,
  target_checklist_index target_checklist_index: Option(Int),
) -> Result(Nil, CastResult) {
  use Nil <- result.try(case checked.max_charges > 0 && charges == 0 {
    True -> Error(ItemCharges)
    False -> Ok(Nil)
  })
  quest_check(
    tables:,
    row: checked.row,
    quests:,
    unit: case checked.takes_target {
      True -> target_checklist_index
      False -> None
    },
  )
}

/// The spell the client finds for the item: ItemSpecial.spell4IdOnActivate of the row the
/// client reads itemSpecialId00 from, which for a proxy item (Item2.flags 0x4000) is the row
/// GameFormula 1214 names, so a proxy has none (`0x1404445d0.proxy`).
pub fn spell_of(
  tables tables: table_store.Tables,
  row row: item2.Item2,
) -> Result(Spell4Id, Refusal) {
  use source <- result.try(
    item_property.proxy_source(tables:, item: row)
    |> result.replace_error(NoItemSpell),
  )
  own_spell_of(tables:, row: source)
}

/// ItemSpecial.spell4IdOnActivate of the row's own itemSpecialId00, when it names one.
pub fn own_spell_of(
  tables tables: table_store.Tables,
  row row: item2.Item2,
) -> Result(Spell4Id, Refusal) {
  use special <- result.try(
    item_special.get(tables:, id: ItemSpecialId(row.item_special_id00))
    |> result.replace_error(NoItemSpell),
  )
  case special.spell4_id_on_activate {
    0 -> Error(NoItemSpell)
    spell4_id -> Ok(Spell4Id(spell4_id))
  }
}

/// The quest checks of StartItemUseCast, for an item that names a quest.
fn quest_check(
  tables tables: table_store.Tables,
  row row: item2.Item2,
  quests quests: QuestView,
  unit unit: Option(Int),
) -> Result(Nil, CastResult) {
  case row.quest2_id_activation_required {
    0 -> Ok(Nil)
    quest_id ->
      case quest_row.quest_of(tables:, id: quest_id) {
        // A quest the client has no row for is in no log.
        Error(_) -> Error(ItemQuestRequirementsNotMet)
        Ok(quest) ->
          case row.quest_objective_activation_required {
            index if index < 0 ->
              case quest_view.state(view: quests, quest:) {
                2 | 3 -> Error(ItemObjectiveComplete)
                1 -> Ok(Nil)
                _ -> Error(ItemQuestRequirementsNotMet)
              }
            index -> objective_check(quests:, quest:, index:, unit:)
          }
      }
  }
}

/// The checks of one objective of the quest: done, open, and for a checklist the unit.
fn objective_check(
  quests quests: QuestView,
  quest quest: quest_row.Quest,
  index index: Int,
  unit unit: Option(Int),
) -> Result(Nil, CastResult) {
  use <- bool.guard(
    when: quest_view.objective_done(view: quests, quest:, index:),
    return: Error(ItemObjectiveComplete),
  )
  use <- bool.guard(
    when: !quest_view.objective_open(view: quests, quest:, index:),
    return: Error(ItemQuestRequirementsNotMet),
  )
  case is_checklist(quest:, index:), unit {
    True, Some(checklist_index) ->
      case
        checklist_index < 0
        || quest_view.is_marked(
          view: quests,
          quest:,
          index:,
          bit: checklist_index,
        )
      {
        True -> Error(ItemQuestRequirementsNotMet)
        False -> Ok(Nil)
      }
    True, None | False, _ -> Ok(Nil)
  }
}

fn is_checklist(quest quest: quest_row.Quest, index index: Int) -> Bool {
  case list.drop(quest.objectives, index) {
    [objective, ..] -> objective.checklist
    [] -> False
  }
}

/// What the use of an item does not do that the client does.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item use",
      missing: "the objective check of a castMethod 3 quest item, whose unit the client reads from the quest record's word 0x18",
    ),
    gap.Entry(
      area: "Item use",
      missing: "the refund of an item whose cast is cancelled after its press: the spend, and the recipes or the mount the item gave, are saved at the press and stay",
    ),
    gap.Entry(
      area: "Item use",
      missing: "the mount items whose spell has an effect of type 92 or 123, or a condition of prerequisite type 270, which no rule reads: they are refused at their use and not used up, so their mounts cannot be got",
    ),
    gap.Entry(
      area: "Item use",
      missing: "the condition of a mount item in `ItemSpecial.prerequisiteIdGeneric00`, which is not read at a use but for the licence of a rented mount: the server's own check of a mount the character holds stands in for it",
    ),
    gap.Entry(
      area: "Item use",
      missing: "a quest reward or a container that gives a mount item: none was looked for, so `!item` and a vendor are the only known ways to get a mount",
    ),
  ]
}
