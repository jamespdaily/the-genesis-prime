//// A press at a placed point (message 0x9b) is judged against the spell's range as the
//// client judges it before it sends the press (`CheckCastTarget` 0x1403b0880, the branch
//// for targeting kinds 4, 7 and 8): the gap from the caster to the point in three
//// dimensions, less the caster's hit radius alone, and the height less that radius when the
//// spell's targetVerticalRange is above -1. The 2 m the server allows on a maximum range
//// above 0 is its own guess.

import genesis_prime/data/message/cast_result
import genesis_prime/shared/spell/spell_plan.{type Spell, Spell}
import genesis_prime/unit/cast/press_target
import genesis_prime/unit/cast/state.{type Caster, PlacedPoint} as cast_state
import gleam/list
import gleam/option.{None, Some}
import support/place_support
import tools/owned_test
import unit/cast/cast_support as support

/// The caster at these coordinates with this hit radius.
fn standing(x x: Float, radius radius: Float) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x:,
      y: 0.0,
      z: 0.0,
    ),
    hit_radius: radius,
  )
}

/// A spell of these three ranges.
fn ranged(min min: Float, max max: Float, vertical vertical: Float) -> Spell {
  let spell = support.child(spell4_id: 5001, base: 1)
  Spell(
    ..spell,
    target_aim: spell_plan.TargetAim(
      ..spell.target_aim,
      limits: spell_plan.Limits(min:, max:, vertical:),
    ),
  )
}

pub fn a_placed_point_is_judged_against_the_spells_range_test() -> Nil {
  use <- owned_test.run(5000)
  let flat = ranged(min: 3.0, max: 10.0, vertical: -1.0)
  let level = ranged(min: 3.0, max: 10.0, vertical: 0.0)
  let tall = ranged(min: 3.0, max: 10.0, vertical: 4.0)
  let touching = ranged(min: 0.0, max: 0.0, vertical: -1.0)
  let near = standing(x: 0.0, radius: 1.0)
  let too_far = Some(cast_state.Refuse(result: cast_result.TargetRangeMax))
  let too_close = Some(cast_state.Refuse(result: cast_result.TargetRangeMin))
  let too_high =
    Some(cast_state.Refuse(result: cast_result.TargetRangeVertical))
  list.each(
    [
      #("the maximum and the 2 m", flat, near, #(13.0, 0.0, 0.0), None),
      #("just past them", flat, near, #(13.25, 0.0, 0.0), too_far),
      #("the minimum", flat, near, #(4.0, 0.0, 0.0), None),
      #("just under it", flat, near, #(3.75, 0.0, 0.0), too_close),
      #("no vertical range, above", flat, near, #(5.0, 8.0, 0.0), None),
      #("no vertical range, below", flat, near, #(5.0, -8.0, 0.0), None),
      #("a vertical range of 0, level", level, near, #(5.0, 1.0, 0.0), None),
      #("a vertical range of 0, above", level, near, #(5.0, 2.0, 0.0), too_high),
      #("the vertical edge", tall, near, #(5.0, 5.0, 0.0), None),
      #("past the vertical edge", tall, near, #(5.0, 5.25, 0.0), too_high),
      #(
        "the caster's radius is what is subtracted",
        flat,
        standing(x: 0.0, radius: 0.5),
        #(13.0, 0.0, 0.0),
        too_far,
      ),
      #("a maximum of 0, touching", touching, near, #(1.0, 0.0, 0.0), None),
      #(
        "a maximum of 0 has no allowance",
        touching,
        near,
        #(1.5, 0.0, 0.0),
        too_far,
      ),
      #("too far and too high", level, near, #(20.0, 20.0, 0.0), too_far),
      #(
        "the origin, near the caster",
        flat,
        standing(x: 5.0, radius: 1.0),
        #(0.0, 0.0, 0.0),
        None,
      ),
      #(
        "the origin, far from the caster",
        flat,
        standing(x: 50.0, radius: 1.0),
        #(0.0, 0.0, 0.0),
        too_far,
      ),
    ],
    fn(row) {
      let #(name, spell, caster, at, expected) = row
      let #(x, y, z) = at
      assert #(
          name,
          press_target.point_refusal(
            spell:,
            caster:,
            point: PlacedPoint(x:, y:, z:),
          ),
        )
        == #(name, expected)
    },
  )
}
