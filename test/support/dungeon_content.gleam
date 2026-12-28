//// The built dungeons for a test whose tables come from no content load.

import genesis_prime/data/table/loader/store
import genesis_prime/root/content/dungeon as content_dungeon
import support/database_support
import support/owned_key

/// `tables` naming a key that holds the built dungeons and their events, as a load's tables name
/// its own. The terms are put once for the run.
pub fn named(tables tables: store.Tables) -> store.Tables {
  let key =
    database_support.once("built_dungeons_key", fn() {
      let key = owned_key.new_shared_key()
      content_dungeon.put(key:)
      key
    })
  store.with_content(tables:, key:)
}
