//// The client's fact files as records: the one Gleam reader of them. A record holds
//// its statement, its grade and, where the record states one, its gap, which is
//// the question the record leaves open. The coverage measure and the tests ask it
//// whether a cited fact exists, how sure it is and what it leaves open.
////
//// ```
//// client-facts.toml ─┐
////                    ├─▶ parse ─▶ Facts (record name ─▶ Record) ─▶ has_record, grade_of, gap_of
//// facts/*.toml ──────┘
//// ```
////
//// - **A record's name is its whole table key**, dots included: the fact checker's
////   `check_facts.py` loads the same files and enforces each record's fields.

import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import tom

/// The folder that holds the fact file and the folder of the topics' files.
const references_folder = ".claude/skills/decoding-the-client/references"

/// How sure a record is.
pub type Grade {
  Sure
  FairlySure
  Guess
}

/// One record of the fact file: what it states, how sure it is and the question it
/// leaves open, when it names one.
pub type Record {
  Record(statement: String, grade: Option(Grade), gap: Option(String))
}

/// Every record of the fact file by its name.
pub type Facts =
  Dict(String, Record)

/// Why the fact file could not be read.
pub type FactFileError {
  /// The file could not be read from disk.
  Unreadable
  /// The text is not TOML, which a key that stands twice is not.
  NotToml
  /// A record is not a table of the text fields the checker allows.
  BadRecord(name: String)
}

/// The fact files of the repository, read from disk.
pub fn read() -> Result(Facts, FactFileError) {
  read_from(references: references_folder)
}

/// The records of the fact files of a references folder: `client-facts.toml` and
/// each `.toml` file of `facts/`, which may be absent. The texts are read as one
/// document, so a key in two files is refused as TOML refuses a table that stands
/// twice.
pub fn read_from(
  references references: String,
) -> Result(Facts, FactFileError) {
  let folder = references <> "/facts"
  use topics <- result.try(case simplifile.read_directory(folder) {
    Ok(names) ->
      Ok(
        list.filter(names, string.ends_with(_, ".toml"))
        |> list.sort(string.compare)
        |> list.map(fn(name) { folder <> "/" <> name }),
      )
    Error(simplifile.Enoent) -> Ok([])
    Error(_) -> Error(Unreadable)
  })
  use texts <- result.try(
    list.try_map(
      [references <> "/client-facts.toml", ..topics],
      simplifile.read,
    )
    |> result.replace_error(Unreadable),
  )
  parse(text: string.join(texts, "\n"))
}

/// The records of a fact file's text.
pub fn parse(text text: String) -> Result(Facts, FactFileError) {
  use document <- result.try(tom.parse(text) |> result.replace_error(NotToml))
  dict.to_list(document)
  |> list.try_map(record_of)
  |> result.map(dict.from_list)
}

fn record_of(
  entry: #(String, tom.Toml),
) -> Result(#(String, Record), FactFileError) {
  let #(name, value) = entry
  let bad = BadRecord(name:)
  case value {
    tom.Table(fields) | tom.InlineTable(fields) -> {
      use statement <- result.try(
        tom.get_string(fields, ["statement"]) |> result.replace_error(bad),
      )
      use grade <- result.try(case tom.get_string(fields, ["grade"]) {
        Ok("sure") -> Ok(Some(Sure))
        Ok("fairly sure") -> Ok(Some(FairlySure))
        Ok("guess") -> Ok(Some(Guess))
        Ok(_) | Error(tom.WrongType(..)) -> Error(bad)
        Error(tom.NotFound(_)) -> Ok(None)
      })
      use gap <- result.map(case tom.get_string(fields, ["gap"]) {
        Ok(gap) -> Ok(Some(gap))
        Error(tom.WrongType(..)) -> Error(bad)
        Error(tom.NotFound(_)) -> Ok(None)
      })
      #(name, Record(statement:, grade:, gap:))
    }
    _ -> Error(bad)
  }
}

/// Whether the facts hold a record named `key`.
pub fn has_record(facts facts: Facts, key key: String) -> Bool {
  dict.has_key(facts, key)
}

/// The record `key`'s grade, or `None` when it has no record or no grade.
pub fn grade_of(facts facts: Facts, key key: String) -> Option(Grade) {
  dict.get(facts, key)
  |> result.map(fn(record) { record.grade })
  |> option.from_result
  |> option.flatten
}

/// The record `key`'s gap, or `None` when it has no record or states no gap.
pub fn gap_of(facts facts: Facts, key key: String) -> Option(String) {
  dict.get(facts, key)
  |> result.map(fn(record) { record.gap })
  |> option.from_result
  |> option.flatten
}
