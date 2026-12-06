//// A row of a content table that the load refuses, named by its table, its key
//// and the rule it breaks. The load collects every refusal of every table, logs
//// them all and then stops the start, so one bad row shows its neighbours
//// (genesis_prime/root/content/content).

import gleam/int
import gleam/list
import gleam/result

/// One refused row: the table's name, the row's key and the rule it breaks, in
/// words.
pub type Refusal {
  Refusal(table: String, row: Row, rule: String)
}

/// The key a content table names its rows by: a number (a spawn, a creature
/// kind) or a name (a game number).
pub type Row {
  RowId(id: Int)
  RowName(name: String)
}

/// The refusal as one line of the log and of the message the start stops with.
pub fn describe(refusal refusal: Refusal) -> String {
  "the table "
  <> refusal.table
  <> " row "
  <> case refusal.row {
    RowId(id:) -> int.to_string(id)
    RowName(name:) -> name
  }
  <> " is refused: "
  <> refusal.rule
}

/// The refusal of each row `rule` refuses, in row order: the row named by its `id_of` number
/// and the first rule it breaks. `rule` gives `Error(Nil)` for a row it takes.
pub fn of_rows(
  table table: String,
  rows rows: List(row),
  id_of id_of: fn(row) -> Int,
  rule rule: fn(row) -> Result(String, Nil),
) -> List(Refusal) {
  list.filter_map(rows, fn(row) {
    rule(row)
    |> result.map(fn(broken) {
      Refusal(table:, row: RowId(id_of(row)), rule: broken)
    })
  })
}

/// The rows `rule` takes, leaving out the ones it refuses.
pub fn taken(
  rows rows: List(row),
  rule rule: fn(row) -> Result(String, Nil),
) -> List(row) {
  list.filter(rows, fn(row) { result.is_error(rule(row)) })
}
