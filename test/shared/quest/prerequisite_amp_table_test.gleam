//// Prerequisite type 231 across the client's tables (`Prerequisite.prerequisiteTypeId.231`,
//// `0x14049d7b0`). Expected values come from the client's tables, counted by
//// `gleam run -m tools/table_rows -- Prerequisite`: 241 rows hold a condition of type 231, each
//// in slot 0 with comparison 2 and an objectId that is an EldanAugmentation row (240 distinct
//// ids); no row of type 11 nests one. A scan of every table file for a column whose name holds
//// "prereq" finds 235 Spell4 rows whose prerequisiteIdCasterCast reaches one, and no row of any
//// other table.

import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{EldanAugmentationId}
import genesis_prime/data/table/loader/tbl_file
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite.{Passes}
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import shared/quest/prerequisite_support
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn every_type_231_prerequisite_row_reads_whole_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let rows =
    list.filter(prerequisite_table.all(tables), fn(row) {
      list.contains(prerequisite.condition_types(row:), 231)
    })
  assert list.length(rows) == 241
    as "241 rows of the client's table hold type 231"
  list.each(rows, fn(row) {
    let label = "Prerequisite " <> int.to_string(row.id)
    assert row.prerequisite_type_id0 == 231
      && row.prerequisite_type_id1 != 231
      && row.prerequisite_type_id2 != 231
      as { label <> ": the condition is in slot 0 only" }
    assert row.prerequisite_comparison_id0 == 2
      as { label <> ": the comparison is 2, AMP not unlocked" }
    assert result.is_ok(eldan_augmentation.get(
      tables:,
      id: EldanAugmentationId(row.object_id0),
    ))
      as { label <> ": its objectId is an EldanAugmentation row" }
    let gate = prerequisite_support.gate_of(tables:, id: row.id)
    assert prerequisite.unread_types(prerequisite: gate) == []
      as { label <> ": no condition is left undecoded" }
    assert prerequisite.check(
        prerequisite: gate,
        subject: prerequisite_support.empty_handed_caster(),
      )
      == Passes
      as { label <> ": comparison 2 passes while no AMP is unlocked" }
  })
  assert list.length(list.unique(list.map(rows, fn(row) { row.object_id0 })))
    == 240
    as "the rows name 240 distinct AMPs"
  assert list.all(prerequisite_table.all(tables), fn(row) {
    row.prerequisite_type_id0 != 11
    || !prerequisite_support.reaches(
      tables:,
      type_id: 231,
      row_id: row.object_id0,
    )
  })
    as "no row of type 11 nests a row with type 231"
}

pub fn no_other_table_holds_a_231_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let gated =
    prerequisite_table.all(tables)
    |> list.filter(fn(row) {
      prerequisite_support.reaches(tables:, type_id: 231, row_id: row.id)
    })
    |> list.map(fn(row) { row.id })
    |> set.from_list
  // Per table and column: how many rows name a Prerequisite row that holds a type 231.
  let counts =
    list.flat_map(client_tables.files(), fn(file) {
      case file {
        "Prerequisite" -> []
        _ -> gated_rows(file:, gated:)
      }
    })
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  assert counts == [#("Spell4.prerequisiteIdCasterCast", 235)]
    as "only Spell4's prerequisiteIdCasterCast names a gate with type 231, in 235 rows"
}

/// For one table file: each column named for a prerequisite with the count of rows whose value
/// is one of the gated ids, the columns with none left out.
fn gated_rows(
  file file: String,
  gated gated: set.Set(Int),
) -> List(#(String, Int)) {
  let assert Ok(tbl_file.Records(description:, bytes:)) =
    tbl_file.records(client_tables.read(file))
    as { file <> " is a table file" }
  case tbl_file.fields(description) {
    Error(tbl_file.NoIdColumn) -> []
    Error(tbl_file.NotPlaced(..)) ->
      panic as { file <> " has columns that cannot be placed" }
    Ok(fields) -> {
      let columns =
        list.filter(fields, fn(field) {
          field.column.column_type == tbl_file.Integer32
          && string.contains(string.lowercase(field.column.name), "prereq")
        })
      list.filter_map(columns, fn(field) {
        let held =
          values_at(
            bytes:,
            record_size: description.record_size,
            offset: field.offset,
          )
        case list.count(held, set.contains(gated, _)) {
          0 -> Error(Nil)
          rows -> Ok(#(description.table <> "." <> field.column.name, rows))
        }
      })
    }
  }
}

/// The unsigned 32-bit value at `offset` of each record.
fn values_at(
  bytes bytes: BitArray,
  record_size record_size: Int,
  offset offset: Int,
) -> List(Int) {
  case bytes {
    <<record:bytes-size(record_size), rest:bits>> if record_size > 0 -> {
      let assert <<_:bytes-size(offset), value:little-size(32), _:bits>> =
        record
        as "the field lies in the record"
      [value, ..values_at(bytes: rest, record_size:, offset:)]
    }
    _ -> []
  }
}
