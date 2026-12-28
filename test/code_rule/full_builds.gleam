//// The one-builder rule for the records of `test` whose fields change often. A record written
//// in full has to be edited when it gains a field; one written over its builder's record with
//// `..` does not. So a call of a listed constructor or function outside its builder's file is
//// reported. A record update and a pattern are no calls.

import code_rule/source.{type Breach, type SourceFile}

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
]

/// Each full build in the files of a listed record outside its builder's file.
pub fn breaches(
  rows _rows: List(Listed),
  files _files: List(SourceFile),
) -> List(Breach) {
  panic as "the rule is not written yet"
}

/// Each row whose builder's file is not among the files or no longer builds the record.
pub fn unbuilt(
  rows _rows: List(Listed),
  files _files: List(SourceFile),
) -> List(Breach) {
  panic as "the rule is not written yet"
}
