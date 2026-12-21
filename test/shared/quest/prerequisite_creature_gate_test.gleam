//// Which target prerequisites a creature checks itself
//// (`prerequisite.checked_by_creature`, `genesis_prime/shared/spell/spell_plan` `StruckGate`).
//// Expected values come from these places.
//// - The creature holds the casts of every caster on it (its ledger, `stack_ledger.held`), so a
////   gate whose conditions read only that and the unit's own state (types 15, 59 and 129 beside
////   the own-state types) is checked there: `Prerequisite.prerequisiteTypeId.15`, `.59` and
////   `.129` read the casts held on the first unit.
//// - A condition the creature cannot read (143, 108, 47: world difficulty, position, the
////   checker's own state, `Prerequisite.prerequisiteTypeId.143`, `.108`, `.47`) leaves the
////   whole gate to the caster, since one verdict covers every condition.
//// - Type 11 nests another row, which is decided by its own conditions
////   (`Prerequisite.prerequisiteTypeId.11`, `0x1404a1ca0`).
//// - Type 102 (the effects held on the unit) is not in the ledger: the entry lists no effect.

import genesis_prime/shared/quest/prerequisite
import gleam/list
import shared/quest/prerequisite_support as support
import tools/owned_test

/// A prerequisite of one row of these conditions, id 1.
fn of_row(conditions conditions: List(#(Int, Int, Int, Int))) {
  support.loaded_with_arcs(
    id: 1,
    rows: [support.row(id: 1, flags: 0, conditions:)],
    arcs: [support.behind_arc()],
  )
}

pub fn a_gate_of_types_15_59_129_alone_is_checked_by_the_creature_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.checked_by_creature(
    prerequisite: of_row(conditions: [#(15, 1, 0, 41_886)]),
  )
    as "a type 15 gate is checked by the creature from its ledger"
  assert prerequisite.checked_by_creature(
    prerequisite: of_row(conditions: [#(59, 5, 41_886, 2)]),
  )
    as "a type 59 gate is"
  assert prerequisite.checked_by_creature(
    prerequisite: of_row(conditions: [#(129, 2, 313, 0)]),
  )
    as "a type 129 gate is"
  assert prerequisite.checked_by_creature(
    prerequisite: of_row(conditions: [#(15, 1, 0, 41_886), #(28, 1, 0, 0)]),
  )
    as "a type 15 gate with the unit's own fight state is"
  assert !prerequisite.checked_by_creature(
    prerequisite: of_row(conditions: [#(102, 1, 0, 1)]),
  )
    as "a gate on the effects held (type 102) is not: the ledger lists no effect"
}

pub fn a_gate_mixed_with_type_143_or_108_or_47_is_left_to_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.checked_by_creature(
    prerequisite: of_row(conditions: [#(15, 1, 0, 41_886)]),
  )
    as "the type 15 gate alone is the creature's"
  [#(143, 1, 0, 1), #(108, 1, 53, 0), #(47, 1, 0, 1)]
  |> list.each(fn(other) {
    assert !prerequisite.checked_by_creature(
      prerequisite: of_row(conditions: [#(15, 1, 0, 41_886), other]),
    )
      as "a type 15 gate mixed with a condition the creature cannot read stays with the caster"
    assert !prerequisite.checked_by_creature(
      prerequisite: of_row(conditions: [#(59, 5, 41_886, 2), other]),
    )
    assert !prerequisite.checked_by_creature(
      prerequisite: of_row(conditions: [#(129, 1, 313, 0), other]),
    )
  })
}

pub fn a_gate_nested_through_type_11_is_decided_by_its_nested_row_test() -> Nil {
  use <- owned_test.run(5000)
  let nesting = fn(nested: List(#(Int, Int, Int, Int))) {
    support.loaded_with_arcs(
      id: 1,
      rows: [
        support.row(id: 1, flags: 0, conditions: [#(11, 1, 2, 0)]),
        support.row(id: 2, flags: 0, conditions: nested),
      ],
      arcs: [support.behind_arc()],
    )
  }
  assert prerequisite.checked_by_creature(
    prerequisite: nesting([#(15, 1, 0, 41_886)]),
  )
    as "a row nested behind type 11 that reads only the ledger is the creature's"
  assert !prerequisite.checked_by_creature(
    prerequisite: nesting([#(15, 1, 0, 41_886), #(143, 1, 0, 1)]),
  )
    as "a nested row that holds a condition the creature cannot read leaves the whole gate to the caster"
}
