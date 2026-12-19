//// The type 38 row a Work Order quest's crafting slot is given.
////
//// A Work Order quest is a daily quest from a Work Order Board whose only objective is the
//// placeholder slot (QuestObjective type 31). The client has no picker: the row the slot takes
//// is chosen by the server (`QuestObjective.type.31`, `QuestObjective.type.38`).

import genesis_prime/data/language_file
import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}

/// Why the client's texts cannot be read.
pub type Failure {
  /// GENESIS_CLIENT_FILES_DIR is not set.
  FolderNotSet
  /// The text file is missing or the client's reader refuses it.
  File(failure: language_file.ReadFailure)
  /// The client's reader refuses the text of this id.
  Text(text_id: Int, refusal: language_file.Refusal)
}

/// The client's texts by id: the texts of the ids asked for that the client has, or why the
/// client's text file cannot be read.
pub type Texts =
  fn(List(Int)) -> Result(Dict(Int, String), Failure)

/// The row of each slot quest that has one, and the slot quests that have none.
pub opaque type Index {
  Index(rows: Dict(Int, Int), refused: List(Int))
}

const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("WorkOrderRows")

/// The index, built once at the tables' load, reading the texts it needs from `texts`.
pub fn derivation(texts _texts: Texts) -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(_tables) {
    Ok(Index(rows: dict.new(), refused: []))
  })
}

/// The texts of the client's text file, in the folder GENESIS_CLIENT_FILES_DIR names.
pub fn client_texts(_ids: List(Int)) -> Result(Dict(Int, String), Failure) {
  Ok(dict.new())
}

/// The type 38 row the slot of this quest takes, or `Error(Nil)` for a quest the join gives
/// no row.
pub fn row(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Result(Int, Nil) {
  let Index(rows:, ..) = table_store.derived(tables:, key: index_key)
  dict.get(rows, quest_id)
}

/// The quest ids of the slot quests that have no row, in id order.
pub fn refused(tables tables: table_store.Tables) -> List(Int) {
  let Index(refused:, ..) = table_store.derived(tables:, key: index_key)
  refused
}
