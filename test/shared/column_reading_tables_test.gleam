//// What the plan makes of a client column's values over the client's whole tables
//// (`genesis_prime/shared/column_reading`): each value a row holds is read, or names a
//// question the fact file records, and none is left unexplained. Each test reads the
//// client's files and passes only where they are on the machine.
//// - The stat modifier's parameters: `table_rows -- Spell4Effects effectType=11`
////   (`Spell4Effects.effectType.11.change`). The tables hold 270 rows with a factor on a
////   named kind: 258 read, row 85275 refused by the allies gate (it is aimed at the area
////   behind a target apply prerequisite) and 11 refused for their factor: 3 with a weapon
////   factor, 5 with a vital of the target and 3 with a factor and a multiplier of 0. Row 86849 holds the parameters 12, 13 and 10 with factors and is read;
////   rows 128380 and 128381 (Spell4 54291) hold a factor of 0.1 on type 0, which names no
////   parameter.

import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/column_reading
import genesis_prime/shared/combat/damage
import genesis_prime/shared/spell/spell_plan
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import support/client_tables
import support/spell_tables
import tools/coverage_support
import tools/owned_test
import unitest

/// The first parameter of the row, in column order, that has a factor and a type but 0,
/// read from the row's four slots as the table holds them.
fn first_kind_with_a_factor(row row: Spell4Effects) -> Option(Int) {
  [
    #(row.parameter_type00, row.parameter_value00),
    #(row.parameter_type01, row.parameter_value01),
    #(row.parameter_type02, row.parameter_value02),
    #(row.parameter_type03, row.parameter_value03),
  ]
  |> list.find(fn(slot) { slot.0 != 0 && slot.1 != 0.0 })
  |> result.map(fn(slot) { slot.0 })
  |> option.from_result
}

/// The 11 stat modifier rows of the client's tables the plan does not read, each with the
/// question it names (`Spell4Effects.effectType.11.change`): a weapon factor (kind 6; rows
/// 50223, 50226, 50227 of spell 28953), a vital of the target (kind 15; rows 84297, 174762,
/// 175620, 175623, 185702) and a factor on a row whose multiplier dataBits02 is 0 (rows 61177,
/// 86047, 161948).
fn refused_rows() -> Dict(Int, Refusal) {
  dict.from_list(
    list.flatten([
      list.map([50_223, 50_226, 50_227], fn(id) { #(id, ByKind(6)) }),
      list.map([84_297, 174_762, 175_620, 175_623, 185_702], fn(id) {
        #(id, ByKind(15))
      }),
      list.map([61_177, 86_047, 161_948], fn(id) { #(id, ByZeroMultiplier) }),
    ]),
  )
}

type Refusal {
  ByKind(kind: Int)
  ByZeroMultiplier
}

pub fn every_stat_modifier_row_of_the_real_tables_reads_or_names_an_open_question_and_the_refusal_names_the_first_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let read = spell_tables.rows_read(tables:, effect_type: 11)
  assert read != [] as "the client's tables hold stat modifier rows"
  let refused = refused_rows()
  list.each(read, fn(found) {
    let #(row, reading) = found
    let label = "the stat modifier row " <> int.to_string(row.id)
    let expected = first_kind_with_a_factor(row:)
    let verdict = damage.modifier_parameter_reading(effect: row)
    case verdict.verdict {
      column_reading.Open(question:) ->
        coverage_support.assert_question_recorded(question:, label:)
      column_reading.Unexplained ->
        panic as { label <> " holds a parameter no record or case explains" }
      column_reading.Reads -> Nil
    }
    case dict.get(refused, row.id), reading {
      Ok(ByKind(kind)),
        Error(spell_plan.ParameterNotRead(
          row: spell_plan.ModifierRow,
          parameter_kind:,
          ..,
        ))
      -> {
        assert parameter_kind == kind
          as { label <> ": the refusal names the kind it cannot read" }
        assert verdict.kind == kind as { label <> ": and so does the reading" }
      }
      Ok(ByZeroMultiplier),
        Error(spell_plan.ModifierFactorOnZeroMultiplier(effect_id:, ..))
      -> {
        assert effect_id == row.id as { label <> ": the refusal names the row" }
      }
      Ok(_), _ ->
        panic as {
          label <> " is one of the 11 refused, and is refused otherwise"
        }
      Error(Nil), Ok(_) -> Nil
      Error(Nil), Error(earlier) -> {
        assert expected == None
          || spell_plan.refusal_of(error: earlier).outcome
          == spell_plan.LeavesOut
          as { label <> " is refused, and is not one of the 11" }
        assert case earlier {
          spell_plan.ParameterNotRead(row: spell_plan.ModifierRow, ..) -> False
          _ -> True
        }
          as {
            label <> " is refused for a parameter, and is not one of the 11"
          }
      }
    }
  })
  let with_a_factor =
    list.filter(read, fn(found) {
      first_kind_with_a_factor(row: found.0) != None
    })
  assert list.length(with_a_factor) == 270
    as "270 stat modifier rows hold a factor on a named kind"
  assert list.count(with_a_factor, fn(found) { result.is_ok(found.1) }) == 258
    as "258 of them are read"
  assert dict.size(refused) == 11 as "11 are refused for their factor"
  assert list.filter_map(with_a_factor, fn(found) {
      case found.1 {
        Error(spell_plan.AlliesModifierGateNotRead(..)) -> Ok({ found.0 }.id)
        Ok(_) | Error(_) -> Error(Nil)
      }
    })
    == [85_275]
    as "and row 85275, aimed at the area behind a target apply prerequisite, is refused by the allies gate"
  let held = fn(id) {
    let assert Ok(#(row, _)) =
      list.find(read, fn(found) { { found.0 }.id == id })
      as { "the tables hold the stat modifier row " <> int.to_string(id) }
    row
  }
  assert first_kind_with_a_factor(row: held(86_849)) == Some(12)
    as "row 86849 holds 12, 13 and 10 with factors and is named by 12"
  list.each([128_380, 128_381], fn(id) {
    let row = held(id)
    assert first_kind_with_a_factor(row:) == None
      as "a factor on type 0 names no parameter"
    assert row.parameter_type00 == 0 && row.parameter_value00 != 0.0
      as "rows 128380 and 128381 hold the factor on type 0"
  })
}
