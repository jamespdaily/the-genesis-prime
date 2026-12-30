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
//// - A creature holds its own health, which `Prerequisite.prerequisiteTypeId.40` reads as a
////   percentage (`0x1404a4d90`). The client's Prerequisite 13985 (comparison 6, value 30: at
////   most 30) and 13986 (comparison 3: above 30), the gates of Assassinate's two damage rows.

import genesis_prime/shared/quest/prerequisite.{
  CreatureFacts, Fails, Passes, Vital,
}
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

/// Types 86 and 87 read the unit's movement state flags (`Prerequisite.prerequisiteTypeId.86`,
/// `.87`). Prerequisite 12848 is "not in a jump", and 26484 nests it and 14409, the world
/// difficulty: the gate of Seismic Tremor's damage row (Spell4Effects 75900). 26536 is "not
/// under a cast", and type 108 a facing arc.
pub fn a_gate_of_the_movement_flags_alone_is_told_from_any_other_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("not in a jump", support.fixture_row(12_848), True),
      #("not in a jump, in a Normal world", support.fixture_row(26_484), True),
      #("moving", of_row(conditions: [#(87, 1, 0, 0)]), True),
      #("the world difficulty", support.fixture_row(14_409), False),
      #("not under a cast", support.fixture_row(26_536), False),
      #(
        "a jump and a facing arc",
        of_row(conditions: [#(86, 2, 0, 0), #(108, 1, 53, 0)]),
        False,
      ),
      #(
        "a jump and the unit's fight state",
        of_row(conditions: [#(86, 2, 0, 0), #(28, 1, 0, 0)]),
        False,
      ),
    ],
    fn(row) {
      let #(reason, prerequisite, alone) = row
      assert #(reason, prerequisite.asks_movement_alone(prerequisite:))
        == #(reason, alone)
    },
  )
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

pub fn a_struck_creatures_health_decides_a_type_40_gate_test() -> Nil {
  use <- owned_test.run(5000)
  let at_most_30 = support.fixture_row(row: 13_985)
  let above_30 = support.fixture_row(row: 13_986)
  assert prerequisite.checked_by_creature(prerequisite: at_most_30)
    && prerequisite.checked_by_creature(prerequisite: above_30)
    as "a struck creature checks both gates itself"
  list.each(
    [
      #(29.0, Passes, Fails),
      #(30.0, Passes, Fails),
      #(31.0, Fails, Passes),
    ],
    fn(row) {
      let #(health, low, high) = row
      let subject =
        prerequisite.of_creature(
          facts: CreatureFacts(
            ..support.creature_facts(),
            health: Vital(current: health, maximum: 100.0),
          ),
        )
      assert prerequisite.check(prerequisite: at_most_30, subject:) == low
        as "at most 30 percent of health"
      assert prerequisite.check(prerequisite: above_30, subject:) == high
        as "above 30 percent of health"
    },
  )
}
