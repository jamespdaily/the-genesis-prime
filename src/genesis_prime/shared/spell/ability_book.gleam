//// The abilities a character holds at a level, as the ability bag the client's press names
//// by index: the class's level-1 abilities, its innate, the Recall Ability item, the House
//// item of a residence owner, then each ability the level has reached. The bag is a function
//// of the class, the level and whether the character owns a residence, so a character that
//// levels in a session and one that logs in at that level hold the same bag in the same
//// order, and nothing about the bag is saved.
////
//// ```
//// Loadout (abilities, innate, later) + level ─▶ bag(level) ─▶ 0x0111 per slot, 0x01A0 of the book
//// a level rise old ─▶ new                   ─▶ granted(old, new) ─▶ 0x0111 from slot length(bag(old)), 0x01A0
//// ```
////
//// - **The bag** is the level-1 abilities in bar order, the innate at the index the
////   abilities number (3), the Recall Ability item after it, then the later abilities whose
////   level is at or below the character's, by level then SpellLevel id
////   (genesis_prime/shared/item/loadout). The client's own check of whether an
////   ability is available asks the same rows against the unit's level (`0x1403bb040`).
//// - **The Recall Ability item** is in every character's bag (Jim's decision, whose client
////   has no rule for who holds it): the Recall frame's button walks the bag from index 0 for
////   the first item of Spell4Base 7575 (`0x1405c9900`), so the slot is the server's pick, a
////   guess: after the innate, so a rise's abilities keep the indexes `granted` gives them.
//// - **The House item** is in the bag of a character that owns a residence, right after the
////   Recall Ability item: the recall bar's House button walks the bag from index 0 for the
////   first item of Spell4Base 22919 (`0x1405c9900`). The slot is the server's pick, a guess,
////   and the item is sent with the bag at each join, so a residence settled in play gives
////   it at the next join. A character without a residence has no such item.
//// - **A rise grants** the later abilities above the old level and at or below the new one,
////   in the bag's order, so the bag at a level is the bag at a lower level followed by what
////   the rise between them grants.
//// - **A row with a prerequisite** is a level's grant only when its one condition asks for an
////   AMP (type 227, `loadout.later_rows`): the ability is in the bag from its level as a gate,
////   and available only while the active set's AMP list holds the AMP. The bag's indexes do
////   not change when the AMP is picked: the server shows the ability at tier 0 until then
////   (a guess that the client draws a bag ability at tier 0 locked: no recording holds the
////   order of an AMP unlock). A row with any other prerequisite is not a level's
////   grant (`SpellLevel.spell4Id.no_prerequisite`). The spell of a gated ability is planned
////   with every other later ability, and a press of it while its AMP is not held is refused
////   unknown (`cast_press.ability_at`, `Caster.locked`).
//// - **An ability the server cannot plan** is in the bag and in the book like any
////   other, and a press of it is refused unknown (`cast_press.ability_at`);
////   `spell_plan.unplanned` lists the ones among the later abilities, gated or not, and
////   `give_unplanned_abilities` in genesis_prime/root/table_loader/derivation holds the one
////   switch that leaves them out.

import genesis_prime/data/table/id.{
  type EldanAugmentationId, type Spell4BaseId, Spell4BaseId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_plan
import gleam/list
import gleam/option.{None, Some}

/// The ability bag at a level, as Spell4Base ids by bag index. A press names a bag index.
/// `house_item` is whether the character owns a residence, which adds the House item.
pub fn bag(
  loadout loadout: Loadout,
  level level: Int,
  house_item house_item: Bool,
) -> List(Spell4BaseId) {
  let start = case loadout.innate {
    Some(held) -> list.append(loadout.abilities, [held.active_base])
    None -> loadout.abilities
  }
  let items = case house_item {
    True -> [
      Spell4BaseId(recall_spells.recall_item_base),
      Spell4BaseId(recall_spells.house_item_base),
    ]
    False -> [Spell4BaseId(recall_spells.recall_item_base)]
  }
  list.flatten([start, items, granted(loadout:, from_level: 1, to_level: level)])
}

/// The ability book as the client holds it at a level: the bag, then the alternate each
/// bag ability names that the server can plan (`opcode.0x1a0`: the client's book holds
/// the alternates a surged press casts). The one place a connection reads it from.
pub fn book(
  tables tables: table_store.Tables,
  loadout loadout: Loadout,
  level level: Int,
  house_item house_item: Bool,
) -> List(Spell4BaseId) {
  spell_plan.book(
    plans: spell_plan.plans_with_later(tables:),
    bag: bag(loadout:, level:, house_item:),
  )
}

/// The abilities a rise from one level to a higher one gives, in bag order; none for a
/// level that is not higher.
pub fn granted(
  loadout loadout: Loadout,
  from_level from_level: Int,
  to_level to_level: Int,
) -> List(Spell4BaseId) {
  loadout.later
  |> list.filter(fn(unlock) {
    unlock.level > from_level && unlock.level <= to_level
  })
  |> list.map(fn(unlock) { unlock.base })
}

/// How many items the bag holds at a level: the next free bag index.
pub fn size(
  loadout loadout: Loadout,
  level level: Int,
  house_item house_item: Bool,
) -> Int {
  list.length(bag(loadout:, level:, house_item:))
}

/// A bag ability that is available only while an AMP is in the active set's list.
pub type Gate {
  Gate(base: Spell4BaseId, amp: EldanAugmentationId)
}

/// The gated abilities of the bag at a level, in bag order.
pub fn gates(loadout loadout: Loadout, level level: Int) -> List(Gate) {
  list.filter_map(loadout.later, fn(unlock) {
    case unlock.gate {
      Some(amp) if unlock.level <= level -> Ok(Gate(base: unlock.base, amp:))
      _ -> Error(Nil)
    }
  })
}

/// The bases among the gates whose AMP is not in the list: the abilities the bag holds
/// that the client shows locked.
pub fn locked(
  gates gates: List(Gate),
  amps amps: List(EldanAugmentationId),
) -> List(Spell4BaseId) {
  list.filter_map(gates, fn(gate) {
    case list.contains(amps, gate.amp) {
      True -> Error(Nil)
      False -> Ok(gate.base)
    }
  })
}

/// The book without the abilities its gates lock for these AMPs.
pub fn available(
  book book: List(Spell4BaseId),
  gates gates: List(Gate),
  amps amps: List(EldanAugmentationId),
) -> List(Spell4BaseId) {
  let locked = locked(gates:, amps:)
  list.filter(book, fn(base) { !list.contains(locked, base) })
}
