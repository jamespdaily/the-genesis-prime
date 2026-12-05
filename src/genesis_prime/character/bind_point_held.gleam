//// The bind point a character enters with: the id the store holds, kept when the BindPoint
//// table has a row for it and dropped (sent as 0, the saved value left alone) when it has none,
//// as the client's `HasBindPoint` (0x1406fbe80) would find no row for it either.

import genesis_prime/data/table/loader/store as table_store

/// The id the character holds from the stored one, and the stored id when it was dropped.
pub type Judged {
  Judged(held: Int, dropped: List(Int))
}

/// The id the entry holds and sends, from the id the store holds.
pub fn judged(
  tables _tables: table_store.Tables,
  stored _stored: Int,
) -> Judged {
  Judged(held: 0, dropped: [])
}

/// What a dropped id says in the entry's warning.
pub fn dropped_text(dropped dropped: List(Int)) -> String {
  case dropped {
    [] -> ""
    _ -> "a saved bind point with no BindPoint row"
  }
}
