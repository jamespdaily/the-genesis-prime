//// The NPC pages of Jabbithole's local record (`npcs.jsonl`, one page to a line) as the drop
//// import reads them: each plain page's zone, name, address, capture stamp, Rank and
//// Eliteness and the lists of its Drops tab, one list to a game version. A retail record is
//// a lead for what the client lacks (no client table holds a loot table); the import
//// checks every value it takes from a page against the client's own tables.
////
//// ```
//// npcs.jsonl ─▶ a line ─▶ JSON ─▶ plain page: its Drops tables, each row checked ─▶ Reading
////                          variant page ("veteran") ─▶ skipped and counted
//// ```
////
//// - **Every plain page is kept**, with its lists when it has a Drops tab and with none
////   when it has none (an Abilities-only page, a page with neither tab): a page without a
////   Drops tab differs from no page, which the join (`tools/retail_creature_drops`) tells
////   apart. 826 plain pages have a Drops tab and no Abilities tab; 13,670 have neither.
//// - **A row is a cell `<share>% (<drops>/<kills>)`.** The file refuses a row whose printed
////   share is not 100 x drops / kills rounded half-up to the printed number of decimals
////   (984 rows of the record sit on an exact tie, such as `3.13% (1/32)`, and all agree with
////   half-up), whose text drops or kills differ from the cell's own fields, whose drops are
////   0 or above its kills, and a table whose rows hold two `kills` figures. A page that
////   repeats a version label refuses the file too.
//// - **A line that is not JSON, or lacks a field the reader needs,** refuses the whole file
////   naming its line (the first is line 1).

import gleam/bool
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// One row of a Drops table: an Item2 id and its count of drops.
pub type Row {
  Row(item2_id: Int, drops: Int)
}

/// One table of a page's Drops tab: its version label (none: the table has no label), the
/// kills the rows count and the rows in the order listed.
pub type Listing {
  Listing(version: Option(String), kills: Int, rows: List(Row))
}

/// A plain page of the record: the Jabbithole zone (a MapZone id), the creature's name,
/// the page's address, its capture stamp, its Rank and Eliteness (none: the page has none
/// or an empty one) and the lists of its Drops tab, none for a page without one.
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

/// What a file holds: its plain pages in file order and how many variant pages it skipped.
pub type Reading {
  Reading(pages: List(Page), variants_skipped: Int)
}

/// Why the file is refused: the line (the first is line 1) and what is wrong with it.
pub type Refusal {
  Refusal(line: Int, why: String)
}

/// The sentence for a refusal.
pub fn describe(refusal refusal: Refusal) -> String {
  "npcs.jsonl line " <> int.to_string(refusal.line) <> ": " <> refusal.why
}

/// A row as the file writes it: the item and the cell's text, drops and kills.
type RawRow {
  RawRow(item2_id: Int, text: String, drops: Int, kills: Int)
}

type RawTable {
  RawTable(version: Option(String), rows: List(RawRow))
}

type Raw {
  Raw(
    zone: Int,
    variant: Option(String),
    name: String,
    url: String,
    captured: String,
    rank: Option(String),
    eliteness: Option(String),
    tables: List(RawTable),
  )
}

/// Why a line is refused.
type Why {
  /// The line is not JSON, or lacks a field the reader needs.
  NotRead(error: json.DecodeError)
  /// The page names one version label on two tables.
  RepeatedLabel
  /// The rows of one table hold two kills figures.
  TwoKills
  /// A row's cell is not what its fields and printed share allow.
  BadCell(text: String, problem: CellProblem)
}

/// What is wrong with a cell.
type CellProblem {
  NotACell
  OtherFigures
  DropsOutOfRange
  WrongShare(decimals: Int)
}

/// A cell's text `24.62% (16/65)` read: the share's digits (2462), its decimals (2), the
/// drops and the kills.
type Cell {
  Cell(printed: Int, decimals: Int, drops: Int, kills: Int)
}

/// Parses the file's text.
pub fn read(text text: String) -> Result(Reading, Refusal) {
  string.split(text, "\n")
  |> list.index_map(fn(line, index) { #(index + 1, line) })
  |> list.try_fold(
    Reading(pages: [], variants_skipped: 0),
    fn(reading, numbered) {
      read_line(reading:, number: numbered.0, line: string.trim(numbered.1))
    },
  )
  |> result.map(fn(reading) {
    Reading(..reading, pages: list.reverse(reading.pages))
  })
}

/// Adds one line to the reading; an empty line adds nothing.
fn read_line(
  reading reading: Reading,
  number number: Int,
  line line: String,
) -> Result(Reading, Refusal) {
  use <- bool.guard(when: line == "", return: Ok(reading))
  let refused = fn(why) { Refusal(line: number, why: why_text(why)) }
  use raw <- result.try(
    json.parse(line, raw_decoder())
    |> result.map_error(fn(error) { refused(NotRead(error:)) }),
  )
  case raw.variant {
    Some(_) ->
      Ok(Reading(..reading, variants_skipped: reading.variants_skipped + 1))
    None -> {
      use page <- result.map(page_of(raw) |> result.map_error(refused))
      Reading(..reading, pages: [page, ..reading.pages])
    }
  }
}

fn page_of(raw: Raw) -> Result(Page, Why) {
  use listings <- result.map(listings_of(raw.tables))
  Page(
    zone: raw.zone,
    name: raw.name,
    url: raw.url,
    captured: raw.captured,
    rank: raw.rank,
    eliteness: raw.eliteness,
    listings:,
  )
}

/// The page's tables as lists: a repeated version label is refused, a table with no row
/// holds no list.
fn listings_of(tables: List(RawTable)) -> Result(List(Listing), Why) {
  let labels = list.map(tables, fn(table) { table.version })
  use <- bool.guard(
    when: list.length(list.unique(labels)) != list.length(labels),
    return: Error(RepeatedLabel),
  )
  list.try_map(tables, listing_of)
  |> result.map(option.values)
}

fn listing_of(table: RawTable) -> Result(Option(Listing), Why) {
  case table.rows {
    [] -> Ok(None)
    [first, ..] -> {
      use rows <- result.try(
        list.try_map(table.rows, fn(row) {
          use _ <- result.map(check(row))
          Row(item2_id: row.item2_id, drops: row.drops)
        }),
      )
      use <- bool.guard(
        when: !list.all(table.rows, fn(row) { row.kills == first.kills }),
        return: Error(TwoKills),
      )
      Ok(Some(Listing(version: table.version, kills: first.kills, rows:)))
    }
  }
}

/// Refuses a row whose text and fields disagree, whose drops are 0 or above its kills, or
/// whose printed share is not 100 x drops / kills rounded half-up to its printed decimals.
fn check(row: RawRow) -> Result(Nil, Why) {
  let bad = fn(problem) { Error(BadCell(text: row.text, problem:)) }
  use cell <- result.try(
    parse_chance(row.text)
    |> result.replace_error(BadCell(text: row.text, problem: NotACell)),
  )
  use <- bool.guard(
    when: cell.drops != row.drops || cell.kills != row.kills,
    return: bad(OtherFigures),
  )
  use <- bool.guard(
    when: row.drops < 1 || row.drops > row.kills,
    return: bad(DropsOutOfRange),
  )
  use <- bool.guard(
    when: cell.printed != half_up(row.drops, row.kills, cell.decimals),
    return: bad(WrongShare(decimals: cell.decimals)),
  )
  Ok(Nil)
}

/// 100 x drops / kills rounded half-up to `decimals` decimals, as a whole number of the
/// last decimal's units, in whole-number arithmetic so a tie is exact.
fn half_up(drops: Int, kills: Int, decimals: Int) -> Int {
  let numerator = 100 * drops * power_of_ten(decimals)
  { 2 * numerator + kills } / { 2 * kills }
}

fn power_of_ten(exponent: Int) -> Int {
  case exponent {
    0 -> 1
    _ -> 10 * power_of_ten(exponent - 1)
  }
}

fn parse_chance(text: String) -> Result(Cell, Nil) {
  use #(share, rest) <- result.try(string.split_once(text, "% ("))
  use #(counts, close) <- result.try(string.split_once(rest, ")"))
  use <- bool.guard(when: close != "", return: Error(Nil))
  use #(drops, kills) <- result.try(string.split_once(counts, "/"))
  use drops <- result.try(int.parse(drops))
  use kills <- result.try(int.parse(kills))
  use <- bool.guard(when: drops < 0 || kills <= 0, return: Error(Nil))
  use #(printed, decimals) <- result.map(parse_share(share))
  Cell(printed:, decimals:, drops:, kills:)
}

/// A share's digits and decimals: `24.62` is 2462 and 2.
fn parse_share(share: String) -> Result(#(Int, Int), Nil) {
  case string.split_once(share, ".") {
    Error(Nil) -> int.parse(share) |> result.map(fn(whole) { #(whole, 0) })
    Ok(#(whole, fraction)) -> {
      use <- bool.guard(
        when: fraction == "" || string.starts_with(fraction, "-"),
        return: Error(Nil),
      )
      use whole_number <- result.try(int.parse(whole))
      use fraction_number <- result.map(int.parse(fraction))
      let decimals = string.length(fraction)
      #(whole_number * power_of_ten(decimals) + fraction_number, decimals)
    }
  }
}

/// The sentence for a refusal's reason.
fn why_text(why: Why) -> String {
  case why {
    NotRead(error:) -> why_not_read(error)
    RepeatedLabel -> "the page repeats a version label"
    TwoKills -> "the rows of one table hold two kills figures"
    BadCell(text:, problem:) -> {
      let cell = "the cell " <> text
      case problem {
        NotACell -> cell <> " is not <share>% (<drops>/<kills>)"
        OtherFigures ->
          cell <> " names other drops or kills than the cell's fields"
        DropsOutOfRange -> cell <> " has drops of 0 or above its kills"
        WrongShare(decimals:) ->
          cell
          <> " is not the share of its drops and kills rounded half-up to "
          <> int.to_string(decimals)
          <> " decimals"
      }
    }
  }
}

fn why_not_read(error: json.DecodeError) -> String {
  case error {
    json.UnexpectedEndOfInput -> "the line ends inside its JSON"
    json.UnexpectedByte(byte) -> "the byte " <> byte <> " is not JSON here"
    json.UnexpectedSequence(sequence) ->
      "the sequence " <> sequence <> " is not JSON here"
    json.UnableToDecode(errors) ->
      "a field the reader needs is missing or of another type: "
      <> string.join(
        list.map(errors, fn(error) {
          "wanted "
          <> error.expected
          <> " found "
          <> error.found
          <> " at "
          <> string.join(error.path, ".")
        }),
        "; ",
      )
  }
}

fn raw_decoder() -> decode.Decoder(Raw) {
  use zone <- decode.field("zone", decode.int)
  use variant <- decode.field("variant", decode.optional(decode.string))
  use name <- decode.field("name", decode.string)
  use url <- decode.field("url", decode.string)
  use captured <- decode.field("captured", decode.string)
  use rank <- decode.then(label_at("Rank"))
  use eliteness <- decode.then(label_at("Eliteness"))
  use tables <- decode.then(decode.optionally_at(
    ["tabs", "Drops"],
    [],
    decode.list(table_decoder()),
  ))
  decode.success(Raw(
    zone:,
    variant:,
    name:,
    url:,
    captured:,
    rank:,
    eliteness:,
    tables:,
  ))
}

/// A label of the page's info block: none when absent or empty.
fn label_at(key: String) -> decode.Decoder(Option(String)) {
  decode.optionally_at(["info", key], "", decode.string)
  |> decode.map(fn(label) {
    case label {
      "" -> None
      label -> Some(label)
    }
  })
}

fn table_decoder() -> decode.Decoder(RawTable) {
  use version <- decode.optional_field(
    "version",
    None,
    decode.optional(decode.string),
  )
  use rows <- decode.field("rows", decode.list(row_decoder()))
  decode.success(RawTable(version:, rows:))
}

fn row_decoder() -> decode.Decoder(RawRow) {
  use item2_id <- decode.subfield(["Name", "id"], decode.int)
  use text <- decode.subfield(["Drop chance", "text"], decode.string)
  use drops <- decode.subfield(["Drop chance", "drops"], decode.int)
  use kills <- decode.subfield(["Drop chance", "kills"], decode.int)
  decode.success(RawRow(item2_id:, text:, drops:, kills:))
}
