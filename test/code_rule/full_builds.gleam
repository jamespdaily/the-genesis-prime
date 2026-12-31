//// The one-builder rule for the records of `test` whose fields change often. A record written
//// in full has to be edited when it gains a field; one written over its builder's record with
//// `..` does not. So a call of a listed constructor or function outside its builder's file is
//// reported. A record update and a pattern are no calls. `dev` is not read: one load
//// tool there writes a `WhoRow`.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import gleam/list
import gleam/string

/// One listed record: the module it is from, its constructor (or the function that takes its
/// fields as arguments) and the test support file that builds it.
pub type Listed {
  Listed(from: String, name: String, builder: String)
}

pub const listed = [
  Listed(
    "genesis_prime/platform/store/store",
    "CharacterLoaded",
    "test/character/world_entry_support.gleam",
  ),
  Listed(
    "genesis_prime/character/world_entry",
    "Origin",
    "test/character/world_entry_support.gleam",
  ),
  Listed(
    "genesis_prime/shared/unit/unit_carried",
    "Carried",
    "test/support/game_connection_support.gleam",
  ),
  Listed(
    "genesis_prime/shared/unit/unit_news",
    "Appeared",
    "test/support/game_connection_support.gleam",
  ),
  Listed(
    "genesis_prime/shared/spell/spell_plan",
    "Spell",
    "test/unit/cast/cast_support.gleam",
  ),
  Listed(
    "genesis_prime/shared/creature/creature_combat",
    "Attack",
    "test/shared/creature/spawn_support.gleam",
  ),
  Listed(
    "genesis_prime/unit/cast/cast",
    "went",
    "test/unit/cast/cast_support.gleam",
  ),
  Listed(
    "genesis_prime/character/quest/quest_turn_in",
    "answered",
    "test/character/quest/quest_turn_in_support.gleam",
  ),
  Listed(
    "genesis_prime/platform/who_index",
    "WhoRow",
    "test/support/who_support.gleam",
  ),
  Listed(
    "genesis_prime/platform/who_table",
    "LookedUp",
    "test/support/who_support.gleam",
  ),
  Listed(
    "genesis_prime/character/guild/guild",
    "Player",
    "test/support/guilds_rule_support.gleam",
  ),
  Listed(
    "genesis_prime/shared/combat/kill_credit",
    "Credit",
    "test/support/kill_credit_support.gleam",
  ),
]

/// The line of each full build of the row's record in the file.
fn built_at(row: Listed, file: SourceFile) -> List(Int) {
  // A file that calls it names it, at the call or in its import.
  case string.contains(file.text, row.name) {
    False -> []
    True ->
      syntax.lines_of(
        text: file.text,
        byte_offsets: syntax.call_starts_of(file:, from: row.from, named: [
          row.name,
        ]),
      )
  }
}

/// Each full build in the files of a listed record outside its builder's file.
pub fn breaches(
  rows rows: List(Listed),
  files files: List(SourceFile),
) -> List(Breach) {
  list.flat_map(files, fn(file) {
    list.filter(rows, fn(row) { row.builder != file.path })
    |> list.flat_map(fn(row) {
      list.map(built_at(row, file), fn(line) {
        Breach(
          path: file.path,
          line:,
          rule: row.name
            <> " built in full: write it over its builder in "
            <> row.builder,
        )
      })
    })
  })
}

/// Each row whose builder's file is not among the files or no longer builds the record.
pub fn unbuilt(
  rows rows: List(Listed),
  files files: List(SourceFile),
) -> List(Breach) {
  list.filter(rows, fn(row) {
    !list.any(files, fn(file) {
      file.path == row.builder && built_at(row, file) != []
    })
  })
  |> list.map(fn(row) {
    Breach(
      path: row.builder,
      line: 1,
      rule: "listed as the builder of " <> row.name <> ", but does not build it",
    )
  })
}
