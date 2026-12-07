//// The NPC pages of Jabbithole's local record (`npcs.jsonl`, one page to a line) as the quest
//// giver import reads them: each plain page's name, address, capture stamp and the places its
//// `locations` list holds, each a map name with an x and a z. A page has no height and no
//// facing. `tools/jabbithole_page` keeps only the pages with an Abilities tab, so the locations
//// need a reader of their own.
////
//// `read` parses every line, so a line that is not JSON, or lacks a field the reader needs,
//// refuses the whole file naming its line. It keeps the pages of the plain version of a creature
//// (a `variant` such as "veteran" repeats the name) that list at least one location.

import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/jabbithole_page

/// One place of a page's Locations list: the map's name as the page writes it and the position
/// on that map, in the units of the world's x and z.
pub type Location {
  Location(map: String, x: Float, z: Float)
}

/// A plain page that lists locations: the creature's name, the page's address, its capture
/// stamp (14 digits) and its locations in the order listed.
pub type Page {
  Page(name: String, url: String, captured: String, locations: List(Location))
}

/// A line as parsed: its page and whether it is a variant of the creature.
type Parsed {
  Parsed(page: Page, variant: Option(String))
}

/// The place the server takes a page to stand at: the one function that chooses it. A page that
/// lists several locations has no single place of its own, so the choice is a guess: the first
/// location listed. The stand's row names the page's address and capture and marks its facing
/// a guess (`facing_guess`).
pub fn position(page page: Page) -> Result(Location, Nil) {
  list.first(page.locations)
}

/// Parses the file's text, giving the plain pages that list at least one location.
pub fn read(text text: String) -> Result(List(Page), jabbithole_page.Refusal) {
  string.split(text, "\n")
  |> list.index_map(fn(line, index) { #(index + 1, line) })
  |> list.try_fold([], fn(pages, numbered) {
    let #(number, line) = numbered
    case string.trim(line) {
      "" -> Ok(pages)
      line ->
        case json.parse(line, parsed_decoder()) {
          Error(error) ->
            Error(jabbithole_page.Refusal(
              line: number,
              why: jabbithole_page.why(error),
            ))
          Ok(Parsed(page:, variant: None)) ->
            case page.locations {
              [] -> Ok(pages)
              [_, ..] -> Ok([page, ..pages])
            }
          Ok(Parsed(variant: Some(_), ..)) -> Ok(pages)
        }
    }
  })
  |> result.map(list.reverse)
}

fn parsed_decoder() -> decode.Decoder(Parsed) {
  use variant <- decode.field("variant", decode.optional(decode.string))
  use name <- decode.field("name", decode.string)
  use url <- decode.field("url", decode.string)
  use captured <- decode.field("captured", decode.string)
  use locations <- decode.field("locations", decode.list(location_decoder()))
  decode.success(Parsed(
    page: Page(name:, url:, captured:, locations:),
    variant:,
  ))
}

fn location_decoder() -> decode.Decoder(Location) {
  use map <- decode.field("map", decode.string)
  use x <- decode.field("x", number())
  use z <- decode.field("z", number())
  decode.success(Location(map:, x:, z:))
}

/// A number the record writes as a float or a whole number.
fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, or: [decode.map(decode.int, int.to_float)])
}
