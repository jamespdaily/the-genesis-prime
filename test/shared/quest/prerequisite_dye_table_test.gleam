//// The dye tables a type 245 condition reads (`genesis_prime/shared/quest/prerequisite`),
//// against the client's rows. Expected values come from these places:
//// - `gleam run -m tools/table_rows -- Prerequisite`, `-- DyeColorRamp` and `GenericUnlockEntry.txt`,
////   joined by a scratch script: 249 Prerequisite rows hold a type 245 condition, naming 219
////   distinct DyeColorRamp ids from 2 to 504; each ramp is unlocked by one GenericUnlockEntry of
////   type 1 whose unlockObject is the ramp id.
//// - `IsDyeUnlocked` `0x1403c16e0`: the ramp's prerequisiteId, when not 0, is the prerequisite a
////   held dye must also pass; only DyeColorRamp 355 (Prerequisite 39265) and 371 (39251) name one.

import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import support/client_tables
import tools/owned_test
import unitest

/// The ramp ids the type 245 conditions of the Prerequisite rows name, each once.
fn named_ramps() -> List(Int) {
  prerequisite_table.all(client_tables.shared())
  |> list.flat_map(fn(row) {
    [
      #(row.prerequisite_type_id0, row.object_id0),
      #(row.prerequisite_type_id1, row.object_id1),
      #(row.prerequisite_type_id2, row.object_id2),
    ]
  })
  |> list.filter_map(fn(condition) {
    case condition {
      #(245, ramp_id) -> Ok(ramp_id)
      _ -> Error(Nil)
    }
  })
  |> set.from_list
  |> set.to_list
}

pub fn dye_rows_resolve_ramp_and_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let lookups = prerequisite.lookups_of(tables: client_tables.shared())
  let ramps = named_ramps()
  assert list.length(ramps) == 219
    as "the type 245 conditions name 219 distinct DyeColorRamp ids"
  list.each(ramps, fn(ramp_id) {
    assert result.is_ok(lookups.ramps(ramp_id))
      as "each named ramp has a DyeColorRamp row"
    assert result.is_ok(lookups.dye_entries(ramp_id))
      as "each named ramp has a GenericUnlockEntry of type 1"
  })
}

pub fn ramps_355_and_371_load_their_prerequisite_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let named =
    list.filter_map(dye_color_ramp.all(tables), fn(ramp) {
      case ramp.prerequisite_id {
        0 -> Error(Nil)
        prerequisite_id -> Ok(#(ramp.id, prerequisite_id))
      }
    })
  assert list.sort(named, by: fn(a, b) { int.compare(a.0, b.0) })
    == [#(355, 39_265), #(371, 39_251)]
    as "only the ramps 355 and 371 name a prerequisite, 39265 and 39251"
  assert list.count(named_ramps(), fn(ramp_id) {
      list.any(named, fn(ramp) { ramp.0 == ramp_id })
    })
    == 2
    as "both lie among the 219 ramps the type 245 conditions name, so the other 217 carry none"
  let lookups = prerequisite.lookups_of(tables:)
  list.each(named, fn(ramp) {
    let assert Ok(row) = lookups.rows(PrerequisiteId(ramp.1))
      as "the ramp's prerequisite has a row"
    assert #(row.prerequisite_type_id0, row.prerequisite_type_id1) == #(270, 0)
      as "it holds one type 270 condition"
  })
}
