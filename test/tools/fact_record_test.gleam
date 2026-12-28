//// The coverage measure's reader of the client's facts (`tools/coverage/fact_record`).

import envoy
import gleam/dict
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import simplifile
import support/planted_table
import tools/coverage/fact_record.{Guess, Sure}
import tools/owned_test

pub fn the_coverage_measure_reads_a_record_of_the_folder_test() -> Nil {
  use <- owned_test.run(5000)
  use references <- planted_table.with_folder(result.unwrap(
    envoy.get("TMPDIR"),
    "/tmp",
  ))
  let assert Ok(Nil) =
    simplifile.write(
      references <> "/client-facts.toml",
      "[\"Old.a\"]\nstatement = \"old\"\ngrade = \"sure\"\n",
    )
  let names = fn() {
    let assert Ok(facts) = fact_record.read_from(references:)
      as "the planted facts read"
    list.sort(dict.keys(facts), string.compare)
  }
  assert names() == ["Old.a"] as "a fact file with no folder beside it"
  let assert Ok(Nil) = simplifile.create_directory(references <> "/facts")
  let assert Ok(Nil) =
    simplifile.write(
      references <> "/facts/rune-fill.toml",
      "[\"Topic.b\"]\nstatement = \"topic\"\ngrade = \"guess\"\ngap = \"g\"\n",
    )
  assert names() == ["Old.a", "Topic.b"]
  let assert Ok(facts) = fact_record.read_from(references:)
  assert fact_record.grade_of(facts:, key: "Old.a") == option.Some(Sure)
  assert fact_record.grade_of(facts:, key: "Topic.b") == option.Some(Guess)
}
