//// The load's check of the rune rows, over the client's whole tables: a rune's crafting group
//// mask is that of its one property (`0x14040e460`), so no rune of the tables that is not a
//// proxy has two stats.

import genesis_prime/shared/item/rune_fit
import gleam/list
import support/client_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn no_live_rune_has_two_stats_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let requirements = rune_fit.requirements()
  assert requirements != [] as "the load checks the rune rows"
  let tables = client_tables.shared()
  assert list.flat_map(requirements, fn(requirement) {
      requirement.missing(tables)
    })
    == []
}
