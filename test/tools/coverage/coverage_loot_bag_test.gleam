//// The loot bag line of the coverage measure (`tools/coverage/loot_bag`), on the client's real
//// tables. Skipped where `GENESIS_NO_CLIENT=1`. Expected values come from these places.
//// - `table_rows -- SalvageException`: 1169 rows, of which 1124 hold flags bit 0 (each names its own
////   Item2, 1123 of which have an Item2 row), and 3 of those hold bit 2 (Item2 91285, 91286 and
////   92775, flags 5).
//// - `table_rows -- Item2`: one of the 1123 rows holds flags 0x100 (the client's CanSalvageItem
////   refuses it, 0x1403d67d0), which is not a key item; 52456 rows are of one of the 30 types
////   `table_rows -- Salvage` names and have no exception row and no 0x100, of which 51808 have a
////   Salvage row at or below their power level and 648 have none (the type's lowest row is above it).
//// - `table_rows -- SalvageException`: 45 rows hold flags 0; each has an Item2 row of a type no
////   Salvage row names (174, 199, 212, 349, 400 to 403, 449, 453), and none of those holds 0x100.
//// - The server salvages the gear a Salvage row allows (`salvage_yield`), gives the two quest
////   items among the 45 their fixed yield and the other 43 no effect; the other gaps of salvage are lines of the measure.
//// - The test plants a record for Item2 49996 and 49448, bags of flags 1, and counts the rest
////   from the tables on its own.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/salvage
import genesis_prime/data/table/salvage_exception
import genesis_prime/shared/item/loot_bag_content.{Row}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import tools/coverage/loot_bag
import tools/owned_test
import unitest

pub fn bags_without_a_record_are_counted_in_coverage_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(contents) =
    loot_bag_content.select(
      rows: [
        Row(bag_item2_id: 49_996, item2_id: 49_988, drops: 39),
        Row(bag_item2_id: 49_448, item2_id: 49_451, drops: 27),
      ],
      tables:,
    )
    as "the planted records name items the client holds"
  let report = loot_bag.measure(tables:, contents:)
  // The counts from the tables alone.
  let bit_0 =
    list.filter(salvage_exception.all(tables), fn(row) {
      int.bitwise_and(row.flags, 1) != 0
      && result_has_row(tables:, item2_id: row.item2_id)
    })
  let flagged = fn(item2_id) {
    let assert Ok(row) = item2.get(tables:, id: Item2Id(item2_id))
    int.bitwise_and(row.flags, 0x100) != 0
  }
  let refused = list.filter(bit_0, fn(row) { flagged(row.item2_id) })
  let rest = list.filter(bit_0, fn(row) { !flagged(row.item2_id) })
  let keys = list.filter(rest, fn(row) { int.bitwise_and(row.flags, 4) != 0 })
  let openable =
    list.filter(rest, fn(row) { int.bitwise_and(row.flags, 4) == 0 })
  assert report.flag_bit_0_items == list.length(bit_0)
    as "the items a flag-bit-0 row names that have an Item2 row"
  assert report.flag_bit_0_items == 1123
  assert report.refused_by_the_client == list.length(refused)
  assert report.refused_by_the_client == 1
  assert report.key_items == list.length(keys)
  assert report.key_items == 3 as "the three lockbox-key items"
  assert report.with_a_record == 2 as "the two planted bags"
  assert report.without_a_record == list.length(openable) - 2
  assert report.without_a_record == 1117
  // The items a Salvage row alone allows, and those whose type's Salvage rows are all above their
  // power level (the client's FindSalvageRows finds none for them).
  let lowest =
    list.fold(salvage.all(tables), dict.new(), fn(lowest, row) {
      dict.upsert(lowest, row.item2_type_id, fn(level) {
        int.min(option.unwrap(level, row.level), row.level)
      })
    })
  let named =
    set.from_list(
      list.map(salvage_exception.all(tables), fn(row) { row.item2_id }),
    )
  let named_bit_0 =
    set.from_list(
      list.filter_map(salvage_exception.all(tables), fn(row) {
        case int.bitwise_and(row.flags, 1) != 0 {
          True -> Ok(row.item2_id)
          False -> Error(Nil)
        }
      }),
    )
  let others =
    list.filter(item2.all(tables), fn(row) {
      !set.contains(named, row.id) && int.bitwise_and(row.flags, 0x100) == 0
    })
  let salvage_only =
    list.count(others, fn(row) {
      dict.get(lowest, row.item2_type_id)
      |> result.map(fn(level) { level <= row.power_level })
      == Ok(True)
    })
  let below =
    list.count(others, fn(row) {
      dict.get(lowest, row.item2_type_id)
      |> result.map(fn(level) { level <= row.power_level })
      == Ok(False)
    })
  assert report.salvage_row_items == salvage_only
  assert report.below_salvage_rows == below
  assert report.salvage_row_items == 51_808
  assert report.below_salvage_rows == 648
  // The items a SalvageException row without bit 0 names: the
  // client sends them from the confirm button (the client's FindSalvageRows finds the exception
  // row), and the server gives them no effect.
  let exception_only =
    list.count(item2.all(tables), fn(row) {
      set.contains(named, row.id)
      && !set.contains(named_bit_0, row.id)
      && int.bitwise_and(row.flags, 0x100) == 0
    })
  assert report.exception_only_items == exception_only
  assert report.exception_only_items == 45
    as "the 45 exception rows of flags 0 (types 199, 212, 174, 349, 449, 400 to 403 and 453)"
  // The measure's lines name each count with its unit.
  let text = loot_bag.render(report:)
  list.each(
    [
      "2 of 1119 Item2 rows",
      "1117 have no record",
      "3 Item2 rows need a key",
      "1 Item2 rows are refused by the client",
      "51808 of 51808 Item2 rows of a type a Salvage row names at or below their power level give one salvage result",
      "non-gear items with no recorded contents",
      "the quest item 47806, refused",
      "cloth salvageables",
      "five rarer tech scraps",
      "salvage critical",
      "item level was raised past its Item2 row",
      "salvage achievements",
      "648 Item2 rows are of a type whose Salvage rows are all above",
      "45 Item2 rows are named by a SalvageException row of flags 0: the client sends them from the salvage confirm; the server gives 2 of them, quest items, their fixed yield and the others no effect",
    ],
    fn(part) {
      assert string.contains(text, part) as { "the lines say: " <> part }
    },
  )
}

fn result_has_row(tables tables: store.Tables, item2_id item2_id: Int) -> Bool {
  item2.get(tables:, id: Item2Id(item2_id)) != Error(Nil)
}
