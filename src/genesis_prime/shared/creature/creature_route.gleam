//// A route a creature walks: the client's authored spline (Spline2 and its Spline2Node rows)
//// and the way a kind 5 movement command walks a unit along it, copied from the client's
//// sampler so the server finds the creature where the client draws it.
////
//// ```
//// nodes in ordinal order ─▶ build ─▶ Route (tangents, sample points, arrival parameters, rate)
//// elapsed ms ─▶ raw position p = elapsed seconds x rate ─▶ walk mode ─▶ parameter q and sign
////            ─▶ the leg and the curve parameter t ─▶ the point, then the offset
//// ```
////
//// - **The route runs from the second node to the second-last**; the first and last nodes only
////   shape the curve (`PrepareSplineNodes`, `0x1407a4700`). A route has at least 4 nodes.
//// - **Time** is `T + D` seconds a pass: `T` is the last travelled node's frame time less the pauses
////   before it (speed -1) or the length over the speed, and `D` the sum of the pauses; the rate is
////   `1 / (T + D)` a second (`movement_command.kind_5.timing`, `BuildSplineSpeedTiming`).
//// - **A leg** is a straight line (type 0) or a cubic Hermite curve (type 1) whose tangent at a node
////   is `|in|^2 out + |out|^2 in` normalised and scaled by the chord (`0x1407a4700`), measured by
////   recursive midpoints while the half-chords exceed the chord by more than 0.1
////   (`AddSplineCurveLength`, `0x1407a5230`).
//// - **The walk mode** turns the raw position into the parameter and a travel sign
////   (`SplineWalkModePosition`, `0x1407a3400`, run 144 times in the emulator).
//// - **The offset** is applied in a frame of the route's horizontal direction by the decoder's
////   reading (`movement_command.kind_5.offset_axes`, read, not run): the sampled height is kept,
////   where the client replaces it with the height of the nearest route point (a gap).
//// - **The bound** (`bound`) is a sphere that holds every place the walk reaches, from the nodes'
////   box and the legs' longest chord, never from sampling.
//// Gaps: a leg whose chord is under 0.01 takes the direction of the nearest leg that has one (the
//// client reads node data at +0x30, whose layout is not read); a leg that takes no route time holds
//// the unit at its start (the client divides by zero there); facing and velocity are not sampled.

import gleam/option.{type Option, None}

/// A point or a direction in the spline's own units, which are the world's: x, y (up), z.
pub type Vector =
  #(Float, Float, Float)

/// How a leg is drawn: Spline2.splineType 0 is straight, anything else a curve
/// (`0x1407a4700` tests the word against 0).
pub type Curve {
  Straight
  Curved
}

/// One node of a route's spline, in ordinal order: where it is, its frame time in seconds (the
/// arrival time counted from the first travelled node, earlier pauses included) and its pause in
/// seconds after arriving (Spline2Node.frameTime, .delay).
pub type Node {
  Node(position: Vector, frame_time: Float, delay: Float)
}

/// How a walk mode moves the unit along the route.
pub type Course {
  /// Modes 0 and 9: forward once, held at the last node, with an end flag.
  OnceForward
  /// Modes 3 and 10: backward once, held at the first node, with an end flag.
  OnceBackward
  /// Modes 1 and 6: forward and back for ever, each end node's pause spent twice a turn.
  BackAndForth
  /// Modes 4 and 7: back and forth, starting at the end going back.
  BackAndForthFromEnd
  /// Mode 2: forward round; from the last node it jumps to the first.
  LoopForward
  /// Mode 5: backward round.
  LoopBackward
  /// Mode 8: back and forth, each end node's pause spent once a visit.
  BackAndForthPausedOnce
  /// Modes 11 to 15: as mode 0 with no end flag and no travel sign.
  OnceForwardUnflagged
}

/// Which way the unit faces as it walks (the mode's facing sign).
pub type Facing {
  /// The way it travels.
  ByTravel
  /// Always forward (modes 6 and 10).
  AlwaysForward
  /// Always backward (modes 7 and 9).
  AlwaysBackward
}

/// A walk mode of the client's movement command: 4 bits.
pub type Mode {
  Mode(number: Int, course: Course, facing: Facing)
}

/// The walk mode of a 4-bit number, or `Error` for a number above 15.
pub fn mode(number number: Int) -> Result(Mode, Nil) {
  case number {
    0 -> Ok(Mode(number:, course: OnceForward, facing: ByTravel))
    9 -> Ok(Mode(number:, course: OnceForward, facing: AlwaysBackward))
    3 -> Ok(Mode(number:, course: OnceBackward, facing: ByTravel))
    10 -> Ok(Mode(number:, course: OnceBackward, facing: AlwaysForward))
    1 -> Ok(Mode(number:, course: BackAndForth, facing: ByTravel))
    6 -> Ok(Mode(number:, course: BackAndForth, facing: AlwaysForward))
    4 -> Ok(Mode(number:, course: BackAndForthFromEnd, facing: ByTravel))
    7 -> Ok(Mode(number:, course: BackAndForthFromEnd, facing: AlwaysBackward))
    2 -> Ok(Mode(number:, course: LoopForward, facing: ByTravel))
    5 -> Ok(Mode(number:, course: LoopBackward, facing: ByTravel))
    8 -> Ok(Mode(number:, course: BackAndForthPausedOnce, facing: ByTravel))
    11 | 12 | 13 | 14 | 15 ->
      Ok(Mode(number:, course: OnceForwardUnflagged, facing: ByTravel))
    _ -> Error(Nil)
  }
}

/// Whether the walk ends and holds its last node: the one-way modes (0, 3, 9, 10 and 11 to 15).
pub fn is_one_way(mode mode: Mode) -> Bool {
  case mode.course {
    OnceForward | OnceBackward | OnceForwardUnflagged -> True
    BackAndForth
    | BackAndForthFromEnd
    | LoopForward
    | LoopBackward
    | BackAndForthPausedOnce -> False
  }
}

/// Why a spline is not a route.
pub type Refusal {
  /// The client's `0x1407a4700` fails a spline of fewer than 4 nodes.
  TooFewNodes(count: Int)
  /// A walk mode above 15.
  NoSuchMode(number: Int)
  /// A pass of no time: the rate would be 0 and the unit would never move.
  NoCycle
}

/// A route, ready to sample.
pub opaque type Route {
  Route
}

/// What a walk mode makes of a raw position: the parameter q, the travel sign and the end flag.
pub type Walked {
  Walked(q: Float, sign: Float, ended: Bool)
}

/// Where on its spline a raw position puts the unit.
pub type Located {
  Located(node: Int, t: Float, walked: Walked)
}

/// A sphere that holds every place the route's walk reaches, offset included.
pub type Bound {
  Bound(centre: Vector, radius: Float)
}

const nowhere = #(0.0, 0.0, 0.0)

/// The route of a spline (a placeholder that samples nothing).
pub fn build(
  curve _curve: Curve,
  nodes _nodes: List(Node),
  mode_number _mode_number: Int,
  speed _speed: Float,
  offset _offset: Vector,
) -> Result(Route, Refusal) {
  Ok(Route)
}

pub fn walk_mode(
  mode _mode: Mode,
  p _p: Float,
  first_pause _first_pause: Float,
  last_pause _last_pause: Float,
) -> Walked {
  Walked(q: -1.0, sign: 0.0, ended: False)
}

pub fn locate(route _route: Route, p _p: Float) -> Located {
  Located(node: -1, t: -1.0, walked: Walked(q: -1.0, sign: 0.0, ended: False))
}

pub fn point(route _route: Route, node _node: Int, t _t: Float) -> Vector {
  nowhere
}

pub fn raw_position(route _route: Route, elapsed_ms _elapsed_ms: Int) -> Float {
  0.0
}

pub fn drawn_at(route _route: Route, elapsed_ms _elapsed_ms: Int) -> Vector {
  nowhere
}

pub fn drawn(route _route: Route, located _located: Located) -> Vector {
  nowhere
}

pub fn offset_of(route _route: Route) -> Vector {
  nowhere
}

pub fn seconds(route _route: Route) -> Float {
  0.0
}

pub fn mode_of(route _route: Route) -> Mode {
  Mode(number: 0, course: OnceForward, facing: ByTravel)
}

pub fn period_ms(route _route: Route) -> Option(Float) {
  None
}

pub fn cycle_ms(route _route: Route) -> Option(Float) {
  None
}

pub fn travelled(route _route: Route) -> List(Vector) {
  []
}

pub fn bound(route _route: Route) -> Bound {
  Bound(centre: nowhere, radius: 0.0)
}

pub fn arrival_ms(route _route: Route, node _node: Int) -> Float {
  0.0
}

pub fn node_place(route _route: Route, node _node: Int) -> Vector {
  nowhere
}

pub fn node_at(
  route _route: Route,
  place _place: Vector,
  within _within: Float,
) -> Option(Int) {
  None
}
