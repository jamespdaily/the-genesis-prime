//// The abilities a character holds at a level, as the ability bag the client's press names
//// by index: the class's level-1 abilities, its innate, the Recall Ability item, the House
//// item, the Escape House item, then each ability the level has reached. That bag is a function
//// of the class and the level, so a character that levels in a session and one that logs in at
//// that level hold the same bag in the same order, and nothing about it is saved. Above it the
//// bag holds the spells the character collected (`Collected`), each at its saved place.
////
//// ```
//// Loadout (abilities, innate, later) + level ─▶ bag(level) ─▶ 0x0111 per slot, 0x01A0 of the book
//// a level rise old ─▶ new                   ─▶ granted(old, new) ─▶ 0x0111 from slot length(bag(old)), 0x01A0
//// the stored collected spells (mounts, pets) ─▶ 0x0111 at 256 + position, 0x01A0
//// ```
////
//// - **The bag** is the level-1 abilities in bar order, the innate at the index the
////   abilities number (3), the three items after it, then the later abilities whose
////   level is at or below the character's, by level then SpellLevel id
////   (genesis_prime/shared/item/loadout). The client's own check of whether an
////   ability is available asks the same rows against the unit's level (`0x1403bb040`).
//// - **The Recall Ability item** is in every character's bag (Jim's decision, whose client
////   has no rule for who holds it): the Recall frame's button walks the bag from index 0 for
////   the first item of Spell4Base 7575 (`0x1405c9900`), so the slot is the server's pick, a
////   guess: after the innate, so a rise's abilities keep the indexes `granted` gives them.
//// - **The House item** is in every character's bag, right after the Recall Ability item:
////   the recall bar's House button walks the bag from index 0 for the first item of
////   Spell4Base 22919 (`0x1405c9900`). The slot is the server's pick, a guess. A character
////   with no home holds it too, so a home settled in play moves no bag slot: the client shows
////   the House button to an owner only, and the server moves nobody for a press without a home.
//// - **The Escape House item** is in every character's bag, right after the House item: the
////   Escape button walks the bag from index 0 for the first item of Spell4Base 25520
////   (`0x14077faa0`, `0x140b775b0`). The slot is the server's pick, a guess. A visitor with no
////   home presses it too.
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
  type EldanAugmentationId, type Spell4BaseId, Spell4BaseId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/platform/store/store.{type CollectedSpell, CollectedSpell}
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The ability bag at a level, as Spell4Base ids by bag index. A press names a bag index.
pub fn bag(loadout loadout: Loadout, level level: Int) -> List(Spell4BaseId) {
  let start = case loadout.innate {
    Some(held) -> list.append(loadout.abilities, [held.active_base])
    None -> loadout.abilities
  }
  let items = list.map(recall_spells.item_bases, Spell4BaseId)
  list.flatten([start, items, granted(loadout:, from_level: 1, to_level: level)])
}

/// The ability book as the client holds it at a level: the bag, then the alternate each
/// bag ability names that the server can plan (`opcode.0x1a0`: the client's book holds
/// the alternates a surged press casts). The one place a connection reads it from.
pub fn book(
  tables tables: table_store.Tables,
  loadout loadout: Loadout,
  level level: Int,
) -> List(Spell4BaseId) {
  spell_plan.book(
    plans: spell_plan.plans_with_later(tables:),
    bag: bag(loadout:, level:),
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
pub fn size(loadout loadout: Loadout, level level: Int) -> Int {
  list.length(bag(loadout:, level:))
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

/// The bag index of the first collected spell. Every class's bag stays below it, so a level
/// rise moves no mount or pet.
pub const first_collected_index = 256

/// A collected spell of the character's bag: its Spell4, its place in the collection, the
/// Spell4Base the client's book shows it by and what it is. The place of a rental that ended is
/// given again when it was the last, and what the player bound to its bag index names the next.
pub type Collected {
  Collected(
    spell4_id: Int,
    position: Int,
    base: Spell4BaseId,
    kind: Kept,
    /// The Unix millisecond a rented mount's time ends; none for a spell owned for good.
    ends_at_unix_ms: Option(Int),
  )
}

/// What a collected spell is, read from its rows at the load and at the gain and not stored.
pub type Kept {
  /// A mount: it has a bag index a press names.
  Mount
  /// A vanity pet: it has a bag index a press names.
  Pet
  /// A riding licence, which adds `speed` to the mount's speed while its holder rides
  /// (`spell_plan.licence_speed`). No press names it: the client's book holds it, so that an
  /// item that asks for it knows the player has it, and no bag slot does.
  Licence(speed: Float)
}

/// The bag index of the collected spell at this place in the collection.
pub fn collected_index(position position: Int) -> Int {
  first_collected_index + position
}

/// The stored collected spells as the bag holds them; the error is a stored Spell4 id that
/// has no row.
pub fn collected_of(
  tables tables: table_store.Tables,
  stored stored: List(CollectedSpell),
) -> Result(List(Collected), Int) {
  list.try_map(stored, fn(held) {
    case spell4.get(tables:, id: Spell4Id(held.spell4_id)) {
      Ok(row) ->
        Ok(Collected(
          spell4_id: held.spell4_id,
          position: held.position,
          base: spell4.spell4_base_id_base_spell(row),
          kind: kind_of(tables:, spell4_id: held.spell4_id),
          ends_at_unix_ms: held.ends_at_unix_ms,
        ))
      Error(Nil) -> Error(held.spell4_id)
    }
  })
}

/// What the collected spell is, by its own rows.
fn kind_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Kept {
  case spell_plan.licence_speed(tables:, spell4_id:) {
    Ok(speed) -> Licence(speed:)
    Error(Nil) ->
      case spell_plan.plans_pet(tables:, spell4_id:) {
        True -> Pet
        False -> Mount
      }
  }
}

/// The Spell4Bases the collected spells add to the ability book, in position order.
pub fn collected_bases(
  collected collected: List(Collected),
) -> List(Spell4BaseId) {
  list.map(collected, fn(held) { held.base })
}

/// The book with the collected spells after its abilities.
pub fn with_collected(
  book book: List(Spell4BaseId),
  collected collected: List(Collected),
) -> List(Spell4BaseId) {
  list.append(book, collected_bases(collected:))
}

/// The mounts and pets among the collected spells: those with a bag index.
pub fn in_bag(collected collected: List(Collected)) -> List(Collected) {
  list.filter(collected, fn(held) {
    case held.kind {
      Mount | Pet -> True
      Licence(..) -> False
    }
  })
}

/// The mount or pet a press of the bag index names.
pub fn collected_at(
  collected collected: List(Collected),
  bag_index bag_index: Int,
) -> Result(Collected, Nil) {
  list.find(in_bag(collected:), fn(held) {
    collected_index(position: held.position) == bag_index
  })
}

/// Whether an item that gives these spells gives some and none the character lacks: its use
/// would only spend it. The unit refuses it at the press, and the character checks again at
/// the spend, because the unit hears of a mount only after the store's answer.
pub fn holds_every(
  collected collected: List(Collected),
  spell4_ids spell4_ids: List(Int),
) -> Bool {
  spell4_ids != []
  && list.all(spell4_ids, fn(spell4_id) {
    list.any(collected, fn(held) { held.spell4_id == spell4_id })
  })
}

/// The rented mounts among the collected spells, each with the Unix millisecond its time ends.
pub fn rentals(collected collected: List(Collected)) -> List(#(Int, Int)) {
  list.filter_map(collected, fn(held) {
    case held.ends_at_unix_ms {
      Some(ends_at_unix_ms) -> Ok(#(held.spell4_id, ends_at_unix_ms))
      None -> Error(Nil)
    }
  })
}

/// The earliest end of a rental among the collected spells, or none when none is rented.
pub fn next_rental_end(collected collected: List(Collected)) -> Option(Int) {
  list.map(rentals(collected:), fn(rental) { rental.1 })
  |> list.reduce(int.min)
  |> option.from_result
}

/// The rented mounts whose time ended at `now_unix_ms` or earlier.
pub fn ended_rentals(
  collected collected: List(Collected),
  now_unix_ms now_unix_ms: Int,
) -> List(Int) {
  rentals(collected:)
  |> list.filter(fn(rental) { rental.1 <= now_unix_ms })
  |> list.map(fn(rental) { rental.0 })
}

/// The collected spells a use of an item adds to these: each Spell4 id at the next free place,
/// as the store places it (collect_character_spells.sql). The error is an id that has no row.
pub fn collected_added(
  tables tables: table_store.Tables,
  held held: List(Collected),
  spell4_ids spell4_ids: List(Int),
  ends_at_unix_ms ends_at_unix_ms: Option(Int),
) -> Result(List(Collected), Int) {
  let next =
    list.fold(held, 0, fn(next, mount) { int.max(next, mount.position + 1) })
  collected_of(
    tables:,
    stored: list.index_map(spell4_ids, fn(spell4_id, offset) {
      CollectedSpell(spell4_id:, position: next + offset, ends_at_unix_ms:)
    }),
  )
}
