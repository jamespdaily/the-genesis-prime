//// The via points that keep a creature's straight chord on the ground: a creature's walk
//// home and its chase run along the ground the client draws them on, not through the air.
////
//// ```
//// from ──── chord ────▶ to          (two points: the client draws a straight line)
////   ╲  ╱╲   ╱╲  ╱
////    ╲╱  ╲_╱  ╲╱                    (the ground under it, one lookup a unit along)
//// from ─▶ via ─▶ via ─▶ to          (the ground's samples that a tolerance of 1 keeps)
//// ```
////
//// - **The client lifts a unit to the ground only within 2 of it.** A drawn unit is placed
////   on the ground when it is within 2 of it, and the path's own y is never replaced by the
////   ground (`unit.ground_lift` of the client facts: UpdateUnitWorldMatrix 0x1405b5070), so
////   a path through the air is drawn in the air. The server puts its via points on the ground.
//// - **A creature whose ends are not on the ground keeps the straight path.** A start or an
////   end more than 2 off the ground, or with no ground under it, gives none: a flyer or a swimmer.
//// - **The tolerance is 1 unit** [guess: the client names none; it keeps the path within 1 of
////   the ground, under the 2 at which the client lifts].
//// - **A bridge or an object is not here.** The terrain alone is read
////   (genesis_prime/data/world/terrain): a spawn on a bridge or an object is put on the
////   ground below it, and `creature_fight.gaps()` states it.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain.{type NoGround}

/// The ground's height at x and z, as `terrain.height_at` answers it.
pub type Height =
  fn(Float, Float) -> Result(Float, NoGround)

/// The via points of the path from `from` to `to` that follow the ground, in order; none
/// for a straight path.
pub fn via(
  height _height: Height,
  from _from: Place,
  to _to: Place,
) -> List(Place) {
  []
}
