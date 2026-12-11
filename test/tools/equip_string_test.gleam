//// The server's equip string for a profile, which the session verdict compares with the string
//// the client's add-on saves. Expected values come from these places.
//// - The add-on sweeps the item ids 1 to `GenesisEquipSweepLastId`, the Item2 table's last id (the
////   header's row count, read from Item2.tbl), and saves one character of "0123x" for each, in
////   order; the server writes one character of "0123x?" for each id of the same range.
//// - The sweep range of the real client tables is 93,022 ids (the last Item2 id).
//// - Each character is the digit of `tools/equip_digit` for the wearer of
////   `tools/equip_string.wearer_of`, so the string and the digit rule never disagree.
//// - A profile whose class the Class table lacks has no wearer, so no string.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import tools/equip_digit
import tools/equip_string.{Profile}
import tools/owned_test
import unitest

pub fn the_tool_prints_one_digit_per_item_id_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let profile = Profile(faction_id: 166, class_id: 2, level: 30)
  let assert Ok(text) = equip_string.string_of(tables:, profile:)
  let characters = string.to_graphemes(text)
  assert list.length(characters) == 93_022
    as "one character for each id from 1 to the last Item2 id, 93,022"
  assert list.all(characters, fn(character) {
    string.contains("0123x?", character)
  })
    as "every character is one of 0, 1, 2, 3, x and ?"
  assert equip_string.last_id(tables) == 93_022 as "the sweep's last id"
  let assert Ok(wearer) = equip_string.wearer_of(tables:, profile:)
  let sample = [1, 5894, 7245, 50_770, 74_914, 93_022]
  assert list.map(sample, fn(id) {
      list.drop(characters, id - 1) |> list.first |> result.unwrap("")
    })
    == list.map(sample, fn(id) {
      equip_digit.digit_of(tables:, item2_id: id, wearer:)
    })
    as "the id's place in the string holds the shared builder's digit for the id"
  assert list.length(
      list.filter(characters, fn(character) { character == "x" }),
    )
    == 93_022 - list.length(item2.all(tables))
    as "x marks exactly the ids with no row in the 72,106 Item2 rows"
  assert item2.get(tables, id: Item2Id(93_022)) |> result.is_ok
    as "the last id has a row"
  assert equip_string.string_of(
      tables:,
      profile: Profile(faction_id: 166, class_id: 99, level: 30),
    )
    == Error(equip_string.UnknownClass(class_id: 99))
    as "an unknown class fails the load instead of printing a string"
}
