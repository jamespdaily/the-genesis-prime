//// How the tiers 2 to 9 of the swept abilities are bought: the client's ability builder spends
//// the character's ability points on tiers, and a character at level 50 holds 41, so not every
//// tier of every ability is held at once. The sweep buys the tiers in passes, each inside the
//// points, and presses what each pass holds.

import genesis_prime/data/table/id.{type Spell4BaseId, type Spell4Id}
import genesis_prime/shared/spell/spell_tier.{type SpellTiers}
import gleam/bool
import gleam/int
import gleam/list
import gleam/order
import gleam/result

/// The most tiers one pass holds: a save carries at most 31 tier edits (its count is 5 bits),
/// and the save that buys a pass also gives each tier of the pass before back.
pub const edits_per_pass = 15

/// One tier of one ability to buy: its Spell4 row and the points the climb from tier 1 costs.
pub type Item {
  Item(base: Spell4BaseId, tier: Int, spell4_id: Spell4Id, cost: Int)
}

/// The passes the tiers are bought in, and the tiers that no pass holds because they cost more
/// than all the points.
pub type Passes {
  Passes(passes: List(List(Item)), unreachable: List(Item))
}

/// The bases whose tiers are bought: those of `bases` that no other of them names as its
/// alternate, because the server refuses a tier for an alternate (the book holds it as part of the
/// ability that names it).
pub fn bought_bases(
  tiers tiers: SpellTiers,
  bases bases: List(Spell4BaseId),
) -> List(Spell4BaseId) {
  let alternates =
    list.filter_map(bases, fn(base) { spell_tier.alternate_of(tiers:, base:) })
  list.filter(bases, fn(base) { !list.contains(alternates, base) })
}

/// Each tier 2 to 9 of the bases that a character of the level can hold, with its cost: the
/// points of the climb from tier 1 (`spell_tier.change_cost`), and only the tiers whose level
/// the character has reached (`spell_tier.level_needed`), because the builder refuses a tier the
/// level does not reach.
pub fn items_of(
  tiers tiers: SpellTiers,
  bases bases: List(Spell4BaseId),
  level level: Int,
) -> List(Item) {
  list.flat_map(bases, fn(base) {
    list.filter_map(spell_tier.tiers_above_1(tiers:, base:), fn(entry) {
      let #(tier, spell4_id) = entry
      use needed <- result.try(spell_tier.level_needed(tiers:, tier:))
      use <- bool.guard(when: needed > level, return: Error(Nil))
      use cost <- result.map(spell_tier.change_cost(
        tiers:,
        base:,
        from: 1,
        to: tier,
      ))
      Item(base:, tier:, spell4_id:, cost:)
    })
  })
}

/// A pass being filled: the items it holds, the points left and the bases it holds.
type Pass {
  Pass(items: List(Item), left: Int)
}

/// The items split into passes: each item is in one pass, no pass spends past `points`, holds
/// more than `edits_per_pass` items or holds a base twice. The dearest item is placed first, in
/// the first pass that has room and no tier of its base, so the passes are few and the plan is
/// the same each time.
pub fn plan(items items: List(Item), points points: Int) -> Passes {
  let #(unreachable, reachable) =
    list.partition(items, fn(item) { item.cost > points })
  let dearest_first =
    list.sort(reachable, fn(first, second) {
      int.compare(second.cost, first.cost)
      |> order.break_tie(int.compare(first.base.value, second.base.value))
      |> order.break_tie(int.compare(first.tier, second.tier))
    })
  let filled =
    list.fold(dearest_first, [], fn(passes, item) {
      place(item:, into: passes, points:)
    })
  Passes(
    passes: list.map(filled, fn(pass) { list.reverse(pass.items) }),
    unreachable:,
  )
}

/// The passes with the item in the first that holds it, or in a new last pass.
fn place(
  item item: Item,
  into passes: List(Pass),
  points points: Int,
) -> List(Pass) {
  case passes {
    [] -> [Pass(items: [item], left: points - item.cost)]
    [pass, ..rest] ->
      case
        item.cost <= pass.left
        && list.length(pass.items) < edits_per_pass
        && !list.any(pass.items, fn(held) { held.base == item.base })
      {
        True -> [
          Pass(items: [item, ..pass.items], left: pass.left - item.cost),
          ..rest
        ]
        False -> [pass, ..place(item:, into: rest, points:)]
      }
  }
}
