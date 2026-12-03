//// The attack a creature with no attack row of its own strikes with, as a marked guess.
//// The client holds no link from a creature to a spell (`creature.ai_data`), so a creature
//// with no `creature_kind` or `creature_auto_attack` row punched (the default row 0's Spell4
//// 5649). This module derives a better guess where the client's tables give a signal.
////
//// ```
//// Creature2, its spawns' factions, the rows ─▶ candidate_of ─▶ Candidate
//// Candidates, tables ─▶ judge ─▶ Derived(guesses, punching)
//// guess_rows(derived) ─▶ creature_auto_attack.Row (in memory) ─▶ creature_kind.select
//// ```
////
//// Stub: the rule is not built yet.

import genesis_prime/data/gap
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_special
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// The weapon families whose shared attack a creature holding one strikes with.
pub type Family {
  OneHandSword
  TwoHandSword
  Pistols
  Rifle
  Claws
  Staff
  ShockPaddles
}

/// What a creature holds in its right hand, from its Creature2 row.
pub type Held {
  NothingHeld
  NoDisplayRow(display_id: Int)
  Held(item_slot_id: Int, model: String)
}

/// What the rule needs to know of one creature.
pub type Candidate {
  Candidate(
    creature_id: Int,
    own_faction: Int,
    held: Held,
    fights: Bool,
    has_own_attack_row: Bool,
    spawn_factions: List(Int),
  )
}

/// The signal a guess comes from.
pub type Basis {
  HeldWeapon(Family)
}

/// A creature's guessed attacks, in turn.
pub type Guess {
  Guess(creature_id: Int, spells: List(Int), basis: Basis, spawns: Int)
}

/// Why a creature keeps the punch.
pub type Reason {
  HasRow
  TakesNoPartInCombat
  NoPlayerCanAttack
  NoWeapon
  NoDisplayRowFor(display_id: Int)
  NotAWeapon
  HammerScytheSpear(folder: String)
  NoSharedAttack(folder: Option(String))
  GuessRefused(spell4_id: Int, rule: String)
}

/// A creature that keeps the punch.
pub type Punch {
  Punch(creature_id: Int, reason: Reason, spawns: Int)
}

/// The rule's result.
pub type Derived {
  Derived(guesses: List(Guess), punching: List(Punch))
}

/// The family of a weapon model folder.
pub fn family_of_folder(folder _folder: String) -> Result(Family, Nil) {
  Ok(OneHandSword)
}

/// The shared attacks of a family, in the order the creature strikes them.
pub fn spells_of(family _family: Family) -> List(Int) {
  []
}

/// The folder of a weapon model path, none when the path has none.
pub fn folder_of(model _model: String) -> Option(String) {
  option.None
}

/// The candidate of one Creature2 row.
pub fn candidate_of(
  creature creature: Creature2,
  tables _tables: table_store.Tables,
  kill_named _kill_named: Set(Int),
  with_attack_row _with_attack_row: Set(Int),
  with_any_row _with_any_row: Set(Int),
  spawn_factions _spawn_factions: Dict(Int, List(Int)),
  factions _factions: Factions,
) -> Candidate {
  Candidate(
    creature_id: creature.id,
    own_faction: 0,
    held: NothingHeld,
    fights: False,
    has_own_attack_row: False,
    spawn_factions: [],
  )
}

/// The guesses and the creatures that keep the punch.
pub fn judge(
  candidates _candidates: List(Candidate),
  tables _tables: table_store.Tables,
) -> Derived {
  Derived(guesses: [], punching: [])
}

/// The derived guesses as in-memory auto-attack rows for `creature_kind.select`.
pub fn guess_rows(derived _derived: Derived) -> List(creature_auto_attack.Row) {
  []
}

/// The whole derivation for a load.
pub fn plan(
  tables _tables: table_store.Tables,
  kill_named _kill_named: Set(Int),
  kind_rows _kind_rows: List(creature_kind.Row),
  special_rows _special_rows: List(creature_special.Row),
  auto_attack_rows _auto_attack_rows: List(creature_auto_attack.Row),
  spawns _spawns: List(#(Int, Int)),
  factions _factions: Factions,
) -> Derived {
  Derived(guesses: [], punching: [])
}

/// The sentence of a reason, for the coverage lines.
pub fn describe_reason(reason _reason: Reason) -> String {
  ""
}

/// The lines that count the guessed and punching creatures by basis and reason.
pub fn report(derived _derived: Derived) -> List(String) {
  []
}

/// What the rule leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
