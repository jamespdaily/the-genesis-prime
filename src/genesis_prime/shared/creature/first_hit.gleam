//// Whether a creature belongs to the player who hits it first, or is open to everyone who
//// fights it, by the client's `IsFirstHitTagged` (`0x14045bd30`, `Creature2.first_hit`), which
//// its nameplate reads to grey a name another player tagged (`ui.tagged_nameplate`).

import genesis_prime/data/kind/creation_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{type Creature2Id, GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/spawn
import gleam/int

/// Who a creature belongs to.
pub type FirstHit {
  /// The first player to hit it, and that player's group.
  FirstHit
  /// Everyone who fights it.
  OpenToAll
}

/// The row whose first number is the highest difficulty of an open creature
/// (`GameFormula.957`), and the number the client takes when the row is missing.
const difficulty_formula = 957

const difficulty_without_the_row = 6

/// The difficulty the client takes for a row that holds none, from which a creature is no
/// longer its first hitter's by its difficulty (`0x14045bd30`).
const unranked_difficulty = 25

/// The `Creature2.flags` bit of a creature that belongs to its first hitter whatever its
/// difficulty.
const first_hit_flag = 0x400

/// The `Creature2.flags` bit that makes the client's `IsTagged` false (`0x1406612c0`).
const tag_ignored_flag = 0x40000000

/// The rule of the creature, whose row a spawned unit's tables hold.
pub fn rule_of(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> FirstHit {
  let row = spawn.row_of_spawned(tables:, creature_id:)
  let highest_open = case
    game_formula.get(tables:, id: GameFormulaId(difficulty_formula))
  {
    Ok(formula) -> formula.dataint0
    Error(Nil) -> difficulty_without_the_row
  }
  let first_hit =
    int.bitwise_and(row.flags, first_hit_flag) != 0
    || {
      row.creature2_difficulty_id > highest_open
      && row.creature2_difficulty_id < unranked_difficulty
    }
    || creation_type.kind_of(row.creation_type_enum) == creation_type.Harvest
  // The client shows no tag on a creature of this bit, so nobody can see that it is another
  // player's: it is open, which is a choice Jim has yet to confirm.
  case first_hit && int.bitwise_and(row.flags, tag_ignored_flag) == 0 {
    True -> FirstHit
    False -> OpenToAll
  }
}
