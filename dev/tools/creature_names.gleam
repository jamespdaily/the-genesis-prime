//// The name of each Creature2 row as the client's text file gives it, for the developer tools
//// and the tests: the load of the server takes the same names through `content.load`'s `names`.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store
import gleam/option.{None, Some}
import gleam/result
import tools/language_file

/// The name of every Creature2 row as `en-US.bin` gives it (the file is read once for the
/// returned function), "" for a creature with no row or no text; or why the file is refused. A
/// text the file refuses stops the run.
pub fn read(
  tables tables: store.Tables,
) -> Result(fn(Int) -> String, language_file.ReadFailure) {
  use file <- result.map(language_file.read_client_file())
  fn(creature_id) {
    case creature2.get(tables, Creature2Id(creature_id)) {
      Error(Nil) -> ""
      Ok(creature) ->
        case
          language_file.text(file:, text_id: creature.localized_text_id_name)
        {
          Ok(Some(name)) -> name
          Ok(None) -> ""
          Error(refusal) -> panic as language_file.describe(refusal:)
        }
    }
  }
}

/// The words of a failure to read the text file.
pub fn describe(failure failure: language_file.ReadFailure) -> String {
  case failure {
    language_file.Unreadable(file:, reason:) ->
      "the client's text file " <> file <> " is unreadable: " <> reason
    language_file.Refused(refusal:) -> language_file.describe(refusal:)
  }
}
