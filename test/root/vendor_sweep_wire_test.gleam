//// The vendor sweep on a whole server: a character stands beside one vendor on a server and a
//// database of its own, the vendors are read from the migrated database through the real
//// `vendor.select`, and the sweep opens the window and buys and sells each item it lists.
//// The shown prices these tests hold the buys to are the client's, read from the raw Item2 rows
//// and the tabulated fact `vendor.start_zone_prices`, never from the server's price code.

import bots/vendor_sweep/answer.{
  Bought, NotOffered, NotTried, Refused, Sold, WindowRefused,
}
import bots/vendor_sweep/expect
import genesis_prime/data/message/buyback_entry
import gleam/int
import gleam/list
import support/client_tables
import support/vendor_sweep_support as support
import tools/owned_test
import unitest

/// The Exile faction and the supplier Ingavak, a vendor of faction 171.
const exile = 167

const dominion = 166

const ingavak = 28_739

/// What the vendor window shows for one lot of each item the seven vendors list: the fact
/// `vendor.start_zone_prices` at multiplier 1.0 (the shown buy price of one item times the
/// item's lot of Item2.buyFromVendorStackCount; item 20791 comes in lots of 5). The sweep sells
/// each stack the moment it is bought, inside its refund window, so the sale gives this price
/// back: the client's sell price of an item is not tried by the sweep.
const prices = [
  #(14_838, 67),
  #(20_791, 65),
  #(12_044, 30),
  #(13_176, 525),
  #(13_185, 525),
  #(13_194, 525),
  #(13_188, 525),
  #(13_191, 525),
  #(13_179, 525),
  #(13_151, 328),
  #(13_163, 328),
  #(27_875, 328),
  #(13_154, 281),
  #(13_166, 281),
  #(27_876, 281),
  #(27_874, 421),
  #(13_157, 421),
  #(13_169, 421),
  #(27_873, 468),
  #(13_148, 468),
  #(13_160, 468),
]

/// Supplier Ingavak (28739), an Exile character with ample credits: the window lists 21 items
/// and the sweep buys and sells each; the item 12078 is not listed. The credits each buy took
/// are the client's shown price of the lot, and each sale gave that price back as a refund.
pub fn ingavak_sells_and_buys_each_of_his_21_items_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let run =
    support.run_vendor(
      creature_id: ingavak,
      player_faction: exile,
      credits: support.ample_credits,
    )
  assert list.length(run.rows) == 22 as "22 stock rows"
  let bought =
    list.filter(run.rows, fn(row) { answer.word(answer: row.buy) == "bought" })
  let sold =
    list.filter(run.rows, fn(row) { answer.word(answer: row.sell) == "sold" })
  assert list.length(bought) == 21 as "21 lines bought"
  assert list.length(sold) == 21 as "21 lines sold"
  let assert [missing] =
    list.filter(run.rows, fn(row) { row.buy == NotOffered })
    as "one line is not offered"
  assert missing.expected.item2_id == 12_078
    as "it is the deprecated Item2 12078"
  assert missing.sell == NotOffered as "its sale is not tried"
  list.each(run.rows, fn(row) {
    case list.find(prices, fn(price) { price.0 == row.expected.item2_id }) {
      Ok(#(item, due)) -> {
        assert row.buy == Bought(spent: due)
          as {
            "the credits spent on "
            <> int.to_string(item)
            <> " are the shown price of the lot"
          }
        assert row.sell == Sold(gained: due)
          as {
            "the credits gained for "
            <> int.to_string(item)
            <> " are the price paid, which the open refund gives back"
          }
      }
      Error(Nil) -> Nil
    }
  })
}

/// The same vendor and a character with 0 credits: every offered line is refused with code 20
/// (not enough cash), the sale of what was not bought is not tried, and the one line that is
/// not offered stays so.
pub fn a_character_without_credits_is_refused_every_buy_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let run =
    support.run_vendor(creature_id: ingavak, player_faction: exile, credits: 0)
  let offered = list.filter(run.rows, fn(row) { row.expected.offered })
  assert list.length(offered) == 21 as "21 lines are offered"
  list.each(offered, fn(row) {
    assert row.buy == Refused(code: 20)
      as { "item " <> int.to_string(row.expected.item2_id) <> " is refused 20" }
    assert row.sell == NotTried as "no stack was bought, so none is sold"
  })
}

/// A Dominion character (166) at vendor 27039 (faction 170, friendly to the Dominion): the
/// window opens, and each line is what its row's expectation says: 21 bought and sold, the
/// deprecated item not offered.
pub fn a_dominion_character_at_a_dominion_vendor_gets_the_rows_answers_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let run =
    support.run_vendor(
      creature_id: 27_039,
      player_faction: dominion,
      credits: support.ample_credits,
    )
  assert run.vendor_faction == 170 as "Creature2 27039 holds faction 170"
  assert list.length(run.rows) == 22 as "22 stock rows"
  list.each(run.rows, fn(row) {
    assert answer.word(answer: row.buy)
      == expect.buy_word(expected: row.expected)
      as { "the buy of " <> int.to_string(row.expected.item2_id) }
    assert answer.word(answer: row.sell)
      == expect.sale_word(expected: row.expected)
      || row.buy == NotOffered
      as { "the sale of " <> int.to_string(row.expected.item2_id) }
  })
}

/// A Dominion character at an Exile vendor (faction 171): the client's check refuses the
/// window with code 62 (the existing vendor facts: a vendor that is hostile to the player), the
/// sweep records that as a line of every row, and the sale is not tried.
pub fn a_character_of_the_other_faction_is_refused_the_window_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let run =
    support.run_vendor(
      creature_id: ingavak,
      player_faction: dominion,
      credits: support.ample_credits,
    )
  assert run.vendor_faction == 171 as "Creature2 28739 holds faction 171"
  assert list.length(run.rows) == 22 as "a refused window still lists every row"
  list.each(run.rows, fn(row) {
    assert row.buy == WindowRefused(code: 62)
      as "the window is refused with code 62 and the sweep goes on"
    assert row.sell == NotTried as "no stack was bought"
  })
}

/// The sale of the stack just bought gave what the 0xBA entry says (the sweep reads the two
/// and calls a difference a mismatch), and the Buyback list the window sends when it is opened
/// again holds the last sale's entry.
pub fn a_sale_pays_what_its_buyback_entry_says_and_the_list_holds_it_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let run =
    support.run_vendor(
      creature_id: ingavak,
      player_faction: exile,
      credits: support.ample_credits,
    )
  let sold =
    list.filter_map(run.rows, fn(row) {
      case row.sell {
        Sold(gained:) -> Ok(#(row.expected.item2_id, gained))
        _ -> Error(Nil)
      }
    })
  let assert Ok(#(item, gained)) = list.last(sold) as "the sweep sold items"
  assert list.any(run.buyback, fn(entry) {
    entry.item_id == item && entry.amount_1 == gained
  })
    as "the Buyback list holds the last sale, for the credits it gave"
  assert list.all(run.buyback, fn(entry: buyback_entry.BuybackEntry) {
    entry.currency_type_1 == 1
  })
    as "every entry is paid in credits"
}
