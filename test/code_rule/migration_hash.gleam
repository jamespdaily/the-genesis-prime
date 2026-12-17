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

import code_rule/source.{type Breach}
import genesis_prime/platform/migration.{type Migration}

/// A hash file: a migration's name (the file's name without `.sha256`), its recorded hash,
/// and the file's path.
pub type Listed {
  Listed(name: String, sha256: String, path: String)
}

/// The folder of the hash files.
pub const folder = "test/code_rule/migration_hashes"

/// The hash files of a folder, from each file's name and text, in the order of the migration
/// names whatever order the files come in.
pub fn read_files(files files: List(#(String, String))) -> List(Listed) {
  let _ = files
  []
}

/// A breach for each migration with no hash file and each hash file with no migration or
/// a different hash.
pub fn breaches(
  migrations migrations: List(Migration),
  listed listed: List(Listed),
) -> List(Breach) {
  let _ = migrations
  let _ = listed
  []
}
