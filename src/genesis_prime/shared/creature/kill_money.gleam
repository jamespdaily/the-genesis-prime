//// The money a killed creature drops. No client table holds an amount, a chance or a weight
//// for the money of a kill, and no retail record holds a sample, so the rule is a designed
//// one, taken from bezgelor as this server's guess:
////
//// ```
//// share  = factor x level^2 x rank weight / members of the party paid
//// amount = share x (1 - spread to 1 + spread, one roll), rounded, at least 1 copper
//// ```
////
//// - The level is the creature's, and the rank weight is the client's Creature2Difficulty
////   value a kill's experience is weighed by (`kill_credit.weight`). A creature with no
////   weight pays nothing.
//// - The factor and the spread are the game numbers `kill_money_factor` and
////   `kill_money_spread` (migration 0166).
//// - Each member of a party rolls its own share, and no remainder is left to give.
//// - The least amount is 1: the client cannot take a loot of amount 0 (`0x1403a6440`).

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/random
import genesis_prime/shared/combat/kill_credit.{type Credit}
import gleam/bool
import gleam/float
import gleam/int
import gleam/option.{type Option, None, Some}

/// A player's share of a kill's money before the roll, in copper, shared by `sharers`
/// members of its party; none for a creature with no weight.
pub fn share(
  credit credit: Credit,
  sharers sharers: Int,
  tables tables: table_store.Tables,
  factor factor: Float,
) -> Option(Float) {
  let weight = kill_credit.weight(credit:, tables:)
  use <- bool.guard(when: weight <=. 0.0, return: None)
  let level = int.to_float(credit.level)
  Some(factor *. level *. level *. weight /. int.to_float(sharers))
}

/// The money of a share once it is rolled, in copper: the first word of `entropy`
/// (`random.word_bytes` of it) places it from `spread` below the share to `spread` above.
pub fn amount(
  share share: Float,
  spread spread: Float,
  entropy entropy: BitArray,
) -> Int {
  let roll = random.fraction(random.first_word(bytes: entropy))
  int.max(1, float.round(share *. { 1.0 -. spread +. 2.0 *. spread *. roll }))
}
