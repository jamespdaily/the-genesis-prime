//// The built dungeons and their events as the server holds them: two content terms under a
//// load's key, built from the records in code. Tables that name the key read them.
////
//// ```
//// content.load ─▶ put(key); its tables name the key (`store.with_content`)
//// a rule that holds those tables ─▶ genesis_prime/data/world/dungeon, dungeon_event: read
//// ```

import genesis_prime/data/table/loader/store.{type Key}
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event

/// Puts the dungeons and their events under the key, once.
pub fn put(key key: Key) -> Nil {
  store.put_content(
    key:,
    table: dungeon.content_table,
    id: 0,
    value: dungeon.built(),
  )
  store.put_content(
    key:,
    table: dungeon_event.content_table,
    id: 0,
    value: dungeon_event.built(),
  )
}

/// `tables` naming a key of their own that holds them, for a tool that reads dungeons and runs
/// no content load. The terms stay for the life of the VM, so it is called once in a run.
pub fn beside(tables tables: store.Tables) -> store.Tables {
  let key = store.new_key()
  put(key:)
  store.with_content(tables:, key:)
}
