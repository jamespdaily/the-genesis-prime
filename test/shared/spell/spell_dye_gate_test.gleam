//// The spells gated on a dye the account has not unlocked, pressed by a caster whose account holds
//// or lacks the dye (prerequisite type 245). Expected values come from these places:
//// - The client's rows (`gleam run -m tools/table_rows -- Spell4 46411 81617 82418`, `-- Prerequisite
////   31656 38137 38536`, `-- DyeColorRamp 2 355 371`): Spell4 46411 holds CasterCast Prerequisite
////   31656, one type 245 condition, comparison 2, objectId 2 (DyeColorRamp 2, unlocked by
////   GenericUnlockEntry 101). Spell4 81617 holds 38137 (ramp 371, entry 84) and Spell4 82418 holds
////   38536 (ramp 355, entry 98); those two ramps name a prerequisite of one type 270 condition.
//// - `PrerequisiteDyeUnlocked` `0x1404a1790`, `IsDyeUnlocked` `0x1403c16e0`: comparison 2 passes when
////   the dye is not held.
//// - `0x1403ace00`: a failed caster gate refuses the press with 151; a gate the server cannot
////   read is refused with 151 and one warning.

import genesis_prime/data/message/cast_result
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/spell4
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/prerequisite.{Checker}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/state as cast_state
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/client_tables
import tools/owned_test
import unit/cast/cast_support as support
import unitest

/// The caster whose account holds exactly these GenericUnlockEntry ids.
fn unlocking(entries entries: List(Int)) -> cast_state.Caster {
  let caster = support.caster()
  cast_state.Caster(
    ..caster,
    checker: Checker(
      ..caster.checker,
      generic_unlocks: Some(set.from_list(entries)),
    ),
  )
}

/// The press of the real spell's CasterCast, as the plan holds it, by this caster: its
/// refusals and the warnings the press writes.
fn pressed(
  spell4_id spell4_id: Int,
  caster caster: cast_state.Caster,
) -> #(List(Int), List(String)) {
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let assert Ok(planned) =
    spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: [])
    as { "Spell4 " <> int.to_string(spell4_id) <> " plans alone" }
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell: support.gated(
        caster_cast: planned.caster_cast,
        target_cast: None,
      )),
      state: cast_state.new(),
      caster:,
      bag: support.gated_bag_index,
      at: 1000,
    )
  #(
    support.refusal_results(effects:),
    list.filter_map(support.logs(effects:), fn(line) {
      case line.0 {
        LogWarning -> Ok(line.1)
        _ -> Error(Nil)
      }
    }),
  )
}

/// The caster gate's refusal: 151.
fn refused() -> List(Int) {
  [cast_result.to_value(cast_result.PrereqCasterCast)]
}

pub fn dye_spell_casts_when_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 46411: comparison 2 on ramp 2 (entry 101). An account that holds nothing, or other
  // entries, casts it.
  list.each([[], [63, 24, 98, 84]], fn(entries) {
    let #(refusals, warnings) =
      pressed(spell4_id: 46_411, caster: unlocking(entries:))
    assert refusals == []
      as "Spell4 46411 is cast by an account that has not unlocked dye 2"
    assert warnings == [] as "its gate reads whole, so no warning is written"
  })
}

pub fn dye_spell_refused_151_when_held_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(refusals, warnings) =
    pressed(spell4_id: 46_411, caster: unlocking(entries: [63, 101]))
  assert refusals == refused()
    as "Spell4 46411 is refused 151 for an account that has unlocked dye 2 (entry 101)"
  assert warnings == []
    as "the gate decides by its rule, not as a type the server cannot read"
}

pub fn dye_spells_with_ramp_prerequisite_warn_270_only_when_held_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 81617 (ramp 371, entry 84) and 82418 (ramp 355, entry 98): the ramp's own
  // prerequisite is one type 270 condition the server does not read, and the client evaluates it
  // only for a held dye.
  list.each([#(81_617, 84), #(82_418, 98)], fn(named) {
    let #(spell4_id, dye_entry) = named
    let #(refusals, warnings) =
      pressed(spell4_id:, caster: unlocking(entries: []))
    assert refusals == []
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is cast by an account that has not unlocked the dye"
      }
    assert warnings == []
      as "a dye not held leaves the ramp's prerequisite unevaluated, so no warning is written"
    let #(held, held_warnings) =
      pressed(spell4_id:, caster: unlocking(entries: [dye_entry]))
    assert held == refused()
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is refused 151 for an account that holds the dye: its ramp's prerequisite gives no verdict"
      }
    assert list.any(held_warnings, string.contains(_, "270"))
      as "and the warning names type 270"
  })
}

pub fn dye_gate_frees_218_spell4_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // 249 Prerequisite rows hold a type 245 condition; 220 Spell4 rows name one as their
  // CasterCast. Two of them name a ramp that carries a type 270 prerequisite; the other 218 read
  // whole.
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let dyed =
    prerequisite_table.all(tables)
    |> list.filter(fn(row) {
      row.prerequisite_type_id0 == 245
      || row.prerequisite_type_id1 == 245
      || row.prerequisite_type_id2 == 245
    })
    |> list.map(fn(row) { row.id })
  assert list.length(dyed) == 249
    as "249 Prerequisite rows hold a type 245 condition"
  let gated =
    spell4.all(tables)
    |> list.filter(fn(row) {
      list.contains(dyed, row.prerequisite_id_caster_cast)
    })
  assert list.length(gated) == 220
    as "220 Spell4 rows name one of them as their CasterCast"
  let unread =
    list.map(gated, fn(row) {
      let assert Ok(planned) =
        spell_plan.spell_alone(tables:, sources:, spell4_id: row.id, chain: [])
        as { "Spell4 " <> int.to_string(row.id) <> " plans alone" }
      let assert spell_plan.CastGate(prerequisite: gate) = planned.caster_cast
        as { "Spell4 " <> int.to_string(row.id) <> " has a CasterCast gate" }
      prerequisite.unread_types(prerequisite: gate)
    })
  assert list.count(unread, fn(types) { types == [] }) == 218
    as "218 of the 220 gates read whole"
  assert list.count(unread, fn(types) { types == [270] }) == 2
    as "the other two hold only type 270, behind the ramps 355 and 371"
}

/// Evidence: the `Prerequisite` load error for a ramp with no unlock entry names the
/// DyeColorRamp, never a row of GenericUnlockEntry with the ramp's number.
pub fn plan_error_for_a_dye_without_an_unlock_entry_names_the_ramp_test() -> Nil {
  use <- owned_test.run(5000)
  let sentence =
    spell_plan.describe(error: spell_plan.NoDyeUnlockEntry(ramp_id: 357))
  assert string.contains(sentence, "DyeColorRamp 357")
    as "the sentence names the ramp that has no entry"
  assert !string.contains(sentence, "no row 357")
    as "the sentence does not name a missing row 357 of the unlock table"
}
