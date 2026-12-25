//// Migration 0114 (`priv/migrations/0114_chat_channel_slot.sql`): the places characters held in
//// custom channels before they had a saved number are numbered for each character in the order
//// it joined them, the channel's id on a tie.

import gleam/list
import gleam/string
import support/content_support
import support/database_support
import tools/owned_test
import unitest

/// The character's id, the channel's id and the value of `column` of each place, by character
/// and channel.
fn places(database database: String, column column: String) -> List(String) {
  content_support.psql(
    database:,
    sql: "select character_id || ' ' || channel_id || ' ' || coalesce("
      <> column
      <> "::text, 'none') from \"character\".character_chat_member order by character_id, channel_id",
  )
  |> string.split("\n")
}

pub fn the_channel_migration_numbers_old_places_in_join_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let database =
    database_support.database_before_migration(
      on: shared,
      called: "chat_channel_slot",
    )
  // Two characters and three channels. The first character joined channel 3, then 1, then 2;
  // the second joined channels 2 and 1 at the same moment.
  [
    "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ('login-1', '\\x01', '\\x02', '01234567-89ab-cdef-0123-456789abcdef')",
    "insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select account_id, name, 1, 3, 1, 166, 9, 2, 1387, 1100, 1.5, 2.5, 3.5, 4 from account cross join (values ('Zed Qu'), ('Abe Cd')) as made (name) order by name desc",
    "insert into \"character\".character_chat_channel (name) values ('One'), ('Two'), ('Three')",
    "insert into \"character\".character_chat_member (channel_id, character_id, joined_at) select channel.channel_id, character.character_id, joined.at::timestamptz from (values ('Three', 'Zed Qu', '2026-01-01'), ('One', 'Zed Qu', '2026-01-02'), ('Two', 'Zed Qu', '2026-01-03'), ('Two', 'Abe Cd', '2026-01-04'), ('One', 'Abe Cd', '2026-01-04')) as joined (channel, character, at) join \"character\".character_chat_channel as channel on channel.name = joined.channel join character on character.name = joined.character",
  ]
  |> list.each(fn(sql) {
    let _printed = content_support.psql(database:, sql:)
    Nil
  })

  let assert Ok(_) =
    database_support.migrate(with: shared.settings, database:, arguments: [])
    as "the migration applies"

  let assert [a, b, c, d, e] = places(database:, column: "slot")
    as "five places"
  let numbered =
    list.map([a, b, c, d, e], fn(line) {
      let assert [_, channel, number] = string.split(line, " ")
        as "three values"
      #(channel, number)
    })
  assert numbered
    == [#("1", "2"), #("2", "3"), #("3", "1"), #("1", "1"), #("2", "2")]
}
