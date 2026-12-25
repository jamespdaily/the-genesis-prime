//// What the ability builder's save and the entry make of a gated ability: a class ability of level
//// 16 that is available only while its AMP is in the set's list
//// (`genesis_prime/character/ability/limited_action_set`, `genesis_prime/shared/spell/ability_book`).
//// Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.227` (`0x1403cdf50`): the ability's SpellLevel row holds the
////   player's AMP in the active set's list as its condition. The Spellslinger's row is SpellLevel
////   1101 (Spell4Base 23274, level 16), gated by EldanAugmentation 196 (category 3, tier 2, power
////   2, no required AMP).
//// - A tier 2 AMP of category 3 needs 11 power spent in its tiers 0 and 1 (`EldanAugmentationCategory`
////   3, `amp_spec`): the Spellslinger's 182 to 184 (tier 0, 1 each), 178 and 185 (tier 1, 4 each).
////   13 power in all, of the 42 the Spellslinger of level 50 holds.
//// - `lua.ActionSetLib.CodeEnumLimitedActionSetResult`: 18 for a slot or a tier change the book
////   does not offer, 43 for a held AMP the list leaves out.
//// - The server judges the ability available by the AMPs the save sends: a save that picks the
////   AMP may place the ability (a guess, the client makes no such check: `0x1407580e0`), and an
////   entry judges each set by the AMPs it stores.

import character/ability/limited_action_set_support as support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support

const spellslinger = 7

/// The Spellslinger's gated ability: Spell4Base of SpellLevel 1101.
const gated = 23_274

/// The AMP that gates it.
const gating_amp = 196

/// The AMPs a Spellslinger picks to hold 196: 11 power in category 3's tiers 0 and 1, then 196.
const chain = [178, 182, 183, 184, 185, 196]

/// The level at which all eight large slots are open and the Spellslinger holds the AMP power.
const level = 50

/// The class's own bar with the gated ability in slot 3.
fn gated_bar() -> List(Int) {
  list.index_map(support.own_bar(class_id: spellslinger), fn(id, slot) {
    case slot {
      3 -> gated
      _ -> id
    }
  })
}

/// The rows of set 0 that hold the gated bar.
fn gated_rows() -> List(store.ActionSlotRow) {
  support.rows_of(set: 0, ids: gated_bar())
}

/// The ids of the slots a saved set holds, slot 0 first, 0 for an empty slot.
fn slot_ids_of(
  saved saved: limited_action_set.Saved,
  set set: Int,
) -> List(Int) {
  limited_action_set.rows(saved:).slots
  |> list.filter(fn(row) { row.action_set == set })
  |> list.map(fn(row) {
    case row.spell4_base_id {
      Some(id) -> id
      None -> 0
    }
  })
}

pub fn a_bar_slot_may_hold_a_gated_ability_when_the_same_save_picks_its_amp_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let #(saved, effects) =
    support.taken(
      saved: limited_action_set.none(),
      level:,
      body: support.body_with(
        ids: gated_bar(),
        set: 0,
        tier_changes: [],
        amp_ids: chain,
      ),
    )
  assert support.the_action_set(frames: support.frames_of(effects:)).result == 1
    as "the save that picks 196 places the ability it gates"
  assert support.held_ids(tables:, saved:) == gated_bar()
    as "the gated ability is in slot 3"
  assert support.held_amp_ids(saved:, set: 0) == chain
  assert support.logs_of(effects:) == []
}

pub fn a_bar_slot_holding_a_gated_ability_is_refused_when_the_save_leaves_its_amp_out_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let #(saved, effects) =
    support.taken(
      saved: limited_action_set.none(),
      level:,
      body: support.body_with(
        ids: gated_bar(),
        set: 0,
        tier_changes: [],
        amp_ids: [],
      ),
    )
  assert support.the_action_set(frames: support.frames_of(effects:)).result
    == 18
    as "the ability is not in the book while 196 is not picked: BadSpellInActionSet"
  assert support.held_ids(tables:, saved:)
    == support.own_bar(class_id: spellslinger)
    as "the bar stays the class's own"
  assert cast_support.ids(frames: support.frames_of(effects:))
    == [0x019D, 0x01A3, 0x00B2]
  let assert [#(LogWarning, text)] = support.logs_of(effects:)
  assert string.contains(text, "AMP 196")
    as "the log names the AMP that unlocks the ability"
  assert string.contains(text, "slot 3")
  // A save that picks another AMP still leaves the ability locked.
  let #(_, effects) =
    support.taken(
      saved: limited_action_set.none(),
      level:,
      body: support.body_with(
        ids: gated_bar(),
        set: 0,
        tier_changes: [],
        amp_ids: [182, 183, 184],
      ),
    )
  assert support.the_action_set(frames: support.frames_of(effects:)).result
    == 18
    as "an AMP that does not unlock it leaves it out"
}

pub fn a_tier_change_of_a_gated_ability_whose_amp_is_not_held_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4Base 23274 holds a tier 5 row (Spell4 49054), open at level 25.
  let tier_change = fn(amp_ids) {
    support.taken(
      saved: limited_action_set.none(),
      level:,
      body: support.body_with(
        ids: support.own_bar(class_id: spellslinger),
        set: 0,
        tier_changes: [#(gated, 5)],
        amp_ids:,
      ),
    )
  }
  let #(saved, effects) = tier_change([])
  assert support.the_action_set(frames: support.frames_of(effects:)).result
    == 18
    as "the ability is not in the book, so it has no tier to change"
  assert limited_action_set.held_tiers(saved:, set: 0) == []
  let assert [#(LogWarning, text)] = support.logs_of(effects:)
  assert string.contains(text, "AMP 196")
    as "the log names the AMP that unlocks the ability"
  // The same change in a save that picks the AMP is accepted.
  let #(saved, effects) = tier_change(chain)
  assert support.the_action_set(frames: support.frames_of(effects:)).result == 1
  assert limited_action_set.held_tiers(saved:, set: 0)
    == [#(Spell4BaseId(gated), 5)]
}

pub fn stored_bars_at_entry_drop_a_gated_ability_whose_amp_is_not_stored_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let stored_in = fn(sets) {
    support.with_rows(
      slots: list.flat_map(sets, fn(set) {
        support.rows_of(set:, ids: gated_bar())
      }),
      tiers: list.map(sets, fn(set) { #(set, gated, 5) }),
      amps: list.flat_map(sets, fn(set) {
        case set {
          1 -> list.map(chain, fn(id) { #(set, id) })
          _ -> []
        }
      }),
    )
  }
  let saved =
    support.judged_with_rows(
      tables:,
      class_id: spellslinger,
      level:,
      rows: stored_in([0, 1]),
    ).saved
  assert slot_ids_of(saved:, set: 1) == gated_bar()
    as "set 1 stores the AMP, so it keeps the ability in slot 3"
  assert limited_action_set.held_tiers(saved:, set: 1)
    == [#(Spell4BaseId(gated), 5)]
    as "and its tier"
  assert slot_ids_of(saved:, set: 0) == support.own_bar(class_id: spellslinger)
    as "set 0 stores no AMP, so its slot 3 is empty"
  assert limited_action_set.held_tiers(saved:, set: 0) == []
    as "and the tier of the ability is dropped"
}

pub fn a_save_that_drops_a_held_amp_is_still_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let saved =
    support.judged_with_rows(
      tables:,
      class_id: spellslinger,
      level:,
      rows: support.with_rows(
        slots: gated_rows(),
        tiers: [],
        amps: list.map(chain, fn(id) { #(0, id) }),
      ),
    ).saved
  assert support.held_ids(tables:, saved:) == gated_bar()
    as "the player holds the gated ability in slot 3 with its AMP"
  let without = list.filter(chain, fn(id) { id != gating_amp })
  let #(after, effects) =
    support.taken(
      saved:,
      level:,
      body: support.body_with(
        ids: support.own_bar(class_id: spellslinger),
        set: 0,
        tier_changes: [],
        amp_ids: without,
      ),
    )
  assert support.the_action_set(frames: support.frames_of(effects:)).result
    == 43
    as "a held AMP leaves only by the paid reset"
  assert after == saved
  assert support.ids_of(bar: limited_action_set.bar_of(
      saved: after,
      set: limited_action_set.first_set(),
      class_bar: support.class_abilities_of(tables:, class_id: spellslinger),
    ))
    == gated_bar()
    as "the held bar keeps the gated ability"
  assert support.amp_lists_in(frames: support.frames_of(effects:))
    == [#(0, chain)]
    as "and the answer names the held list"
  // The bar that keeps the ability without its AMP is refused too.
  let #(after, effects) =
    support.taken(
      saved:,
      level:,
      body: support.body_with(
        ids: gated_bar(),
        set: 0,
        tier_changes: [],
        amp_ids: without,
      ),
    )
  assert support.the_action_set(frames: support.frames_of(effects:)).result != 1
  assert after == saved
}
