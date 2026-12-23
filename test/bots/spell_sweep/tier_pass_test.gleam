//// The passes the sweep buys the tiers 2 to 9 of the swept abilities in: every tier is in one
//// pass, no pass spends past the ability points of a character of the level, and one ability is
//// held at one tier in a pass.

import bots/spell_sweep/tier_pass.{type Item, Item}
import genesis_prime/character/ability/ability_points
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/spell_tier
import gleam/int
import gleam/list
import gleam/set
import qcheck
import support/fixture_tables
import tools/owned_test

/// The level the sweep's characters are made at (`spell_sweep_support.level`).
const level = 50

fn item_ids(items items: List(Item)) -> List(Int) {
  list.map(items, fn(item) { item.spell4_id.value }) |> list.sort(int.compare)
}

/// What a plan must hold whatever the items: each item once, in a pass or in the unreachable
/// ones; a pass with no base twice; and a cost inside the points for every item a pass holds,
/// and past them for every item left unreachable.
fn assert_plan_is_sound(items items: List(Item), points points: Int) -> Nil {
  let tier_pass.Passes(passes:, unreachable:) = tier_pass.plan(items:, points:)
  assert item_ids(list.append(list.flatten(passes), unreachable))
    == item_ids(items)
    as "every item is in exactly one pass or is unreachable"
  list.each(passes, fn(pass) {
    assert list.fold(pass, 0, fn(sum, item) { sum + item.cost }) <= points
      as "a pass spends no more than the points"
    let bases = list.map(pass, fn(item) { item.base.value })
    assert set.size(set.from_list(bases)) == list.length(bases)
      as "a base is at one tier in a pass"
    assert pass != [] as "no pass is empty"
  })
  list.each(unreachable, fn(item) {
    assert item.cost > points
      as "an item is unreachable only when it costs more than all the points"
  })
}

/// A plan over generated items and points holds each item once, within the points, and over
/// the real rows of the tables: each pass's cost by the rule of the builder's save
/// (`spell_tier.spent`) is within the points of a character of the level, and every tier 2 to 9
/// row of the tables that the level reaches is an item.
pub fn a_tier_pass_plan_covers_every_tier_row_and_never_spends_past_the_points_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.given(
    qcheck.tuple2(
      qcheck.list_from(qcheck.tuple3(
        qcheck.bounded_int(from: 1, to: 6),
        qcheck.bounded_int(from: 2, to: 9),
        qcheck.bounded_int(from: 1, to: 30),
      )),
      qcheck.bounded_int(from: 1, to: 41),
    ),
    fn(drawn) {
      let #(rows, points) = drawn
      let items =
        list.index_map(rows, fn(row, index) {
          let #(base, tier, cost) = row
          Item(
            base: Spell4BaseId(base),
            tier:,
            spell4_id: Spell4Id(index),
            cost:,
          )
        })
      assert_plan_is_sound(items:, points:)
    },
  )
  let tables = fixture_tables.shared()
  let tiers = spell_tier.tiers(tables:)
  let bases =
    spell4.all(tables)
    |> list.filter(fn(row) { row.tier_index == 1 })
    |> list.map(fn(row) { Spell4BaseId(row.spell4_base_id_base_spell) })
    |> list.unique
  let items = tier_pass.items_of(tiers:, bases:, level:)
  let reachable =
    list.flat_map(bases, fn(base) {
      list.filter(spell_tier.tiers_above_1(tiers:, base:), fn(entry) {
        case spell_tier.level_needed(tiers:, tier: entry.0) {
          Ok(needed) -> needed <= level
          Error(Nil) -> False
        }
      })
    })
  assert items != [] as "the tables hold tier rows a level 50 character can buy"
  assert list.length(items) == list.length(reachable)
    as "every tier 2 to 9 row the level reaches is an item"
  let points = ability_points.total(tables:, level:)
  assert_plan_is_sound(items:, points:)
  let tier_pass.Passes(passes:, ..) = tier_pass.plan(items:, points:)
  list.each(passes, fn(pass) {
    let spent =
      spell_tier.spent(
        tiers:,
        held: list.map(pass, fn(item) { #(item.base, item.tier) }),
      )
    assert spent <= points
      as "a pass costs no more by the rule of the save than the character has"
  })
}
