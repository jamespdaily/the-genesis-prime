//// The fact file read as records (`tools/coverage/fact_record`): the statement, grade
//// and gap of each record, and the tests' reader of them (`fact_file`).
//// - `0x140566ad0` is graded sure and states no gap: the fact file's record of the flat part
////   of the client's value formula.

import envoy
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile
import support/fact_file.{NoRecord}
import support/planted_table
import tools/coverage/fact_record.{
  BadRecord, FairlySure, Guess, NotToml, Record, Sure,
}
import tools/owned_test

const planted =
  "
[\"first\"]
statement = \"What the first holds.\"
proof = \"Where.\"
grade = \"guess\"
gap = \"What is open.\"

[\"second\"]
statement = \"What the second holds.\"
proof = \"Where.\"
grade = \"fairly sure\"

[\"third\"]
statement = \"What the third holds.\"
proof = \"Where.\"
grade = \"sure\"
"

pub fn a_records_statement_grade_and_gap_are_read_when_it_has_them_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(facts) = fact_record.parse(text: planted)
    as "the planted text is a fact file"
  assert dict.get(facts, "first")
    == Ok(Record(
      statement: "What the first holds.",
      grade: Some(Guess),
      gap: Some("What is open."),
    ))
    as "a record with a gap holds it"
  assert fact_record.grade_of(facts:, key: "second") == Some(FairlySure)
    as "the grade of a record with no gap"
  assert fact_record.gap_of(facts:, key: "second") == None
    as "a record states a gap or none"
  assert fact_record.grade_of(facts:, key: "third") == Some(Sure)
  assert fact_record.grade_of(facts:, key: "missing") == None
    as "a record that is not there has no grade"
  assert !fact_record.has_record(facts:, key: "missing")
  assert fact_record.has_record(facts:, key: "first")
}

pub fn a_record_with_a_grade_the_checker_does_not_allow_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  assert fact_record.parse(
      text: "[\"odd\"]\nstatement = \"S.\"\ngrade = \"likely\"\n",
    )
    == Error(BadRecord(name: "odd"))
    as "a grade is sure, fairly sure or guess"
  assert fact_record.parse(text: "[\"odd\"]\nproof = \"P.\"\n")
    == Error(BadRecord(name: "odd"))
    as "a record states what it holds"
}

pub fn the_tests_reader_gives_a_records_grade_and_gap_and_names_a_missing_record_test() -> Nil {
  use <- owned_test.run(5000)
  assert fact_file.grade_of(record: "0x140566ad0") == Ok(Some(Sure))
    as "the formula's flat part is graded sure"
  assert fact_file.gap_of(record: "0x140566ad0") == Ok(None)
    as "and states no gap"
  assert fact_file.grade_of(record: "no.such.record")
    == Error(NoRecord(name: "no.such.record"))
  assert fact_file.gap_of(record: "no.such.record")
    == Error(NoRecord(name: "no.such.record"))
}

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
  assert fact_record.grade_of(facts:, key: "Old.a") == Some(Sure)
  assert fact_record.grade_of(facts:, key: "Topic.b") == Some(Guess)
  let assert Ok(Nil) =
    simplifile.write(
      references <> "/facts/salvage.toml",
      "[\"Old.a\"]\nstatement = \"again\"\ngrade = \"sure\"\n",
    )
  assert fact_record.read_from(references:) == Error(NotToml)
    as "a key in two files is refused"
}
