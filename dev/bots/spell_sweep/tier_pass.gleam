//// How the tiers 2 to 9 of the swept abilities are bought: the client's ability builder spends
//// the character's ability points on tiers, and a character at level 50 holds 41, so not every
//// tier of every ability is held at once. The sweep buys the tiers in passes, each inside the
//// points, and presses what each pass holds.

import genesis_prime/data/table/id.{type Spell4BaseId, type Spell4Id}
import genesis_prime/shared/spell/spell_tier.{type SpellTiers}

/// One tier of one ability to buy: its Spell4 row and the points the climb from tier 1 costs.
pub type Item {
  Item(base: Spell4BaseId, tier: Int, spell4_id: Spell4Id, cost: Int)
}

/// The passes the tiers are bought in, and the tiers that no pass holds because they cost more
/// than all the points.
pub type Passes {
  Passes(passes: List(List(Item)), unreachable: List(Item))
}

/// Each tier 2 to 9 of the bases that a character of the level can hold, with its cost.
pub fn items_of(
  tiers _tiers: SpellTiers,
  bases _bases: List(Spell4BaseId),
  level _level: Int,
) -> List(Item) {
  []
}

/// The items split into passes: each item is in one pass, no pass spends past `points`, and no
/// base is twice in one pass.
pub fn plan(items items: List(Item), points _points: Int) -> Passes {
  Passes(passes: [], unreachable: items)
}
