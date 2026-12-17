//// The vendor sweep on a whole server: a character stands beside one vendor on a server and a
//// database of its own, the vendors are read from the migrated database through the real
//// `vendor.select`, and the sweep opens the window and buys and sells each item it lists.
//// These tests read the two refusals the gate part's runs do not meet (a character with no
//// credits, a window refused by faction); the gate part holds every row's buy and sales to the
//// client's prices.

import bots/vendor_sweep/answer.{NotTried, Refused, WindowRefused}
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

// Whole server: a bot with 0 credits at a vendor on a real connection is refused every offered line with code 20, and the sale is not tried
/// The same vendor and a character with 0 credits: every offered line is refused with code 20
/// (not enough cash), the sale of what was not bought is not tried, and the one line that is
/// not offered stays so.
pub fn a_character_without_credits_is_refused_every_buy_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("vendor_sweep")
  use <- unitest.guard(client_tables.present())
  let run =
    support.run_vendor(creature_id: ingavak, player_faction: exile, credits: 0)
  let offered = list.filter(run.rows, fn(row) { row.expected.offered })
  assert list.length(offered) == 21 as "21 lines are offered"
  list.each(offered, fn(row) {
    assert row.buy == Refused(code: 20)
      as { "item " <> int.to_string(row.expected.item2_id) <> " is refused 20" }
    assert row.refund == NotTried && row.sell == NotTried
      as "no stack was bought, so none is sold"
  })
}

// Whole server: a bot of the other faction at a vendor on a real connection is refused the window with code 62, and the sweep goes on
/// A Dominion character at an Exile vendor (faction 171): the client's check refuses the
/// window with code 62 (the existing vendor facts: a vendor that is hostile to the player), the
/// sweep records that as a line of every row, and the sale is not tried.
pub fn a_character_of_the_other_faction_is_refused_the_window_test() -> Nil {
  use <- owned_test.run(60_000)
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
    assert row.refund == NotTried && row.sell == NotTried
      as "no stack was bought"
  })
}
