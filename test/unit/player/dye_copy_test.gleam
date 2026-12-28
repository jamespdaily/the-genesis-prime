//// The unit's copy of the account's dye entries (`copies.entering`, `copies.take` of
//// `ItemsChanged`, `unit_entry.start`). Expected values come from these places.
//// - `PrerequisiteDyeUnlocked` `0x1404a1790`: the client holds the account's entries where the
////   check runs, so a unit that decides a dye-gated spell holds its own copy of them.
//// - `copies.take`: a copy is applied only above the held revision of its kind; the unit
////   crashes at a stale one by design (`copy.applied`).
//// - `ItemsChanged` carries the entries as the character holds them whole, as it carries the
////   schematics.

import character/world_entry_support
import genesis_prime/shared/unit/copy
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/player/copies.{Applied}
import genesis_prime/unit/start.{UnitStart}
import gleam/set
import root/unit_take_support
import tools/owned_test

pub fn unit_applies_the_dye_entries_of_the_items_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = unit_take_support.entered().copies
  assert held.generic_unlocks == set.new()
    as "the unit starts holding none of the account's entries"
  let change =
    copy.ItemsChanged(
      items: held.items,
      answered: 0,
      schematics: held.schematics,
      generic_unlocks: set.from_list([101, 7]),
      looks: held.looks,
      collected: held.collected,
      offered: set.new(),
    )
  let assert Applied(copies:, change: applied, ..) =
    copies.take(copies: held, revision: 1, change:)
    as "revision 1 is above the held 0"
  assert copies.generic_unlocks == set.from_list([101, 7])
    as "the unit holds the entries the copy carries"
  let assert copy.ItemsChanged(generic_unlocks:, ..) = applied
    as "the copy is handed back to be written"
  assert generic_unlocks == set.from_list([101, 7])
    as "and the change the unit writes carries them too"
}

pub fn entering_unit_starts_with_the_accounts_entries_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, generic_unlocks: set.from_list([101, 63])),
      placement:,
      unit_settings: unit_take_support.the_unit_settings(),
    )
    as "the tables hold the level's rows"
  assert unit.copies.generic_unlocks == set.from_list([101, 63])
    as "the unit's copy begins with the entries the start carries"
}
