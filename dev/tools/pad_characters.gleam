//// Many characters of one account, made with one statement, for a test or a load run that
//// needs more than it can make one by one.

import gleam/int
import gleam/list
import gleam/string

/// The digits 0 to 9 as the letters a name may hold.
const letters = "abcdefghij"

/// The number of the character whose name `insert_statement` made, in a statement that reads
/// the character table as `character`.
pub const number_sql =
  "translate(substring(character.name from 5), 'abcdefghij', '0123456789')::int"

/// The name of the `number`th character: "Pad " and the number's four digits as the letters a
/// to j, since a name holds no digit.
pub fn name(number number: Int) -> String {
  "Pad "
  <> {
    list.map([1000, 100, 10, 1], fn(place) {
      string.slice(from: letters, at_index: number / place % 10, length: 1)
    })
    |> string.concat
  }
}

/// The statement that inserts `count` characters of the account, numbered from 1 in the order
/// of their ids and named by `name`.
pub fn insert_statement(
  account_id account_id: Int,
  count count: Int,
) -> String {
  "insert into \"character\".\"character\" (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select "
  <> int.to_string(account_id)
  <> ", 'Pad ' || translate(lpad(n::text, 4, '0'), '0123456789', '"
  <> letters
  <> "'), 1, 3, 1, 166, 9, 2, 1387, 1100, 1.5, 2.5, 3.5, 4 from generate_series(1, "
  <> int.to_string(count)
  <> ") as n order by n"
}
