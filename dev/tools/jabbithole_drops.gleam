//// The NPC pages of Jabbithole's local record (`npcs.jsonl`) as the drop import reads
//// them. Stub.

import gleam/option.{type Option}

/// One row of a Drops table: an Item2 id and its count of drops.
pub type Row {
  Row(item2_id: Int, drops: Int)
}

/// One table of a page's Drops tab.
pub type Listing {
  Listing(version: Option(String), kills: Int, rows: List(Row))
}

/// A plain page of the record.
pub type Page {
  Page(
    zone: Int,
    name: String,
    url: String,
    captured: String,
    rank: Option(String),
    eliteness: Option(String),
    listings: List(Listing),
  )
}

/// What a file holds: its plain pages and how many variant pages it skipped.
pub type Reading {
  Reading(pages: List(Page), variants_skipped: Int)
}

/// Why the file is refused: the line and what is wrong with it.
pub type Refusal {
  Refusal(line: Int, why: String)
}

/// The sentence for a refusal.
pub fn describe(refusal refusal: Refusal) -> String {
  "npcs.jsonl line " <> refusal.why
}

/// Parses the file's text.
pub fn read(text _text: String) -> Result(Reading, Refusal) {
  Ok(Reading(pages: [], variants_skipped: 0))
}
