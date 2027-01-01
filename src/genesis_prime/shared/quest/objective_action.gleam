//// The quest objectives whose action the client's own data names: a spell effect that
//// advances the objective, and an item that needs it open.
////
//// ```
//// Spell4Effects effectType 42 (quest, index) ──┐
//// Item2 quest2IdActivationRequired + index ────┴▶ derivation ─▶ named / by_effect / by_item
//// ```
////
//// - **A spell effect** is `QuestAdvanceObjective` (`Spell4Effects.effectType.42`):
////   `dataBits00` is a Quest2 id, `dataBits01` the objective's index in that quest and
////   `dataBits02` the amount. A row that names a quest or an index the tables lack is kept
////   and matches no objective.
//// - **An item** names an objective when its `quest2IdActivationRequired` is a quest and its
////   `questObjectiveActivationRequired` is not negative (`0x140398cc0`: the client
////   refuses the item's cast unless that objective is open). An item that names a quest
////   alone names no objective. An item with no ItemSpecial (`Item2.itemSpecialId00` 0) casts
////   no spell, so no use of it can advance the objective it names (`by_casting_item`).
////
//// The sets are built once when the tables load, from every Spell4Effects and Item2 row.
//// An objective in either set is one a cast does, so `objective.script_of` leaves a marked
//// scripted one of them open until the cast counts for it, unless the tool or the kill table
//// holds it.
//// The spells of the rows that reach the caster are kept by objective, as the press of such
//// a spell is a tool goal's button (genesis_prime/shared/quest/tool_link).

import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/effect_kind
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set.{type Set}

/// The (quest id, objective index) pairs of each source, kept apart so that each can be
/// told from the other: by a spell effect, with the Spell4 ids of the rows that reach the
/// caster (bit 1 of `Spell4Effects.targetFlags`), each once and in order, by an item, and
/// by an item that casts a spell. A row aimed at the primary target alone names the objective,
/// but a cast at a creature advances no quest by it.
type Named {
  Named(
    by_effect: Dict(#(Int, Int), List(Int)),
    by_item: Set(#(Int, Int)),
    by_casting_item: Set(#(Int, Int)),
  )
}

const named_key: table_store.DerivedKey(Named) =
  table_store.DerivedKey("NamedObjectives")

/// The objectives a spell effect or an item names, as a value the tables' load builds once
/// under the tables' key.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: named_key, build: fn(tables) {
    let naming_items =
      item2.all(tables)
      |> list.filter(fn(row) {
        row.quest2_id_activation_required != 0
        && row.quest_objective_activation_required >= 0
      })
    Ok(Named(
      by_effect: spell4_effects.all(tables)
        |> list.filter(fn(row) {
          effect_kind.kind_of(effect_type: row.effect_type)
          == effect_kind.QuestAdvance
        })
        |> list.fold(dict.new(), fn(named, row) {
          dict.upsert(named, #(row.data_bits00, row.data_bits01), fn(spells) {
            let spells = option.unwrap(spells, [])
            case int.bitwise_and(row.target_flags, 1) == 1 {
              True -> [row.spell_id, ..spells]
              False -> spells
            }
          })
        })
        |> dict.map_values(fn(_, spells) {
          list.sort(list.unique(spells), int.compare)
        }),
      by_item: objectives_of(items: naming_items),
      by_casting_item: naming_items
        |> list.filter(fn(row) { row.item_special_id00 != 0 })
        |> objectives_of(items: _),
    ))
  })
}

/// The (quest id, objective index) pairs the items name.
fn objectives_of(items items: List(item2.Item2)) -> Set(#(Int, Int)) {
  list.map(items, fn(row) {
    #(
      row.quest2_id_activation_required,
      row.quest_objective_activation_required,
    )
  })
  |> set.from_list
}

/// Whether a spell effect advances the quest's objective at `index`.
pub fn by_effect(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  dict.has_key(table_store.derived(tables:, key: named_key).by_effect, #(
    quest_id,
    index,
  ))
}

/// The spells with a row that advances the quest's objective at `index` on the caster, each
/// once, in Spell4 id order.
pub fn advancing_spells(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> List(Int) {
  dict.get(table_store.derived(tables:, key: named_key).by_effect, #(
    quest_id,
    index,
  ))
  |> result.unwrap([])
}

/// Whether an item needs the quest's objective at `index` open.
pub fn by_item(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  set.contains(table_store.derived(tables:, key: named_key).by_item, #(
    quest_id,
    index,
  ))
}

/// Whether an item that casts a spell needs the quest's objective at `index` open.
pub fn by_casting_item(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  set.contains(table_store.derived(tables:, key: named_key).by_casting_item, #(
    quest_id,
    index,
  ))
}

/// Whether a spell effect or an item names the quest's objective at `index`.
pub fn named(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  by_effect(tables:, quest_id:, index:) || by_item(tables:, quest_id:, index:)
}
