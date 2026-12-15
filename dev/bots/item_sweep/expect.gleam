//// What each item the client gives a spell must do when it is used, read from the client's raw
//// rows: the item's spell, whom the spell is cast at, and the checks the client makes before it
//// sends a use. The server's use rule (`item_use.check`) is never read, so a rule that disagrees
//// with the client's tables shows as a difference.
////
//// ```
//// Item2.itemSpecialId00 ─▶ ItemSpecial.spell4IdOnActivate ─▶ Spell4 ─▶ Spell4TargetMechanics
////   no Spell4 row: the client finds no spell, so it sends no use (UseItem 0x1403998e0)
//// ```
////
//// The order of the client's checks, UseItem `0x1403998e0`: Item2.prerequisiteId (17), then
//// `CheckItemSpellCast` `0x14056a070`: the spell's caster and target prerequisites (151, 281),
//// then `StartItemUseCast` `0x140398cc0`: the charges (25), the level (26) and the quest (28).

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/target_mechanic.{type Kind}

/// One item the client gives a spell, as its rows give it.
pub type Expected {
  Expected(
    item2_id: Int,
    /// ItemSpecial.spell4IdOnActivate of Item2.itemSpecialId00.
    spell4_id: Int,
    /// Whether the Spell4 table has the spell's row. The client sends no use of an item whose
    /// spell has none: UseItem finds no spell and falls to its other uses or to result 23.
    spell_row: Bool,
    /// Whom the spell's Spell4TargetMechanics row says it is cast at; `Unread(-1)` for a spell
    /// with no row to read.
    kind: Kind,
    /// Item2.prerequisiteId: a condition UseItem tests first (0 for none).
    prerequisite_id: Int,
    /// Item2.quest2IdActivationRequired: the quest the bot must hold (0 for none).
    quest_id: Int,
    /// Item2.questObjectiveActivationRequired: -1 for the quest as a whole.
    quest_objective: Int,
    /// Item2.maxCharges, 0 for a row that holds none or less.
    max_charges: Int,
    /// Item2.requiredLevel.
    required_level: Int,
    /// Spell4.prerequisiteIdCasterCast (0 for none; 0 when the spell has no row).
    caster_prerequisite_id: Int,
    /// Spell4.prerequisiteIdTargetCast (0 for none; 0 when the spell has no row).
    target_prerequisite_id: Int,
    /// How long the item's use holds the player: the spell's castTime, channelMaxTime and
    /// spellCoolDown (0 when the spell has no row).
    recovery_ms: Int,
  )
}

/// The kind of a spell that has no Spell4 row, so no target mechanic to read.
pub const no_spell_kind = target_mechanic.Unread(target_type: -1)

/// Every Item2 row that is not a proxy and whose ItemSpecial names a spell to cast when the item
/// is activated, in the order of the Item2 table, each from its raw rows.
pub fn of_tables(tables tables: table_store.Tables) -> List(Expected) {
  let _ = tables
  todo as "the item list from the raw rows"
}

/// Whether the client sends a use of the item at all.
pub fn casts(row row: Expected) -> Bool {
  let _ = row
  todo as "whether the client sends a use"
}

/// The results the client's checks give a bot of this level, in the client's order.
pub fn refusals(row row: Expected, level level: Int) -> List(Int) {
  let _ = #(row, level)
  todo as "the client's refusals"
}
