//// The zone exits of the migration's rows, for a test whose tables come from no content load.

import genesis_prime/data/table/loader/store
import genesis_prime/data/world/soldier_event
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/root/content/zone_exit as content_zone_exit
import genesis_prime/shared/player/zone_exit
import support/content_support
import support/database_support
import support/dungeon_content
import support/fixture_tables
import support/owned_key

/// The rows of a migrated database of the test's own.
pub fn migrated_rows() -> List(zone_exit.Row) {
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_zone_exit.rows(content_support.connect(database:))
    as "the query ran"
  rows
}

/// The fixture's tables naming a key that holds the built dungeons and these exits, as a
/// load's tables name its own. The terms are erased with the test.
pub fn over(
  tables tables: store.Tables,
  exits exits: zone_exit.Exits,
) -> store.Tables {
  let key = owned_key.new_fixture_key()
  content_dungeon.put(key:, selected: dungeon_content.records())
  zone_exit.put(key:, exits:)
  content_soldier_event.put(key:, events: soldier_event.indexed(events: []))
  store.with_content(tables:, key:)
}

/// `tables` with the exits the load takes of the migration's rows.
pub fn migrated(tables tables: store.Tables) -> store.Tables {
  let assert Ok(exits) =
    zone_exit.select(rows: migrated_rows(), tables: fixture_tables.shared())
    as "the load takes the migration's rows"
  over(tables:, exits:)
}
