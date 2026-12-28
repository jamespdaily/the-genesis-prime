//// The ability builder's save and the switch of the active set: the client's 0xB1 holds the
//// twelve Spell4Base ids of the action set's slots, the tier edits and the AMPs, and its 0x0174
//// the set it wants to play. The rule judges both, and a save is answered with the bar, tiers
//// and AMPs the player has, the only way the client's bar, book tiers and AMP list change. The
//// client's name is "limited action set" (`ActionSetLib`); a feature of the connection's rule
//// (genesis_prime/connection/connection) taken from inside 0x038C in the world.
////
//// ```
//// load: ActionSlotPrereq + Prerequisite rows ─▶ Unlocks (slot ─▶ the levels it opens at)
//// load: Spell4 + Spell4TierRequirements ─▶ SpellTiers (genesis_prime/shared/spell/spell_tier)
//// load: AMP rows, categories and power ─▶ amp_spec.Specs (genesis_prime/shared/spell/amp_spec)
//// 0xB1 {12 ids, set, tier changes, AMP ids}
////      ─▶ take(unlocks, tiers, amps, player, saved, class_bar, save)
////      every check passes ─▶ Saved' and 0x019D (12 shortcuts, result 1), 0x01A0 (book's
////         tiers, active set), 0x0169 (points left), 0x01A3 (set's AMPs), 0x00B2 (bit 1)
////      a check fails ─▶ Saved unchanged, 0x019D (held bar, result), 0x01A3 (held AMPs),
////         0x00B2 (bit 0), a warning
//// 0x0174 {set} ─▶ switch(tiers, player, saved, class_bar, set)
////      every check passes ─▶ Saved' and 0x0175 (Ok), then the new set's 0x019D, 0x01A0,
////         0x0169 and 0x01A3
////      a check fails ─▶ Saved unchanged, 0x0175 (error), a warning
//// place save ─▶ rows(saved) ─▶ the store's slot, tier and AMP rows, 12 slot rows a set,
////      and the active set
//// entry ─▶ entering(unlocks, tiers, amps, class_id, points_total, level, book, rows)
////      ─▶ Saved, or a RowError that ends the entry
//// ```
////
//// - The client checks little (`0x1407580e0`): never that a slot is open, ability held or id once.
//// - The client names each check's result (`lua.ActionSetLib.CodeEnumLimitedActionSetResult`).
//// - The order 25, 27, 30 is the client's (`0x1407580e0`); 2, 13, 18, 40 are the server's mapping.
//// - Tiers after the bar: 18, 13, 41, 42; order and mapping are the server's (`0x140748390`).
//// - AMPs after the tiers: 13, 43 (a dropped held AMP; the paid reset removes one, `opcode.0x151`).
//// - Tiers and AMPs save with the bar, whole; every entry rejudges them (`rows`, `entering`).
//// - A stored tier stays only while the book, the Spell4 rows and the level allow.
//// - Stored tiers over the level's points reset to 1 with a refund (the server's choice).
//// - A slot opens by its Prerequisite row (`ActionSlotPrereq.prerequisiteIdUnlock`).
//// - The kept conditions are all type 177 (`Prerequisite.prerequisiteTypeId.177`).
//// - The book holds the bag and the plans' alternates (genesis_prime/shared/spell/ability_book `book`).
//// - An ability whose Prerequisite is a type 227 AMP condition is in the bag from its level and
////   usable only while the set's AMP list holds that AMP (`ability_book.gates`); a save that
////   places it or raises its tier without the AMP in the same list is 18 (`AbilityLocked`).
//// - Slots 8 and 9 (gadget, path) hold none: an id there is 18, the client's 24 (`0x1404aacb0`).
//// - The answer is the active set and its held bar of twelve, an empty slot as type 0.
//// - A set opens with an unlock item (`SpellEffectType.UnlockActionBar`) and set 0 is open
////   to every character without one (the server's choice, a guess). Entry sends one 0x019D for
////   each open set and none for a locked one (`opened_frames`); the rows of the opened sets are
////   written with the item's spend, never by the place save.
//// - 0x00B2's bit (1 accepted, 0 refused) is a guess: the client only adds a combat log line.
//// - A stored bar stays only in slots still open and for abilities the book holds.
//// - A stored row outside the table's checks or repeated for one key is a `RowError`.
//// - Load fails for a slot outside 0 to 11, no row or two rows, or a missing Prerequisite.
//// - Prerequisite id 0, which the client reads as "always open", has no row (`0x140758020`).

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/ability/ability_points
import genesis_prime/data/gap
import genesis_prime/data/message/action_set_save
import genesis_prime/data/table/action_slot_prereq
import genesis_prime/data/table/id.{
  type ClassId, type EldanAugmentationId, type Spell4BaseId, EldanAugmentationId,
  PrerequisiteId, Spell4BaseId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store.{
  type AbilityTierRow, type ActionSets, type ActionSlotRow, type AmpRow,
  AbilityTierRow, ActionSets, ActionSlotRow, AmpRow,
}
import genesis_prime/shared/quest/prerequisite.{type Relation}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/unit/copy
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The slots that hold abilities of the book: the eight large slots. Slots 8 and 9 are the
/// gadget and the path ability; 10 and 11 are never filled (`opcode.0xb1`).
const ability_slots = 8

/// The action sets there are (`AbilityBook.CodeEnumSpecConstant`, MaxNumSpecs).
const action_sets = 4

/// The largest Spell4Base id the 18 bits of the ability messages carry (`opcode.0x1a0`).
const largest_ability_id = 262_143

/// The largest tier the 4 bits of the ability book's message carry (`opcode.0x1a0`).
const largest_tier = 15

/// The largest EldanAugmentation id the 16 bits of the AMP lists carry (`opcode.0xb1`,
/// `opcode.0x1a3`).
const largest_amp_id = 65_535

/// The bar of an action set: twelve slots, slot 0 first, each an ability or empty. Built by
/// `take`, `bar_of` or `entering`, read by `slots`.
pub opaque type Bar {
  Bar(slots: List(Option(Spell4BaseId)))
}

/// The slots of a bar, slot 0 first.
pub fn slots(bar bar: Bar) -> List(Option(Spell4BaseId)) {
  bar.slots
}

/// Which action set: 0 to 3 (`AbilityBook.CodeEnumSpecConstant`).
pub opaque type SetIndex {
  SetIndex(number: Int)
}

/// The set index of a number, or `Error(Nil)` for a number above 3.
fn set_index(number number: Int) -> Result(SetIndex, Nil) {
  use <- bool.guard(
    when: number < 0 || number >= action_sets,
    return: Error(Nil),
  )
  Ok(SetIndex(number:))
}

/// The set every character has open without an item, and the one it plays until it switches:
/// the one the client treats as active for a new object (`opcode.0x19d`).
pub fn first_set() -> SetIndex {
  SetIndex(number: 0)
}

/// The bars the player has saved, by set, the tiers above tier 1 the player holds, by set
/// and ability, the AMPs the player holds, by set, in id order, and the sets the player
/// `opened` with unlock items, in number order. A set with no entry has the class's bar, an
/// ability with no entry is at tier 1 and a set with no entry holds no AMP. `active` is the set
/// the player plays: the one a save and an AMP reset are judged for and whose bar, tiers and
/// AMPs the unit stands on.
pub opaque type Saved {
  Saved(
    active: SetIndex,
    bars: Dict(Int, Bar),
    tiers: Dict(Int, Dict(Spell4BaseId, Int)),
    amps: Dict(Int, List(EldanAugmentationId)),
    opened: List(Int),
  )
}

/// A player who plays set 0, has saved no bar, holds no tier above 1 and no AMP and has
/// opened no set.
pub fn none() -> Saved {
  Saved(
    active: first_set(),
    bars: dict.new(),
    tiers: dict.new(),
    amps: dict.new(),
    opened: [],
  )
}

/// The number of the set the player plays.
pub fn active_set(saved saved: Saved) -> Int {
  saved.active.number
}

/// The sets open to a character that opened the sets `opened` with unlock items, in number
/// order: those and set 0, which every character has without an item (the server's choice,
/// a guess).
pub fn open_sets_of(opened opened: List(Int)) -> List(Int) {
  [first_set().number, ..opened]
  |> list.unique
  |> list.sort(int.compare)
}

/// The sets open to the player, in number order (`open_sets_of`).
pub fn open_sets(saved saved: Saved) -> List(Int) {
  open_sets_of(opened: saved.opened)
}

/// The saved sets once an unlock item opened `sets`, and those of them that were not open
/// before, in the order given.
pub fn with_opened(
  saved saved: Saved,
  sets sets: List(Int),
) -> #(Saved, List(Int)) {
  let open = open_sets(saved:)
  let new = list.filter(sets, fn(set) { !list.contains(open, set) })
  let opened = list.sort(list.append(saved.opened, new), int.compare)
  #(Saved(..saved, opened:), new)
}

/// The 0x019D that tells the client each of `sets` is open, in the order given, each with the
/// filled slots of the bar the player has in it. `class_bar` is the class's level-1 abilities.
pub fn opened_frames(
  saved saved: Saved,
  sets sets: List(Int),
  class_bar class_bar: List(Spell4BaseId),
) -> List(Frame) {
  use number <- list.filter_map(sets)
  use set <- result.map(set_index(number:))
  ability_book_frame.action_set(
    set: set.number,
    result: ability_book_frame.action_set_ok,
    slots: bar_of(saved:, set:, class_bar:).slots,
    shortcuts: ability_book_frame.FilledSlots,
  )
}

/// The AMPs a set holds, in id order.
pub fn held_amps(
  saved saved: Saved,
  set set: Int,
) -> List(EldanAugmentationId) {
  amps_of(amps: saved.amps, set:)
}

/// The AMPs a set's list holds in a dict of the sets' lists: none for a set with no entry.
fn amps_of(
  amps amps: Dict(Int, List(EldanAugmentationId)),
  set set: Int,
) -> List(EldanAugmentationId) {
  dict.get(amps, set) |> result.unwrap([])
}

/// What the unit reads of the saved bars: the tiers above 1, the AMPs and the bar of the active
/// set, as the copy the character sends it (genesis_prime/shared/unit/copy `Bars`).
/// `class_bar` is the class's level-1 abilities, the bar a player who saved none holds.
pub fn held_bars(
  saved saved: Saved,
  class_bar class_bar: List(Spell4BaseId),
) -> copy.Bars {
  let set = saved.active.number
  copy.Bars(
    held_tiers: held_tiers(saved:, set:),
    held_amps: held_amps(saved:, set:),
    bar: slots(bar: bar_of(saved:, set: saved.active, class_bar:)),
    open_sets: open_sets(saved:),
  )
}

/// The tier an ability is at in a set: 1 unless the player raised it.
fn tier_of(saved saved: Saved, set set: Int, base base: Spell4BaseId) -> Int {
  dict.get(saved.tiers, set)
  |> result.try(dict.get(_, base))
  |> result.unwrap(1)
}

/// The tier the book shows for an ability in a set (the 0x01A0 of the entry and of a save): the
/// tier the player holds, except for an alternate, which shows the tier of the ability of the book
/// that names it (`spell_tier.alternate_of`), 1 when that ability holds none. The client's surged
/// press reads the alternate's own book entry (`0x1405e7e50`, `0x140565090`) and the server
/// casts the alternate inside the held tier's plan (genesis_prime/shared/spell/held_tier), so the two
/// agree only when the alternate shows its ability's tier. The alternate's own saved tier
/// never counts. The reverse lookup is one-to-one only by the data (genesis_prime/shared/spell/spell_tier).
pub fn book_tier_of(
  tiers tiers: spell_tier.SpellTiers,
  saved saved: Saved,
  set set: Int,
  book book: List(Spell4BaseId),
  base base: Spell4BaseId,
) -> Int {
  case naming_ability(tiers:, book:, base:) {
    Ok(ability) -> tier_of(saved:, set:, base: ability)
    Error(Nil) -> tier_of(saved:, set:, base:)
  }
}

/// The tier the book's 0x01A0 shows for a base in a set: `book_tier_of`, except the abilities
/// the bag holds locked while the set's AMP list leaves out the AMP that unlocks them, which
/// show `ability_book_frame.locked_tier`.
pub fn shown_tier_of(
  tiers tiers: spell_tier.SpellTiers,
  saved saved: Saved,
  set set: Int,
  book book: List(Spell4BaseId),
  locked locked: Dict(Int, List(Spell4BaseId)),
  base base: Spell4BaseId,
) -> Int {
  ability_book_frame.shown_tier(
    locked:,
    set:,
    base:,
    held: book_tier_of(tiers:, saved:, set:, book:, base:),
  )
}

/// The ability of the book that names this base as its alternate, or `Error(Nil)` for a base
/// that is no alternate of the book.
fn naming_ability(
  tiers tiers: spell_tier.SpellTiers,
  book book: List(Spell4BaseId),
  base base: Spell4BaseId,
) -> Result(Spell4BaseId, Nil) {
  list.find(book, fn(ability) {
    spell_tier.alternate_of(tiers:, base: ability) == Ok(base)
  })
}

/// The abilities of a set held above tier 1 with their tiers, in Spell4Base order.
pub fn held_tiers(
  saved saved: Saved,
  set set: Int,
) -> List(#(Spell4BaseId, Int)) {
  dict.get(saved.tiers, set)
  |> result.map(dict.to_list)
  |> result.unwrap([])
  |> list.sort(fn(a, b) { int.compare({ a.0 }.value, { b.0 }.value) })
}

/// The points the tiers of the player's active set cost: the sum of what each held tier costs
/// from tier 1. Each set spends the level's points on its own (the server's choice, a guess).
pub fn points_spent(
  tiers tiers: spell_tier.SpellTiers,
  saved saved: Saved,
) -> Int {
  spell_tier.spent(tiers:, held: held_tiers(saved:, set: saved.active.number))
}

/// The bar the player has in a set: the saved one, or the class's level-1 abilities in
/// slots 0 to 2 with the rest empty when none is saved.
pub fn bar_of(
  saved saved: Saved,
  set set: SetIndex,
  class_bar class_bar: List(Spell4BaseId),
) -> Bar {
  case dict.get(saved.bars, set.number) {
    Ok(bar) -> bar
    Error(Nil) ->
      Bar(slots: list.append(
        list.map(class_bar, Some),
        list.repeat(None, prerequisite.slots_in_a_bar - list.length(class_bar)),
      ))
  }
}

/// A saved row of any kind the store holds for a set.
pub type StoredRow {
  /// A slot of a bar.
  StoredSlot(row: ActionSlotRow)
  /// An ability held above tier 1.
  StoredTier(row: AbilityTierRow)
  /// An AMP held.
  StoredAmp(row: AmpRow)
  /// The set the character plays.
  StoredActiveSet(set: Int)
}

/// What the entry made of the stored rows: the player's saved sets, and each set whose stored
/// AMP list the client's check refuses, which `saved` leaves out.
pub type Judged {
  Judged(saved: Saved, dropped_amps: List(DroppedAmps))
}

/// A stored AMP list the entry dropped whole, and the client's refusal that dropped it.
pub type DroppedAmps {
  DroppedAmps(set: Int, refusal: amp_spec.Refusal)
}

/// A saved row the table's checks cannot hold, which the load never gives.
pub type RowError {
  /// A row whose set, key or value is outside the table's checks.
  RowOutsideTable(row: StoredRow)
  /// Two rows for one key of one set.
  RowRepeated(row: StoredRow)
}

/// The rows a player's saved bars, tiers and AMPs are written as: twelve slot rows for each
/// saved set, in set then slot order, an empty slot with no ability; a tier row for each
/// ability held above tier 1 in each set, in set then Spell4Base order; and an AMP row for each
/// AMP held in each set, in set then EldanAugmentation order. None when nothing is saved.
/// Every save of the place carries the whole of it and the active set: the store deletes the
/// tier and AMP rows a save leaves out. The opened sets come with them for the next map's
/// entry; the place save writes none of them.
pub fn rows(saved saved: Saved) -> ActionSets {
  ActionSets(
    active: saved.active.number,
    opened_sets: saved.opened,
    slots: in_set_order(sets: saved.bars, rows_of: fn(action_set, bar) {
      list.index_map(bar.slots, fn(slot_held, slot) {
        ActionSlotRow(
          action_set:,
          slot:,
          spell4_base_id: option.map(slot_held, fn(base) { base.value }),
        )
      })
    }),
    tiers: in_set_order(sets: saved.tiers, rows_of: fn(action_set, _) {
      list.map(held_tiers(saved:, set: action_set), fn(held) {
        AbilityTierRow(
          action_set:,
          spell4_base_id: { held.0 }.value,
          tier: held.1,
        )
      })
    }),
    amps: in_set_order(sets: saved.amps, rows_of: fn(action_set, ids) {
      list.map(ids, fn(id) {
        AmpRow(action_set:, eldan_augmentation_id: id.value)
      })
    }),
  )
}

/// The rows of every set of a dict, one set after another in set order, each set's rows
/// from `rows_of`, which gives them in the order of their key.
fn in_set_order(
  sets sets: Dict(Int, group),
  rows_of rows_of: fn(Int, group) -> List(row),
) -> List(row) {
  dict.to_list(sets)
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  |> list.flat_map(fn(entry) { rows_of(entry.0, entry.1) })
}

/// The rows the store loaded for each set, by key, or the first row the table's checks cannot
/// hold: a set above 3, a row `outside_table` refuses, or a second row for one key of one
/// set.
fn by_set(
  rows rows: List(row),
  stored stored: fn(row) -> StoredRow,
  set_of set_of: fn(row) -> Int,
  key_of key_of: fn(row) -> key,
  value_of value_of: fn(row) -> value,
  outside_table outside_table: fn(row) -> Bool,
) -> Result(Dict(Int, Dict(key, value)), RowError) {
  list.try_fold(rows, dict.new(), fn(sets, row) {
    let action_set = set_of(row)
    use <- bool.guard(
      when: action_set < 0 || action_set >= action_sets || outside_table(row),
      return: Error(RowOutsideTable(row: stored(row))),
    )
    let held = result.unwrap(dict.get(sets, action_set), dict.new())
    use <- bool.guard(
      when: dict.has_key(held, key_of(row)),
      return: Error(RowRepeated(row: stored(row))),
    )
    Ok(dict.insert(
      sets,
      action_set,
      dict.insert(held, key_of(row), value_of(row)),
    ))
  })
}

/// The bars a player has from the rows the store loaded, judged as at entry: a saved
/// ability stays in its slot only while the player's book still holds it and the slot is
/// open at the player's level, and any other slot is empty (the next save writes it so).
/// A set with rows is saved, even when every slot of it is empty, and a slot with no row in
/// a saved set is empty. `Error` for a row the table's checks cannot hold.
///
/// A saved tier stays only while the player's book holds its ability, the Spell4 rows hold
/// that tier of it, the player's level reaches the tier (`Spell4TierRequirements`) and the
/// points the level gives cover it; any other is dropped and the next save deletes its row.
/// Judging is for each set on its own. For a set whose tiers, once those are dropped, cost
/// more points than the level gives (only a changed table or an edited database can make it),
/// the server chooses to reset every tier of the set to tier 1 and refund all its points, so
/// the player chooses again; the client never reads a stored tier. The entry's points left are never below 0 and every tier it
/// holds has a cost, which `ability_points.points_frame` and `spell_tier.spent` need.
///
/// A saved AMP list stays only while the client's own check accepts it whole for the player's
/// class and level (`amp_spec.check` with nothing held and the set's AMPs as the picks); a set
/// the check refuses has its whole list dropped, with the refusal, and the next save deletes its
/// rows (the server's choice, as for a set's tiers over the points), since a held AMP's spell
/// stands on the player and a list the check refuses holds an AMP with no row, of another
/// class or over the power.
pub fn entering(
  unlocks unlocks: Unlocks,
  tiers tiers: spell_tier.SpellTiers,
  amps amp_specs: amp_spec.Specs,
  class_id class_id: ClassId,
  points_total points_total: Int,
  level level: Int,
  book book: List(Spell4BaseId),
  gates gates: List(ability_book.Gate),
  rows rows: ActionSets,
) -> Result(Judged, RowError) {
  use active <- result.try(
    set_index(number: rows.active)
    |> result.replace_error(
      RowOutsideTable(row: StoredActiveSet(set: rows.active)),
    ),
  )
  use sets <- result.try(slot_sets_of(rows: rows.slots))
  use stored <- result.try(tier_sets_of(rows: rows.tiers))
  use stored_amps <- result.map(amp_sets_of(rows: rows.amps))
  let #(amps, dropped_amps) =
    amps_kept(stored: stored_amps, specs: amp_specs, class_id:, level:)
  let open = open_slots(unlocks:, level:)
  let saved =
    Saved(
      active:,
      bars: dict.map_values(sets, fn(set, slot_ids) {
        let book = available_in(set:, book:, gates:, amps:)
        Bar(
          slots: list.repeat(Nil, prerequisite.slots_in_a_bar)
          |> list.index_map(fn(_, slot) {
            case dict.get(slot_ids, slot) {
              Ok(Some(id)) ->
                case
                  list.contains(open, slot),
                  list.contains(book, Spell4BaseId(id))
                {
                  True, True -> Some(Spell4BaseId(id))
                  _, _ -> None
                }
              _ -> None
            }
          }),
        )
      }),
      tiers: dict.map_values(stored, fn(set, held) {
        tiers_kept(
          held:,
          tiers:,
          points_total:,
          level:,
          book: available_in(set:, book:, gates:, amps:),
        )
      })
        |> dict.filter(fn(_, held) { !dict.is_empty(held) }),
      amps:,
      opened: rows.opened_sets,
    )
  Judged(saved:, dropped_amps:)
}

/// The book as a set's own AMP list leaves it: the abilities its AMPs gate are in it only for
/// the AMPs the set holds.
fn available_in(
  set set: Int,
  book book: List(Spell4BaseId),
  gates gates: List(ability_book.Gate),
  amps amps: Dict(Int, List(EldanAugmentationId)),
) -> List(Spell4BaseId) {
  ability_book.available(book:, gates:, amps: amps_of(amps:, set:))
}

/// The AMP lists of the sets the client's check accepts, in id order, and the sets whose list
/// it refuses with the refusal, in set order.
fn amps_kept(
  stored stored: Dict(Int, Dict(EldanAugmentationId, Nil)),
  specs specs: amp_spec.Specs,
  class_id class_id: ClassId,
  level level: Int,
) -> #(Dict(Int, List(EldanAugmentationId)), List(DroppedAmps)) {
  let #(kept, dropped) =
    dict.to_list(stored)
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.map(fn(set_held) {
      let #(set, held) = set_held
      let ids =
        dict.keys(held)
        |> list.sort(fn(a, b) { int.compare(a.value, b.value) })
      case amp_spec.check(specs:, class_id:, level:, held: [], picks: ids) {
        Ok(Nil) -> Ok(#(set, ids))
        Error(refusal) -> Error(DroppedAmps(set:, refusal:))
      }
    })
    |> result.partition
  #(dict.from_list(kept), list.reverse(dropped))
}

/// The tiers of one set the entry keeps: those the book, the Spell4 rows and the level allow,
/// or none when their cost is over the points the level gives (the server's choice: refund
/// and let the player choose again).
fn tiers_kept(
  held held: Dict(Spell4BaseId, Int),
  tiers tiers: spell_tier.SpellTiers,
  points_total points_total: Int,
  level level: Int,
  book book: List(Spell4BaseId),
) -> Dict(Spell4BaseId, Int) {
  let allowed =
    dict.to_list(held)
    |> list.filter(fn(entry) {
      let #(base, tier) = entry
      list.contains(book, base)
      && result.is_ok(spell_tier.change_cost(tiers:, base:, from: 1, to: tier))
      && case spell_tier.level_needed(tiers:, tier:) {
        Ok(needed) -> level >= needed
        Error(Nil) -> False
      }
    })
  case spell_tier.spent(tiers:, held: allowed) > points_total {
    True -> dict.new()
    False -> dict.from_list(allowed)
  }
}

/// The tier rows of each set by ability, or the first row the table's checks cannot hold: a
/// set above 3, an ability of 0 or beyond 18 bits, a tier outside 2 to 15 (the 4 bits of the
/// ability book's message, `opcode.0x1a0`) or a second row for one ability of one set.
fn tier_sets_of(
  rows rows: List(AbilityTierRow),
) -> Result(Dict(Int, Dict(Spell4BaseId, Int)), RowError) {
  by_set(
    rows:,
    stored: StoredTier,
    set_of: fn(row) { row.action_set },
    key_of: fn(row) { Spell4BaseId(row.spell4_base_id) },
    value_of: fn(row) { row.tier },
    outside_table: fn(row) {
      row.spell4_base_id < 1
      || row.spell4_base_id > largest_ability_id
      || row.tier < 2
      || row.tier > largest_tier
    },
  )
}

/// The slot rows of each set by slot, or the first row the table's checks cannot hold: a set
/// above 3, a slot outside 0 to 11, an ability beyond 18 bits or a second row for one slot.
fn slot_sets_of(
  rows rows: List(ActionSlotRow),
) -> Result(Dict(Int, Dict(Int, Option(Int))), RowError) {
  by_set(
    rows:,
    stored: StoredSlot,
    set_of: fn(row) { row.action_set },
    key_of: fn(row) { row.slot },
    value_of: fn(row) { row.spell4_base_id },
    outside_table: fn(row) {
      row.slot < 0
      || row.slot >= prerequisite.slots_in_a_bar
      || !fits_the_message(ability: row.spell4_base_id)
    },
  )
}

/// The AMP rows of each set by AMP, or the first row the table's checks cannot hold: a set
/// above 3, an id outside 1 to 65535 or a second row for one AMP of one set.
fn amp_sets_of(
  rows rows: List(AmpRow),
) -> Result(Dict(Int, Dict(EldanAugmentationId, Nil)), RowError) {
  by_set(
    rows:,
    stored: StoredAmp,
    set_of: fn(row) { row.action_set },
    key_of: fn(row) { EldanAugmentationId(row.eldan_augmentation_id) },
    value_of: fn(_) { Nil },
    outside_table: fn(row) {
      row.eldan_augmentation_id < 1
      || row.eldan_augmentation_id > largest_amp_id
    },
  )
}

/// Whether a saved ability is none or an id the 18 bits of the message carry
/// (`opcode.0x1a0`), which the table's check holds.
fn fits_the_message(ability ability: Option(Int)) -> Bool {
  case ability {
    None -> True
    Some(id) -> id >= 1 && id <= largest_ability_id
  }
}

/// A sentence that says which row the load gave that the table's checks cannot hold.
pub fn describe_row(error error: RowError) -> String {
  case error {
    RowOutsideTable(row:) ->
      describe_stored(row:) <> " is outside what the table allows"
    RowRepeated(row:) -> describe_stored(row:) <> " is there twice"
  }
}

fn describe_stored(row row: StoredRow) -> String {
  case row {
    StoredSlot(row:) ->
      "the saved action slot row of set "
      <> int.to_string(row.action_set)
      <> " slot "
      <> int.to_string(row.slot)
    StoredTier(row:) ->
      "the saved ability tier row of set "
      <> int.to_string(row.action_set)
      <> " ability "
      <> int.to_string(row.spell4_base_id)
    StoredAmp(row:) ->
      "the saved AMP row of set "
      <> int.to_string(row.action_set)
      <> " AMP "
      <> int.to_string(row.eldan_augmentation_id)
    StoredActiveSet(set:) ->
      "the saved active action set " <> int.to_string(set)
  }
}

/// What the slots of a bar open at, one for each of the twelve.
pub opaque type Unlocks {
  Unlocks(slots: List(Opening))
}

/// When a slot opens: while every condition holds at the player's level, or never.
type Opening {
  /// Every condition's relation to the level and its value.
  OpensWhen(conditions: List(#(Relation, Int)))
  /// A row the rule does not read: its conditions are not all of type 177, or any one is
  /// enough.
  NeverOpens
}

const unlocks_key: table_store.DerivedKey(Unlocks) =
  table_store.DerivedKey("ActionSlotUnlocks")

/// Why the unlocks cannot be built from the tables.
type BuildError {
  /// An ActionSlotPrereq row names a slot the bar does not have.
  NoSuchSlot(row_id: Int, slot_index: Int)
  /// Two ActionSlotPrereq rows name the same slot.
  SlotRepeated(slot_index: Int)
  /// No ActionSlotPrereq row names the slot.
  NoSlotRow(slot_index: Int)
  /// The row's prerequisite is not a Prerequisite row.
  NoPrerequisite(slot_index: Int, prerequisite_id: Int)
}

/// The unlocks as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`).
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: unlocks_key, build: fn(tables) {
    build(tables:) |> result.map_error(describe_build)
  })
}

/// The unlocks the tables' load built.
pub fn unlocks(tables tables: table_store.Tables) -> Unlocks {
  table_store.derived(tables:, key: unlocks_key)
}

fn build(tables tables: table_store.Tables) -> Result(Unlocks, BuildError) {
  use by_slot <- result.try(
    list.try_fold(action_slot_prereq.all(tables), dict.new(), fn(by_slot, row) {
      case row.slot_index >= 0 && row.slot_index < prerequisite.slots_in_a_bar {
        False -> Error(NoSuchSlot(row_id: row.id, slot_index: row.slot_index))
        True ->
          case dict.has_key(by_slot, row.slot_index) {
            True -> Error(SlotRepeated(slot_index: row.slot_index))
            False -> Ok(dict.insert(by_slot, row.slot_index, row))
          }
      }
    }),
  )
  list.repeat(Nil, prerequisite.slots_in_a_bar)
  |> list.index_map(fn(_, slot_index) { slot_index })
  |> list.try_map(fn(slot_index) {
    use row <- result.try(
      dict.get(by_slot, slot_index)
      |> result.replace_error(NoSlotRow(slot_index:)),
    )
    let prerequisite_id = row.prerequisite_id_unlock
    prerequisite_table.get(tables:, id: PrerequisiteId(prerequisite_id))
    |> result.replace_error(NoPrerequisite(slot_index:, prerequisite_id:))
    |> result.map(opening_of)
  })
  |> result.map(fn(openings) { Unlocks(slots: openings) })
}

/// A slot's opening from its Prerequisite row, as the client keeps it: the conditions
/// before the first of type 0, all of type 177 (the unit's level, compared by the
/// condition's own relation), none of them optional.
fn opening_of(row row: prerequisite_table.Prerequisite) -> Opening {
  let kept = prerequisite.kept_conditions(row:)
  let level_type = 177
  case
    kept != []
    && !prerequisite.is_any(row:)
    && list.all(kept, fn(condition) { condition.0 == level_type })
  {
    True ->
      OpensWhen(
        conditions: list.map(kept, fn(condition) {
          let #(_, comparison, _, value) = condition
          #(prerequisite.relation_of(code: comparison), value)
        }),
      )
    False -> NeverOpens
  }
}

fn describe_build(error error: BuildError) -> String {
  case error {
    NoSuchSlot(row_id:, slot_index:) ->
      "the table ActionSlotPrereq row "
      <> int.to_string(row_id)
      <> " names slot "
      <> int.to_string(slot_index)
      <> ", and a bar has slots 0 to "
      <> int.to_string(prerequisite.slots_in_a_bar - 1)
    SlotRepeated(slot_index:) ->
      "the table ActionSlotPrereq has two rows for slot "
      <> int.to_string(slot_index)
    NoSlotRow(slot_index:) ->
      "the table ActionSlotPrereq has no row for slot "
      <> int.to_string(slot_index)
    NoPrerequisite(slot_index:, prerequisite_id:) ->
      "the table ActionSlotPrereq row of slot "
      <> int.to_string(slot_index)
      <> " names Prerequisite "
      <> int.to_string(prerequisite_id)
      <> ", which the table Prerequisite does not have"
  }
}

/// The slots open at a level, in slot order.
pub fn open_slots(unlocks unlocks: Unlocks, level level: Int) -> List(Int) {
  unlocks.slots
  |> list.index_map(fn(opening, slot) { #(slot, opening) })
  |> list.filter_map(fn(slot) {
    case opens(opening: slot.1, level:) {
      True -> Ok(slot.0)
      False -> Error(Nil)
    }
  })
}

fn opens(opening opening: Opening, level level: Int) -> Bool {
  case opening {
    NeverOpens -> False
    OpensWhen(conditions:) ->
      list.all(conditions, fn(condition) {
        prerequisite.compare(
          relation: condition.0,
          measured: level,
          value: condition.1,
        )
      })
  }
}

/// What the rule knows of the player: the level that opens slots and gives the AMP power, its
/// class, the ability points, the book of abilities it holds, and whether it is dead or in
/// combat.
pub type Player {
  Player(
    level: Int,
    class_id: ClassId,
    points_total: Int,
    book: List(Spell4BaseId),
    /// The bag's gated abilities at the level: each is in the book only while its AMP is in the
    /// set's list.
    gates: List(ability_book.Gate),
    dead: Bool,
    in_combat: Bool,
  )
}

/// What the rule asks the connection to do, in order.
pub type Effect {
  /// Write a frame to the client.
  Send(frame: Frame)
  /// Write a log line.
  Log(level: LogLevel, text: String)
}

/// A check a save fails, with the result the client names it by.
type Fault {
  InvalidActionSetTable(ids: Int)
  PlayerIsDead
  InCombat
  InvalidSpecIndex(set: Int, active: Int)
  BadSpellInActionSet(slot: Int, id: Int)
  /// An ability the bag holds that the save's own AMP list does not unlock.
  AbilityLocked(slot: Int, id: Int, amp: EldanAugmentationId)
  SlotUnlockPrereqFalse(slot: Int, id: Int, level: Int)
  DuplicateSpell(id: Int)
  TierOfUnheldAbility(id: Int)
  TierOfLockedAbility(id: Int, amp: EldanAugmentationId)
  TierChangedTwice(id: Int)
  InvalidSpellTier(id: Int, tier: Int, level: Int)
  InsufficientAbilityPoints(spent: Int, total: Int)
  AmpTwice(id: Int)
  HeldAmpMissing(id: Int)
  AmpRefused(refusal: amp_spec.Refusal)
}

/// The client's number for the result (`lua.ActionSetLib.CodeEnumLimitedActionSetResult`).
fn result_of(fault fault: Fault) -> Int {
  case fault {
    InvalidActionSetTable(..) -> 25
    PlayerIsDead -> 27
    InCombat -> 30
    InvalidSpecIndex(..) -> 40
    BadSpellInActionSet(..) -> 18
    AbilityLocked(..) -> 18
    SlotUnlockPrereqFalse(..) -> 2
    DuplicateSpell(..) -> 13
    TierOfUnheldAbility(..) -> 18
    TierOfLockedAbility(..) -> 18
    TierChangedTwice(..) -> 13
    InvalidSpellTier(..) -> 41
    InsufficientAbilityPoints(..) -> 42
    AmpTwice(..) -> 13
    HeldAmpMissing(..) -> 43
    AmpRefused(refusal:) -> amp_spec.result_of(refusal:)
  }
}

fn describe_fault(fault fault: Fault) -> String {
  case fault {
    InvalidActionSetTable(ids:) ->
      "the save holds "
      <> int.to_string(ids)
      <> " ids, not 12 (InvalidActionSetTable)"
    PlayerIsDead -> "the player is dead (PlayerIsDead)"
    InCombat -> "the player is in combat (InCombat)"
    InvalidSpecIndex(set:, active:) ->
      "the save is for action set "
      <> int.to_string(set)
      <> ", and the active set is "
      <> int.to_string(active)
      <> " (InvalidSpecIndex)"
    BadSpellInActionSet(slot:, id:) ->
      "slot "
      <> int.to_string(slot)
      <> " holds Spell4Base "
      <> int.to_string(id)
      <> ", which the player's book does not offer that slot (BadSpellInActionSet)"
    AbilityLocked(slot:, id:, amp:) ->
      "slot "
      <> int.to_string(slot)
      <> " holds Spell4Base "
      <> int.to_string(id)
      <> ", which is available only while AMP "
      <> int.to_string(amp.value)
      <> " is in the set's list, and the save's list leaves it out (BadSpellInActionSet)"
    SlotUnlockPrereqFalse(slot:, id:, level:) ->
      "slot "
      <> int.to_string(slot)
      <> " holds Spell4Base "
      <> int.to_string(id)
      <> " and is not open at level "
      <> int.to_string(level)
      <> " (SlotUnlockPrereqFalse)"
    DuplicateSpell(id:) ->
      "Spell4Base "
      <> int.to_string(id)
      <> " is in the save twice (DuplicateSpell)"
    TierOfUnheldAbility(id:) ->
      "a tier change names Spell4Base "
      <> int.to_string(id)
      <> ", which the player's book does not hold (BadSpellInActionSet)"
    TierOfLockedAbility(id:, amp:) ->
      "a tier change names Spell4Base "
      <> int.to_string(id)
      <> ", which is available only while AMP "
      <> int.to_string(amp.value)
      <> " is in the set's list, and the save's list leaves it out (BadSpellInActionSet)"
    TierChangedTwice(id:) ->
      "Spell4Base "
      <> int.to_string(id)
      <> " has two tier changes in the save (DuplicateSpell)"
    InvalidSpellTier(id:, tier:, level:) ->
      "Spell4Base "
      <> int.to_string(id)
      <> " has no tier "
      <> int.to_string(tier)
      <> " the player can take at level "
      <> int.to_string(level)
      <> " (InvalidSpellTier)"
    InsufficientAbilityPoints(spent:, total:) ->
      "the tiers of the save cost "
      <> int.to_string(spent)
      <> " ability points and the level gives "
      <> int.to_string(total)
      <> " (InsufficientAbilityPoints)"
    AmpTwice(id:) ->
      "AMP " <> int.to_string(id) <> " is in the save twice (DuplicateSpell)"
    HeldAmpMissing(id:) ->
      "the held AMP "
      <> int.to_string(id)
      <> " is missing from the save's list, and a held AMP leaves only by the paid reset (EldanAugmentation_VersionMismatch)"
    AmpRefused(refusal:) -> amp_spec.describe(refusal:)
  }
}

/// What the client's 0xB1 is answered with: the bar the player has afterwards and the
/// frames and log lines that say so.
/// `class_bar` is the class's level-1 abilities, the bar a player who has saved none holds.
/// A save that fails a check leaves the bar, the tiers and the AMPs as they were and is answered
/// with the result, the held bar and the held AMPs; an accepted save is answered with the bar,
/// the book's tiers in the active set, the points left and the AMPs.
pub fn take(
  unlocks unlocks: Unlocks,
  tiers tiers: spell_tier.SpellTiers,
  amps amps: amp_spec.Specs,
  player player: Player,
  saved saved: Saved,
  class_bar class_bar: List(Spell4BaseId),
  save save: action_set_save.ActionSetSave,
) -> #(Saved, List(Effect)) {
  let sent = list.map(save.amp_ids, EldanAugmentationId)
  case
    fault_of(unlocks:, player:, saved:, sent:, save:)
    |> result.try(fn(_) { tiers_after(tiers:, player:, sent:, saved:, save:) })
    |> result.try(fn(held) {
      amps_after(amps:, player:, saved:, save:)
      |> result.map(fn(held_amps) { #(held, held_amps) })
    })
  {
    Ok(#(held, held_amps)) ->
      accepted(tiers:, player:, saved:, save:, held:, held_amps:)
    Error(fault) -> refused(saved:, class_bar:, fault:)
  }
}

/// What the client's 0x0174 is answered with (`opcode.0x174`, `opcode.0x175`): the set at
/// `index` becomes the active one only when every check passes (`switched_to`). A refusal
/// changes nothing and is answered with the 0x0175 alone. An accepted switch is answered with
/// the 0x0175 and then what the client shows of the new set: its bar, the book's tiers in it,
/// the points left and its AMPs. The running casts, toggles, cooldowns and charges stay as they
/// are and no cooldown starts, which are the server's own guesses.
pub fn switch(
  tiers tiers: spell_tier.SpellTiers,
  player player: Player,
  saved saved: Saved,
  class_bar class_bar: List(Spell4BaseId),
  index index: Int,
) -> #(Saved, List(Effect)) {
  case switched_to(player:, saved:, index:) {
    Error(refusal) -> {
      let error = spec_error_of(refusal:)
      #(saved, [
        Send(ability_book_frame.action_set_switched(index:, error:)),
        Log(
          level: LogWarning,
          text: "0x0174 for action set "
            <> int.to_string(index)
            <> " refused with error "
            <> int.to_string(error)
            <> ": "
            <> describe_switch_refusal(refusal:),
        ),
      ])
    }
    Ok(active) -> {
      let saved = Saved(..saved, active:)
      let bar = bar_of(saved:, set: active, class_bar:)
      let frames =
        list.flatten([
          [
            ability_book_frame.action_set_switched(index:, error: spec_error_ok),
          ],
          set_frames(tiers:, player:, saved:, bar:),
          [amp_list_frame(saved:)],
        ])
      #(saved, list.map(frames, Send))
    }
  }
}

/// The error of an accepted switch (`AbilityBook.CodeEnumSpecError` Ok).
const spec_error_ok = 0

/// A check a switch fails, as the client names it (`AbilityBook.CodeEnumSpecError`). The
/// client's PvPRestricted and InVoid are never answered (`gaps`).
type SwitchRefusal {
  NoSuchSet
  SetAlreadyActive
  SwitchWhileDead
  SwitchInCombat
  SetLocked
}

fn spec_error_of(refusal refusal: SwitchRefusal) -> Int {
  case refusal {
    NoSuchSet -> 1
    SetAlreadyActive -> 2
    SwitchInCombat -> 3
    SwitchWhileDead -> 4
    SetLocked -> 5
  }
}

fn describe_switch_refusal(refusal refusal: SwitchRefusal) -> String {
  case refusal {
    NoSuchSet -> "there are four sets, 0 to 3 (InvalidIndex)"
    SetAlreadyActive -> "it is the active set (NoChange)"
    SwitchWhileDead -> "the player is dead (InvalidPlayer)"
    SwitchInCombat -> "the player is in combat (InCombat)"
    SetLocked -> "the set is not open (IndexLocked)"
  }
}

/// The set a switch to `index` makes active, or the first check it fails: an index above 3 (the
/// client's own check, `0x1403cd800`), the set already active, a dead player (the server's
/// choice), one in combat, and a set that is not open.
fn switched_to(
  player player: Player,
  saved saved: Saved,
  index index: Int,
) -> Result(SetIndex, SwitchRefusal) {
  use set <- result.try(
    set_index(number: index) |> result.replace_error(NoSuchSet),
  )
  use <- bool.guard(when: set == saved.active, return: Error(SetAlreadyActive))
  use <- bool.guard(when: player.dead, return: Error(SwitchWhileDead))
  use <- bool.guard(when: player.in_combat, return: Error(SwitchInCombat))
  use <- bool.guard(
    when: !list.contains(open_sets(saved:), set.number),
    return: Error(SetLocked),
  )
  Ok(set)
}

/// The saved bars with the save's bar in the active set, the tiers it leaves and its AMPs,
/// answered with the bar, the book's tiers in the active set, the points left and the AMPs.
fn accepted(
  tiers tiers: spell_tier.SpellTiers,
  player player: Player,
  saved saved: Saved,
  save save: action_set_save.ActionSetSave,
  held held: Dict(Spell4BaseId, Int),
  held_amps held_amps: List(EldanAugmentationId),
) -> #(Saved, List(Effect)) {
  let bar =
    Bar(
      slots: list.map(save.spell4_base_ids, fn(id) {
        case id {
          0 -> None
          id -> Some(Spell4BaseId(id))
        }
      }),
    )
  let set = saved.active.number
  let saved =
    Saved(..saved, bars: dict.insert(saved.bars, set, bar))
    |> with_tiers(held:)
    |> with_amps(ids: held_amps)
  #(
    saved,
    list.append(list.map(set_frames(tiers:, player:, saved:, bar:), Send), [
      Send(amp_list_frame(saved:)),
      Send(ability_book_frame.action_set_saved(add_combat_log_line: True)),
    ]),
  )
}

/// The saved sets with these tiers above 1 in the active set: no entry for none.
fn with_tiers(saved: Saved, held held: Dict(Spell4BaseId, Int)) -> Saved {
  let set = saved.active.number
  Saved(..saved, tiers: case dict.is_empty(held) {
    True -> dict.delete(saved.tiers, set)
    False -> dict.insert(saved.tiers, set, held)
  })
}

/// The saved sets with these AMPs in the active set: no entry for none.
fn with_amps(saved: Saved, ids ids: List(EldanAugmentationId)) -> Saved {
  let set = saved.active.number
  Saved(..saved, amps: case ids {
    [] -> dict.delete(saved.amps, set)
    ids -> dict.insert(saved.amps, set, ids)
  })
}

/// The frames that show the player the active set's bar, the book's tiers in it and the
/// points left: 0x019D, 0x01A0 and 0x0169.
fn set_frames(
  tiers tiers: spell_tier.SpellTiers,
  player player: Player,
  saved saved: Saved,
  bar bar: Bar,
) -> List(Frame) {
  let set = saved.active.number
  let locked =
    ability_book_frame.locked_by_set(gates: player.gates, held_amps: fn(set) {
      held_amps(saved:, set:)
    })
  [
    answer(set:, bar:, result: ability_book_frame.action_set_ok),
    ability_book_frame.tiers(
      abilities: player.book,
      sets: [set],
      tier_of: fn(set, base) {
        shown_tier_of(tiers:, saved:, set:, book: player.book, locked:, base:)
      },
    ),
    ability_points.points_frame(
      total: player.points_total,
      spent: points_spent(tiers:, saved:),
    ),
  ]
}

/// The saved bars as they were, answered with the held bar, the held AMPs and the check the
/// save failed.
fn refused(
  saved saved: Saved,
  class_bar class_bar: List(Spell4BaseId),
  fault fault: Fault,
) -> #(Saved, List(Effect)) {
  let set = saved.active.number
  let held = bar_of(saved:, set: saved.active, class_bar:)
  #(saved, [
    Send(answer(set:, bar: held, result: result_of(fault:))),
    Send(amp_list_frame(saved:)),
    Send(ability_book_frame.action_set_saved(add_combat_log_line: False)),
    Log(
      level: LogWarning,
      text: "0xB1 refused with result "
        <> int.to_string(result_of(fault:))
        <> ": "
        <> describe_fault(fault:),
    ),
  ])
}

/// The 0x01A3 of the active set's held AMPs.
fn amp_list_frame(saved saved: Saved) -> Frame {
  let set = saved.active.number
  ability_book_frame.amp_list(set:, ids: held_amps(saved:, set:))
}

/// The 0x019D of the active set with every slot of a bar.
fn answer(set set: Int, bar bar: Bar, result result: Int) -> Frame {
  ability_book_frame.action_set(
    set:,
    result:,
    slots: bar.slots,
    shortcuts: ability_book_frame.EverySlot,
  )
}

/// The first check the save fails, in the order of the rule's doc. Only 25 before 27 before
/// 30 is the client's own order (`0x1407580e0`); where 40 sits and the order of 18, 2 and 13
/// are the server's choice, since the client makes none of those checks.
fn fault_of(
  unlocks unlocks: Unlocks,
  player player: Player,
  saved saved: Saved,
  sent sent: List(EldanAugmentationId),
  save save: action_set_save.ActionSetSave,
) -> Result(Nil, Fault) {
  let ids = save.spell4_base_ids
  use <- bool.guard(
    when: list.length(ids) != prerequisite.slots_in_a_bar,
    return: Error(InvalidActionSetTable(ids: list.length(ids))),
  )
  use <- bool.guard(when: player.dead, return: Error(PlayerIsDead))
  use <- bool.guard(when: player.in_combat, return: Error(InCombat))
  use <- bool.guard(
    when: save.action_set_index != saved.active.number,
    return: Error(InvalidSpecIndex(
      set: save.action_set_index,
      active: saved.active.number,
    )),
  )
  let open = open_slots(unlocks:, level: player.level)
  use <- slot_fault(ids:, player:, sent:, open:)
  let held = list.filter(ids, fn(id) { id != 0 })
  case
    list.find(held, fn(id) { list.count(held, fn(other) { other == id }) > 1 })
  {
    Ok(id) -> Error(DuplicateSpell(id:))
    Error(Nil) -> Ok(Nil)
  }
}

/// The tiers the set holds above tier 1 after the save's tier changes, or the first check
/// they fail, in the save's order: an ability the book does not hold, or an alternate given any
/// tier (the book holds it only as part of the ability that names it, and shows that ability's
/// tier; the stock builder never offers one, `0x140748390`), 18, an ability twice 13, a
/// tier the ability has no row for or the player's level does not reach 41, and last tiers that
/// cost more than the level gives 42. A fall is allowed to any tier that has a row, and the
/// points are judged on the tiers the save leaves, so one save may free points on one ability
/// and spend them on another.
/// The tier checks are the server's mapping: the client names the results and does not make
/// them (`lua.ActionSetLib.CodeEnumLimitedActionSetResult`).
fn tiers_after(
  tiers tiers: spell_tier.SpellTiers,
  player player: Player,
  sent sent: List(EldanAugmentationId),
  saved saved: Saved,
  save save: action_set_save.ActionSetSave,
) -> Result(Dict(Spell4BaseId, Int), Fault) {
  let held =
    dict.get(saved.tiers, saved.active.number) |> result.unwrap(dict.new())
  use #(after, _) <- result.try(
    list.try_fold(save.tier_changes, #(held, []), fn(state, change) {
      let #(now, seen) = state
      let base = Spell4BaseId(change.spell4_base_id)
      let tier = change.tier
      use <- bool.guard(
        when: !list.contains(player.book, base),
        return: Error(TierOfUnheldAbility(id: base.value)),
      )
      use <- bool.guard(
        when: result.is_ok(naming_ability(tiers:, book: player.book, base:)),
        return: Error(TierOfUnheldAbility(id: base.value)),
      )
      use <- locked_tier_fault(player:, sent:, base:)
      use <- bool.guard(
        when: list.contains(seen, base),
        return: Error(TierChangedTwice(id: base.value)),
      )
      let held_tier = result.unwrap(dict.get(now, base), 1)
      let reachable =
        spell_tier.change_cost(tiers:, base:, from: 1, to: tier) |> result.is_ok
      let level_reached = case tier > held_tier {
        True ->
          case spell_tier.level_needed(tiers:, tier:) {
            Ok(needed) -> player.level >= needed
            Error(Nil) -> False
          }
        False -> True
      }
      use <- bool.guard(
        when: !reachable || !level_reached,
        return: Error(InvalidSpellTier(
          id: base.value,
          tier:,
          level: player.level,
        )),
      )
      Ok(
        #(
          case tier {
            1 -> dict.delete(now, base)
            tier -> dict.insert(now, base, tier)
          },
          [base, ..seen],
        ),
      )
    }),
  )
  let spent = spell_tier.spent(tiers:, held: dict.to_list(after))
  use <- bool.guard(
    when: spent > player.points_total,
    return: Error(InsufficientAbilityPoints(spent:, total: player.points_total)),
  )
  Ok(after)
}

/// The AMPs the active set holds after the save, in id order, or the first check the list
/// fails: an id twice 13, a held AMP the list leaves out 43 (the stock client never sends such
/// a save: it removes an AMP by the paid reset, `opcode.0x151`), then the client's own check of
/// the held AMPs and the ones the list adds (`amp_spec.check`). Both server checks are the server's
/// mapping: the client never refuses a repeat and makes no check of the list it sends.
fn amps_after(
  amps amps: amp_spec.Specs,
  player player: Player,
  saved saved: Saved,
  save save: action_set_save.ActionSetSave,
) -> Result(List(EldanAugmentationId), Fault) {
  let sent = list.map(save.amp_ids, EldanAugmentationId)
  let held = held_amps(saved:, set: saved.active.number)
  case
    list.find(sent, fn(id) { list.count(sent, fn(other) { other == id }) > 1 }),
    list.find(held, fn(id) { !list.contains(sent, id) })
  {
    Ok(id), _ -> Error(AmpTwice(id: id.value))
    Error(Nil), Ok(id) -> Error(HeldAmpMissing(id: id.value))
    Error(Nil), Error(Nil) ->
      amp_spec.check(
        specs: amps,
        class_id: player.class_id,
        level: player.level,
        held:,
        picks: list.filter(sent, fn(id) { !list.contains(held, id) }),
      )
      |> result.map_error(fn(refusal) { AmpRefused(refusal:) })
      |> result.map(fn(_) {
        list.sort(sent, fn(a, b) { int.compare(a.value, b.value) })
      })
  }
}

/// The AMP that gates the ability when the save's own AMP list leaves it out: an AMP picked in
/// the same save counts, as the client's builder counts the picks it holds while editing.
fn locked_by(
  player player: Player,
  sent sent: List(EldanAugmentationId),
  base base: Spell4BaseId,
) -> Result(EldanAugmentationId, Nil) {
  list.find(player.gates, fn(gate) {
    gate.base == base && !list.contains(sent, gate.amp)
  })
  |> result.map(fn(gate) { gate.amp })
}

/// The check of a tier change on an ability the save's AMP list leaves locked, then the next.
fn locked_tier_fault(
  player player: Player,
  sent sent: List(EldanAugmentationId),
  base base: Spell4BaseId,
  then then: fn() -> Result(a, Fault),
) -> Result(a, Fault) {
  case locked_by(player:, sent:, base:) {
    Ok(amp) -> Error(TierOfLockedAbility(id: base.value, amp:))
    Error(Nil) -> then()
  }
}

/// The first slot that holds an id it may not: a gadget or path slot, a slot not open at the
/// player's level, an id the book does not hold (a collected mount is not in it), or one of the bag's three items (Recall
/// Ability, House, Escape House), which the book holds but which are no Class - Ability spell
/// (Spell4SpellTypes 4), so the client's own check of an action set refuses it in slots 0 to 7
/// (`0x1404aacb0`; for the House and Escape House items a marked guess from their type).
fn slot_fault(
  ids ids: List(Int),
  player player: Player,
  sent sent: List(EldanAugmentationId),
  open open: List(Int),
  then then: fn() -> Result(Nil, Fault),
) -> Result(Nil, Fault) {
  let fault =
    list.index_map(ids, fn(id, slot) { #(slot, id) })
    |> list.find_map(fn(placed) {
      let #(slot, id) = placed
      case id {
        0 -> Error(Nil)
        id ->
          case slot >= ability_slots, list.contains(open, slot) {
            True, _ -> Ok(BadSpellInActionSet(slot:, id:))
            False, False ->
              Ok(SlotUnlockPrereqFalse(slot:, id:, level: player.level))
            False, True ->
              case
                !list.contains(recall_spells.item_bases, id)
                && list.contains(player.book, Spell4BaseId(id))
              {
                True ->
                  case locked_by(player:, sent:, base: Spell4BaseId(id)) {
                    Ok(amp) -> Ok(AbilityLocked(slot:, id:, amp:))
                    Error(Nil) -> Error(Nil)
                  }
                False -> Ok(BadSpellInActionSet(slot:, id:))
              }
          }
      }
    })
  case fault {
    Ok(fault) -> Error(fault)
    Error(Nil) -> then()
  }
}

/// The sets after an AMP reset that leaves the active set holding `remaining`, and the frames that lock
/// what the reset locks. An ability whose unlocking AMP the reset removes leaves the bar and
/// loses its raised tier, and the client is told with 0x019D, 0x01A0 and 0x0169; a reset that
/// removes no such AMP locks nothing and has no frames. That the three frames are what locks
/// an ability is the server's own guess: they are what an accepted save sends.
pub fn reset(
  tiers tiers: spell_tier.SpellTiers,
  player player: Player,
  saved saved: Saved,
  class_bar class_bar: List(Spell4BaseId),
  remaining remaining: List(EldanAugmentationId),
) -> #(Saved, List(Frame)) {
  let set = saved.active.number
  let locked_before =
    ability_book.locked(gates: player.gates, amps: held_amps(saved:, set:))
  let lost =
    ability_book.locked(gates: player.gates, amps: remaining)
    |> list.filter(fn(base) { !list.contains(locked_before, base) })
  let saved = with_amps(saved, ids: remaining)
  use <- bool.guard(when: list.is_empty(lost), return: #(saved, []))
  let held =
    dict.get(saved.tiers, set)
    |> result.unwrap(dict.new())
    |> dict.drop(lost)
  let emptied = fn(bar: Bar) {
    Bar(
      slots: list.map(bar.slots, fn(slot) {
        option.then(slot, fn(base) {
          case list.contains(lost, base) {
            True -> None
            False -> Some(base)
          }
        })
      }),
    )
  }
  let bars = case dict.get(saved.bars, set) {
    Ok(bar) -> dict.insert(saved.bars, set, emptied(bar))
    Error(Nil) -> saved.bars
  }
  let saved = with_tiers(Saved(..saved, bars:), held:)
  let bar = bar_of(saved:, set: saved.active, class_bar:)
  #(saved, set_frames(tiers:, player:, saved:, bar:))
}

/// What the builder's save leaves unchecked or undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Ability builder",
      missing: "A picked AMP's spell that the spell plans leave out does not stand: the pick is held and sent to the client and the cast rule warns once for the spell. The coverage measure lists each such AMP spell.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "No recording holds an AMP unlocking an ability, so the tier a gated ability shows (1 with its AMP held, 0 without) and the place of the tier frame after the save's answer are the server's own guess. A gated ability whose spell the plans cannot build is listed with the abilities left out of the plans, and a press of it is refused as unknown.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "The Primal Matrix's bonus AMP power and the AMPs an item unlocks are never given (the power bonus is 0 and the unlocked list is empty), and the AMP commit message (0x01A2) is not read.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "A held tier the plans cannot cast plays the best lower tier they can: the effects and the tooltip's numbers are the lower tier's (and, for two tiers, an area, a stack group and a flag) while the client shows the held tier. The coverage measure lists each such tier spell.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "The gadget and path slots never open, because the prerequisite types their rows name are not read and no gadget or path ability is in the book; every answer sends them empty, so the client clears them.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "Set 0 is open to every character without its unlock item, which is a guess. A switch of the active set is never answered PvPRestricted or InVoid, since the server has neither. That each set spends the level's ability points on its own, that a switch leaves the running casts, toggles, cooldowns and charges as they are and starts no cooldown, and that the new set's bar, tiers, points and AMPs follow the switch's answer are the server's own guesses.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "A PvP restriction and the Update Action Set cast never apply, so a save is never refused for either.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "A mount on a bar button: the client's own check allows no mount in the eight ability slots, so a save of one is refused with 18, and how the client keeps the buttons of slots 12 to 47 is not read, so nothing of them is saved. The Mount key and the collection window call a mount.",
    ),
    gap.Entry(
      area: "Ability builder",
      missing: "An alternate in the bar shows its icon and a press does nothing: the client's press finds the bag item by the shortcut's Spell4Base.",
    ),
  ]
}
