//// The bind point a character enters with: the id the store holds, kept when the BindPoint
//// table has a row for it and dropped (sent as 0, the saved value left alone) when it has none,
//// as the client's `HasBindPoint` (0x1406fbe80) would find no row for it either.

import genesis_prime/data/table/bind_point
import genesis_prime/data/table/id.{BindPointId}
import genesis_prime/data/table/loader/store as table_store
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// The id the character holds from the stored one, and the stored id when it was dropped.
pub type Judged {
  Judged(held: Int, dropped: List(Int))
}

/// The id the entry holds and sends, from the id the store holds.
pub fn judged(tables tables: table_store.Tables, stored stored: Int) -> Judged {
  case stored {
    0 -> Judged(held: 0, dropped: [])
    _ ->
      case result.is_ok(bind_point.get(tables:, id: BindPointId(stored))) {
        True -> Judged(held: stored, dropped: [])
        False -> Judged(held: 0, dropped: [stored])
      }
  }
}

/// What a dropped id says in the entry's warning.
pub fn dropped_text(dropped dropped: List(Int)) -> String {
  case dropped {
    [] -> ""
    _ ->
      "the BindPoint table has no row for the bind point "
      <> string.join(list.map(dropped, int.to_string), ", ")
      <> ", which was dropped"
  }
}
