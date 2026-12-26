//// The NPC pages of Jabbithole's local record (`npcs.jsonl`, one page to a line) as the
//// vendor import reads them: each page's zone, name, address, capture stamp and the rows of
//// its Sells tab. A retail record is a lead for what the client lacks (its tables hold no
//// vendor stock); the import checks every item against the client's own tables, and takes no
//// price from the record.
////
//// `read` parses every line, so a line that is not JSON, lacks a field the reader needs or
//// holds two Sells tables refuses the whole file naming its line. It keeps the pages of the
//// plain version of a creature that have a Sells tab with at least one row.

import gleam/dynamic/decode
import gleam/option.{type Option}
import tools/jabbithole_page

/// What the record shows in a sold item's cost cell.
pub type Cost {
  /// An amount of coin.
  InCredits
  /// Another currency, an item given in barter, or coin and something more.
  OtherCost
  /// The cell is empty.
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
pub fn read(text text: String) -> Result(List(Page), jabbithole_page.Refusal) {
  jabbithole_page.read_pages(
    text:,
    decoder: page_decoder(),
    wanted: fn(page: Page) { page.rows != [] },
  )
}

fn page_decoder() -> decode.Decoder(#(Page, Option(String))) {
  use zone <- decode.field("zone", decode.int)
  use variant <- decode.field("variant", decode.optional(decode.string))
  use name <- decode.field("name", decode.string)
  use url <- decode.field("url", decode.string)
  use captured <- decode.field("captured", decode.string)
  use rows <- decode.then(sells_decoder())
  decode.success(#(Page(zone:, name:, url:, captured:, rows:), variant))
}

/// The rows of the page's one Sells table; none for a page with no Sells tab.
fn sells_decoder() -> decode.Decoder(List(Row)) {
  use tables <- decode.then(decode.optionally_at(
    ["tabs", "Sells"],
    [],
    decode.list(table_decoder()),
  ))
  case tables {
    [] -> decode.success([])
    [rows] -> decode.success(rows)
    [_, _, ..] -> decode.failure([], "one Sells table")
  }
}

fn table_decoder() -> decode.Decoder(List(Row)) {
  use rows <- decode.field("rows", decode.list(row_decoder()))
  decode.success(rows)
}

fn row_decoder() -> decode.Decoder(Row) {
  use item2_id <- decode.subfield(["Name", "id"], decode.int)
  use cost <- decode.field("Cost", cost_decoder())
  decode.success(Row(item2_id:, cost:))
}

/// A cost cell: coin is an object with its copper, a barter item an object with its id, and
/// anything else is text.
fn cost_decoder() -> decode.Decoder(Cost) {
  decode.one_of(
    decode.at(["copper"], decode.int) |> decode.map(fn(_) { InCredits }),
    [
      decode.at(["id"], decode.int) |> decode.map(fn(_) { OtherCost }),
      decode.string
        |> decode.map(fn(text) {
          case text {
            "" -> NoCost
            _ -> OtherCost
          }
        }),
    ],
  )
}
