//// The store's content tables as the server reads them at start, and the catalog in one
//// persistent term under the load's key.

import genesis_prime/character/item_store/store_catalog.{type Catalog}
import genesis_prime/data/table/loader/store.{type Key}

/// The tables' name in the log and in a term.
pub const table = "store_catalog"

/// Writes the catalog under the key, once.
pub fn put(key key: Key, catalog catalog: Catalog) -> Nil {
  store.put_content(key:, table:, id: 0, value: catalog)
}

/// The catalog the load put under the key.
pub fn catalog(key key: Key) -> Catalog {
  store.content(key:, table:, id: 0)
}
