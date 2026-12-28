//// The server_proxy content table (migration 0018, `genesis_prime/root/content/server_proxy`):
//// the seed row and the table's own refusals. Expected values come from these places:
//// - Two rows, each a server choice: Pulse Blast's Spell4Base 26468, go 1 (its striking go,
////   SpellPhase 5391), cast 42148; and Ricochet's Spell4Base 25626, go 0 (its one go), cast
////   35741, which holds its 20 Volatility (row 72569).
//// - The client keeps phase rows below 32 (`0x14055e180`), so a phase is 0 to 31.
//// - The pattern of `class_resource` (migration 0011): a world-database row names its source
////   row, and a repeated key and an unknown source are refused by the table.

import genesis_prime/root/content/server_proxy as content_server_proxy
import genesis_prime/shared/spell/server_proxy.{Row}
import gleam/list
import gleam/string
import support/content_support
import support/database_support
import tools/owned_test

pub fn a_migrated_database_holds_the_seed_row_with_its_source_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_server_proxy.rows(db: content_support.connect(database:))
    as "the query ran"
  assert rows
    == [
      Row(spell4_base_id: 25_626, phase: 0, spell4_id: 35_741),
      Row(spell4_base_id: 26_468, phase: 1, spell4_id: 42_148),
    ]
    as "the server's choices: Ricochet's go casts 35741, Pulse Blast's striking go 42148"
  assert content_support.count(
      database:,
      sql: "select count(*) from server_proxy where source = 'server_choice' and source_row is null",
    )
    == 2
    as "each row is the server's choice"
}

pub fn the_database_refuses_each_bad_row_under_its_own_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  list.each(
    [
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (1, 32, 2, 'server_choice')",
        "server_proxy_phase_is_below_32",
      ),
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (1, -1, 2, 'server_choice')",
        "server_proxy_phase_is_below_32",
      ),
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (1, 0, 2, 'nobody')",
        "server_proxy_source_is_a_content_source",
      ),
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (26468, 1, 42148, 'server_choice')",
        "server_proxy_pkey",
      ),
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (0, 0, 2, 'server_choice')",
        "server_proxy_ids_are_positive",
      ),
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source, source_row) values (1, 0, 2, 'server_choice', 5)",
        "server_proxy_world_database_row_has_a_source_row",
      ),
      #(
        "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (1, 0, 2, 'world_database')",
        "server_proxy_world_database_row_has_a_source_row",
      ),
    ],
    fn(bad) {
      let assert Error(failed) =
        database_support.psql(
          with: database_support.settings(),
          database:,
          arguments: ["-c", bad.0],
        )
        as "the database refuses the row"
      assert string.contains(failed.output, bad.1)
        as "the refusal names its constraint"
    },
  )
}
