//// The spells of the recall buttons: the Stuck window's (`opcode.0x831`) and the Recall frame's,
//// read from the GameFormula rows the client reads them from.
////
//// ```
//// button 1 ─▶ GameFormula 971 dataint0 ─▶ Spell4 49881 (bind recall, a Teleport row)
//// button 2 ─▶ GameFormula 972 dataint0 ─▶ Spell4 49882 (house recall, a HousingTeleport row)
//// button 3 ─▶ GameFormula 994 dataint0 ─▶ Spell4 52577 (death recall, a SupportStuck row)
//// Recall frame ─▶ the ability bag's item of Spell4Base 7575 ─▶ GameFormula 777 dataint0 ─▶ Spell4 8568 (a Teleport row)
//// Escape button ─▶ the ability bag's item of Spell4Base 25520 ─▶ GameFormula 801 dataint0 ─▶ Spell4 41323 (a HousingEscape row)
//// ```
////
//// - The client's own mapping is `0x14053bfc0` (`opcode.0x831`): a missing row gives the
////   fixed fallback 49881, 49882 or 52577, which the server does not copy: a missing row
////   fails the load of the activations (genesis_prime/shared/spell/activate).
//// - GameFormula 777's dataint0 (Spell4 8568) is the tier 1 row of Spell4Base 7575, the Recall
////   Ability item the Recall frame's button casts (`0x1405c9900`). Its Teleport row is played
////   as the bind recall's is (`plays_teleport`): the player goes to the bind point. It shares
////   the cooldown group 168 with the bind recall's spell. No code of the client names the
////   row, so the tables are the only evidence that the two share a cooldown.

import genesis_prime/data/message/recall_action.{
  type RecallAction, Other, RecallBind, RecallDeath, RecallHouse,
}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import gleam/list
import gleam/result

/// The GameFormula row whose dataint0 is the bind recall's spell (`0x14053bfc0`, button 1).
pub const bind_formula = 971

/// The GameFormula row of the house recall's spell (button 2).
pub const house_formula = 972

/// The GameFormula row of the death recall's spell (button 3).
pub const death_formula = 994

/// The GameFormula row of the Recall Ability item's spell, which shares the bind recall's
/// cooldown group (see the module doc).
pub const item_formula = 777

/// The Spell4Base of the Recall Ability item, which the Recall frame's button finds in the
/// ability bag by walking it from index 0 (`0x1405c9900`, `lua.RecallFrame.RecallActionBtn`).
pub const recall_item_base = 7575

/// The GameFormula row of the House button's spell on the recall bar (GCBar entry 19,
/// `0x14077f8d0`).
pub const house_item_formula = 778

/// The Spell4Base of the House item a residence owner's ability bag holds: the item the recall
/// bar's House button finds by walking the bag from index 0 (`0x1405c9900`).
pub const house_item_base = 22_919

/// The GameFormula row of Escape House's spell: the housing bar's Escape button and the Housing
/// Datachron's Return to Teleporter button, both GCBar entry 20 (`0x14077faa0`).
pub const escape_item_formula = 801

/// The Spell4Base of the Escape item a character's ability bag holds: the item Escape House
/// finds by walking the bag from index 0 (`0x140b775b0`, `0x1405c9900`).
pub const escape_item_base = 25_520

/// The items every ability bag holds for a button to press, in bag order: none is a class
/// ability.
pub const item_bases = [recall_item_base, house_item_base, escape_item_base]

/// The Spell4 of each recall button, of the Recall Ability item the Recall frame casts, and of
/// the House and Escape House buttons, which a press of their items casts.
pub type Recalls {
  Recalls(
    bind: Int,
    house: Int,
    death: Int,
    item: Int,
    house_item: Int,
    escape_item: Int,
  )
}

/// The recall spells of the tables, or the id of the GameFormula row the tables lack.
pub fn recalls_of(tables tables: table_store.Tables) -> Result(Recalls, Int) {
  use bind <- result.try(spell_of(tables:, formula: bind_formula))
  use house <- result.try(spell_of(tables:, formula: house_formula))
  use death <- result.try(spell_of(tables:, formula: death_formula))
  use item <- result.try(spell_of(tables:, formula: item_formula))
  use house_item <- result.try(spell_of(tables:, formula: house_item_formula))
  use escape_item <- result.map(spell_of(tables:, formula: escape_item_formula))
  Recalls(bind:, house:, death:, item:, house_item:, escape_item:)
}

/// The spell of a button's action, or none for an action the client never sends.
pub fn of_action(
  recalls recalls: Recalls,
  action action: RecallAction,
) -> Result(Int, Nil) {
  case action {
    RecallBind -> Ok(recalls.bind)
    RecallHouse -> Ok(recalls.house)
    RecallDeath -> Ok(recalls.death)
    Other(_) -> Error(Nil)
  }
}

/// The Spell4 ids of the recall spells and of the items' spells (Recall Ability, House and Escape
/// House), for those whose GameFormula rows the tables hold.
pub fn spell_ids(tables tables: table_store.Tables) -> List(Int) {
  list.filter_map(
    [
      bind_formula,
      house_formula,
      death_formula,
      item_formula,
      house_item_formula,
      escape_item_formula,
    ],
    fn(formula) { spell_of(tables:, formula:) },
  )
}

/// Whether the spell is one whose Teleport row the recall plays: the bind recall's spell and the
/// Recall Ability item's.
pub fn plays_teleport(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Bool {
  spell_of(tables:, formula: bind_formula) == Ok(spell4_id)
  || spell_of(tables:, formula: item_formula) == Ok(spell4_id)
}

/// The dataint0 of a GameFormula row, or the row's id when the tables lack it.
fn spell_of(
  tables tables: table_store.Tables,
  formula formula: Int,
) -> Result(Int, Int) {
  game_formula.get(tables:, id: GameFormulaId(formula))
  |> result.map(fn(row) { row.dataint0 })
  |> result.replace_error(formula)
}
