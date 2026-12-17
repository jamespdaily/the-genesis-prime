//// What the tests of the saved bug reports and suggestions on the real store share
//// (`support_report_store_test`, `game_wire_report_test`): the rows of `"character".support_report`
//// read straight from the database, and the request that saves one. The columns are those of
//// `priv/migrations/0093_support_report.sql`.

import genesis_prime/platform/store/store.{type SupportAnswer}
import gleam/dynamic/decode
import gleam/option.{type Option}
import platform/store/account_store_support.{type Store}
import pog

/// A row of the table as the tests read it: whose it is, what kind, the numbers the client sent
/// (a number it sent as 0 is absent) and the text.
pub type Row {
  Row(
    report_id: Int,
    kind: String,
    character_id: Option(Int),
    subcategory_id: Option(Int),
    unit_id: Option(Int),
    quest_id: Option(Int),
    text: String,
  )
}

/// Every row of the table, by id.
pub fn rows(pool pool: pog.Connection) -> List(Row) {
  let assert Ok(returned) =
    pog.query(
      "select report_id, kind, character_id, subcategory_id, unit_id, quest_id, text from \"character\".support_report order by report_id",
    )
    |> pog.returning({
      use report_id <- decode.field(0, decode.int)
      use kind <- decode.field(1, decode.string)
      use character_id <- decode.field(2, decode.optional(decode.int))
      use subcategory_id <- decode.field(3, decode.optional(decode.int))
      use unit_id <- decode.field(4, decode.optional(decode.int))
      use quest_id <- decode.field(5, decode.optional(decode.int))
      use text <- decode.field(6, decode.string)
      decode.success(Row(
        report_id:,
        kind:,
        character_id:,
        subcategory_id:,
        unit_id:,
        quest_id:,
        text:,
      ))
    })
    |> pog.execute(pool)
    as "the report rows were read"
  returned.rows
}

/// The store's answer to saving `request`.
pub fn save(
  store store: Store,
  request request: store.SupportRequest,
) -> SupportAnswer {
  let assert store.ForSupport(answer) =
    account_store_support.ask(store:, request: store.Support(request:))
    as "a report request is answered with the answer of the support"
  answer
}
