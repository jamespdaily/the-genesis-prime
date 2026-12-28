//// What the plan makes of the prerequisite types behind the spells it refuses, over the
//// client's whole tables: each Spell4Effects row whose caster apply or target gate holds a type
//// the plan does not read names a record of the fact file (`Prerequisite.prerequisiteTypeId.N`)
//// and none is left unexplained. Each test reads the client's files and passes only where
//// they are on the machine.
//// - The rows: every Spell4Effects row through `spell_plan.read_row`, which counts a row under
////   its first error (`gleam run -m tools/table_rows -- Spell4Effects`).
//// - The types: `gleam run -m tools/table_rows -- PrerequisiteType` holds a row for each.
//// - Type 44 (`Prerequisite.prerequisiteTypeId.44`, `0x14049ee40`): a gate holds a TargetGroup
////   (`gleam run -m tools/table_rows -- TargetGroup`) the check walks for the first unit.
////   The server holds a unit's Creature2 id and, for the caster's own check, its current
////   faction, so a tree that tests only those is decided, and a tree that tests a creature
////   set, a UnitRace, a race or a class stays undecoded. The tests read each tree's kinds
////   straight from the table (types 1 and 2 the creature, 3 and 4 the faction, 5 to 9, 12
////   and 13 a value the server does not hold, 10 and 11 the groups the words name but the
////   group's own id), not through the server's own reading of it.
//// - The gates on types 27, 30, 76, 142, 167 and 295 (`Prerequisite.prerequisiteTypeId.N`,
////   `0x1404a2100`: the first five reach the stub slot `0x140001ba0`, which fails; 295 answers
////   from whether the check has a first unit): the server decodes them, so no gate on one is
////   refused and no Prerequisite row that holds one fails to load or reads as undecoded.

import genesis_prime/data/kind/target_group_kind
import genesis_prime/data/table/id.{
  type PrerequisiteId, Creature2Id, Faction2Id, PrerequisiteId,
  PrerequisiteTypeId, Spell4EffectsId, Spell4Id, TargetGroupId, UnitRaceId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/prerequisite_type
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell4_group_list
import genesis_prime/data/table/target_group as target_group_table
import genesis_prime/data/world/target_group.{Unit}
import genesis_prime/shared/column_reading
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan.{LeavesOut, OpenQuestion, Unbuilt}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import shared/quest/prerequisite_support
import support/client_tables
import support/database_support
import support/fact_file
import support/spell_tables
import support/whole_data
import tools/coverage/fact_record
import tools/coverage/measurement.{Handled, Measured}
import tools/coverage_support
import tools/owned_test
import unitest

/// The key of a type's record.
fn key_of(type_id type_id: Int) -> String {
  "Prerequisite.prerequisiteTypeId." <> int.to_string(type_id)
}

/// The errors of the client's rows that name a prerequisite type, in table order, read once
/// for the run: `ApplyPrerequisiteNotRead` and `TargetPrerequisiteReadsStruckUnit`.
fn prerequisite_refusals() -> List(spell_plan.PlanError) {
  database_support.once("prerequisite_refusals", fn() {
    spell_tables.rows_read_where(tables: client_tables.shared(), keep: fn(_) {
      True
    })
    |> list.filter_map(fn(found) {
      case found.1 {
        Error(spell_plan.ApplyPrerequisiteNotRead(..) as error)
        | Error(spell_plan.TargetPrerequisiteReadsStruckUnit(..) as error) ->
          Ok(error)
        _ -> Error(Nil)
      }
    })
  })
}

/// The type an apply refusal names, with the refusal.
fn apply_types() -> List(#(Int, spell_plan.PlanError)) {
  list.filter_map(prerequisite_refusals(), fn(error) {
    case error {
      spell_plan.ApplyPrerequisiteNotRead(prerequisite_type:, ..) ->
        Ok(#(prerequisite_type, error))
      _ -> Error(Nil)
    }
  })
}

/// The type a target refusal names.
fn target_types() -> List(Int) {
  list.filter_map(prerequisite_refusals(), fn(error) {
    case error {
      spell_plan.TargetPrerequisiteReadsStruckUnit(prerequisite_type:, ..) ->
        Ok(prerequisite_type)
      _ -> Error(Nil)
    }
  })
}

pub fn every_refused_apply_row_names_a_recorded_question_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let applied = apply_types()
  assert applied != [] as "the client's rows hold gates the plan refuses"
  list.each(applied, fn(found) {
    let #(type_id, error) = found
    let label = spell_plan.describe(error:)
    let refusal = spell_plan.refusal_of(error:)
    assert refusal.outcome == LeavesOut
      as { label <> ": the gate leaves the ability out" }
    case refusal.basis {
      OpenQuestion(question:) -> {
        assert question.fact == key_of(type_id:)
          as { label <> ": the question is in the type's own record" }
        coverage_support.assert_question_recorded(question:, label:)
      }
      Unbuilt -> {
        // The press and a sure record: nothing is open, the check is read and not built.
        assert prerequisite.is_read(type_id:)
          || fact_file.grade_of(record: key_of(type_id:))
          == Ok(Some(fact_record.Sure))
          as {
            label
            <> ": a type the server does not decode is unbuilt only with a sure record"
          }
      }
      other ->
        panic as {
          label
          <> ": the gate is neither a question nor unbuilt: "
          <> describe(other)
        }
    }
  })
}

pub fn every_refused_target_row_type_has_a_type_record_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let targeted = target_types()
  assert targeted != []
    as "the client's rows hold target gates the plan refuses"
  list.each(list.unique(targeted), fn(type_id) {
    assert coverage_support.has_record(
      facts: fact_file.records(),
      key: key_of(type_id:),
    )
      as {
        "prerequisite type "
        <> int.to_string(type_id)
        <> ": the fact file holds no record "
        <> key_of(type_id:)
      }
  })
}

pub fn every_type_behind_a_refused_gate_is_a_prerequisite_type_row_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let types =
    list.append(list.map(apply_types(), fn(found) { found.0 }), target_types())
    |> list.unique
  assert types != [] as "the client's rows hold gates the plan refuses"
  list.each(types, fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite_type.get(tables:, id: PrerequisiteTypeId(type_id))
      != Error(Nil)
      as { label <> ": the client's PrerequisiteType table holds no such row" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      != column_reading.Unexplained
      as { label <> ": a row of the client's table is explained by a record" }
  })
}

pub fn the_numbers_no_record_explains_hold_no_prerequisite_type_row_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  // The numbers `a_type_no_record_names_is_unexplained_test` calls unexplained.
  [0, 17, 296]
  |> list.each(fn(type_id) {
    assert prerequisite_type.get(tables:, id: PrerequisiteTypeId(type_id))
      == Error(Nil)
      as {
        "number "
        <> int.to_string(type_id)
        <> " is no row of the client's PrerequisiteType table"
      }
  })
}

/// The types the server decides without state: the five the client's stub slot fails (27, 30,
/// 76, 142, 167) and 295, whose answer is whether the check has a first unit.
const decided_types = [27, 30, 76, 142, 167, 295]

/// The stub types: those of `decided_types` whose condition fails whatever the unit.
const stub_types = [27, 30, 76, 142, 167]

/// The PrerequisiteTypes a gate column of a row leaves a plan or a press unable to check, in
/// the prerequisite it names and the rows that one nests. A column of 0 names none; a column
/// that names a row the table lacks, or one that does not load, panics with the row.
fn undecided_types(
  tables tables: table_store.Tables,
  column column: Int,
  label label: String,
) -> List(Int) {
  case
    spell_plan.column_of(id: column, lookups: prerequisite.lookups_of(tables:))
  {
    Ok(None) -> []
    Ok(Some(gate)) ->
      list.append(
        prerequisite.unread_types(prerequisite: gate),
        prerequisite.press_unread_types(prerequisite: gate),
      )
    Error(error) -> panic as { label <> ": " <> spell_plan.describe(error:) }
  }
}

pub fn no_refusal_of_a_spell_row_names_a_stub_type_or_295_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  // The rows the plan refuses: a Spell4Effects row's apply, target or press gate.
  let refused =
    list.append(list.map(apply_types(), fn(found) { found.0 }), target_types())
  assert refused != [] as "the client's rows hold gates the plan refuses"
  list.each(refused, fn(type_id) {
    assert !list.contains(decided_types, type_id)
      as {
        "a refused gate names type "
        <> int.to_string(type_id)
        <> ", which the server decides"
      }
  })
  // A row the plan refuses for another reason is counted under that one, so the columns
  // of every row are read here too: a Spell4 row's CasterCast, TargetCast and persistence
  // columns, and a Spell4Effects row's apply, persistence and suspend columns.
  let spell4_columns =
    list.flat_map(spell4.all(tables), fn(row) {
      let label = "Spell4 " <> int.to_string(row.id)
      [
        #(label <> " CasterCast", row.prerequisite_id_caster_cast),
        #(label <> " TargetCast", row.prerequisite_id_target_cast),
        #(label <> " CasterPersistence", row.prerequisite_id_caster_persistence),
        #(label <> " TargetPersistence", row.prerequisite_id_target_persistence),
      ]
    })
  let effect_columns =
    list.flat_map(spell4_effects.all(tables), fn(row) {
      let label = "Spell4Effects " <> int.to_string(row.id)
      [
        #(label <> " CasterApply", row.prerequisite_id_caster_apply),
        #(label <> " TargetApply", row.prerequisite_id_target_apply),
        #(label <> " CasterPersistence", row.prerequisite_id_caster_persistence),
        #(label <> " TargetPersistence", row.prerequisite_id_target_persistence),
        #(label <> " TargetSuspend", row.prerequisite_id_target_suspend),
      ]
    })
  list.each(list.append(spell4_columns, effect_columns), fn(column) {
    let #(label, id) = column
    let undecided = undecided_types(tables:, column: id, label:)
    assert list.filter(undecided, list.contains(decided_types, _)) == []
      as {
        label
        <> ": the gate names a type the server decides ("
        <> int.to_string(id)
        <> ") as one it does not read"
      }
  })
}

/// The rows that hold one of these types, or nest a row that does, however deep, in table
/// order.
fn holders_of(
  rows rows: List(prerequisite_table.Prerequisite),
  types types: List(Int),
) -> List(prerequisite_table.Prerequisite) {
  let direct =
    list.filter(rows, fn(row) {
      list.any(prerequisite.kept_conditions(row:), fn(condition) {
        list.contains(types, condition.0)
      })
    })
  let known = set.from_list(list.map(direct, fn(row) { row.id }))
  let all = nesting(rows:, known:)
  list.filter(rows, fn(row) { set.contains(all, row.id) })
}

/// `known` with every row that nests a row of it added, until no row is added.
fn nesting(
  rows rows: List(prerequisite_table.Prerequisite),
  known known: set.Set(Int),
) -> set.Set(Int) {
  let grown =
    list.fold(rows, known, fn(known, row) {
      case
        list.any(prerequisite.kept_conditions(row:), fn(condition) {
          condition.0 == prerequisite.nested_type
          && set.contains(known, condition.2)
        })
      {
        True -> set.insert(known, row.id)
        False -> known
      }
    })
  case set.size(grown) == set.size(known) {
    True -> known
    False -> nesting(rows:, known: grown)
  }
}

pub fn every_gate_on_a_stub_type_or_295_decodes_to_a_condition_its_row_names_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = prerequisite_table.all(tables)
  list.each(decided_types, fn(type_id) {
    assert list.any(rows, fn(row) {
      list.contains(prerequisite.condition_types(row:), type_id)
    })
      as {
        "the client's Prerequisite table holds a condition of type "
        <> int.to_string(type_id)
      }
  })
  let subject = prerequisite_support.holding(held: [], second_unit: None)
  list.each(holders_of(rows:, types: decided_types), fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    let gate = case
      prerequisite.load(
        id: PrerequisiteId(row.id),
        lookups: prerequisite.lookups_of(tables:),
      )
    {
      Ok(gate) -> gate
      Error(error) ->
        panic as { label <> ": " <> prerequisite.describe_load_error(error:) }
    }
    // A condition that decodes to `Unread` is listed by both. A row may hold other types the
    // server does not read (24027 holds 167 and 168), so only the six are looked for.
    assert list.filter(
        prerequisite.unread_types(prerequisite: gate),
        list.contains(decided_types, _),
      )
      == []
      as { label <> ": no condition of a decided type is left undecoded" }
    assert list.filter(
        prerequisite.press_unread_types(prerequisite: gate),
        list.contains(decided_types, _),
      )
      == []
      as { label <> ": a press can check every condition of a decided type" }
    // A row of one stub condition alone: a gating check fails (`Unread` would be `NotRead`)
    // and a visibility check is `NotRead` of the type (`NoCase` would fail).
    case prerequisite.condition_types(row:) {
      [type_id] ->
        case list.contains(stub_types, type_id) {
          True -> {
            assert prerequisite.check(prerequisite: gate, subject:)
              == prerequisite.Fails
              as {
                label
                <> ": a gate on type "
                <> int.to_string(type_id)
                <> " fails"
              }
            assert prerequisite.check_for_visibility(
                prerequisite: gate,
                subject:,
              )
              == prerequisite.NotRead(prerequisite_type: type_id)
              as {
                label
                <> ": a visibility check on type "
                <> int.to_string(type_id)
                <> " is not decided"
              }
          }
          False -> Nil
        }
      _ -> Nil
    }
  })
}

/// What a type 44 tree tests a unit with, by the kinds the table gives its groups.
type TreeReads {
  /// Creature ids alone (types 1 and 2), or nothing a unit can match.
  CreatureOnly
  /// The unit's current faction (types 3 and 4), with no value the server lacks.
  FactionToo
  /// A creature set, a UnitRace, a race or a class (types 5 to 9, 12 and 13): a value the
  /// server does not hold of the unit a gate is tested on.
  ValueNotHeld
}

fn tree_reads(kinds kinds: List(target_group_kind.Kind)) -> TreeReads {
  let not_held = fn(kind) {
    case kind {
      target_group_kind.BySet
      | target_group_kind.ByUnitRace
      | target_group_kind.NotUnitRace
      | target_group_kind.ByRace
      | target_group_kind.NotRace
      | target_group_kind.ByClass
      | target_group_kind.NotClass -> True
      target_group_kind.ByCreature
      | target_group_kind.NotCreature
      | target_group_kind.ByFaction
      | target_group_kind.NotFaction
      | target_group_kind.AllOf
      | target_group_kind.AnyOf
      | target_group_kind.Unread(_) -> False
    }
  }
  let faction = fn(kind) {
    kind == target_group_kind.ByFaction || kind == target_group_kind.NotFaction
  }
  case list.any(kinds, not_held), list.any(kinds, faction) {
    True, _ -> ValueNotHeld
    False, True -> FactionToo
    False, False -> CreatureOnly
  }
}

/// The kinds of the groups that test a unit under the TargetGroup `group`, read from the
/// table as the client's tester walks it: a group that names no sub-group gives its own kind,
/// a type 10 or 11 group those of the groups its non-zero words name but its own id. A group
/// already on the way, or one with no row, tests nothing.
fn tested_kinds(
  tables tables: table_store.Tables,
  group group: Int,
  seen seen: List(Int),
) -> List(target_group_kind.Kind) {
  case
    list.contains(seen, group),
    target_group_table.get(tables:, id: TargetGroupId(group))
  {
    False, Ok(row) -> {
      let kind = target_group_kind.of_row(row)
      case target_group_kind.names_sub_groups(kind) {
        False -> [kind]
        True ->
          [
            row.data0,
            row.data1,
            row.data2,
            row.data3,
            row.data4,
            row.data5,
            row.data6,
          ]
          |> list.filter(fn(word) { word != 0 && word != row.id })
          |> list.flat_map(fn(sub) {
            tested_kinds(tables:, group: sub, seen: [group, ..seen])
          })
      }
    }
    _, _ -> []
  }
}

/// The TargetGroup values of the type 44 conditions of the row and of the rows it nests (type
/// 11 names its row in the objectId), a row already on the way not read twice.
fn type_44_groups(
  rows rows: fn(PrerequisiteId) -> Result(prerequisite_table.Prerequisite, Nil),
  row row: prerequisite_table.Prerequisite,
  seen seen: List(Int),
) -> List(Int) {
  list.flat_map(prerequisite.kept_conditions(row:), fn(condition) {
    case condition.0 {
      44 -> [condition.3]
      type_id if type_id == prerequisite.nested_type ->
        case
          list.contains(seen, condition.2),
          rows(PrerequisiteId(condition.2))
        {
          False, Ok(nested) ->
            type_44_groups(rows:, row: nested, seen: [condition.2, ..seen])
          _, _ -> []
        }
      _ -> []
    }
  })
}

/// What each type 44 tree under the row tests, one entry for each condition.
fn reads_under(
  tables tables: table_store.Tables,
  row row: prerequisite_table.Prerequisite,
) -> List(TreeReads) {
  type_44_groups(rows: prerequisite.table_rows(tables:), row:, seen: [row.id])
  |> list.map(fn(group) {
    tree_reads(kinds: tested_kinds(tables:, group:, seen: []))
  })
}

pub fn every_prerequisite_that_holds_or_nests_type_44_loads_and_stays_unread_only_where_its_tree_reads_a_set_or_unit_race_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let lookups = prerequisite.lookups_of(tables:)
  let holders = holders_of(rows: prerequisite_table.all(tables), types: [44])
  assert holders != [] as "the client's Prerequisite table holds type 44"
  let every_reading =
    list.flat_map(holders, fn(row) {
      let label = "Prerequisite " <> int.to_string(row.id)
      let gate = case prerequisite.load(id: PrerequisiteId(row.id), lookups:) {
        Ok(gate) -> gate
        Error(error) ->
          panic as { label <> ": " <> prerequisite.describe_load_error(error:) }
      }
      let readings = reads_under(tables:, row:)
      assert list.contains(prerequisite.unread_types(prerequisite: gate), 44)
        == list.contains(readings, ValueNotHeld)
        as {
          label
          <> ": a type 44 condition is left undecoded exactly when its tree tests a creature set, UnitRace, race or class"
        }
      assert list.contains(
          prerequisite.unread_on_a_struck_unit(prerequisite: gate),
          44,
        )
        == list.contains(readings, FactionToo)
        as {
          label
          <> ": a type 44 condition needs the unit's own state exactly when its tree tests the faction and nothing the server lacks"
        }
      readings
    })
  assert list.contains(every_reading, CreatureOnly)
    as "the table holds a type 44 over creature groups"
  assert list.contains(every_reading, FactionToo)
    as "the table holds a type 44 over faction groups"
  assert list.contains(every_reading, ValueNotHeld)
    as "the table holds a type 44 over a creature set or a UnitRace"
}

pub fn a_creature_a_type_44_group_lists_passes_comparison_1_and_creature_0_never_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let lookups = prerequisite.lookups_of(tables:)
  // The rows of one type 44 condition over a tree that tests the creature id alone.
  let singles =
    list.filter_map(prerequisite_table.all(tables), fn(row) {
      case prerequisite.kept_conditions(row:) {
        [#(44, comparison, _, group)] ->
          case tree_reads(kinds: tested_kinds(tables:, group:, seen: [])) {
            CreatureOnly -> Ok(#(row, comparison, group))
            FactionToo | ValueNotHeld -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  assert singles != []
    as "the client's table holds a row of one type 44 over creature groups"
  let in_group = fn(group, creature) {
    target_group.contains(
      tables:,
      group:,
      unit: Unit(
        creature_id: Creature2Id(creature),
        faction_id: Faction2Id(0),
        unit_race_id: UnitRaceId(0),
        set_id: 0,
      ),
    )
  }
  // `0x14049ee40`: comparison 1 passes a member, 2 a non-member, any other fails.
  let expected = fn(comparison, member) {
    case comparison, member {
      1, True | 2, False -> prerequisite.Passes
      _, _ -> prerequisite.Fails
    }
  }
  let passes =
    list.flat_map(singles, fn(single) {
      let #(row, comparison, group) = single
      let label = "Prerequisite " <> int.to_string(row.id)
      let assert Ok(gate) =
        prerequisite.load(id: PrerequisiteId(row.id), lookups:)
        as { label <> " loads" }
      let verdict = fn(first) {
        prerequisite.check(
          prerequisite: gate,
          subject: prerequisite.Subject(
            ..prerequisite_support.holding(held: [], second_unit: None),
            first_unit: first,
          ),
        )
      }
      let named = target_group.listed_creatures(tables:, group:)
      list.each([1, ..named], fn(creature) {
        assert verdict(prerequisite.NonPlayer(creature2_id: creature))
          == expected(comparison, in_group(group, creature))
          as {
            label
            <> ": creature "
            <> int.to_string(creature)
            <> " is checked by its membership in group "
            <> int.to_string(group)
          }
      })
      assert verdict(prerequisite.TheChecker)
        == expected(comparison, in_group(group, 0))
        as { label <> ": a player is creature 0, a member only of a negation" }
      let names_creatures_only =
        list.all(tested_kinds(tables:, group:, seen: []), fn(kind) {
          kind == target_group_kind.ByCreature
        })
      assert !{ names_creatures_only && in_group(group, 0) }
        as {
          label
          <> ": creature 0 is no member of a group that only names creatures"
        }
      list.filter(named, fn(creature) {
        comparison == 1 && in_group(group, creature)
      })
    })
  assert passes != []
    as "a creature a type 1 group lists passes a comparison 1 gate on it"
}

pub fn no_refusal_names_type_44_except_for_a_gate_whose_tree_reads_a_set_or_unit_race_or_whose_struck_unit_needs_a_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = prerequisite.table_rows(tables:)
  // What the trees under the gates of the Spell4Effects row, the caster's and the target's.
  let readings_of = fn(effect_id) {
    let assert Ok(effect) =
      spell4_effects.get(tables:, id: Spell4EffectsId(effect_id))
      as { "Spell4Effects " <> int.to_string(effect_id) <> " has a row" }
    list.flat_map(
      [effect.prerequisite_id_caster_apply, effect.prerequisite_id_target_apply],
      fn(column) {
        case rows(PrerequisiteId(column)) {
          Ok(row) -> reads_under(tables:, row:)
          Error(Nil) -> []
        }
      },
    )
  }
  let by_value_not_held =
    list.filter_map(prerequisite_refusals(), fn(error) {
      case error {
        spell_plan.ApplyPrerequisiteNotRead(
          effect_id:,
          prerequisite_type: 44,
          ..,
        ) -> {
          assert list.contains(readings_of(effect_id), ValueNotHeld)
            as {
              "Spell4Effects "
              <> int.to_string(effect_id)
              <> ": refused for type 44, but no tree under its gates tests a creature set, UnitRace, race or class"
            }
          Ok(effect_id)
        }
        spell_plan.TargetPrerequisiteReadsStruckUnit(
          effect_id:,
          prerequisite_type: 44,
          ..,
        ) -> {
          assert list.contains(readings_of(effect_id), FactionToo)
            as {
              "Spell4Effects "
              <> int.to_string(effect_id)
              <> ": refused for the state of a struck unit by type 44, but no tree under its gates tests a faction"
            }
          Error(Nil)
        }
        _ -> Error(Nil)
      }
    })
  assert by_value_not_held != []
    as "the rows behind a creature-set TargetGroup are still refused"
}

/// Whether `measured` stands in the relation the comparison code names to `value`
/// (`0x1404a2090`: 1 equal, 2 not equal, 3 greater, 4 at least, 5 less, 6 at most; any other
/// fails), written out here from the client's code, not through the server's own relation.
fn comparison_holds(
  comparison comparison: Int,
  measured measured: Int,
  value value: Int,
) -> Bool {
  case comparison {
    1 -> measured == value
    2 -> measured != value
    3 -> measured > value
    4 -> measured >= value
    5 -> measured < value
    6 -> measured <= value
    _ -> False
  }
}

/// The type 177 conditions the client's Prerequisite table holds: the unit's true level
/// (`Prerequisite.prerequisiteTypeId.177`, `0x1404a2100` case 0xb1).
pub fn every_true_level_condition_in_the_table_is_read_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = prerequisite_table.all(tables)
  let holders =
    list.filter(rows, fn(row) {
      list.contains(prerequisite.condition_types(row:), 177)
    })
  let conditions =
    list.flat_map(holders, fn(row) {
      list.filter(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 177
      })
    })
  assert list.length(conditions) == 220
    as "the client's Prerequisite table holds 220 conditions of type 177"
  let single_condition_rows =
    list.map(holders, fn(row) {
      let label = "Prerequisite " <> int.to_string(row.id)
      let assert Ok(gate) =
        prerequisite_support.from_tables(tables:, row: row.id)
        as { label <> " loads" }
      assert !list.contains(prerequisite.unread_types(prerequisite: gate), 177)
        as { label <> ": no condition of type 177 is left undecoded" }
      assert !list.contains(
        prerequisite.press_unread_types(prerequisite: gate),
        177,
      )
        as { label <> ": a press can check every condition of type 177" }
      // A row of that one condition alone is decided by the true level the player holds.
      case row.flags, prerequisite.kept_conditions(row:) {
        0, [#(177, comparison, _, value)] -> {
          list.each([1, 20, 29, 30, 31, 100], fn(true_level) {
            let subject = prerequisite_support.player_at(level: 77, true_level:)
            let expected = case
              comparison_holds(comparison:, measured: true_level, value:)
            {
              True -> prerequisite.Passes
              False -> prerequisite.Fails
            }
            assert prerequisite.check(prerequisite: gate, subject:) == expected
              as {
                label
                <> " at true level "
                <> int.to_string(true_level)
                <> ": comparison "
                <> int.to_string(comparison)
                <> " against "
                <> int.to_string(value)
              }
          })
          True
        }
        _, _ -> False
      }
    })
  assert list.count(single_condition_rows, fn(checked) { checked }) == 138
    as "138 rows hold one condition of type 177 alone with flags 0, each decided by the true level"
  let assert Measured(types:, ..) = coverage_support.measured("Prerequisites")
    as "the Prerequisites engine's source is a table"
  let assert Ok(line) = list.find(types, fn(line) { line.type_number == 177 })
    as "type 177 is in use"
  assert line.status == Handled
    as "the coverage measure counts type 177 handled, with no unread row"
}

/// The type 12 conditions the client's Prerequisite table holds: the unit's death state
/// (`Prerequisite.prerequisiteTypeId.12`, `0x1404a2100` case 12, `0x14049c800`).
pub fn every_death_state_condition_in_the_table_is_read_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = prerequisite_table.all(tables)
  let holders =
    list.filter(rows, fn(row) {
      list.contains(prerequisite.condition_types(row:), 12)
    })
  let conditions =
    list.flat_map(holders, fn(row) {
      list.filter(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 12
      })
    })
  assert list.length(conditions) == 168
    as "the client's Prerequisite table holds 168 conditions of type 12"
  assert list.length(holders) == 168
    as "in 168 rows, one condition of type 12 in each"
  let single_condition_rows =
    list.map(holders, fn(row) {
      let label = "Prerequisite " <> int.to_string(row.id)
      let assert Ok(gate) =
        prerequisite_support.from_tables(tables:, row: row.id)
        as { label <> " loads" }
      assert !list.contains(prerequisite.unread_types(prerequisite: gate), 12)
        as { label <> ": no condition of type 12 is left undecoded" }
      assert !list.contains(
        prerequisite.press_unread_types(prerequisite: gate),
        12,
      )
        as { label <> ": a press can check every condition of type 12" }
      // A row of that one condition alone is decided by the death state the unit holds.
      case row.flags, prerequisite.kept_conditions(row:) {
        0, [#(12, comparison, _, value)] -> {
          list.each([False, True], fn(dead) {
            decided_by_the_flag(gate:, label:, comparison:, value:, dead:)
          })
          True
        }
        _, _ -> False
      }
    })
  assert list.count(single_condition_rows, fn(checked) { checked }) > 0
    as "some rows hold one condition of type 12 alone with flags 0, each decided by the flag"
  let assert Measured(types:, ..) = coverage_support.measured("Prerequisites")
    as "the Prerequisites engine's source is a table"
  let assert Ok(line) = list.find(types, fn(line) { line.type_number == 12 })
    as "type 12 is in use"
  assert line.status == Handled
    as "the coverage measure counts type 12 handled, with no unread row"
}

/// The type 56 and 77 conditions the client's Prerequisite table holds: whether entry `value`
/// of the unit's 28-entry crowd-control table is set, and whether any entry is set
/// (`Prerequisite.prerequisiteTypeId.56` and `.77`, `0x1404a2100` cases 56 and 77).
pub fn every_cc_state_condition_in_the_table_is_read_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = prerequisite_table.all(tables)
  list.each([#(56, 124, 81), #(77, 9, 9)], fn(counted) {
    let #(type_number, condition_count, row_count) = counted
    let name = "type " <> int.to_string(type_number)
    let holders =
      list.filter(rows, fn(row) {
        list.contains(prerequisite.condition_types(row:), type_number)
      })
    let conditions =
      list.flat_map(holders, fn(row) {
        list.filter(prerequisite.kept_conditions(row:), fn(condition) {
          condition.0 == type_number
        })
      })
    assert list.length(conditions) == condition_count
      as { "the client's Prerequisite table holds the conditions of " <> name }
    assert list.length(holders) == row_count
      as { "the conditions of " <> name <> " sit in this many rows" }
    let single_condition_rows =
      list.map(holders, fn(row) {
        let label = "Prerequisite " <> int.to_string(row.id)
        let assert Ok(gate) =
          prerequisite_support.from_tables(tables:, row: row.id)
          as { label <> " loads" }
        assert !list.contains(
          prerequisite.unread_types(prerequisite: gate),
          type_number,
        )
          as { label <> ": no condition of " <> name <> " is left undecoded" }
        assert !list.contains(
          prerequisite.press_unread_types(prerequisite: gate),
          type_number,
        )
          as { label <> ": a press can check every condition of " <> name }
        // A row of that one condition alone is decided by the states the unit holds.
        case row.flags, prerequisite.kept_conditions(row:) {
          0, [#(found, comparison, _, value)] if found == type_number -> {
            case type_number {
              56 -> {
                assert value < 28
                  as { label <> ": a value of 56 in the table is below 28" }
              }
              _ -> Nil
            }
            list.each([[], [value], [0, 5, 27]], fn(held) {
              decided_by_the_states(
                gate:,
                label:,
                type_number:,
                comparison:,
                value:,
                held:,
              )
            })
            True
          }
          _, _ -> False
        }
      })
    assert list.count(single_condition_rows, fn(checked) { checked }) > 0
      as {
        "some rows hold one condition of "
        <> name
        <> " alone with flags 0, each decided by the states"
      }
    let assert Measured(types:, ..) = coverage_support.measured("Prerequisites")
      as "the Prerequisites engine's source is a table"
    let assert Ok(line) =
      list.find(types, fn(line) { line.type_number == type_number })
      as { name <> " is in use" }
    assert line.status == Handled
      as {
        "the coverage measure counts " <> name <> " handled, with no unread row"
      }
  })
}

/// The type 86 and 87 conditions the client's Prerequisite table holds: whether bit 0x40 (jump)
/// and bit 0x2 (move asked) of the first unit's state flags word are set
/// (`Prerequisite.prerequisiteTypeId.86` and `.87`, `0x1404a2100` cases 86 and 87).
pub fn prerequisite_86_and_87_decode_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows = prerequisite_table.all(tables)
  // #(type, bit, conditions, rows, conditions of comparison 1, conditions of comparison 2)
  list.each(
    [#(86, 0x40, 22, 22, 11, 11), #(87, 0x2, 26, 26, 18, 8)],
    fn(counted) {
      let #(type_number, bit, condition_count, row_count, found, not_found) =
        counted
      let name = "type " <> int.to_string(type_number)
      let holders =
        list.filter(rows, fn(row) {
          list.contains(prerequisite.condition_types(row:), type_number)
        })
      let conditions =
        list.flat_map(holders, fn(row) {
          list.filter(prerequisite.kept_conditions(row:), fn(condition) {
            condition.0 == type_number
          })
        })
      assert list.length(conditions) == condition_count
        as {
          "the client's Prerequisite table holds the conditions of " <> name
        }
      assert list.length(holders) == row_count
        as { "the conditions of " <> name <> " sit in this many rows" }
      assert list.count(conditions, fn(condition) { condition.1 == 1 }) == found
        as { name <> ": comparison 1 conditions" }
      assert list.count(conditions, fn(condition) { condition.1 == 2 })
        == not_found
        as { name <> ": comparison 2 conditions" }
      let single_condition_rows =
        list.map(holders, fn(row) {
          let label = "Prerequisite " <> int.to_string(row.id)
          let assert Ok(gate) =
            prerequisite_support.from_tables(tables:, row: row.id)
            as { label <> " loads" }
          assert !list.contains(
            prerequisite.unread_types(prerequisite: gate),
            type_number,
          )
            as { label <> ": no condition of " <> name <> " is left undecoded" }
          assert !list.contains(
            prerequisite.press_unread_types(prerequisite: gate),
            type_number,
          )
            as { label <> ": a press can check every condition of " <> name }
          // A row of that one condition alone is decided by the word the unit holds.
          case row.flags, prerequisite.kept_conditions(row:) {
            0, [#(found, comparison, _, _)] if found == type_number -> {
              list.each([0, bit, 0x3ffff, 0x3ffff - bit], fn(word) {
                let subject =
                  prerequisite.with_state_flags(
                    subject: prerequisite_support.holding(
                      held: [],
                      second_unit: None,
                    ),
                    state_flags: word,
                  )
                let set = int.bitwise_and(word, bit) != 0
                let expected = case comparison {
                  1 -> set
                  2 -> !set
                  _ -> False
                }
                assert prerequisite.check(prerequisite: gate, subject:)
                  == case expected {
                    True -> prerequisite.Passes
                    False -> prerequisite.Fails
                  }
                  as {
                    label
                    <> " for the word "
                    <> int.to_string(word)
                    <> ": comparison "
                    <> int.to_string(comparison)
                  }
              })
              True
            }
            _, _ -> False
          }
        })
      assert list.count(single_condition_rows, fn(checked) { checked }) > 0
        as {
          "some rows hold one condition of "
          <> name
          <> " alone with flags 0, each decided by the word"
        }
      let assert Measured(types:, ..) =
        coverage_support.measured("Prerequisites")
        as "the Prerequisites engine's source is a table"
      let assert Ok(line) =
        list.find(types, fn(line) { line.type_number == type_number })
        as { name <> " is in use" }
      assert line.status == Handled
        as {
          "the coverage measure counts "
          <> name
          <> " handled, with no unread row"
        }
    },
  )
}

/// The verdict of a gate of one condition of type 56 or 77 for a unit that holds these state
/// numbers: for type 56 whether entry `value` is held, for type 77 whether any is, by
/// comparison 1 (set) or 2 (not set), any other failing.
fn decided_by_the_states(
  gate gate: prerequisite.Prerequisite,
  label label: String,
  type_number type_number: Int,
  comparison comparison: Int,
  value value: Int,
  held held: List(Int),
) -> Nil {
  let subject =
    prerequisite.with_cc_states(
      subject: prerequisite_support.holding(held: [], second_unit: None),
      cc_states: held,
    )
  let set = case type_number {
    56 -> list.contains(held, value)
    _ -> held != []
  }
  let expected = case comparison {
    1 -> set
    2 -> !set
    _ -> False
  }
  assert prerequisite.check(prerequisite: gate, subject:)
    == case expected {
      True -> prerequisite.Passes
      False -> prerequisite.Fails
    }
    as {
      label
      <> " for the states "
      <> string.inspect(held)
      <> ": comparison "
      <> int.to_string(comparison)
      <> " against "
      <> int.to_string(value)
    }
}

/// The verdict of a gate of one type 12 condition for a unit that is `dead` or alive: the
/// flag against the value by comparison 1 (equal) or 2 (differs), any other failing.
fn decided_by_the_flag(
  gate gate: prerequisite.Prerequisite,
  label label: String,
  comparison comparison: Int,
  value value: Int,
  dead dead: Bool,
) -> Nil {
  let subject =
    prerequisite.Subject(
      ..prerequisite_support.holding(held: [], second_unit: None),
      dead: Some(dead),
    )
  let flag = case dead {
    True -> 1
    False -> 0
  }
  let expected = case comparison {
    1 -> flag == value
    2 -> flag != value
    _ -> False
  }
  assert prerequisite.check(prerequisite: gate, subject:)
    == case expected {
      True -> prerequisite.Passes
      False -> prerequisite.Fails
    }
    as {
      label
      <> " for a flag of "
      <> int.to_string(flag)
      <> ": comparison "
      <> int.to_string(comparison)
      <> " against "
      <> int.to_string(value)
    }
}

fn describe(basis basis: spell_plan.Basis) -> String {
  case basis {
    spell_plan.Unexplained(fact:) -> "unexplained " <> fact
    spell_plan.Structure -> "structure"
    spell_plan.Unbuilt -> "unbuilt"
    spell_plan.OpenQuestion(question:) -> "question " <> question.fact
  }
}

// ---- the types the creature answers from its ledger of casts ----
//
// Types 15, 59 and 129 read the casts held on the unit a gate is tested on
// (`Prerequisite.prerequisiteTypeId.15`, `.59` and `.129`, `0x1404a4ec0`, `0x1404a4f60`,
// `0x140561d80`). A creature the strike names answers them from its ledger of the casts of
// players; a row refused for them is one whose unit holds no such ledger (the primary target of
// a press or a player a heal reaches: targetFlags 2, 3, 6 and 7 name the primary target) or
// whose gate also reads something the creature does not hold (`prerequisite.checked_by_creature`).

/// The types of the casts held on a unit that the creature answers from its ledger.
const ledger_types = [15, 59, 129]

/// The Spell4Effects rows the plan refuses for a gate that reads the casts held on the struck
/// unit, with the type the refusal names, in table order.
fn ledger_refusals() -> List(#(spell4_effects.Spell4Effects, Int)) {
  let tables = client_tables.shared()
  list.filter_map(prerequisite_refusals(), fn(error) {
    case error {
      spell_plan.TargetPrerequisiteReadsStruckUnit(
        effect_id:,
        prerequisite_type:,
        ..,
      ) ->
        case list.contains(ledger_types, prerequisite_type) {
          True -> {
            let assert Ok(row) =
              spell4_effects.get(tables:, id: Spell4EffectsId(effect_id))
              as "the refusal names a Spell4Effects row"
            Ok(#(row, prerequisite_type))
          }
          False -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The target apply gate of an effect row, as the client keeps it.
fn target_gate_of(
  tables tables: table_store.Tables,
  effect effect: spell4_effects.Spell4Effects,
) -> prerequisite.Prerequisite {
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(effect.prerequisite_id_target_apply),
      lookups: prerequisite.lookups_of(tables:),
    )
    as {
      "Spell4Effects "
      <> int.to_string(effect.id)
      <> " holds a target apply gate the tables load"
    }
  gate
}

/// Whether the row names the primary target (targetFlags 2, 3, 6 and 7, the aim codes the
/// client reads) as a unit it reaches.
fn reaches_the_primary_target(
  effect effect: spell4_effects.Spell4Effects,
) -> Bool {
  list.contains([2, 3, 6, 7], effect.target_flags)
}

pub fn the_refused_rows_of_types_15_59_129_are_the_rows_the_ledger_cannot_settle_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let refused = ledger_refusals()
  assert list.length(refused) == 297
    as "of the 478 rows the plan refused for these types, 297 stay refused, 4 of them FacilityModification rows (a count of rows of the client's tables)"
  let #(checkable, other) =
    list.partition(refused, fn(found) {
      prerequisite.checked_by_creature(prerequisite: target_gate_of(
        tables:,
        effect: found.0,
      ))
    })
  assert list.length(checkable) == 103
    as "103 hold a gate the creature could check from its ledger, and all of them reach the primary target of a press, which no strike names"
  assert list.all(checkable, fn(found) { reaches_the_primary_target(found.0) })
    as "a refused row whose gate the creature could check names the primary target"
  let with_type = fn(kind) {
    list.count(other, fn(found) {
      list.contains(
        prerequisite.condition_types(row: target_row(tables:, effect: found.0)),
        kind,
      )
    })
  }
  assert list.length(other) == 194
    as {
      "194 hold a gate that also reads what the creature does not hold, so the caster is the only one left to check them; type 143 in "
      <> int.to_string(with_type(143))
      <> ", type 108 in "
      <> int.to_string(with_type(108))
    }
}

pub fn every_remaining_refusal_names_a_gap_in_the_gap_list_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.tag("gaps")
  use <- unitest.guard(client_tables.present())
  let refused = ledger_refusals()
  assert refused != []
    as "the client's rows hold gates the ledger cannot settle"
  list.each(refused, fn(found) {
    let #(effect, prerequisite_type) = found
    let label = "Spell4Effects " <> int.to_string(effect.id)
    let error =
      spell_plan.TargetPrerequisiteReadsStruckUnit(
        spell4_id: effect.spell_id,
        effect_id: effect.id,
        prerequisite_type:,
      )
    assert string.contains(
      spell_plan.describe(error:),
      "a unit no strike names or its gate reads more",
    )
      as {
        label
        <> ": the refusal says which unit it cannot reach or what else the gate reads"
      }
    let refusal = spell_plan.refusal_of(error:)
    assert refusal.outcome == LeavesOut
      as { label <> ": the gate leaves the ability out" }
  })
  assert list.any(prerequisite.gaps(), fn(entry) {
    entry.area == "Prerequisites"
    && string.contains(entry.missing, "types 15, 59 and 129")
    && string.contains(entry.missing, "primary target of a press")
    && string.contains(entry.missing, "ledger")
  })
    as "the gap list names the rows the ledger cannot settle, with the ledger"
}

pub fn no_row_with_a_settled_type_is_refused_for_that_type_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Each refused row is either one aimed at the primary target or one whose gate the creature
  // cannot check whole, so a row that holds only these types and reaches only struck units is
  // never among them; and a row of that shape the client holds is not refused.
  let refused_ids =
    list.map(ledger_refusals(), fn(found) { found.0.id }) |> set.from_list
  let alone =
    list.filter(spell4_effects.all(tables), fn(effect) {
      effect.prerequisite_id_target_apply != 0
      && !reaches_the_primary_target(effect:)
      && {
        let kinds =
          prerequisite.condition_types(row: target_row(tables:, effect:))
        kinds != [] && list.all(kinds, list.contains(ledger_types, _))
      }
    })
  assert alone != []
    as "the client's rows hold a gate of these types alone on a row aimed at struck units"
  list.each(alone, fn(effect) {
    assert !set.contains(refused_ids, effect.id)
      as {
        "Spell4Effects "
        <> int.to_string(effect.id)
        <> ": its gate holds only types the creature answers and it reaches only struck units, so the plan does not refuse it for them"
      }
  })
}

/// The Prerequisite row behind an effect row's target apply gate.
fn target_row(
  tables tables: table_store.Tables,
  effect effect: spell4_effects.Spell4Effects,
) -> prerequisite_table.Prerequisite {
  let assert Ok(row) =
    prerequisite_table.get(
      tables:,
      id: PrerequisiteId(effect.prerequisite_id_target_apply),
    )
    as "the effect row's target apply gate is a Prerequisite row"
  row
}

pub fn every_type_15_59_129_gate_that_names_a_spell_names_a_row_of_spell4_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let groups =
    spell4_group_list.all(tables)
    |> list.flat_map(spell_plan.group_ids_of)
    |> set.from_list
  // The gates the creature answers: a row aimed at struck units whose gate holds these types
  // alone. The client's tables name some spells and groups no row holds (Prerequisite 18672's
  // second condition names Spell4 44746, which Spell4 lacks): no cast of such a spell is ever
  // in a ledger, so its gate is the same for every unit. Those names are counted, not hidden.
  let settled =
    list.filter(spell4_effects.all(tables), fn(effect) {
      effect.prerequisite_id_target_apply != 0
      && !reaches_the_primary_target(effect:)
      && {
        let kinds =
          prerequisite.condition_types(row: target_row(tables:, effect:))
        kinds != [] && list.all(kinds, list.contains(ledger_types, _))
      }
    })
  assert settled != []
    as "the client's rows hold gates of these types alone on rows aimed at struck units"
  list.each(settled, fn(effect) {
    assert prerequisite.checked_by_creature(prerequisite: target_gate_of(
      tables:,
      effect:,
    ))
      as {
        "Spell4Effects "
        <> int.to_string(effect.id)
        <> ": the creature answers a gate of these types alone from its ledger"
      }
  })
  let absent =
    list.flat_map(settled, fn(effect) {
      list.filter_map(
        prerequisite.kept_conditions(row: target_row(tables:, effect:)),
        fn(condition) {
          case condition {
            #(15, _, _, spell4_id) | #(59, _, spell4_id, _) ->
              case spell4.get(tables:, id: Spell4Id(spell4_id)) {
                Ok(_) -> Error(Nil)
                Error(Nil) -> Ok(#(effect.id, spell4_id))
              }
            #(129, _, group_id, _) ->
              case group_id == 0 || set.contains(groups, group_id) {
                True -> Error(Nil)
                False -> Ok(#(effect.id, group_id))
              }
            _ -> Error(Nil)
          }
        },
      )
    })
  assert absent == [#(104_411, 44_746), #(104_414, 44_746), #(175_775, 0)]
    as "the rows the creature answers name three spells no Spell4 row holds: Spell4 44746 twice and Spell4 0 once, whose casts never sit in a ledger, so their gates are the same for every unit"
}
