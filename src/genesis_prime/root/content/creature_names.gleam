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
/// `file`; a creature the file has no text for is left out. The file is read inside a process
/// of its own that ends with the lookups, so the 52 MB binary is not kept past them; only the
/// few names come back.
pub fn read(
  file file: String,
  tables tables: store.Tables,
  named named: Set(Int),
  spawn_rows spawn_rows: List(Row),
) -> Result(Dict(Int, String), Failure) {
  let ids = creature_attack_guess.name_ids(tables:, named:, spawn_rows:)
  let reply = process.new_subject()
  process.spawn(fn() { process.send(reply, names_in(file:, ids:)) })
  process.receive_forever(reply)
}

fn names_in(
  file file: String,
  ids ids: Dict(Int, Int),
) -> Result(Dict(Int, String), Failure) {
  use language <- result.try(
    language_file.read_file(file:) |> result.map_error(File),
  )
  list.try_fold(dict.to_list(ids), dict.new(), fn(found, entry) {
    let #(creature_id, text_id) = entry
    case language_file.text(file: language, text_id:) {
      Error(refusal) -> Error(Text(creature_id:, text_id:, refusal:))
      Ok(None) -> Ok(found)
      Ok(Some(name)) -> Ok(dict.insert(found, creature_id, name))
    }
  })
}
