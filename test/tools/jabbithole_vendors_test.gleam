//// The vendor import's reader of Jabbithole's NPC pages (`tools/jabbithole_vendors`). The
//// cell shapes are those of the record's `npcs.jsonl`: coin is an object with its copper, a
//// barter item an object with its id, and anything else a text, such as "11s 42c +" or
//// "Renown x 250,000". An older capture names the tab "Sells items" and its cost column
//// "Price", always a text.

import gleam/list
import support/retail_drops_support.{Barter, Coin, Sold, Written} as support
import tools/jabbithole_vendors.{InCredits, NoCost, OtherCost, Row}
import tools/owned_test

fn rows_of(page page: support.Page) -> List(jabbithole_vendors.Row) {
  let assert Ok([read]) =
    jabbithole_vendors.read(text: support.file(pages: [page]))
    as "one page with a list"
  read.rows
}

pub fn a_sells_list_reads_each_cost_cell_as_coin_something_else_or_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let older = [Sold(item: 14_838, cost: Written(text: "3s 34c"))]
  let page = support.Page(..support.page(name: "Ann"), sells_items: older)
  assert rows_of(page) == [Row(item2_id: 14_838, cost: InCredits)]
    as "a page with only the older tab gives its rows, the cost from Price"
  let both =
    support.Page(..page, sells: [Sold(item: 12_044, cost: Coin(copper: 100))])
  assert rows_of(both) == [Row(item2_id: 12_044, cost: InCredits)]
    as "a page with both tabs uses Sells"
  list.each(
    [
      #(Coin(copper: 334), InCredits, "a coin object"),
      #(Barter(item: 1039), OtherCost, "a barter item"),
      #(Written(text: ""), NoCost, "an empty text"),
      #(Written(text: "3s 34c"), InCredits, "coin written out"),
      #(Written(text: "11s 42c +"), InCredits, "coin and a plus"),
      #(Written(text: "38s 8c + 38s 8c"), InCredits, "coin twice"),
      #(Written(text: "1g 32s 51c +"), InCredits, "gold, silver, copper"),
      #(Written(text: "60c +"), InCredits, "copper alone"),
      #(Written(text: "1,204g 5s"), InCredits, "digits with a comma"),
      #(Written(text: "Renown x 250,000"), OtherCost, "another currency"),
      #(Written(text: "Elder Gem x 60"), OtherCost, "gems"),
    ],
    fn(row) {
      let #(cell, expected, shape) = row
      let sold = [Sold(item: 12_044, cost: cell)]
      assert rows_of(support.Page(..support.page(name: "Ann"), sells: sold))
        == [Row(item2_id: 12_044, cost: expected)]
        as shape
    },
  )
}
