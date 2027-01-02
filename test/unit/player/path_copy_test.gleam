//// The unit's copy of the player's path: a spell whose CasterCast a path gates, and a creature
//// whose visibility a path gates, follow the path the unit was last told, with no relog. Expected
//// values come from these places.
//// - The client's Prerequisite type 52 (`Prerequisite.prerequisiteTypeId.52`, the path of the
////   player, comparison 1 equal): the rows 2965 (Soldier, 0), 2966 (Scientist, 2), 2967 (Explorer,
////   3) and 2968 (Settler, 1). The fixture tables hold these rows, and each test ends with the
////   client's own rows where the tables are on this machine.
//// - The client's Spell4 table: 25090 and 25093 have CasterCast 2965 and 45887 has 2966
////   (`gleam run -m tools/table_rows -- Spell4 25090`). A refused press writes the result 151
////   (`PrereqCasterCast`).
//// - The client's Creature2 table: 22934 has visibility 2967, 25545 has 2968, 28759 has 2966
////   and 30235 has 2965 (`gleam run -m tools/table_rows -- Creature2 22934`). A creature whose
////   visibility prerequisite fails for the player is hidden.
//// - The unit's rules: a copy above the held revision is applied and answered with `Applied`; the
////   hidden set is worked out again after the step (`unit_take.settled`) and told to the map once,
////   when it differs from the one held (`visibility_check.checked`).

import character/world_entry_support
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/unit/copy
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import root/unit_take_support
import shared/quest/prerequisite_support
import support/client_tables
import support/path_change_support as path_support
import tools/owned_test
import unitest

/// The results a press refuses with for the spell gated by the path 1 row and by the path 3 row.
fn verdicts(unit unit: unit_state.State) -> #(List(Int), List(Int)) {
  #(
    path_support.pressed_for(unit:, gate: path_support.gate_of(path: 1)),
    path_support.pressed_for(unit:, gate: path_support.gate_of(path: 3)),
  )
}

/// The unit's step at the end of an input, the one the host runs after each.
fn settled_by(
  unit unit: unit_state.State,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(List(Int))) {
  let #(settled, outs) =
    unit_take.settled(
      state: unit,
      unit_settings:,
      now: world_entry_support.now(),
    )
  #(settled, path_support.told_hidden(outs:))
}

/// The ids of the visibility prerequisites that hide the unit's player, in order.
fn hidden_of(unit unit: unit_state.State) -> List(Int) {
  list.sort(
    list.map(set.to_list(unit.hidden), fn(each) { each.prerequisite_id.value }),
    int.compare,
  )
}

/// The Prerequisite row of the client's table, loaded as the plan loads it.
fn client_gate(row row: Int) -> Prerequisite {
  let assert Ok(gate) =
    prerequisite_support.from_tables(tables: client_tables.shared(), row:)
    as "the client's table holds the row, and every row it nests"
  gate
}

pub fn a_spell_gated_by_a_path_follows_the_path_the_unit_was_last_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit_settings = unit_take_support.the_unit_settings()
  // The fixture character is an Explorer (3), so the unit starts on it.
  let unit = unit_take_support.entered()
  assert verdicts(unit:) == #([151], [])
  // Told the Settler path, the unit decides the press by it: the path 1 gate passes, the path 3
  // gate fails.
  let #(settler, outs) =
    path_support.told_path(unit:, unit_settings:, revision: 1, path: 1)
  assert path_support.applied_by(outs:) == [#(copy.PathKind, 1)]
  assert verdicts(unit: settler) == #([], [151])
  // Told the Explorer path again at the next revision, it decides by that.
  let #(explorer, outs) =
    path_support.told_path(unit: settler, unit_settings:, revision: 2, path: 3)
  assert path_support.applied_by(outs:) == [#(copy.PathKind, 2)]
  assert verdicts(unit: explorer) == #([151], [])
  // The client's own spells: each one's CasterCast is a path gate, which a unit told any path
  // passes when that is the gate's path and fails otherwise.
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(
    [#(25_090, 2965, 0), #(25_093, 2965, 0), #(45_887, 2966, 2)],
    fn(spell) {
      let #(spell_id, gate_id, gate_path) = spell
      let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell_id))
      assert spell4.prerequisite_id_caster_cast(row) == PrerequisiteId(gate_id)
      let gate = client_gate(row: gate_id)
      list.each([0, 1, 2, 3], fn(told) {
        let #(told_unit, _) =
          path_support.told_path(unit:, unit_settings:, revision: 1, path: told)
        let expected = case told == gate_path {
          True -> []
          False -> [151]
        }
        assert path_support.pressed_for(unit: told_unit, gate:) == expected
      })
    },
  )
}

pub fn a_creature_gated_by_a_path_appears_and_disappears_when_the_unit_is_told_a_new_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let unit_settings =
    UnitSettings(
      ..unit_take_support.the_unit_settings(),
      visibility: dict.from_list([
        #(unit.map.world_id, [
          visibility.of_no_unit(path_support.gate_of(path: 2)),
        ]),
      ]),
    )
  // On the Explorer path the unit is not a Scientist, so the creature is hidden, and told so once.
  let #(first, told) = settled_by(unit:, unit_settings:)
  assert hidden_of(unit: first) == [2966]
  assert told == [[2966]]
  // Told the Scientist path, the creature appears: the empty set is told.
  let #(scientist, _) =
    path_support.told_path(unit: first, unit_settings:, revision: 1, path: 2)
  let #(appeared, told) = settled_by(unit: scientist, unit_settings:)
  assert hidden_of(unit: appeared) == []
  assert told == [[]]
  // A step that changes nothing tells nothing.
  let #(again, told) = settled_by(unit: appeared, unit_settings:)
  assert hidden_of(unit: again) == []
  assert told == []
  // Told the Explorer path again, the creature is hidden again.
  let #(explorer, _) =
    path_support.told_path(unit: again, unit_settings:, revision: 2, path: 3)
  let #(hidden, told) = settled_by(unit: explorer, unit_settings:)
  assert hidden_of(unit: hidden) == [2966]
  assert told == [[2966]]
  // The client's own creatures: each one's visibility is a path gate, and a unit told any path
  // hides it unless that is the gate's path.
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(
    [
      #(22_934, 2967, 3),
      #(25_545, 2968, 1),
      #(28_759, 2966, 2),
      #(30_235, 2965, 0),
    ],
    fn(creature) {
      let #(creature_id, gate_id, gate_path) = creature
      let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature_id))
      assert creature2.prerequisite_id_visibility(row)
        == PrerequisiteId(gate_id)
      let real_unit_settings =
        UnitSettings(
          ..unit_settings,
          visibility: dict.from_list([
            #(unit.map.world_id, [
              visibility.of_no_unit(client_gate(row: gate_id)),
            ]),
          ]),
        )
      list.each([0, 1, 2, 3], fn(told) {
        let #(told_unit, _) =
          path_support.told_path(
            unit:,
            unit_settings: real_unit_settings,
            revision: 1,
            path: told,
          )
        let #(checked, _) =
          settled_by(unit: told_unit, unit_settings: real_unit_settings)
        let expected = case told == gate_path {
          True -> []
          False -> [gate_id]
        }
        assert hidden_of(unit: checked) == expected
      })
    },
  )
}
