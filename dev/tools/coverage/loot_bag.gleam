//// What the client's salvage request (0x015E) gives, by item: how many of the items its
//// SalvageException table lets the client salvage on a right-click have a recorded content, how
//// many are refused for the key they need, and how many items only a Salvage row allows (gear),
//// with how many of those the server salvages and what of salvage it lacks.
////
//// - **A flag-bit-0 item** is an Item2 row that a SalvageException row of flags bit 0 names
////   (`CanAutoSalvageItem`, 0x1403ad020). An item whose Item2 flags hold 0x100 is refused by the
////   client itself (CanSalvageItem 0x1403d67d0), so it is its own count.
//// - **A key item** has flags bit 2: the client refuses it unless the player holds the key item
////   74335 or 74313, and the server does not model the keys, so it refuses it (a marked guess).
//// - **A bag without a record** is a flag-bit-0 item that needs no key and has no entry in the
////   recorded contents: the server refuses it and keeps it (a marked guess).
//// - **A Salvage-row item** is an Item2 row of a type a Salvage row names at or below the item's
////   power level (the client's FindSalvageRows), with no exception row and no 0x100: the client
////   sends it from the salvage confirm button, and the server gives one result of the list
////   `salvage_yield` makes for it. An item of such a type with every Salvage row above its power
////   level is refused by the client itself (0x48).
//// - **An exception-only item** is an Item2 row that a SalvageException row without bit 0 names (45
////   rows, flags 0) and no 0x100: FindSalvageRows finds its exception row, so the client sends it
////   from the confirm button at level 8 or more, and the server gives it no effect.

import genesis_prime/character/loot_bag as rule
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/salvage
import genesis_prime/data/table/salvage_exception
import genesis_prime/root/content/loot_bag_content as content_loot_bag_content
import genesis_prime/shared/item/loot_bag_content.{type BagContents}
import genesis_prime/shared/item/salvage_yield
import genesis_prime/shared/spell/spell_effect
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import pog
import tools/coverage/play_row

/// What the measure found, each count of Item2 rows.
pub type Report {
  Report(
    /// Item2 rows a SalvageException row of flags bit 0 names.
    flag_bit_0_items: Int,
    /// Of them, the rows the client's CanSalvageItem refuses for Item2 flags 0x100.
    refused_by_the_client: Int,
    /// Of the rest, the rows that need a key (flags bit 2).
    key_items: Int,
    /// Of the rest, the rows with a recorded content.
    with_a_record: Int,
    /// Of the rest, the rows with none.
    without_a_record: Int,
    /// Item2 rows a SalvageException row of flags without bit 0 names, with no 0x100.
    exception_only_items: Int,
    /// Those of `exception_only_items` that are quest items with a fixed yield.
    quest_items: Int,
    /// Item2 rows with no exception row and no 0x100, of a type a Salvage row names at or below
    /// the row's power level.
    salvage_row_items: Int,
    /// Of them, the rows the server has salvage results for.
    salvaged_items: Int,
    /// Item2 rows with no exception row and no 0x100, of a type whose Salvage rows are all above
    /// the row's power level: the client refuses them.
    below_salvage_rows: Int,
  )
}

/// The row of the measure for the play database, or why it cannot be measured.
pub fn report(tables tables: store.Tables, pool pool: play_row.Pool) -> String {
  play_row.report(
    pool:,
    what: "loot bag",
    reads: "read the recorded bag contents",
    tables: "loot_bag_content table",
    row: fn(db) { row(db:, tables:) },
  )
}

/// The row from the database's recorded contents over the client's tables.
pub fn row(
  db db: pog.Connection,
  tables tables: store.Tables,
) -> Result(String, pog.QueryError) {
  use rows <- result.map(content_loot_bag_content.rows(db))
  case loot_bag_content.select(rows:, tables:) {
    Ok(contents) -> render(report: measure(tables:, contents:))
    Error(refusals) ->
      "Loot bags: "
      <> int.to_string(list.length(refusals))
      <> " recorded rows name an Item2 the client lacks, so the server's load fails"
  }
}

/// The measure over the loaded tables and the recorded contents.
pub fn measure(
  tables tables: store.Tables,
  contents contents: BagContents,
) -> Report {
  let bit_0 =
    list.filter(salvage_exception.all(tables), fn(row) {
      spell_effect.has_flag(row.flags, 1)
      && item2.get(tables:, id: Item2Id(row.item2_id)) != Error(Nil)
    })
  let named_bit_0 = set.from_list(list.map(bit_0, fn(row) { row.item2_id }))
  let #(refused, rest) =
    list.partition(bit_0, fn(row) {
      is_refused(tables:, item2_id: row.item2_id)
    })
  let #(keys, openable) =
    list.partition(rest, fn(row) { spell_effect.has_flag(row.flags, 4) })
  let with_a_record =
    list.count(openable, fn(row) {
      result.is_ok(loot_bag_content.get(contents:, bag_item2_id: row.item2_id))
    })
  let lowest = rule.lowest_levels(salvage.all(tables))
  let named =
    set.from_list(
      list.map(salvage_exception.all(tables), fn(row) { row.item2_id }),
    )
  let others =
    list.filter(item2.all(tables), fn(row) {
      !set.contains(named_bit_0, row.id)
      && !spell_effect.has_flag(row.flags, 0x100)
    })
  let allowed =
    list.filter(others, fn(row) {
      !set.contains(named, row.id)
      && rule.salvage_row_reaches(levels: lowest, row:) == Ok(True)
    })
  Report(
    flag_bit_0_items: list.length(bit_0),
    refused_by_the_client: list.length(refused),
    key_items: list.length(keys),
    with_a_record:,
    without_a_record: list.length(openable) - with_a_record,
    exception_only_items: list.count(others, fn(row) {
      set.contains(named, row.id)
    }),
    quest_items: list.count(others, fn(row) {
      set.contains(named, row.id)
      && result.is_ok(salvage_yield.quest_yield(row.id))
    }),
    salvage_row_items: list.length(allowed),
    salvaged_items: list.count(allowed, fn(row) {
      result.is_ok(salvage_yield.drops(tables:, row:, level: row.power_level))
    }),
    below_salvage_rows: list.count(others, fn(row) {
      !set.contains(named, row.id)
      && rule.salvage_row_reaches(levels: lowest, row:) == Ok(False)
    }),
  )
}

fn is_refused(tables tables: store.Tables, item2_id item2_id: Int) -> Bool {
  case item2.get(tables:, id: Item2Id(item2_id)) {
    Ok(row) -> spell_effect.has_flag(row.flags, 0x100)
    Error(Nil) -> False
  }
}

/// The report as the lines of the measure's output.
pub fn render(report report: Report) -> String {
  let openable =
    report.flag_bit_0_items - report.refused_by_the_client - report.key_items
  "Loot bags (SalvageException rows of flags bit 0, the client's right-click salvage): "
  <> int.to_string(report.with_a_record)
  <> " of "
  <> int.to_string(openable)
  <> " Item2 rows have a record of their contents, "
  <> int.to_string(report.without_a_record)
  <> " have no record (the server refuses and keeps the bag; a marked guess)\n"
  <> int.to_string(report.key_items)
  <> " Item2 rows need a key (flags bit 2): the server does not model the keys and refuses them with 0x20\n"
  <> int.to_string(report.refused_by_the_client)
  <> " Item2 rows are refused by the client itself (Item2 flags 0x100)\n"
  <> int.to_string(report.salvaged_items)
  <> " of "
  <> int.to_string(report.salvage_row_items)
  <> " Item2 rows of a type a Salvage row names at or below their power level give one salvage result (the client sends them from the salvage confirm; worn and banked ones are refused)\n"
  <> "Salvage lacks: contents of kits, rune sacks, coffers and other non-gear items with no recorded contents; lockbox keys; the quest item 47806, refused; cloth salvageables (Item2 type 453, deprecated and never held); five rarer tech scraps, never given; the extra result of a salvage critical; an item whose item level was raised past its Item2 row; salvage achievements\n"
  <> int.to_string(report.exception_only_items)
  <> " Item2 rows are named by a SalvageException row of flags 0: the client sends them from the salvage confirm; the server gives "
  <> int.to_string(report.quest_items)
  <> " of them, quest items, their fixed yield and the others no effect\n"
  <> int.to_string(report.below_salvage_rows)
  <> " Item2 rows are of a type whose Salvage rows are all above their power level: the client refuses them itself (0x48)"
}
