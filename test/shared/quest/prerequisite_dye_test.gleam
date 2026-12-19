//// Prerequisite type 245 (`genesis_prime/shared/quest/prerequisite`): whether the account has
//// unlocked a dye. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.245`, `PrerequisiteDyeUnlocked` `0x1404a1790`: a first
////   unit that is neither a player nor a ghost fails for every comparison; otherwise comparison
////   1 passes when the dye is held, 2 when it is not, any other fails; the value is not read.
//// - `IsDyeUnlocked` `0x1403c16e0`: the objectId is a DyeColorRamp id; a ramp with no row, or
////   with no unlock entry of type 1, is not held. A held entry passes only when the ramp's
////   prerequisiteId is 0 or that prerequisite passes, and the prerequisite is not evaluated
////   for a dye not held. The prerequisite is the client's own player's whatever unit is the
////   first.
//// - The client's rows (`gleam run -m tools/table_rows`, and `GenericUnlockEntry.txt`): ramp 357
////   is unlocked by entry 63 and names no prerequisite; ramp 362 by entry 24; ramp 2 by entry
////   101; ramp 355 (entry 98) names Prerequisite 39265 and ramp 371 (entry 84) names 39251,
////   each one type 270 condition of comparison 4; Prerequisite 39615 holds 245 (ramp 362) and
////   type 246 (Item2 74710), both comparison 2; Prerequisite 43976 holds type 270 (comparison 4,
////   value 480000), 246 (Item2 81289, comparison 2) and 245 (ramp 357, comparison 2).
//// - Marked guesses (2026-12-18): a ghost reads as a player, the server models no ghost; the
////   server has no character-scope unlock flag, so held means the account entry is held.

import genesis_prime/shared/column_reading
import genesis_prime/shared/quest/prerequisite.{Fails, NotRead, Passes}
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support as support
import tools/owned_test

/// Ramp 357, unlocked by GenericUnlockEntry 63, which names no prerequisite.
const ramp = 357

const entry = 63

/// The subject whose first unit is `unit` and whose checker holds exactly these entries.
fn holding(
  unit unit: prerequisite.FirstUnit,
  entries entries: List(Int),
) -> prerequisite.Subject {
  support.holding(held: [], second_unit: None)
  |> support.of_unit(unit:)
  |> support.unlocking(entries:)
}

/// The verdict of a type 245 condition on `ramp_id`.
fn dye_verdict(
  comparison comparison: Int,
  ramp_id ramp_id: Int,
  value value: Int,
  subject subject: prerequisite.Subject,
) -> prerequisite.Verdict {
  prerequisite.check(
    prerequisite: support.dye_single(condition: #(
      245,
      comparison,
      ramp_id,
      value,
    )),
    subject:,
  )
}

pub fn type_245_is_in_the_read_list_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.is_read(type_id: 245)
    as "the coverage measure counts type 245 as handled: the client's check is read in full (0x1404a1790)"
  assert prerequisite.prerequisite_type_reading(prerequisite_type: 245)
    == column_reading.Reads
    as "the plan reads a gate of type 245, so no question is open"
}

pub fn dye_comparison_2_not_held_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // Nothing held, and other entries held, are both not holding entry 63.
  list.each([[], [101, 24, 98, 84]], fn(entries) {
    assert dye_verdict(
        comparison: 2,
        ramp_id: ramp,
        value: 0,
        subject: holding(unit: prerequisite.TheChecker, entries:),
      )
      == Passes
      as "comparison 2 asks for the dye not held, and entry 63 is not among the entries"
  })
}

pub fn dye_comparison_2_held_fails_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([[entry], [101, entry, 24]], fn(entries) {
    assert dye_verdict(
        comparison: 2,
        ramp_id: ramp,
        value: 0,
        subject: holding(unit: prerequisite.TheChecker, entries:),
      )
      == Fails
      as "comparison 2 asks for the dye not held, and entry 63 is held"
  })
}

pub fn dye_comparison_1_is_the_inverse_test() -> Nil {
  use <- owned_test.run(5000)
  assert dye_verdict(
      comparison: 1,
      ramp_id: ramp,
      value: 0,
      subject: holding(unit: prerequisite.TheChecker, entries: [entry]),
    )
    == Passes
    as "comparison 1 passes when the dye is held"
  assert dye_verdict(
      comparison: 1,
      ramp_id: ramp,
      value: 0,
      subject: holding(unit: prerequisite.TheChecker, entries: [101]),
    )
    == Fails
    as "comparison 1 fails when the dye is not held"
}

pub fn dye_other_comparison_fails_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 3, 4, 5, 6, 7], fn(comparison) {
    list.each([[], [entry]], fn(entries) {
      assert dye_verdict(
          comparison:,
          ramp_id: ramp,
          value: 0,
          subject: holding(unit: prerequisite.TheChecker, entries:),
        )
        == Fails
        as {
          "comparison "
          <> int.to_string(comparison)
          <> " is neither 1 nor 2: the client returns 0 whether or not the dye is held"
        }
    })
  })
}

pub fn dye_non_player_first_unit_fails_both_comparisons_test() -> Nil {
  use <- owned_test.run(5000)
  // A creature (Creature2 73464) fails comparison 2 too, unlike the mount types: the client's
  // unit-type test returns 0 before it reads the comparison.
  let rows = [
    #(prerequisite.NonPlayer(creature2_id: 73_464), [], 1),
    #(prerequisite.NonPlayer(creature2_id: 73_464), [], 2),
    #(prerequisite.NonPlayer(creature2_id: 73_464), [entry], 1),
    #(prerequisite.NonPlayer(creature2_id: 73_464), [entry], 2),
    #(prerequisite.NonPlayer(creature2_id: 73_464), [entry], 3),
  ]
  list.each(rows, fn(row) {
    let #(unit, entries, comparison) = row
    assert dye_verdict(
        comparison:,
        ramp_id: ramp,
        value: 0,
        subject: holding(unit:, entries:),
      )
      == Fails
      as {
        "a first unit that is not a player fails comparison "
        <> int.to_string(comparison)
      }
  })
}

pub fn dye_other_player_reads_the_checkers_own_account_test() -> Nil {
  use <- owned_test.run(5000)
  // The client asks its own account whichever player the first unit is.
  let other = prerequisite.OtherPlayer
  assert dye_verdict(
      comparison: 1,
      ramp_id: ramp,
      value: 0,
      subject: holding(unit: other, entries: [entry]),
    )
    == Passes
    as "the checker's account holds the entry, so comparison 1 passes for another player"
  assert dye_verdict(
      comparison: 2,
      ramp_id: ramp,
      value: 0,
      subject: holding(unit: other, entries: [entry]),
    )
    == Fails
    as "and comparison 2 fails"
  assert dye_verdict(
      comparison: 2,
      ramp_id: ramp,
      value: 0,
      subject: holding(unit: other, entries: []),
    )
    == Passes
    as "the checker's account holds nothing, so comparison 2 passes for another player"
}

pub fn dye_unknown_unit_or_no_dye_data_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  let without_data =
    support.holding(held: [], second_unit: None)
    |> fn(subject) {
      prerequisite.Subject(
        ..subject,
        checker: option.Some(support.empty_checker()),
      )
    }
  let subjects = [
    #(
      "an unknown first unit",
      holding(unit: prerequisite.UnknownUnit, entries: [entry]),
    ),
    #("a subject with no checker", support.holding(held: [], second_unit: None)),
    #("a checker that holds no entries copy", without_data),
  ]
  list.each(subjects, fn(named) {
    let #(name, subject) = named
    list.each([1, 2], fn(comparison) {
      assert dye_verdict(comparison:, ramp_id: ramp, value: 0, subject:)
        == NotRead(245)
        as { name <> " gives no verdict for type 245" }
    })
  })
  // The same checker with its copy of the account's entries decides.
  assert dye_verdict(
      comparison: 2,
      ramp_id: ramp,
      value: 0,
      subject: holding(unit: prerequisite.TheChecker, entries: []),
    )
    == Passes
    as "a checker with the entries copy gives a verdict where the others give none"
}

pub fn dye_row_without_ramp_or_entry_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [support.row(id: 1, flags: 0, conditions: [#(245, 2, 357, 0)])]
  assert support.load_with_dyes(id: 1, rows:, ramps: [], entries: [])
    == Error(prerequisite.NoDyeColorRampRow(id: 357))
    as "a ramp with no DyeColorRamp row fails the load: the server does not treat it as not held"
  assert support.load_with_dyes(
      id: 1,
      rows:,
      ramps: support.planted_ramps(),
      entries: [],
    )
    == Error(prerequisite.NoDyeUnlockEntry(ramp_id: 357))
    as "a ramp with no unlock entry of type 1 fails the load"
  // Inside a nested prerequisite (type 11) the row still fails the whole load.
  let nested = [
    support.row(id: 1, flags: 0, conditions: [#(11, 1, 2, 0)]),
    support.row(id: 2, flags: 0, conditions: [#(245, 2, 357, 0)]),
  ]
  assert support.load_with_dyes(id: 1, rows: nested, ramps: [], entries: [])
    == Error(prerequisite.NoDyeColorRampRow(id: 357))
    as "a nested row's missing ramp fails the outer load"
  assert prerequisite.describe_load_error(error: prerequisite.NoDyeColorRampRow(
      id: 357,
    ))
    == "the table DyeColorRamp has no row 357"
    as "the sentence names the table and the row"
  assert prerequisite.describe_load_error(error: prerequisite.NoDyeUnlockEntry(
      ramp_id: 357,
    ))
    == "the table GenericUnlockEntry has no entry of type 1 for the DyeColorRamp 357"
    as "the sentence names the table and the ramp"
}

pub fn dye_value_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 1, 357, 63, 4_000_000], fn(value) {
    assert dye_verdict(
        comparison: 2,
        ramp_id: ramp,
        value:,
        subject: holding(unit: prerequisite.TheChecker, entries: []),
      )
      == Passes
      as { "value " <> int.to_string(value) <> " changes nothing: not held" }
    assert dye_verdict(
        comparison: 2,
        ramp_id: ramp,
        value:,
        subject: holding(unit: prerequisite.TheChecker, entries: [entry]),
      )
      == Fails
      as { "value " <> int.to_string(value) <> " changes nothing: held" }
  })
}

pub fn dye_ramp_prerequisite_gives_not_read_only_when_held_test() -> Nil {
  use <- owned_test.run(5000)
  // Ramp 355 (entry 98) names Prerequisite 39265, one type 270 condition the server does not
  // read; ramp 371 (entry 84) names 39251, the same.
  list.each([#(355, 98), #(371, 84)], fn(named) {
    let #(ramp_id, ramp_entry) = named
    let held = holding(unit: prerequisite.TheChecker, entries: [ramp_entry])
    let not_held = holding(unit: prerequisite.TheChecker, entries: [entry])
    list.each([1, 2], fn(comparison) {
      assert dye_verdict(comparison:, ramp_id:, value: 0, subject: held)
        == NotRead(270)
        as {
          "ramp "
          <> int.to_string(ramp_id)
          <> " held: its prerequisite is evaluated and type 270 gives no verdict"
        }
    })
    assert dye_verdict(comparison: 2, ramp_id:, value: 0, subject: not_held)
      == Passes
      as "not held: the prerequisite is not evaluated, so comparison 2 passes"
    assert dye_verdict(comparison: 1, ramp_id:, value: 0, subject: not_held)
      == Fails
      as "not held: comparison 1 fails"
  })
}

pub fn dye_ramp_prerequisite_not_evaluated_when_not_held_test() -> Nil {
  use <- owned_test.run(5000)
  // A ramp that names a prerequisite which passes (type 117, comparison 2: no public event is
  // active), and one that names a prerequisite which fails (type 117, comparison 1).
  let passing = support.row(id: 5, flags: 0, conditions: [#(117, 2, 0, 0)])
  let failing = support.row(id: 6, flags: 0, conditions: [#(117, 1, 0, 0)])
  let verdict = fn(ramp_prerequisite, entries, comparison) {
    let assert Ok(loaded) =
      support.load_with_dyes(
        id: 1,
        rows: [
          support.row(id: 1, flags: 0, conditions: [#(245, comparison, 357, 0)]),
          passing,
          failing,
        ],
        ramps: [support.ramp_row(id: 357, prerequisite_id: ramp_prerequisite)],
        entries: [#(357, entry)],
      )
      as "the planted rows load"
    prerequisite.check(
      prerequisite: loaded,
      subject: holding(unit: prerequisite.TheChecker, entries:),
    )
  }
  assert verdict(5, [entry], 1) == Passes
    as "held, and its prerequisite passes: the dye is held"
  assert verdict(5, [entry], 2) == Fails as "and comparison 2 fails"
  assert verdict(6, [entry], 1) == Fails
    as "held, and its prerequisite fails: the dye is not held (0x1403c16e0)"
  assert verdict(6, [entry], 2) == Passes as "and comparison 2 passes"
  assert verdict(6, [], 2) == Passes
    as "not held, and its prerequisite would fail: comparison 2 passes as for any dye not held"
  assert verdict(6, [], 1) == Fails as "and comparison 1 fails"
}

pub fn dye_with_type_246_fails_before_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 39615: 245 (ramp 362, comparison 2) and 246 (Item2 74710, comparison 2: the
  // item is not held).
  let rows = [
    support.row(id: 39_615, flags: 0, conditions: [
      #(245, 2, 362, 0),
      #(246, 2, 0, 74_710),
    ]),
  ]
  let assert Ok(loaded) =
    support.load_with_dyes(
      id: 39_615,
      rows:,
      ramps: support.planted_ramps(),
      entries: support.planted_dye_entries(),
    )
    as "Prerequisite 39615 loads"
  let with_item = fn(subject) {
    support.checked_by(
      subject:,
      items: [#(74_710, 0)],
      book: [],
      world_difficulty: 0,
    )
  }
  let bare = support.holding(held: [], second_unit: None)
  // No dye data: the 245 condition gives no verdict, and the item held fails the 246 condition.
  assert prerequisite.check(prerequisite: loaded, subject: with_item(bare))
    == Fails
    as "a failing condition decides before one with no verdict"
  assert prerequisite.check(prerequisite: loaded, subject: bare) == NotRead(245)
    as "with the item not held, 246 passes and the 245 condition gives no verdict"
  // With dye data, the row decides on both.
  assert prerequisite.check(
      prerequisite: loaded,
      subject: support.unlocking(subject: with_item(bare), entries: []),
    )
    == Fails
    as "the item is held: 246 comparison 2 fails"
  assert prerequisite.check(
      prerequisite: loaded,
      subject: support.unlocking(subject: bare, entries: []),
    )
    == Passes
    as "the dye (entry 24) and the item are both not held: both conditions pass"
  assert prerequisite.check(
      prerequisite: loaded,
      subject: support.unlocking(subject: bare, entries: [24]),
    )
    == Fails
    as "the dye (entry 24) is held: 245 comparison 2 fails"
}

pub fn dye_row_with_type_270_is_not_read_when_the_rest_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 43976: 270 (comparison 4, value 480000), 246 (Item2 81289, comparison 2) and
  // 245 (ramp 357, comparison 2). Type 270 is not read.
  let assert Ok(loaded) =
    support.load_with_dyes(
      id: 43_976,
      rows: [
        support.row(id: 43_976, flags: 0, conditions: [
          #(270, 4, 0, 480_000),
          #(246, 2, 0, 81_289),
          #(245, 2, 357, 0),
        ]),
      ],
      ramps: support.planted_ramps(),
      entries: support.planted_dye_entries(),
    )
    as "Prerequisite 43976 loads"
  let bare = support.holding(held: [], second_unit: None)
  assert prerequisite.check(
      prerequisite: loaded,
      subject: support.unlocking(subject: bare, entries: []),
    )
    == NotRead(270)
    as "the item and the dye are not held: both pass, and type 270 gives no verdict"
  assert prerequisite.check(
      prerequisite: loaded,
      subject: support.unlocking(subject: bare, entries: [63]),
    )
    == Fails
    as "the dye (entry 63) is held: 245 fails, which decides before type 270"
  assert prerequisite.check(
      prerequisite: loaded,
      subject: support.unlocking(
        subject: support.checked_by(
          subject: bare,
          items: [#(81_289, 0)],
          book: [],
          world_difficulty: 0,
        ),
        entries: [],
      ),
    )
    == Fails
    as "the item is held: 246 comparison 2 fails, which decides before type 270"
}
