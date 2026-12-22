//// How a strike's states meet a unit's Interrupt Armor
//// (`genesis_prime/shared/combat/interrupt_armor`), the rule a creature's and a player's
//// side share. Expected values come from these places.
//// - `Spell4Effects.effectType.4` and dataBits03 of a CCStateSet row: the Interrupt Armor
////   a state removes. The client reads no armor before a state, so whether a state lands
////   is the server's rule (`UnitProperty2.InterruptArmor_Threshold`).
//// - `crowd_control_result` of `opcode.0x247.cc_state`: 5 is armor reduced, 6 blocked and
////   4 infinite armor.
//// - Guesses: the armor is met once for the whole strike, before a point is taken, so no
////   state lands while any is left, also when the points are more than it; each state
////   takes its points from what is left; a state that takes nothing is blocked.

import genesis_prime/data/message/crowd_control_result.{
  TargetInfiniteInterruptArmor, TargetInterruptArmorBlocked,
  TargetInterruptArmorReduced,
}
import genesis_prime/shared/combat/interrupt_armor.{Blocks, Lands, Line}
import genesis_prime/shared/creature/creature_combat.{
  Armor, InfiniteArmor, NoArmor,
}
import gleam/list
import tools/owned_test

pub fn states_meet_interrupt_armor_as_the_table_says_test() -> Nil {
  use <- owned_test.run(5000)
  let reduced = fn(points) {
    Line(points:, result: TargetInterruptArmorReduced)
  }
  let blocked = Line(points: 0, result: TargetInterruptArmorBlocked)
  let rows = [
    #("no maximum: the state lands", NoArmor, 0, [1], Lands),
    #("armor worn to 0: the state lands", Armor(2), 0, [1], Lands),
    #(
      "armor above the points: it blocks and the rest stays",
      Armor(3),
      3,
      [1],
      Blocks(left: 2, lines: [reduced(1)]),
    ),
    #(
      "armor equal to the points: it blocks and none is left",
      Armor(1),
      1,
      [1],
      Blocks(left: 0, lines: [reduced(1)]),
    ),
    #(
      "armor below the points: it still blocks and only what is left is taken",
      Armor(1),
      1,
      [2],
      Blocks(left: 0, lines: [reduced(1)]),
    ),
    #(
      "a state that removes nothing is blocked and takes nothing",
      Armor(2),
      2,
      [0],
      Blocks(left: 2, lines: [blocked]),
    ),
    #(
      "infinite armor blocks and takes nothing",
      InfiniteArmor,
      0,
      [1],
      Blocks(left: 0, lines: [
        Line(points: 0, result: TargetInfiniteInterruptArmor),
      ]),
    ),
    #(
      "two states of 1 and 2 points on armor of 2 take 1 each",
      Armor(2),
      2,
      [1, 2],
      Blocks(left: 0, lines: [reduced(1), reduced(1)]),
    ),
    #(
      "two states of 2 and 1 points on armor of 2: neither lands, the second takes nothing",
      Armor(2),
      2,
      [2, 1],
      Blocks(left: 0, lines: [reduced(2), blocked]),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, maximum, current, points, expected) = row
    assert interrupt_armor.met(maximum:, current:, points:) == expected as name
  })
}
