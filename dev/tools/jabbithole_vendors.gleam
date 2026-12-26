//// The NPC pages of Jabbithole's local record (`npcs.jsonl`, one page to a line) as the
//// vendor import reads them: each page's zone, name, address, capture stamp and the rows of
//// its sells list. A retail record is a lead for what the client lacks (its tables hold no
//// vendor stock); the import checks every item against the client's own tables, and takes no
//// price from the record.
////
//// `read` parses every line, so a line that is not JSON, lacks a field the reader needs or
//// holds two tables in the tab read refuses the whole file naming its line. It keeps the
//// pages of the plain version of a creature that have a sells list with at least one row.
//// The list is the "Sells" tab, whose cost column is "Cost", or, on a page with none, the
//// older captures' "Sells items" tab, whose cost column is "Price".

import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/jabbithole_page

/// What the record shows in a sold item's cost cell.
pub type Cost {
  /// Amounts of coin, whether the record holds their copper or only their text.
  InCredits
  /// Another currency or an item given in barter.
  OtherCost
  /// The cell is empty.
  NoCost
}

/// One row of a sells list: the item and its cost cell.
pub type Row {
  Row(item2_id: Int, cost: Cost)
}

/// A page with a sells list: the Jabbithole zone (a MapZone id), the creature's name, the
/// page's address, its capture stamp and the list's rows in the order listed.
pub type Page {
  Page(zone: Int, name: String, url: String, captured: String, rows: List(Row))
}

/// The plain pages of the file's text with a sells list.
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

/// The rows of the page's sells list; none for a page with neither tab.
fn sells_decoder() -> decode.Decoder(List(Row)) {
  use newer <- decode.then(tab_decoder(tab: "Sells", cost_column: "Cost"))
  case newer {
    Some(rows) -> decode.success(rows)
    None ->
      tab_decoder(tab: "Sells items", cost_column: "Price")
      |> decode.map(option.unwrap(_, []))
  }
}

/// The rows of the one table of the page's tab; `None` for a page without the tab.
fn tab_decoder(
  tab tab: String,
  cost_column cost_column: String,
) -> decode.Decoder(Option(List(Row))) {
  use tables <- decode.then(decode.optionally_at(
    ["tabs", tab],
    [],
    decode.list(decode.at(["rows"], decode.list(row_decoder(cost_column:)))),
  ))
  case tables {
    [] -> decode.success(None)
    [rows] -> decode.success(Some(rows))
    [_, _, ..] -> decode.failure(None, "one " <> tab <> " table")
  }
}

fn row_decoder(cost_column cost_column: String) -> decode.Decoder(Row) {
  use item2_id <- decode.subfield(["Name", "id"], decode.int)
  use cost <- decode.field(cost_column, cost_decoder())
  decode.success(Row(item2_id:, cost:))
}

/// A cost cell: coin is an object with its copper, a barter item an object with its id, and
/// anything else is text.
fn cost_decoder() -> decode.Decoder(Cost) {
  decode.one_of(
    decode.at(["copper"], decode.int) |> decode.map(fn(_) { InCredits }),
    [
      decode.at(["id"], decode.int) |> decode.map(fn(_) { OtherCost }),
      decode.string |> decode.map(cost_of_text),
    ],
  )
}

/// A text of nothing but coin amounts and plus signs, such as "38s 8c + 38s 8c" or "60c +",
/// names no other currency.
fn cost_of_text(text: String) -> Cost {
  case text {
    "" -> NoCost
    _ ->
      case list.all(string.split(text, " "), is_coin_or_plus) {
        True -> InCredits
        False -> OtherCost
      }
  }
}

/// A plus sign, or an amount of gold, silver or copper, such as "1,204g".
fn is_coin_or_plus(word: String) -> Bool {
  case word, string.last(word) {
    "+", _ -> True
    _, Ok("g") | _, Ok("s") | _, Ok("c") ->
      string.drop_end(word, 1)
      |> string.replace(",", "")
      |> int.parse
      |> result.is_ok
    _, _ -> False
  }
}
