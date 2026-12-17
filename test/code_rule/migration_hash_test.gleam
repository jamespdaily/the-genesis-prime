//// The migration-hash rule. A migration file's SHA-256 (as
//// `genesis_prime.load_migrations` computes it) must equal its hash file in
//// `test/code_rule/migration_hashes`: a changed file is a breach at its hash file, and a
//// migration with no hash file and a hash file with no migration are breaches. The hashes
//// below are SHA-256 of the ASCII text "abc" (FIPS 180-2 appendix B) and "abd"
//// (`shasum -a 256`). The last test runs the rule over the real folders.

import code_rule/migration_hash
import code_rule/rule_report
import genesis_prime
import genesis_prime/platform/migration.{Migration}
import gleam/list
import gleam/string
import simplifile
import tools/owned_test
import unitest

const abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

const abd = "a52d159f262b2c6ddb724a61840befc36eb30c88877a4030b65cbe86298449c9"

pub fn a_migration_without_a_hash_file_a_changed_migration_and_a_stray_hash_file_are_each_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let migrations = [
    Migration(name: "0001_a", sha256: abc),
    Migration(name: "0002_b", sha256: abc),
    Migration(name: "0003_c", sha256: abc),
  ]
  let hash_files = fn(files) {
    migration_hash.breaches(
      migrations:,
      listed: migration_hash.read_files(files:),
    )
  }
  assert hash_files([
      #("0001_a.sha256", abc <> "\n"),
      #("0002_b.sha256", abc <> "\n"),
      #("0003_c.sha256", abc <> "\n"),
    ])
    == []
    as "a hash file for each migration, each with its migration's hash, breaks nothing"
  let breaches =
    hash_files([
      #("0001_a.sha256", abc <> "\n"),
      #("0002_b.sha256", abd <> "\n"),
      #("0004_d.sha256", abc <> "\n"),
    ])
  assert list.map(breaches, fn(breach) { breach.path })
    == [
      "priv/migrations/0003_c.sql",
      migration_hash.folder <> "/0002_b.sha256",
      migration_hash.folder <> "/0004_d.sha256",
    ]
    as "the migration with no hash file is a breach at the migration, the changed one and the stray hash file are breaches at their hash files"
  let assert [without_file, changed, stray] = breaches
  assert string.contains(without_file.rule, "0003_c")
    as "the breach names the migration with no hash file"
  assert string.contains(changed.rule, "0002_b")
    as "the breach names the changed migration"
  assert string.contains(stray.rule, "0004_d")
    as "the breach names the stray hash file's migration"
}

pub fn the_hash_files_are_read_in_name_order_whatever_order_git_wrote_them_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let files = [
    #("0001_a.sha256", abc <> "\n"),
    #("0002_b.sha256", abd <> "\n"),
    #("0010_c.sha256", abc <> "\n"),
  ]
  let in_name_order = [
    migration_hash.Listed(
      name: "0001_a",
      sha256: abc,
      path: migration_hash.folder <> "/0001_a.sha256",
    ),
    migration_hash.Listed(
      name: "0002_b",
      sha256: abd,
      path: migration_hash.folder <> "/0002_b.sha256",
    ),
    migration_hash.Listed(
      name: "0010_c",
      sha256: abc,
      path: migration_hash.folder <> "/0010_c.sha256",
    ),
  ]
  list.each(list.permutations(files), fn(written) {
    assert migration_hash.read_files(files: written) == in_name_order
      as "the rows are in name order, whichever order the files came in"
  })
}

pub fn every_migration_of_the_real_tree_has_its_recorded_hash_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let migrations = genesis_prime.load_migrations()
  assert migrations != [] as "the migrations are found"
  let assert Ok(names) = simplifile.read_directory(migration_hash.folder)
    as "the hash folder is listed"
  let files =
    names
    |> list.filter(string.ends_with(_, ".sha256"))
    |> list.map(fn(name) {
      let path = migration_hash.folder <> "/" <> name
      let assert Ok(text) = simplifile.read(path)
        as { "could not read " <> path }
      #(name, text)
    })
  rule_report.check_breaches(
    rule: "migration_hash",
    breaches: migration_hash.breaches(
      migrations:,
      listed: migration_hash.read_files(files:),
    ),
  )
}
