//// The name of each creature the attack plan can judge, read from the client's text file
//// `en-US.bin` at the content load and by the coverage run: the one function both call.

import genesis_prime/data/language_file
import genesis_prime/data/table/loader/store
import genesis_prime/shared/creature/creature_attack_guess
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set.{type Set}

/// Why the names cannot be read.
pub type Failure {
  /// The text file is missing or refused.
  File(failure: language_file.ReadFailure)
  /// The file holds a name text that is not UTF-16.
  Text(creature_id: Int, text_id: Int, refusal: language_file.Refusal)
  /// The reader gave no answer within `within_ms`, so it was ended.
  TimedOut(file: String, within_ms: Int)
  /// The reader ended without an answer.
  ReaderEnded(file: String)
}

/// The names read: each creature's name by its Creature2 id, and the creatures whose name text
/// id is not 0 yet the file holds no text for, as `#(creature id, text id)` in creature order.
/// Text id 0 means the creature has no name, so it is in neither.
pub type Names {
  Names(named: Dict(Int, String), lacking: List(#(Int, Int)))
}

/// The sentence for a failure.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    File(failure:) -> language_file.describe_failure(failure:)
    Text(creature_id:, text_id:, refusal:) ->
      "the name text "
      <> int.to_string(text_id)
      <> " of creature "
      <> int.to_string(creature_id)
      <> ": "
      <> language_file.describe(refusal:)
    TimedOut(..) | ReaderEnded(..) -> ""
  }
}

/// The names of the creatures the plan reaches, by Creature2 id, from the language file at
/// `file`. The file is read inside a process of its own that ends with the lookups, so the 52 MB
/// binary is not kept past them; only the few names come back.
pub fn read(
  file file: String,
  tables tables: store.Tables,
  named named: Set(Int),
  spawn_rows spawn_rows: List(Row),
) -> Result(Names, Failure) {
  let ids = creature_attack_guess.name_ids(tables:, named:, spawn_rows:)
  read_within(file:, within_ms: reader_deadline_ms, reader: fn() {
    names_in(file:, ids:)
  })
}

/// How long the name read may take before it is ended: the server's own guess.
pub const reader_deadline_ms = 60_000

/// The answer of `reader`, run in a process of its own that is ended at `within_ms`, for the
/// text file `file`.
pub fn read_within(
  file file: String,
  within_ms within_ms: Int,
  reader reader: fn() -> Result(Names, Failure),
) -> Result(Names, Failure) {
  let _ = #(file, within_ms, reader)
  panic as "stub"
}

/// The names of the creatures `ids` gives (Creature2 id to name text id) from the language file
/// at `file`, read in the caller's process.
pub fn names_in(
  file file: String,
  ids ids: Dict(Int, Int),
) -> Result(Names, Failure) {
  use language <- result.try(
    language_file.read_file(file:) |> result.map_error(File),
  )
  dict.to_list(ids)
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.try_fold(Names(dict.new(), []), fn(found, entry) {
    let #(creature_id, text_id) = entry
    case text_id {
      // Text id 0 is no text: the creature has no name by design.
      0 -> Ok(found)
      _ ->
        case language_file.text(file: language, text_id:) {
          Error(refusal) -> Error(Text(creature_id:, text_id:, refusal:))
          Ok(None) ->
            Ok(
              Names(..found, lacking: [#(creature_id, text_id), ..found.lacking]),
            )
          Ok(Some(name)) ->
            Ok(
              Names(..found, named: dict.insert(found.named, creature_id, name)),
            )
        }
    }
  })
  |> result.map(fn(found) {
    Names(..found, lacking: list.reverse(found.lacking))
  })
}
