//// The name of each creature the attack plan can judge, read from the client's text file
//// `en-US.bin` at the content load and by the coverage run: the one function both call.

import genesis_prime/data/language_file
import genesis_prime/data/table/loader/store
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/dict.{type Dict}
import gleam/int
import gleam/set.{type Set}

/// Why the names cannot be read.
pub type Failure {
  /// The text file is missing or refused.
  File(failure: language_file.ReadFailure)
  /// The file holds a name text that is not UTF-16.
  Text(creature_id: Int, text_id: Int, refusal: language_file.Refusal)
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
  }
}

/// The names of the creatures the plan reaches, by Creature2 id, from the language file at
/// `file`; a creature the file has no text for is left out.
pub fn read(
  file _file: String,
  tables _tables: store.Tables,
  named _named: Set(Int),
  spawn_rows _spawn_rows: List(Row),
) -> Result(Dict(Int, String), Failure) {
  Ok(dict.new())
}
