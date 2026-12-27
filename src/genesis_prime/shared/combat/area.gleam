//// Which units an area strikes: pure geometry on the ground, from a centre and
//// the way it faces. The caster's connection selects a go's targets here from the
//// units its client shows (genesis_prime/unit/spell/strike), so the client is struck by
//// the picture it aimed at.
////
//// ```
//// candidates (alive foes the client shows)        centre: a unit's place and facing
////   keep those inside (the hit shapes capped by the area row's range, or the row alone)
////   order them by the row's order: nearest or furthest from the centre first, at random by
////   a seed, or by health, the least held or the most missing first
////   (the lower unit id first on a tie)
////   take the row's target count
//// ```
////
//// - **The client never selects** an area's targets: it reads the row only for the
////   UI and draws whatever units the go names, so who is struck, how many and in
////   what order is the server's rule (`Spell4AoeTargetConstraints.client_use`).
//// - **Facing** is the yaw of the last movement command of kind 14: the unit faces
////   (-sin yaw, -cos yaw), so yaw 0 faces -z and yaw pi/2 faces -x; a unit at the
////   offset (dx, dz) lies at the angle atan2(-dx, -dz) - yaw off the facing,
////   wrapped to -pi..pi (`movement_command.kind_14.facing`, `0x1401b3170`).
//// - **The area row** gives a unit's distance between `min_range` and `max_range`
////   and an angle off the facing of at most half `degrees`; 360 is all round. The
////   angle is the whole arc (`0x1405ecf20`). A spell with hit shapes uses the row's
////   range only: its shapes say where it reaches. The range stays on the distance
////   between the two centres: it is a selection constraint, not a shape, so a unit's
////   radius does not count in it.
////   (`Spell4.58591.area`: Kick's cone is narrower than its 180 degrees.)
//// - **A hit shape** is a telegraph's damage shape placed on the caster: its
////   offsets, x and z negated before the turn so a positive z is ahead
////   (`0x14054b1b0`), and its turn, which adds to the centre's yaw as a turn of the
////   unit itself does (`0x14054b1b0.shape_turn`, `0x14054b1b0.aside_offset`). The
////   point the shape is measured from is `origin_of`. A unit is inside when its hit circle touches the
////   shape: the distance from its centre to the nearest point of the shape is at most
////   its hit radius. The client sizes a drawn shape by the viewer's own radius
////   (`0x14054d170` case 4, `0x14054da10`) and tests no unit against a shape
////   (`unit.hit_radius`), so that a struck unit's body counts, for every shape
////   whatever flag 0x200 says, is the server's choice. The shapes are a circle, a
////   rectangle or box (the nearest point is the centre clamped to it, so a corner is
////   round) and a cone, an annular sector from its inner to its outer radius over its
////   angle, which has no point at its tip when its inner radius is above 0.
//// - **Distance** is horizontal, from centre to centre; the vertical range is -1 for every
////   row and the shapes lie on the ground (`Spell4AoeTargetConstraints.targetVerticalRange`);
////   what "closest" measures is the server's choice.
//// - **Order** is the area row's `targetSelection`, a name the client has and a rule it does
////   not apply (`Spell4AoeTargetConstraints.targetSelection`): Nearest (Closest) takes the
////   nearest first and Furthest the farthest first, each the lower unit id first on a tie;
////   Random takes the units by a 32-bit mix of a seed and the unit id (`mix`), a guess: the
////   client names Random and orders nothing. A player's strike seeds it with its cast id,
////   so every go of one cast ranks the units alike. LowestHealth takes the unit holding the
////   least health first, the nearer to the centre first on a tie: the amount held, not the
////   amount missing, as the text of Spell4 27181 reads "lowest absolute health"; a guess, as
////   the client orders nothing. The texts of three order 4 areas read "most injured allies"
////   (317805 and 468923, Voidspring; 681699, item 74102), as order 5 texts do (245146,
////   315701), which points to the amount missing; the name LowestAbsoluteHealth points to the
////   amount held. If the guess is wrong, an unhurt ally with a small health pool is taken
////   before a badly hurt one with a large pool, most of all for the 2 targets of row 604.
////   MissingMostHealth takes the unit whose
////   maximum health less its health is the greatest first, the nearer to the centre first on a
////   tie, and a unit at full health after every hurt one: the amount, not the fraction, since
////   Spell4 27181 reads "lowest absolute health" for order 4 and 27182 "missing the most
////   health" for 5; the client orders nothing, so the order of ties and of the unhurt is the
////   server's guess.
//// - **Where a player's strike is centred** is `centre_of`, by the spell's anchor: the caster's
////   pose now for a row the client draws on the caster each frame, the pose the cast started at
////   for a row it holds there (`0x14054b1b0.follows_caster`, `0x14054b1b0.fixed_placement`,
////   `0x14053a210.held_position`).

import genesis_prime/data/world/start_place.{type Place}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/order
import gleam_community/maths

/// A place on the ground: x and z, the axes the client's yaw turns about.
pub type Point {
  Point(x: Float, z: Float)
}

/// The point on the ground a place stands at.
pub fn point_of(place place: Place) -> Point {
  Point(x: start_place.x(place), z: start_place.z(place))
}

/// A centre and the way it faces: the place of a caster, or of the unit a child
/// cast is made on, and the yaw of its last kind 14 command.
pub type Pose {
  Pose(at: Point, yaw: Float)
}

/// The pose of a place: its ground point and its facing's yaw.
pub fn pose_of(place place: Place) -> Pose {
  Pose(at: point_of(place:), yaw: start_place.facing(place).yaw)
}

/// A telegraph's damage shape (`TelegraphDamage.damageShapeEnum`).
pub type Shape {
  /// Shape 0.
  Circle(radius: Float)
  /// Shape 2: a box centred on the placement.
  Box(width: Float, length: Float)
  /// Shapes 1, 4, 5 and 8: from the inner to the outer radius, over `degrees` in all; a ring
  /// is 360 degrees and a pie the arc of 360 less its missing slice (genesis_prime/shared/spell/spell_area).
  Cone(inner: Float, outer: Float, degrees: Float)
  /// Shape 7: from the placement, `length` ahead of it.
  Rectangle(width: Float, length: Float)
}

/// Where a spell's hit is centred, which is where its picture is drawn
/// (genesis_prime/shared/spell/telegraph_entries): a spell has one anchor, which the load reads from the
/// hit rows' `targetTypeFlags` and flags (genesis_prime/shared/spell/spell_area `anchor_of`). A player's
/// spell holds `FollowsCaster`, `FixedAtCaster` or, with no hit row, `FollowsTarget`.
pub type Anchor {
  /// Rows with neither 0x4000 nor 0x1000: the client draws them on the caster each frame
  /// from its own place and facing, so the hit is centred on the caster where it stands at
  /// the strike (`0x14054b1b0.follows_caster`).
  FollowsCaster
  /// Rows with 0x4000 or 0x1000: the client draws them where the server put them at the
  /// cast's start, so the hit is centred on the pose the cast started at
  /// (`0x14054b1b0.fixed_placement`). So are a player's rows placed at the position the cast
  /// holds (`targetTypeFlags` 8), which the client stores once at the start and draws there
  /// (`0x140546e60.placement_branches`, `0x14053a210.held_position`).
  FixedAtCaster
  /// Rows with neither 0x4000 nor 0x1000 placed on the cast's target (`targetTypeFlags` 0 or
  /// bit 2): the client draws them on the unit of the cast's primary target each frame, so
  /// the hit is centred on that target where it stands at the strike, with its facing
  /// (`0x14054b1b0.follows_caster`, `0x140546e60.placement_branches`). The client drops the
  /// row when it cannot find the target's unit in its world, not when the target dies or leaves
  /// the fight (`0x14054b1b0.unit_gone`), so the hit finds nobody only once the target is
  /// no longer in the creature's viewers.
  FollowsTarget
  /// Rows with 0x4000 or 0x1000 placed on the cast's target: the client draws them at the
  /// entries the 0x7ff carried, so the hit is centred on the pose the target stood in when
  /// the cast began, and stays there whatever the target does (a server choice, a guess: the
  /// client only draws the entry where it is told, `0x14054b1b0.fixed_placement`). The row is
  /// bound to the target's unit as well (`0x14054b1b0.unit_gone`), so it too finds nobody once
  /// the target is no longer in the creature's viewers.
  FixedAtTarget
}

/// The cast's primary target as a strike centres a row on it: the caster itself, or another
/// unit the picture shows at a pose (a child cast on a struck unit).
pub type Primary {
  TheCaster
  AnotherUnit(pose: Pose)
}

/// Where a cast's area is centred, and whether that is the caster's own place.
pub type Centre {
  Centre(pose: Pose, on_the_caster: Bool)
}

/// Where a player's hit is centred, by the spell's anchor: a row that follows the caster is
/// on the caster's pose now (`caster`); a row fixed at the caster is on the pose the cast
/// started at (`started_at`), whatever the caster has done since; a row on the primary
/// target follows it (the caster's pose now when the caster is the primary target) and a
/// fixed one stays at the start pose when the caster is the primary target, else on the
/// pose the target stood in when the cast went (`stood_at`) when there is one, else on the
/// pose the picture shows the target at. The centre is the caster's for an anchor on the
/// caster and for a primary target that is the caster, also when the start pose is the point
/// a cast was placed at (`cast_press.gaps`).
pub fn centre_of(
  anchor anchor: Anchor,
  caster caster: Pose,
  started_at started_at: Pose,
  primary primary: Primary,
  stood_at stood_at: Option(Pose),
) -> Centre {
  case anchor, primary {
    FollowsCaster, _ -> Centre(pose: caster, on_the_caster: True)
    FixedAtCaster, _ -> Centre(pose: started_at, on_the_caster: True)
    FollowsTarget, TheCaster -> Centre(pose: caster, on_the_caster: True)
    FixedAtTarget, TheCaster -> Centre(pose: started_at, on_the_caster: True)
    FollowsTarget, AnotherUnit(pose:) -> Centre(pose:, on_the_caster: False)
    FixedAtTarget, AnotherUnit(pose:) ->
      Centre(pose: option.unwrap(stood_at, pose), on_the_caster: False)
  }
}

/// A shape placed on a unit, the caster or the cast's target: where it lies against that
/// unit's place and facing. The struck unit's hit radius grows it.
pub type Placement {
  Placement(
    shape: Shape,
    /// The offset ahead of the unit, from the row's z (positive is ahead).
    ahead: Float,
    /// The row's x offset, negated before the turn: a positive x lies at
    /// (-cos yaw, sin yaw) from the unit.
    aside: Float,
    /// The turn of the shape off the unit's facing, in degrees.
    turn_degrees: Float,
  )
}

/// A unit that may be struck, as the connection's picture gives it: the unit id,
/// its place, its hit radius, its health and the health it is missing (its maximum health less
/// its health). Both are 0 for a creature, which no order by health reads.
/// The connection leaves out the dead, the units that are not foes and the caster before it
/// gives candidates.
pub type Candidate {
  Candidate(
    unit_id: Int,
    at: Point,
    hit_radius: Float,
    health: Int,
    missing_health: Int,
  )
}

/// The order an area takes the units inside it in (`Spell4AoeTargetConstraints.targetSelection`,
/// the client's `CodeEnumAOESelectionType`): the first `target_count` are struck.
pub type Order {
  /// Closest (1): the nearest to the centre first.
  Nearest
  /// Furthest (2): the farthest from the centre first.
  Furthest
  /// Random (3): by `select_ordered`'s seed, a guess marked in `mix`.
  Random
  /// LowestHealth (4, LowestAbsoluteHealth): the unit holding the least health first, the
  /// nearer to the centre first on a tie.
  LowestHealth
  /// MissingMostHealth (5): the unit missing the most health first, the nearer to the centre
  /// first on a tie.
  MissingMostHealth
}

/// The order this `targetSelection` names, and nothing for a number the client does not name.
pub fn order_of(target_selection target_selection: Int) -> Result(Order, Nil) {
  case target_selection {
    1 -> Ok(Nearest)
    2 -> Ok(Furthest)
    3 -> Ok(Random)
    4 -> Ok(LowestHealth)
    5 -> Ok(MissingMostHealth)
    _ -> Error(Nil)
  }
}

/// An area row: `Spell4AoeTargetConstraints` minRange, maxRange, angle, targetCount and
/// targetSelection, in the client's units.
pub type Row {
  Row(
    min_range: Float,
    max_range: Float,
    degrees: Float,
    target_count: Int,
    order: Order,
  )
}

/// How a unit counts as inside the area (genesis_prime/shared/spell/spell_area `inside`).
pub type Inside {
  /// By the area row alone: the unit's distance between `min_range` and
  /// `max_range` and its angle off the facing. A spell with no telegraph row.
  InsideRow
  /// By any of these shapes placed on the centre, capped by the row's range: the
  /// unit's distance from the centre is between `min_range` and `max_range`, whatever
  /// the row's angle.
  InsideShapes(placements: List(Placement))
}

/// The angle of `target` off the facing `yaw` of a unit at `from`, in radians
/// wrapped to -pi..pi: atan2(-dx, -dz) - yaw (`movement_command.kind_14.facing`).
/// 0 for a target on the unit's own point.
pub fn bearing(
  from from: Point,
  target target: Point,
  yaw yaw: Float,
) -> Float {
  let dx = target.x -. from.x
  let dz = target.z -. from.z
  // The sum of squares is +0.0 for either sign of a zero difference, which `==`
  // (`=:=` on floats) tells apart from -0.0.
  case dx *. dx +. dz *. dz == 0.0 {
    True -> 0.0
    False -> wrapped(maths.atan2(float.negate(dx), float.negate(dz)) -. yaw)
  }
}

/// Whether a target stands within half of `arc_degrees` to either side of the facing `yaw`
/// of a unit at `from`, on the ground plane (`0x1400a7a40`, the test the client runs of a
/// spell's target angle before it sends the cast). An arc of 0 passes everyone. A target on
/// the unit's own point is at the angle of half a turn, which no arc below 360 reaches.
pub fn faces(
  from from: Point,
  target target: Point,
  yaw yaw: Float,
  arc_degrees arc_degrees: Float,
) -> Bool {
  let half_arc = maths.degrees_to_radians(arc_degrees) *. 0.5
  let dx = target.x -. from.x
  let dz = target.z -. from.z
  case arc_degrees == 0.0, dx *. dx +. dz *. dz == 0.0 {
    True, _ -> True
    False, True -> half_arc >=. maths.pi()
    False, False ->
      float.absolute_value(bearing(from:, target:, yaw:)) <=. half_arc
  }
}

pub fn wrapped(angle: Float) -> Float {
  let two_pi = 2.0 *. maths.pi()
  case angle >. maths.pi() {
    True -> wrapped(angle -. two_pi)
    False ->
      case angle <. float.negate(maths.pi()) {
        True -> wrapped(angle +. two_pi)
        False -> angle
      }
  }
}

fn distance(from from: Point, to to: Point) -> Float {
  let dx = to.x -. from.x
  let dz = to.z -. from.z
  let assert Ok(root) = float.square_root(dx *. dx +. dz *. dz)
    as "a sum of squares is not negative"
  root
}

/// The ground distance between two bodies' edges: the distance between their points
/// less both hit radii, never below 0. The client's own reach test measures in three
/// dimensions (`0x1403ad690`), so the ground distance is never larger than its.
pub fn edge_gap(
  from from: Point,
  from_radius from_radius: Float,
  to to: Point,
  to_radius to_radius: Float,
) -> Float {
  float.max(distance(from:, to:) -. from_radius -. to_radius, 0.0)
}

/// Whether the candidate is inside the area of the row at the centre.
fn is_inside(
  candidate candidate: Candidate,
  centre centre: Pose,
  row row: Row,
  inside inside: Inside,
) -> Bool {
  let reach = distance(from: centre.at, to: candidate.at)
  let in_range = reach >=. row.min_range && reach <=. row.max_range
  case inside {
    InsideRow ->
      in_range
      && float.absolute_value(bearing(
        from: centre.at,
        target: candidate.at,
        yaw: centre.yaw,
      ))
      <=. maths.degrees_to_radians(row.degrees /. 2.0) +. 0.000001
    InsideShapes(placements:) ->
      in_range
      && list.any(placements, fn(placement) {
        in_shape(candidate:, centre:, placement:)
      })
  }
}

/// The point a row's shape is measured from when it is placed on a unit at `centre`: the
/// unit's point moved `ahead` along its facing and `aside` to the side a positive x offset
/// lies on, (-cos yaw, sin yaw). The telegraph's entry names this point for a row the client
/// does not offset itself, and the hit measures from it, so the picture and the hit agree.
pub fn origin_of(
  centre centre: Pose,
  ahead ahead: Float,
  aside aside: Float,
) -> Point {
  let facing_x = float.negate(maths.sin(centre.yaw))
  let facing_z = float.negate(maths.cos(centre.yaw))
  Point(
    x: centre.at.x +. ahead *. facing_x -. aside *. maths.cos(centre.yaw),
    z: centre.at.z +. ahead *. facing_z +. aside *. maths.sin(centre.yaw),
  )
}

/// Whether an angle of this many degrees, a cone's or an area row's, is all round, so the
/// facing it is measured from changes nothing.
pub fn is_all_round(degrees degrees: Float) -> Bool {
  degrees >=. 360.0
}

/// Whether the placement takes the same units at any facing of the unit it is placed on: a
/// circle or a full ring with no offset (an offset moves its origin along that facing). A turn
/// changes neither shape.
pub fn reads_no_facing(placement placement: Placement) -> Bool {
  let round = case placement.shape {
    Circle(..) -> True
    Cone(degrees:, ..) -> is_all_round(degrees:)
    Box(..) | Rectangle(..) -> False
  }
  round && is_zero(placement.ahead) && is_zero(placement.aside)
}

/// Whether the number is 0.0 or -0.0, which are equal as numbers but not as Erlang terms.
fn is_zero(number: Float) -> Bool {
  number >=. 0.0 && number <=. 0.0
}

/// Whether the unit's hit circle overlaps the placed shape.
fn in_shape(
  candidate candidate: Candidate,
  centre centre: Pose,
  placement placement: Placement,
) -> Bool {
  let origin =
    origin_of(centre:, ahead: placement.ahead, aside: placement.aside)
  let yaw = centre.yaw +. maths.degrees_to_radians(placement.turn_degrees)
  let shape_x = float.negate(maths.sin(yaw))
  let shape_z = float.negate(maths.cos(yaw))
  let dx = candidate.at.x -. origin.x
  let dz = candidate.at.z -. origin.z
  let forward = dx *. shape_x +. dz *. shape_z
  let sideways = dx *. maths.cos(yaw) -. dz *. maths.sin(yaw)
  let reach = distance(from: origin, to: candidate.at)
  let gap = case placement.shape {
    Circle(radius:) -> float.max(reach -. radius, 0.0)
    Box(width:, length:) ->
      gap_to_box(
        sideways:,
        forward:,
        half_width: width /. 2.0,
        near: float.negate(length /. 2.0),
        far: length /. 2.0,
      )
    Rectangle(width:, length:) ->
      gap_to_box(
        sideways:,
        forward:,
        half_width: width /. 2.0,
        near: 0.0,
        far: length,
      )
    Cone(inner:, outer:, degrees:) ->
      gap_to_cone(
        angle: bearing(from: origin, target: candidate.at, yaw:),
        reach:,
        inner:,
        outer:,
        half_angle: maths.degrees_to_radians(degrees /. 2.0),
      )
  }
  gap <=. candidate.hit_radius
}

/// The distance from a point to a box that is `half_width` either side of the shape's
/// line and from `near` to `far` along it: 0 inside, else to the nearest point of the
/// box, which is the point clamped to it.
fn gap_to_box(
  sideways sideways: Float,
  forward forward: Float,
  half_width half_width: Float,
  near near: Float,
  far far: Float,
) -> Float {
  distance(
    from: Point(x: 0.0, z: 0.0),
    to: Point(
      x: float.max(float.absolute_value(sideways) -. half_width, 0.0),
      z: float.max(float.max(near -. forward, forward -. far), 0.0),
    ),
  )
}

/// The distance from a unit at distance `reach` from a cone's apex and `angle` off its
/// facing to the cone: inside its angle, how far it is outside the band from `inner`
/// to `outer`; beyond a side, the distance to the nearer side segment, which runs from
/// `inner` to `outer` along the ray at `half_angle`, ending at its corners.
fn gap_to_cone(
  angle angle: Float,
  reach reach: Float,
  inner inner: Float,
  outer outer: Float,
  half_angle half_angle: Float,
) -> Float {
  let beyond = float.absolute_value(angle) -. half_angle
  case beyond <=. 0.000001 {
    True -> float.max(float.max(inner -. reach, reach -. outer), 0.0)
    False -> {
      let along = float.max(inner, float.min(outer, reach *. maths.cos(beyond)))
      distance(
        from: Point(x: along, z: 0.0),
        to: Point(x: reach *. maths.cos(beyond), z: reach *. maths.sin(beyond)),
      )
    }
  }
}

/// How far from the centre the hit shapes reach at most: the farthest point of any of
/// them, from the placement's offset and the shape's own extent (a circle's radius, a
/// cone's outer radius, a box's or rectangle's far corner), or `None` when the area is the
/// row alone (`InsideRow`), which holds no shape. A rule that needs a distance from the
/// centre to a unit it can still strike caps it by the area row's `max_range` and adds the
/// struck unit's hit radius itself (`in_shape`).
pub fn farthest_of(inside inside: Inside) -> Option(Float) {
  case inside {
    InsideRow -> None
    InsideShapes(placements:) ->
      list.map(placements, fn(placement) {
        length_of(placement.ahead, placement.aside)
        +. extent_of(shape: placement.shape)
      })
      |> list.reduce(float.max)
      |> option.from_result
  }
}

/// The farthest point of a shape from its own placement.
fn extent_of(shape shape: Shape) -> Float {
  case shape {
    Circle(radius:) -> radius
    Box(width:, length:) -> length_of(width /. 2.0, length /. 2.0)
    Cone(outer:, ..) -> outer
    Rectangle(width:, length:) -> length_of(width /. 2.0, length)
  }
}

/// The length of the vector (a, b).
fn length_of(a: Float, b: Float) -> Float {
  distance(from: Point(x: 0.0, z: 0.0), to: Point(x: a, z: b))
}

/// The unit ids the area strikes in the row's order: the candidates inside, nearest or
/// farthest from the centre first, or by `mix` of the seed and the unit id, or by health
/// (LowestHealth the least held first, MissingMostHealth the most missing first, the nearer
/// first among equals), at most the row's target count. Every order puts the lower unit id first on a tie. The seed is
/// read only by Random. A player's strike and a creature's share this function.
pub fn select_ordered(
  candidates candidates: List(Candidate),
  centre centre: Pose,
  row row: Row,
  inside inside: Inside,
  seed seed: Int,
) -> List(Int) {
  ordered(
    found: list.filter(candidates, fn(candidate) {
      is_inside(candidate:, centre:, row:, inside:)
    })
      |> list.map(found_from(_, centre:)),
    row:,
    seed:,
  )
}

/// `select_ordered` with one more candidate, the caster, in an area centred on the caster
/// (`Centre.on_the_caster`) that counts its caster (`spell_area.counts_caster`): it stands at the centre, at distance 0, and takes no shape test, ranked by the row's order as
/// the others are (LowestHealth by the health it holds, MissingMostHealth by the health it
/// misses).
/// Distance 0 ranks the caster first among units equal in that order, so first of all at
/// MissingMostHealth when every unit misses none: a guess, as the client orders nothing
/// (`Spell4AoeTargetConstraints.targetSelection`).
pub fn select_ordered_with_caster(
  candidates candidates: List(Candidate),
  caster caster: Candidate,
  centre centre: Pose,
  row row: Row,
  inside inside: Inside,
  seed seed: Int,
) -> List(Int) {
  ordered(
    found: [
      Found(
        unit_id: caster.unit_id,
        distance: 0.0,
        health: caster.health,
        missing_health: caster.missing_health,
      ),
      ..list.filter(candidates, fn(candidate) {
        is_inside(candidate:, centre:, row:, inside:)
      })
      |> list.map(found_from(_, centre:))
    ],
    row:,
    seed:,
  )
}

/// A candidate with its distance from the centre.
fn found_from(candidate candidate: Candidate, centre centre: Pose) -> Found {
  Found(
    unit_id: candidate.unit_id,
    distance: distance(from: centre.at, to: candidate.at),
    health: candidate.health,
    missing_health: candidate.missing_health,
  )
}

/// The found units sorted by the row's order, the lower unit id first on a tie, the first
/// `target_count` of them.
fn ordered(
  found found: List(Found),
  row row: Row,
  seed seed: Int,
) -> List(Int) {
  let by_order = case row.order {
    Nearest -> fn(first: Found, second: Found) {
      float.compare(first.distance, second.distance)
    }
    Furthest -> fn(first: Found, second: Found) {
      float.compare(second.distance, first.distance)
    }
    Random -> fn(first: Found, second: Found) {
      int.compare(
        mix(seed:, unit_id: first.unit_id),
        mix(seed:, unit_id: second.unit_id),
      )
    }
    LowestHealth -> fn(first: Found, second: Found) {
      int.compare(first.health, second.health)
      |> order.break_tie(float.compare(first.distance, second.distance))
    }
    MissingMostHealth -> fn(first: Found, second: Found) {
      int.compare(second.missing_health, first.missing_health)
      |> order.break_tie(float.compare(first.distance, second.distance))
    }
  }
  list.sort(found, fn(first, second) {
    by_order(first, second)
    |> order.break_tie(int.compare(first.unit_id, second.unit_id))
  })
  |> list.take(row.target_count)
  |> list.map(fn(found) { found.unit_id })
}

/// A candidate inside the area, with its distance from the centre.
type Found {
  Found(unit_id: Int, distance: Float, health: Int, missing_health: Int)
}

/// A unit's place in a Random order: a 32-bit hash of the seed and the unit id (the
/// finalizer of MurmurHash3 over `seed * 0x9E3779B1 + unit_id`), so the same seed
/// orders the same units the same way and each unit is as likely as another to come first.
/// A guess: the client names Random (`Spell4AoeTargetConstraints.targetSelection` 3) and
/// orders nothing, so the retail order is not known.
fn mix(seed seed: Int, unit_id unit_id: Int) -> Int {
  let word = int.bitwise_and(seed * 0x9E3779B1 + unit_id, 0xFFFFFFFF)
  let word = xor_shifted(word:, bits: 16)
  let word = int.bitwise_and(word * 0x85EBCA6B, 0xFFFFFFFF)
  let word = xor_shifted(word:, bits: 13)
  let word = int.bitwise_and(word * 0xC2B2AE35, 0xFFFFFFFF)
  xor_shifted(word:, bits: 16)
}

/// The word xor itself shifted right by `bits`.
fn xor_shifted(word word: Int, bits bits: Int) -> Int {
  int.bitwise_exclusive_or(word, int.bitwise_shift_right(word, bits))
}
