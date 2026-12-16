//// What the client's salvage request (0x015E) gives, by item: how many of the items its
//// SalvageException table lets the client salvage on a right-click have a recorded content, how
//// many are refused for the key they need, and how many items only a Salvage row allows.
////
//// - **A flag-bit-0 item** is an Item2 row that a SalvageException row of flags bit 0 names
////   (`CanAutoSalvageItem`, 0x1403ad020). An item whose Item2 flags hold 0x100 is refused by the
////   client itself (CanSalvageItem 0x1403d67d0), so it is its own count.
//// - **A key item** has flags bit 2: the client refuses it unless the player holds the key item
////   74335 or 74313, and the server does not model the keys, so it refuses it (a marked guess).
//// - **A bag without a record** is a flag-bit-0 item that needs no key and has no entry in the
////   recorded contents: the server refuses it and keeps it (a marked guess).
//// - **A Salvage-row item** is an Item2 row of a type a Salvage row names, with no flag-bit-0
////   exception row and no 0x100: the client sends it from the salvage confirm button, and the
////   server gives it no effect.

import genesis_prime/data/table/loader/store
import genesis_prime/shared/item/loot_bag_content.{type BagContents}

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
    /// Item2 rows of a type a Salvage row names, with no flag-bit-0 exception row and no 0x100.
    salvage_row_items: Int,
  )
}

/// The measure over the loaded tables and the recorded contents.
pub fn measure(
  tables _tables: store.Tables,
  contents _contents: BagContents,
) -> Report {
  Report(
    flag_bit_0_items: 0,
    refused_by_the_client: 0,
    key_items: 0,
    with_a_record: 0,
    without_a_record: 0,
    salvage_row_items: 0,
  )
}

/// The report as the lines of the measure's output.
pub fn render(report _report: Report) -> String {
  ""
}
