//// The migration-hash rule: a file of `priv/migrations` has the SHA-256 its
//// hash file records, so a change to a migration that a database may
//// have run (the server refuses a database whose recorded hash differs,
//// genesis_prime/platform/migration) fails the local check unless its hash file is edited too.
////
//// Two guards cover the change, and each catches what the other cannot:
//// this rule compares the files with the hash files of the same tree, so it needs no
//// git history and catches a file changed without its hash file; CI's
//// `scripts/data/migration_base.py` compares the pull request with its base, so it
//// catches a file changed together with its hash file, which this rule accepts.
//// ```
//// genesis_prime.load_migrations ──► name, SHA-256 of each file
//// the hash files (`folder`) ───────► name, recorded SHA-256 of each file
////        each migration ─► no hash file, or a different hash ─► breach
////        each hash file ─► no migration ─► breach
//// ```
////
//// - The hash is the one `genesis_prime.load_migrations` computes for the
////   server, so the hash files hold what a database records.
//// - The folder holds one `<name>.sha256` file per migration, holding the hash and a newline.
////   A new migration adds its own file in the same pull request, so two pull requests that add
////   migrations edit no file in common.
//// - A migration with no hash file is a breach at the migration's path; every other breach is
////   at its hash file.

import code_rule/source.{type Breach, Breach}
import genesis_prime/platform/migration.{type Migration}
import gleam/dict
import gleam/list
import gleam/string

/// A hash file: a migration's name (the file's name without `.sha256`), its recorded hash,
/// and the file's path.
pub type Listed {
  Listed(name: String, sha256: String, path: String)
}

/// The folder of the hash files.
pub const folder = "test/code_rule/migration_hashes"

const extension = ".sha256"

/// The hash files of a folder, from each file's name and text, in the order of the migration
/// names whatever order the files come in. A file whose name does not end in `.sha256` panics.
pub fn read_files(files files: List(#(String, String))) -> List(Listed) {
  files
  |> list.map(fn(file) {
    let #(file_name, text) = file
    let assert True = string.ends_with(file_name, extension)
      as {
        folder <> "/" <> file_name <> " is not a `<migration name>.sha256` file"
      }
    Listed(
      name: string.drop_end(file_name, string.length(extension)),
      sha256: string.trim(text),
      path: folder <> "/" <> file_name,
    )
  })
  |> list.sort(fn(first, second) { string.compare(first.name, second.name) })
}

/// A breach for each migration with no hash file and each hash file with no migration or
/// a different hash.
pub fn breaches(
  migrations migrations: List(Migration),
  listed listed: List(Listed),
) -> List(Breach) {
  let recorded = list.map(listed, fn(file) { file.name })
  let actual =
    list.map(migrations, fn(migration) { #(migration.name, migration.sha256) })
    |> dict.from_list
  let without_file =
    list.filter_map(migrations, fn(migration) {
      case list.contains(recorded, migration.name) {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: "priv/migrations/" <> migration.name <> ".sql",
            line: 1,
            rule: migration.name
              <> " has no hash file in "
              <> folder
              <> ": add `"
              <> migration.name
              <> ".sha256` holding the SHA-256 of the file",
          ))
      }
    })
  let at_hash_files =
    list.filter_map(listed, fn(file) {
      case dict.get(actual, file.name) {
        Error(Nil) ->
          Ok(Breach(
            path: file.path,
            line: 1,
            rule: file.name <> " has no migration file",
          ))
        Ok(sha256) if sha256 == file.sha256 -> Error(Nil)
        Ok(_) ->
          Ok(Breach(
            path: file.path,
            line: 1,
            rule: file.name
              <> " differs from its migration: restore the migration to the bytes on main and put the change in a new migration; never edit a hash file",
          ))
      }
    })
  list.append(without_file, at_hash_files)
}
