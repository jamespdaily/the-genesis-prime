//// How a character name is folded to compare two names, one place for every rule that does so.
//// The `character` level and the `shared` level both read it (`character_name.fold` calls it).

import gleam/string

/// The name folded as the database's unique index folds it (migration 0005,
/// ICU's `lower`), which is how two names that differ only in case are one name.
/// A test compares it with the database's fold for every letter the rule takes
/// (`character_name.fold`, which calls this).
pub fn fold(name name: String) -> String {
  string.lowercase(name)
}
