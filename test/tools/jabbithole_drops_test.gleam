//// The reader of Jabbithole's drops (`tools/jabbithole_drops`). Expected values come from
//// these places.
//// - The file (`npcs.jsonl`, 23,966 pages): 22,529 plain pages and 1,437 `veteran` variants;
////   826 plain pages have a Drops tab and no Abilities tab, 13,670 have neither tab.
//// - A cell's text is `<share>% (<drops>/<kills>)`; 425,594 of the 467,117 rows print the
////   share to two decimals, 41,523 to one. The share is 100 x drops / kills rounded
////   half-up to the printed decimals in all of them, among them 984 rows on an exact tie
////   such as `3.13% (1/32)` (3.125). The cases below with a tie or a plain rounding
////   are real rows; the refused ones are planted changes of them.
//// - No page repeats a version label; the rows of one table share their kills.

import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/retail_drops_support as support
import tools/jabbithole_drops
import tools/jabbithole_page
import tools/owned_test

fn kept_rows(
  pages pages: List(jabbithole_drops.Page),
) -> List(List(#(Int, Int))) {
  list.flat_map(pages, fn(page) {
    list.map(page.listings, fn(listing) {
      list.map(listing.rows, fn(row) { #(row.item2_id, row.drops) })
    })
  })
}

pub fn the_drops_reader_keeps_a_page_without_abilities_and_a_page_with_no_tab_test() -> Nil {
  use <- owned_test.run(5000)
  let with_drops =
    support.Page(
      ..support.page(name: "Drops Only"),
      drops: Some([
        support.table(version: "Drop 5", rows: [support.drop(5001, 4, 10)]),
        support.table(version: "launch", rows: [support.drop(5002, 2, 20)]),
      ]),
    )
  let neither = support.page(name: "Neither Tab")
  let abilities_only =
    support.Page(..support.page(name: "Abilities Only"), abilities: True)
  let variant =
    support.Page(
      ..support.page(name: "Drops Only"),
      variant: Some("veteran"),
      drops: Some([
        support.table(version: "Drop 5", rows: [support.drop(9, 1, 10)]),
      ]),
    )
  let assert Ok(reading) =
    jabbithole_drops.read(
      text: support.file(pages: [with_drops, neither, abilities_only, variant]),
    )
    as "a file of well-formed pages is read"
  assert list.map(reading.pages, fn(page) { page.name })
    == ["Drops Only", "Neither Tab", "Abilities Only"]
    as "the Drops-only page, the page with neither tab and the Abilities-only page are kept, the variant is not"
  assert reading.variants_skipped == 1 as "the variant page is counted"
  assert kept_rows(reading.pages) == [[#(5001, 4)], [#(5002, 2)]]
    as "the Drops-only page keeps its two tables in the order they are listed; the two others hold no list"
  let assert [first, ..] = reading.pages
  assert list.map(first.listings, fn(listing) {
      #(listing.version, listing.kills)
    })
    == [#(Some("Drop 5"), 10), #(Some("launch"), 20)]
    as "each table keeps its version label and its kills"
  assert first.rank == Some("Challenger") && first.eliteness == Some("Solo")
    as "the page's Rank and Eliteness are kept"
  let assert [_, second, third] = reading.pages
  assert second.listings == [] && third.listings == []
    as "a page with no Drops tab has no list"
  let unlabelled =
    support.Page(
      ..support.page(name: "No Labels"),
      rank: None,
      eliteness: None,
      drops: Some([
        support.Table(version: None, rows: [support.drop(7, 5, 10)]),
      ]),
    )
  let assert Ok(unlabelled_reading) =
    jabbithole_drops.read(text: support.file(pages: [unlabelled]))
  let assert [page] = unlabelled_reading.pages
  assert page.rank == None && page.eliteness == None
    as "a page with no Rank and no Eliteness has none"
  assert list.map(page.listings, fn(listing) { listing.version }) == [None]
    as "a table with no label has no version"
}

/// The reader's refusal of a one-row page, for the line it names and a sentence part.
fn refusal_of(
  text text: String,
) -> Result(jabbithole_drops.Reading, jabbithole_page.Refusal) {
  jabbithole_drops.read(text:)
}

fn with_rows(rows: List(support.Drop)) -> String {
  support.file(pages: [
    support.page(name: "Padding"),
    support.Page(
      ..support.page(name: "Planted"),
      drops: Some([support.table(version: "Drop 5", rows:)]),
    ),
  ])
}

pub fn the_drops_reader_checks_the_percent_to_its_printed_precision_and_refuses_contradictions_test() -> Nil {
  use <- owned_test.run(5000)
  let accepted = [
    support.Drop(item: 1, text: "24.62% (16/65)", drops: 16, kills: 65),
    support.Drop(item: 2, text: "33.3% (1/3)", drops: 1, kills: 3),
    support.Drop(item: 3, text: "3.13% (1/32)", drops: 1, kills: 32),
    support.Drop(item: 4, text: "6.3% (1/16)", drops: 1, kills: 16),
  ]
  // Each accepted row is planted alone in a table of its own kills.
  list.each(accepted, fn(row) {
    assert result.is_ok(refusal_of(text: with_rows([row])))
      as { "accepted: " <> row.text }
  })
  let refused = [
    #(
      support.Drop(item: 1, text: "24.61% (16/65)", drops: 16, kills: 65),
      "24.6153 rounds to 24.62, not 24.61",
    ),
    #(
      support.Drop(item: 2, text: "33.4% (1/3)", drops: 1, kills: 3),
      "33.33 rounds to 33.3 at one decimal",
    ),
    #(
      support.Drop(item: 3, text: "3.12% (1/32)", drops: 1, kills: 32),
      "3.125 is a tie and half-up gives 3.13",
    ),
    #(
      support.Drop(item: 4, text: "6.2% (1/16)", drops: 1, kills: 16),
      "6.25 is a tie and half-up gives 6.3",
    ),
    #(
      support.Drop(item: 5, text: "25.00% (4/16)", drops: 3, kills: 16),
      "the text's drops differ from the field",
    ),
    #(
      support.Drop(item: 6, text: "0.00% (0/16)", drops: 0, kills: 16),
      "drops 0",
    ),
    #(
      support.Drop(item: 7, text: "125.00% (20/16)", drops: 20, kills: 16),
      "drops above kills",
    ),
  ]
  list.each(refused, fn(case_) {
    let #(row, reason) = case_
    let assert Error(refusal) = refusal_of(text: with_rows([row]))
      as { "refused: " <> reason }
    assert refusal.line == 2 as { "names the planted line: " <> reason }
  })
  let assert Error(two_kills) =
    refusal_of(
      text: with_rows([
        support.drop(1, 1, 10),
        support.drop(2, 1, 20),
      ]),
    )
    as "two kills in one list"
  assert two_kills.line == 2
  assert string.contains(jabbithole_page.describe(refusal: two_kills), "kills")
    as "the sentence names the kills"
  let repeated =
    support.file(pages: [
      support.Page(
        ..support.page(name: "Twice"),
        drops: Some([
          support.table(version: "Drop 5", rows: [support.drop(1, 1, 10)]),
          support.table(version: "Drop 5", rows: [support.drop(2, 1, 10)]),
        ]),
      ),
    ])
  let assert Error(repeated_label) = refusal_of(text: repeated)
    as "a repeated version label"
  assert repeated_label.line == 1
  let assert Error(not_json) =
    refusal_of(
      text: support.file(pages: [support.page(name: "A")]) <> "not json\n",
    )
    as "a line that is not JSON"
  assert not_json.line == 2
  let assert Error(missing) =
    refusal_of(text: "{\"zone\": 15, \"variant\": null, \"name\": \"A\"}\n")
    as "a line without a field the reader needs"
  assert missing.line == 1
}

pub fn the_drops_reader_skips_blank_lines_and_counts_them_test() -> Nil {
  use <- owned_test.run(5000)
  // an empty line, one of spaces and one that is a carriage return; each page's line ends in
  // one too
  let text =
    "\n   \n\r\n"
    <> string.replace(
      support.file(pages: [support.page(name: "Padding")]),
      "\n",
      "\r\n",
    )
  let assert Ok(reading) = jabbithole_drops.read(text:)
    as "blank lines are skipped"
  assert list.map(reading.pages, fn(page) { page.name }) == ["Padding"]
  let assert Error(refusal) = jabbithole_drops.read(text: "\n \n\r\nnot a page")
  assert refusal.line == 4 as "the blank lines count in a line's number"
}
