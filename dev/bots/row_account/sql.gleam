//// This module contains the code to run the sql queries defined in
//// `./dev/bots/row_account/sql`.
//// > 🐿️ This module was generated automatically using v4.7.0 of
//// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
////

import gleam/dynamic/decode
import pog

/// A row you get from running the `insert_row_account` query
/// defined in `./dev/bots/row_account/sql/insert_row_account.sql`.
///
/// > 🐿️ This type definition was generated automatically using v4.7.0 of the
/// > [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub type InsertRowAccountRow {
  InsertRowAccountRow(account_id: Int)
}

/// Makes a row's account when the database has none: the login name ($1), the
/// salt ($2) and verifier ($3) of its password and the game account id ($4) as
/// its 8-4-4-4-12 text. Gives the new account's id, and no row for a login name
/// already there, whose account is left as it is.
///
/// > 🐿️ This function was generated automatically using v4.7.0 of
/// > the [squirrel package](https://github.com/giacomocavalieri/squirrel).
///
pub fn insert_row_account(
  db: pog.Connection,
  arg_1: String,
  arg_2: BitArray,
  arg_3: BitArray,
  arg_4: String,
) -> Result(pog.Returned(InsertRowAccountRow), pog.QueryError) {
  let decoder = {
    use account_id <- decode.field(0, decode.int)
    decode.success(InsertRowAccountRow(account_id:))
  }

  "-- Makes a row's account when the database has none: the login name ($1), the
-- salt ($2) and verifier ($3) of its password and the game account id ($4) as
-- its 8-4-4-4-12 text. Gives the new account's id, and no row for a login name
-- already there, whose account is left as it is.
insert into account (login_name, srp_salt, srp_verifier, game_account_id)
values ($1, $2, $3, $4::text::uuid)
on conflict (login_name) do nothing
returning account_id;
"
  |> pog.query
  |> pog.parameter(pog.text(arg_1))
  |> pog.parameter(pog.bytea(arg_2))
  |> pog.parameter(pog.bytea(arg_3))
  |> pog.parameter(pog.text(arg_4))
  |> pog.returning(decoder)
  |> pog.execute(db)
}
