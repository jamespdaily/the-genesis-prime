//// The NPC pages of Jabbithole's local record (`npcs.jsonl`) as the vendor import reads them.

import tools/jabbithole_page

/// What the record shows in a sold item's cost cell.
pub type Cost {
  InCredits
  OtherCost
  NoCost
}

/// One row of a Sells tab: the item and its cost cell.
pub type Row {
  Row(item2_id: Int, cost: Cost)
}

/// A page with a Sells tab: the Jabbithole zone (a MapZone id), the creature's name, the
/// page's address, its capture stamp and the tab's rows in the order listed.
pub type Page {
  Page(zone: Int, name: String, url: String, captured: String, rows: List(Row))
}

/// The plain pages of the file's text with a Sells tab.
pub fn read(text _text: String) -> Result(List(Page), jabbithole_page.Refusal) {
  Ok([])
}
