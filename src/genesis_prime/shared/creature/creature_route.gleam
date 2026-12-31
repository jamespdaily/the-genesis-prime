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

import genesis_prime/data/gap
import genesis_prime/data/kind/spline_kind.{type Kind, Curved, Straight}
import genesis_prime/data/message/half_float
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// A point or a direction in the spline's own units, which are the world's: x, y (up), z.
pub type Vector =
  #(Float, Float, Float)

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
  /// An offset component the client's 16-bit float cannot carry (beyond 65,504 in size): the server places the unit
  /// by the offset and the frame sends it, so one value must serve both or the route is not one.
  OffsetNotAHalfFloat(offset: Vector)
}

/// A route, ready to sample.
pub opaque type Route {
  Route(
    curve: Kind,
    mode: Mode,
    points: Dict(Int, Vector),
    count: Int,
    tangents: Dict(Int, #(Vector, Vector)),
    samples: Dict(Int, Sample),
    sample_count: Int,
    arrivals: Dict(Int, Float),
    rate: Float,
    seconds: Float,
    first_pause: Float,
    last_pause: Float,
    offset: Vector,
    offset_bits: #(Int, Int, Int),
    holds: Dict(Int, Sphere),
  )
}

/// A sphere: a centre and a radius.
type Sphere {
  Sphere(centre: Vector, radius: Float)
}

/// A sample point of the route: the length from its start, the pause there in seconds, the node
/// of the spline and the curve parameter within the node's leg (0 at the node itself).
type Sample {
  Sample(length: Float, delay: Float, node: Int, t: Float)
}

/// The smallest squared chord the client takes a direction from (`0x1407a4700`: 0.0001).
const smallest_chord_squared = 0.0001

/// The chord below which a curve's length is only added, not measured (`0x1407a5230`).
const smallest_chord = 0.00001

/// How much longer the two half-chords may be than the chord before a curve is split
/// (`0x1407a5230`).
const split_excess = 0.1

/// The speed at or below which the client takes the spline's own timing (`0x1407a4ce0`).
const smallest_speed = 0.00001

/// The route of a spline: its leg type, its nodes in ordinal order, the walk mode, the speed (-1 for
/// the spline's own timing) and the offset, which is rounded to the half floats a kind 5 carries.
pub fn build(
  curve curve: Kind,
  nodes nodes: List(Node),
  mode_number mode_number: Int,
  speed speed: Float,
  offset offset: Vector,
) -> Result(Route, Refusal) {
  use mode <- result.try(
    mode(number: mode_number) |> result.replace_error(NoSuchMode(mode_number)),
  )
  let count = list.length(nodes)
  use <- bool.guard(when: count < 4, return: Error(TooFewNodes(count:)))
  let points =
    list.index_map(nodes, fn(node, index) { #(index, node.position) })
    |> dict.from_list
  let delays =
    list.index_map(nodes, fn(node, index) { #(index, node.delay) })
    |> dict.from_list
  let frame_times =
    list.index_map(nodes, fn(node, index) { #(index, node.frame_time) })
    |> dict.from_list
  let tangents = tangents_of(curve:, points:, count:)
  let #(samples, length) =
    sample_points(curve:, points:, tangents:, delays:, count:)
  let sample_count = dict.size(samples)
  let #(arrivals, rate, seconds) =
    timing(
      samples:,
      sample_count:,
      delays:,
      frame_times:,
      count:,
      length:,
      speed:,
    )
  use <- bool.guard(when: rate <=. 0.0, return: Error(NoCycle))
  use #(offset, offset_bits) <- result.try(rounded_offset(offset))
  Ok(Route(
    curve:,
    mode:,
    points:,
    count:,
    tangents:,
    samples:,
    sample_count:,
    arrivals:,
    rate:,
    seconds:,
    first_pause: rate *. dict_float(delays, 1),
    last_pause: rate *. dict_float(delays, count - 2),
    offset:,
    offset_bits:,
    holds: holds_of(curve:, points:, tangents:, samples:, sample_count:),
  ))
}

/// A float of a dictionary, 0.0 where it has none.
fn dict_float(held: Dict(Int, Float), key: Int) -> Float {
  result.unwrap(dict.get(held, key), 0.0)
}

/// The offset as the half floats the client receives it in: the values the client reads and the bits the frame
/// sends, or a refusal when a component has no half float.
fn rounded_offset(
  offset: Vector,
) -> Result(#(Vector, #(Int, Int, Int)), Refusal) {
  let half = fn(value) {
    use bits <- result.try(half_float.to_bits(value:))
    use client <- result.map(half_float.client_value(bits:))
    #(client, bits)
  }
  case half(offset.0), half(offset.1), half(offset.2) {
    Ok(x), Ok(y), Ok(z) -> Ok(#(#(x.0, y.0, z.0), #(x.1, y.1, z.1)))
    _, _, _ -> Error(OffsetNotAHalfFloat(offset:))
  }
}

// ---------------------------------------------------------------- vectors

/// The whole numbers from `first` to `last`, both included; none when `last` is below `first`.
fn span(first: Int, last: Int) -> List(Int) {
  case last < first {
    True -> []
    False ->
      int.range(from: first, to: last + 1, with: [], run: fn(all, number) {
        [number, ..all]
      })
      |> list.reverse
  }
}

fn hypot(a: Float, b: Float) -> Float {
  result.unwrap(float.square_root(a *. a +. b *. b), 0.0)
}

fn minus(a: Vector, b: Vector) -> Vector {
  #(a.0 -. b.0, a.1 -. b.1, a.2 -. b.2)
}

fn plus(a: Vector, b: Vector) -> Vector {
  #(a.0 +. b.0, a.1 +. b.1, a.2 +. b.2)
}

fn times(a: Vector, factor: Float) -> Vector {
  #(a.0 *. factor, a.1 *. factor, a.2 *. factor)
}

fn dot(a: Vector, b: Vector) -> Float {
  a.0 *. b.0 +. a.1 *. b.1 +. a.2 *. b.2
}

fn size(a: Vector) -> Float {
  result.unwrap(float.square_root(dot(a, a)), 0.0)
}

/// The straight distance between two places.
pub fn distance(a: Vector, b: Vector) -> Float {
  size(minus(a, b))
}

fn point_of(points: Dict(Int, Vector), index: Int) -> Vector {
  result.unwrap(dict.get(points, index), #(0.0, 0.0, 0.0))
}

// ---------------------------------------------------------------- tangents and points

/// The leaving and arriving tangent of each travelled node (`0x1407a4700`): a straight spline keeps
/// the chords to its neighbours; a curve the direction `|in|^2 out + |out|^2 in` normalised and
/// scaled by the outgoing chord (leaving) and the incoming chord (arriving), or the plain chords
/// when either squared chord is under 0.0001.
fn tangents_of(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  count count: Int,
) -> Dict(Int, #(Vector, Vector)) {
  span(1, count - 2)
  |> list.map(fn(index) {
    let incoming = minus(point_of(points, index), point_of(points, index - 1))
    let outgoing = minus(point_of(points, index + 1), point_of(points, index))
    let squared_in = dot(incoming, incoming)
    let squared_out = dot(outgoing, outgoing)
    let tangents = case curve {
      Straight -> #(outgoing, incoming)
      Curved ->
        case
          squared_in <=. smallest_chord_squared
          || squared_out <=. smallest_chord_squared
        {
          True -> #(outgoing, incoming)
          False -> {
            let weighted =
              plus(times(outgoing, squared_in), times(incoming, squared_out))
            let length = size(weighted)
            case length >. 0.0 {
              False -> #(outgoing, incoming)
              True -> {
                let direction = times(weighted, 1.0 /. length)
                #(
                  times(
                    direction,
                    result.unwrap(float.square_root(squared_out), 0.0),
                  ),
                  times(
                    direction,
                    result.unwrap(float.square_root(squared_in), 0.0),
                  ),
                )
              }
            }
          }
        }
    }
    #(index, tangents)
  })
  |> dict.from_list
}

/// The point of the leg that starts at node `index`, at curve parameter `t` (0 at the node, 1 at the
/// next): a straight line, or the cubic Hermite curve through the two nodes with the leaving
/// tangent of the first and the arriving tangent of the second.
fn leg_point(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  index index: Int,
  t t: Float,
) -> Vector {
  let from = point_of(points, index)
  let to = point_of(points, index + 1)
  case curve {
    Straight -> plus(from, times(minus(to, from), t))
    Curved -> {
      let leaving = tangent_out(tangents, index)
      let arriving = tangent_in(tangents, index + 1)
      let t2 = t *. t
      let t3 = t2 *. t
      plus(
        plus(
          times(from, 2.0 *. t3 -. 3.0 *. t2 +. 1.0),
          times(leaving, t3 -. 2.0 *. t2 +. t),
        ),
        plus(times(to, 3.0 *. t2 -. 2.0 *. t3), times(arriving, t3 -. t2)),
      )
    }
  }
}

fn tangent_out(tangents: Dict(Int, #(Vector, Vector)), index: Int) -> Vector {
  result.unwrap(dict.get(tangents, index), #(#(0.0, 0.0, 0.0), #(0.0, 0.0, 0.0))).0
}

fn tangent_in(tangents: Dict(Int, #(Vector, Vector)), index: Int) -> Vector {
  result.unwrap(dict.get(tangents, index), #(#(0.0, 0.0, 0.0), #(0.0, 0.0, 0.0))).1
}

/// The slope of the leg that starts at node `index` at parameter `t` (the Hermite derivative; the
/// chord for a straight leg).
fn leg_slope(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  index index: Int,
  t t: Float,
) -> Vector {
  let from = point_of(points, index)
  let to = point_of(points, index + 1)
  case curve {
    Straight -> minus(to, from)
    Curved -> {
      let leaving = tangent_out(tangents, index)
      let arriving = tangent_in(tangents, index + 1)
      let t2 = t *. t
      plus(
        plus(
          times(from, 6.0 *. t2 -. 6.0 *. t),
          times(leaving, 3.0 *. t2 -. 4.0 *. t +. 1.0),
        ),
        plus(
          times(to, 6.0 *. t -. 6.0 *. t2),
          times(arriving, 3.0 *. t2 -. 2.0 *. t),
        ),
      )
    }
  }
}

// ---------------------------------------------------------------- sample points

/// The route's sample points and its length (`0x1407a4700`): one for each travelled node (with its
/// pause) and, on a curve, the midpoints `0x1407a5230` adds, each with the length so far.
fn sample_points(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  delays delays: Dict(Int, Float),
  count count: Int,
) -> #(Dict(Int, Sample), Float) {
  let #(reversed, length) =
    list.fold(span(1, count - 3), #([], 0.0), fn(held, index) {
      let #(reversed, length) = held
      let reversed = [
        Sample(length:, delay: dict_float(delays, index), node: index, t: 0.0),
        ..reversed
      ]
      let from = point_of(points, index)
      let to = point_of(points, index + 1)
      case curve {
        Straight -> #(reversed, length +. distance(from, to))
        Curved ->
          measured(
            curve:,
            points:,
            tangents:,
            index:,
            from: #(0.0, from),
            to: #(1.0, to),
            chord: distance(from, to),
            held: #(reversed, length),
          )
      }
    })
  let samples = [
    Sample(
      length:,
      delay: dict_float(delays, count - 2),
      node: count - 2,
      t: 0.0,
    ),
    ..reversed
  ]
  #(
    list.reverse(samples)
      |> list.index_map(fn(sample, position) { #(position, sample) })
      |> dict.from_list,
    length,
  )
}

/// One piece of a curve leg measured (`0x1407a5230`): when the two half-chords through the midpoint
/// are longer than the chord by more than 0.1 the piece is split, each half measured the same way
/// and a sample point added at the midpoint between them; otherwise the chord's length is added.
fn measured(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  index index: Int,
  from from: #(Float, Vector),
  to to: #(Float, Vector),
  chord chord: Float,
  held held: #(List(Sample), Float),
) -> #(List(Sample), Float) {
  let #(reversed, length) = held
  use <- bool.guard(when: chord <. smallest_chord, return: #(
    reversed,
    length +. chord,
  ))
  let middle_t = { from.0 +. to.0 } *. 0.5
  let middle = leg_point(curve:, points:, tangents:, index:, t: middle_t)
  let first = distance(from.1, middle)
  let second = distance(middle, to.1)
  use <- bool.guard(when: first +. second <=. chord +. split_excess, return: #(
    reversed,
    length +. chord,
  ))
  let #(reversed, length) =
    measured(
      curve:,
      points:,
      tangents:,
      index:,
      from:,
      to: #(middle_t, middle),
      chord: first,
      held: #(reversed, length),
    )
  measured(
    curve:,
    points:,
    tangents:,
    index:,
    from: #(middle_t, middle),
    to:,
    chord: second,
    held: #(
      [Sample(length:, delay: 0.0, node: index, t: middle_t), ..reversed],
      length,
    ),
  )
}

// ---------------------------------------------------------------- timing

/// The arrival parameter of every sample point, the rate and the seconds of a pass
/// (`0x1407a4ce0`, `movement_command.kind_5.timing`).
fn timing(
  samples samples: Dict(Int, Sample),
  sample_count sample_count: Int,
  delays delays: Dict(Int, Float),
  frame_times frame_times: Dict(Int, Float),
  count count: Int,
  length length: Float,
  speed speed: Float,
) -> #(Dict(Int, Float), Float, Float) {
  let speed = case speed <=. smallest_speed {
    True -> -1.0
    False -> speed
  }
  let node_samples =
    span(0, sample_count - 1)
    |> list.filter(fn(position) { sample_at(samples, position).t == 0.0 })
  // The raw arrival of each travelled node: its frame time less the pauses before it.
  let #(raw, pauses) =
    list.fold(span(1, count - 2), #(dict.new(), 0.0), fn(held, index) {
      let #(raw, pauses) = held
      let position = node_sample_position(samples, node_samples, index)
      #(
        dict.insert(raw, position, dict_float(frame_times, index) -. pauses),
        pauses +. dict_float(delays, index),
      )
    })
  let last = sample_count - 1
  let last_raw = dict_float(raw, last)
  let travel = case speed == -1.0 {
    True -> last_raw
    False -> length /. speed
  }
  let scale = case last_raw >. 0.0 {
    True -> travel /. last_raw
    False -> 0.0
  }
  let seconds = travel +. pauses
  let rate = case seconds >. smallest_speed {
    True -> 1.0 /. seconds
    False -> 0.0
  }
  let raw = dict.insert(raw, 0, 0.0)
  let #(arrivals, _) =
    list.fold(
      list.zip(
        list.take(node_samples, list.length(node_samples) - 1),
        list.drop(node_samples, 1),
      ),
      #(raw, 0.0),
      fn(held, pair) {
        let #(arrivals, passed) = held
        let #(from, to) = pair
        let from_sample = sample_at(samples, from)
        let to_sample = sample_at(samples, to)
        let arrival =
          clamp(
            { scale *. dict_float(arrivals, from) +. passed } *. rate,
            0.0,
            1.0,
          )
        let arrivals = dict.insert(arrivals, from, arrival)
        let passed = passed +. from_sample.delay
        case from + 1 < to {
          False -> #(arrivals, passed)
          True -> {
            let leave = from_sample.delay *. rate +. arrival
            let leg_length = to_sample.length -. from_sample.length
            let slope = case leg_length >. smallest_chord {
              True ->
                {
                  { scale *. dict_float(arrivals, to) +. passed }
                  *. rate
                  -. leave
                }
                /. leg_length
              False -> 0.0
            }
            let arrivals =
              list.fold(span(from + 1, to - 1), arrivals, fn(held, inner) {
                dict.insert(
                  held,
                  inner,
                  clamp(
                    {
                      { sample_at(samples, inner).length -. from_sample.length }
                      *. slope
                    }
                      +. leave,
                    0.0,
                    1.0,
                  ),
                )
              })
            #(arrivals, passed)
          }
        }
      },
    )
  #(dict.insert(arrivals, last, 1.0), rate, seconds)
}

/// The position among the samples of travelled node `index`'s own sample (the one with t 0).
fn node_sample_position(
  samples: Dict(Int, Sample),
  node_samples: List(Int),
  index: Int,
) -> Int {
  list.find(node_samples, fn(position) {
    sample_at(samples, position).node == index
  })
  |> result.unwrap(0)
}

fn sample_at(samples: Dict(Int, Sample), position: Int) -> Sample {
  result.unwrap(
    dict.get(samples, position),
    Sample(length: 0.0, delay: 0.0, node: 0, t: 0.0),
  )
}

fn clamp(value: Float, low: Float, high: Float) -> Float {
  float.min(high, float.max(low, value))
}

// ---------------------------------------------------------------- the walk mode

/// What a walk mode makes of a raw position: the parameter q (0 the first travelled node, 1 the last),
/// the travel sign (+1 forward, -1 backward; 0 where the client leaves it unset) and whether the
/// end flag is set.
pub type Walked {
  Walked(q: Float, sign: Float, ended: Bool)
}

/// The walk mode's parameter and sign for the raw position `p` (`0x1407a3400`). `first_pause` and
/// `last_pause` are the first and last travelled nodes' pauses as a share of a pass, which mode 8
/// spends once a visit.
pub fn walk_mode(
  mode mode: Mode,
  p p: Float,
  first_pause first_pause: Float,
  last_pause last_pause: Float,
) -> Walked {
  case mode.course {
    OnceForward ->
      case p >. 1.0, p <. 0.0 {
        True, _ -> Walked(q: 1.0, sign: 1.0, ended: True)
        _, True -> Walked(q: 0.0, sign: 1.0, ended: True)
        False, False -> Walked(q: p, sign: 1.0, ended: False)
      }
    OnceBackward ->
      case p >. 1.0, p <. 0.0 {
        True, _ -> Walked(q: 0.0, sign: -1.0, ended: True)
        _, True -> Walked(q: 1.0, sign: -1.0, ended: True)
        False, False -> Walked(q: 1.0 -. p, sign: -1.0, ended: False)
      }
    OnceForwardUnflagged -> Walked(q: p, sign: 0.0, ended: False)
    LoopForward ->
      Walked(
        q: case p == 1.0 {
          True -> 1.0
          False -> floored(p, 1.0)
        },
        sign: 1.0,
        ended: False,
      )
    LoopBackward -> {
      // from_end = 1 - p: for p above 1 (from_end below 0), 1 less the remainder of p - 1; for p from 0 to 1,
      // from_end itself (so 0.0 at p = 1); for p below 0, its remainder. Past p = 1 the whole positions give q 1.0
      // (the client's runs at p 2, 3, 4 and 13), not 0.0.
      let from_end = 1.0 -. p
      Walked(
        q: case from_end <. 0.0, from_end <=. 1.0 {
          True, _ -> 1.0 -. c_fmod(p -. 1.0, 1.0)
          _, True -> from_end
          False, False -> c_fmod(from_end, 1.0)
        },
        sign: -1.0,
        ended: False,
      )
    }
    BackAndForth -> folded(folded_to_two(p))
    BackAndForthFromEnd -> {
      let folded = folded_to_two(p)
      case folded <=. 1.0 {
        True -> Walked(q: 1.0 -. folded, sign: -1.0, ended: False)
        False -> Walked(q: folded -. 1.0, sign: 1.0, ended: False)
      }
    }
    BackAndForthPausedOnce ->
      case p <. 0.0 {
        True -> Walked(q: 0.0, sign: 1.0, ended: False)
        False -> {
          let cycle = { 1.0 -. last_pause } +. { 1.0 -. first_pause }
          let shifted =
            p
            +. int.to_float(float.truncate({ p +. 1.0 -. last_pause } /. cycle))
            *. last_pause
            +. int.to_float(float.truncate(p /. cycle) + 1)
            *. first_pause
          folded(case shifted >. 2.0 {
            True -> c_fmod(shifted, 2.0)
            False -> shifted
          })
        }
      }
  }
}

/// A position folded into 0 to 2 with the mirror at 0 (the client's back and forth).
fn folded_to_two(p: Float) -> Float {
  case p <. 0.0, p >. 2.0 {
    True, _ -> 2.0 -. c_fmod(-1.0 *. p, 2.0)
    _, True -> c_fmod(p, 2.0)
    False, False -> p
  }
}

/// A position in 0 to 2 as the parameter: forward up to 1, then back.
fn folded(position: Float) -> Walked {
  case position <=. 1.0 {
    True -> Walked(q: position, sign: 1.0, ended: False)
    False -> Walked(q: 2.0 -. position, sign: -1.0, ended: False)
  }
}

/// The remainder of `value` over `divisor` that takes the sign of the divisor (the loop modes wrap a
/// position below 0 round to the far end, as the client's runs show).
fn floored(value: Float, divisor: Float) -> Float {
  value -. float.floor(value /. divisor) *. divisor
}

/// C's fmod: the remainder that takes the sign of the dividend (the client calls it with a positive
/// dividend only).
fn c_fmod(value: Float, divisor: Float) -> Float {
  value -. int.to_float(float.truncate(value /. divisor)) *. divisor
}

// ---------------------------------------------------------------- sampling

/// Where on its spline a raw position puts the unit: the node of the leg, the curve parameter within
/// it, and the walk mode's parameter, sign and end flag.
pub type Located {
  Located(node: Int, t: Float, walked: Walked)
}

/// The leg and curve parameter of the raw position `p` (`SampleSpline`, `0x1407a37c0`): the walk
/// mode's parameter q is searched among the arrival parameters, the unit stands at a node while q is in
/// its pause, and moves linearly in q between a leg's ends.
pub fn locate(route route: Route, p p: Float) -> Located {
  let walked =
    walk_mode(
      mode: route.mode,
      p:,
      first_pause: route.first_pause,
      last_pause: route.last_pause,
    )
  let last = route.sample_count - 1
  let low = search(route.arrivals, walked.q, 0, last)
  let high = int.min(last, low + 1)
  let from = sample_at(route.samples, low)
  let to = sample_at(route.samples, high)
  let to_t = case to.node == from.node {
    True -> to.t
    False -> 1.0
  }
  let start = route.rate *. from.delay +. dict_float(route.arrivals, low)
  let stop =
    dict_float(route.arrivals, high)
    -. case high == last {
      True -> route.rate *. to.delay
      False -> 0.0
    }
  let width = stop -. start
  let progress = case width >. 0.0 {
    True -> clamp({ walked.q -. start } /. width, 0.0, 1.0)
    False ->
      case walked.q >=. stop {
        True -> 1.0
        False -> 0.0
      }
  }
  Located(node: from.node, t: from.t +. { to_t -. from.t } *. progress, walked:)
}

/// The index of the last sample whose arrival is at or before `q` (the client's binary search: the
/// first and last samples bound it).
fn search(arrivals: Dict(Int, Float), q: Float, low: Int, high: Int) -> Int {
  case low + 1 < high {
    False -> low
    True -> {
      let middle = { low + high } / 2
      case q <. dict_float(arrivals, middle) {
        True -> search(arrivals, q, low, middle)
        False -> search(arrivals, q, middle, high)
      }
    }
  }
}

/// The point of the spline at node `node` and curve parameter `t`, without the offset
/// (`SampleSplinePointWithOffset`, `0x1407a5460`).
pub fn point(route route: Route, node node: Int, t t: Float) -> Vector {
  leg_point(
    curve: route.curve,
    points: route.points,
    tangents: route.tangents,
    index: node,
    t:,
  )
}

/// The raw position of a route elapsed time: `elapsed_ms` seconds times the rate (the start position
/// of a kind 5 is 0).
pub fn raw_position(route route: Route, elapsed_ms elapsed_ms: Int) -> Float {
  int.to_float(elapsed_ms) *. 0.001 *. route.rate
}

/// The place the unit is drawn at after `elapsed_ms` of the route: the sampled point with the offset.
pub fn drawn_at(route route: Route, elapsed_ms elapsed_ms: Int) -> Vector {
  let located = locate(route:, p: raw_position(route:, elapsed_ms:))
  drawn(route:, located:)
}

/// The first whole millisecond of the route's own elapsed time from `from_ms` and before `until_ms` at which
/// the unit is drawn (`drawn_at`) within `range` of `target`, in three dimensions and inclusive, and was not
/// within it the millisecond before (at the first millisecond of the route it has no millisecond before, so
/// it is not an entry). None when there is none.
///
/// The search is exact: it returns what a scan of `drawn_at` one millisecond at a time returns, and it asks
/// `drawn_at`'s own numbers at every millisecond it decides. It skips only what it can show is out of range:
/// the walk mode cuts the time into stretches in which the walk is a straight run along the samples (or holds
/// still), a tree of spheres over the sample pieces skips the pieces far from the target, and a piece's curve
/// is halved in time, each half held by the four control points of its Bezier form (and the offset, which turns
/// with the route's direction, by the hull of that piece's derivative control points), until a few
/// milliseconds are left to scan.
pub fn next_entry(
  route route: Route,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  target target: Vector,
  range range: Float,
) -> Option(Int) {
  let first = int.max(1, from_ms)
  let last = until_ms - 1
  use <- bool.guard(when: first > last, return: None)
  let hunt =
    Hunt(
      route:,
      target:,
      range:,
      spread: hypot(route.offset.0, route.offset.2) +. position_slack,
      first:,
      last:,
    )
  let breaks =
    breakpoints(
      route:,
      from: raw_position(route:, elapsed_ms: first - 1),
      to: raw_position(route:, elapsed_ms: until_ms),
    )
  list.window(breaks, 2)
  |> list.find_map(fn(pair) {
    case pair {
      [from, to] -> stretch(hunt:, from:, to:)
      _ -> Error(Nil)
    }
  })
  |> option.from_result
}

/// What one search holds: the route, the target and range, how far the drawn place may lie from the curve (the
/// offset's horizontal length and a slack for the float error of the time to curve conversion) and the first
/// and last millisecond asked.
type Hunt {
  Hunt(
    route: Route,
    target: Vector,
    range: Float,
    spread: Float,
    first: Int,
    last: Int,
  )
}

/// A stretch of the raw position in which the walk mode is one straight run: the raw position `at` has the
/// parameter `q_at`, and the parameter changes by `slope` (1, -1 or 0) for each unit of raw position.
type Run {
  Run(
    at: Float,
    q_at: Float,
    slope: Float,
    rate: Float,
    from_ms: Float,
    to_ms: Float,
    first: Int,
    last: Int,
  )
}

/// The slack, in units, between the place a curve parameter gives and the place the search's float
/// arithmetic gives for it.
const position_slack = 0.001

/// The slack, in milliseconds, with which a stretch of the walk owns the whole milliseconds at its ends.
const time_slack = 0.000001

/// The milliseconds a search scans one at a time, without a sphere test.
const scan_span = 6

/// The raw positions at which the walk mode's runs begin and end, from `from` to `to` (both included).
fn breakpoints(
  route route: Route,
  from from: Float,
  to to: Float,
) -> List(Float) {
  let inner = case route.mode.course {
    BackAndForthPausedOnce -> paused_once_breaks(route:, from:, to:)
    OnceForward
    | OnceBackward
    | BackAndForth
    | BackAndForthFromEnd
    | LoopForward
    | LoopBackward
    | OnceForwardUnflagged -> whole_numbers_between(from:, to:)
  }
  [from, ..list.append(inner, [to])]
}

fn whole_numbers_between(from from: Float, to to: Float) -> List(Float) {
  span(
    float.truncate(float.floor(from)) + 1,
    float.truncate(float.ceiling(to)) - 1,
  )
  |> list.map(int.to_float)
}

/// The mode 8 walk's runs (`walk_mode`): the pauses shift the raw position by a count of whole cycles, so
/// the runs end where a count changes, and where the shifted position crosses a whole number (the fold).
fn paused_once_breaks(
  route route: Route,
  from from: Float,
  to to: Float,
) -> List(Float) {
  let cycle = { 1.0 -. route.last_pause } +. { 1.0 -. route.first_pause }
  use <- bool.guard(
    when: cycle <=. 0.0,
    return: whole_numbers_between(from:, to:),
  )
  let counts =
    span(
      float.truncate(float.floor(from /. cycle)),
      float.truncate(float.ceiling(to /. cycle)) + 1,
    )
  let changes =
    list.flat_map(counts, fn(count) {
      let whole = int.to_float(count) *. cycle
      [whole, whole -. 1.0 +. route.last_pause]
    })
    |> list.filter(fn(place) { place >. from && place <. to })
    |> list.sort(float.compare)
  let edges = list.append([from, ..changes], [to])
  let folds =
    list.window(edges, 2)
    |> list.flat_map(fn(pair) {
      case pair {
        [low, high] -> {
          let middle = { low +. high } *. 0.5
          let shift =
            int.to_float(float.truncate(
              { middle +. 1.0 -. route.last_pause } /. cycle,
            ))
            *. route.last_pause
            +. int.to_float(float.truncate(middle /. cycle) + 1)
            *. route.first_pause
          span(
            float.truncate(float.floor(low +. shift)) + 1,
            float.truncate(float.ceiling(high +. shift)) - 1,
          )
          |> list.map(fn(whole) { int.to_float(whole) -. shift })
        }
        _ -> []
      }
    })
  list.sort(list.append(changes, folds), float.compare)
}

/// The first entry in the walk between the raw positions `from` and `to`, which hold one run of the walk mode.
fn stretch(
  hunt hunt: Hunt,
  from from: Float,
  to to: Float,
) -> Result(Int, Nil) {
  let route = hunt.route
  use <- bool.guard(when: to <=. from, return: Error(Nil))
  let rate = 0.001 *. route.rate
  let from_ms = from /. rate
  let to_ms = to /. rate
  let first = int.max(hunt.first, ceil_int(from_ms -. time_slack))
  let last = int.min(hunt.last, floor_int(to_ms +. time_slack))
  use <- bool.guard(when: first > last, return: Error(Nil))
  let low_at = from +. 0.25 *. { to -. from }
  let high_at = from +. 0.75 *. { to -. from }
  let q_low = parameter(route:, at: low_at)
  let q_high = parameter(route:, at: high_at)
  let slope = case q_high == q_low, q_high >. q_low {
    True, _ -> 0.0
    False, True -> 1.0
    False, False -> -1.0
  }
  let middle = { q_low +. q_high } *. 0.5
  case slope == 0.0 || middle <. 0.0 || middle >. 1.0 {
    True -> held(hunt:, first:, last:)
    False -> {
      let run =
        Run(
          at: low_at,
          q_at: q_low,
          slope:,
          rate:,
          from_ms:,
          to_ms:,
          first:,
          last:,
        )
      let end_q = parameter_of(run:, ms: from_ms)
      let start_q = parameter_of(run:, ms: to_ms)
      let low = clamp(float.min(end_q, start_q), 0.0, 1.0)
      let high = clamp(float.max(end_q, start_q), 0.0, 1.0)
      let last_piece = route.sample_count - 1
      let first_piece = search(route.arrivals, low, 0, last_piece)
      let last_piece_of_run = search(route.arrivals, high, 0, last_piece)
      pieces(hunt:, run:, key: 1, lo: 0, hi: route.sample_count - 2, wanted: #(
        first_piece,
        last_piece_of_run,
      ))
    }
  }
}

fn ceil_int(value: Float) -> Int {
  float.truncate(float.ceiling(value))
}

fn floor_int(value: Float) -> Int {
  float.truncate(float.floor(value))
}

/// The walk mode's parameter q at a raw position.
fn parameter(route route: Route, at at: Float) -> Float {
  walk_mode(
    mode: route.mode,
    p: at,
    first_pause: route.first_pause,
    last_pause: route.last_pause,
  ).q
}

/// The parameter q of the run at the millisecond `ms` (a float).
fn parameter_of(run run: Run, ms ms: Float) -> Float {
  run.q_at +. run.slope *. { ms *. run.rate -. run.at }
}

/// The millisecond (a float) at which the run has parameter `q`.
fn moment_of(run run: Run, q q: Float) -> Float {
  { run.at +. { q -. run.q_at } /. run.slope } /. run.rate
}

/// The entry of a walk that holds still on whole milliseconds `first` to `last`: the place is the same from the
/// second of them on, so only the first two can be an entry.
fn held(hunt hunt: Hunt, first first: Int, last last: Int) -> Result(Int, Nil) {
  case entered(hunt:, at: first) {
    True -> Ok(first)
    False ->
      case first < last && entered(hunt:, at: first + 1) {
        True -> Ok(first + 1)
        False -> Error(Nil)
      }
  }
}

/// Whether the place the route draws at the millisecond is within range of the target (the creature's own
/// test: squared distance, inclusive).
fn within(hunt hunt: Hunt, at at: Int) -> Bool {
  let place = drawn_at(route: hunt.route, elapsed_ms: at)
  let dx = place.0 -. hunt.target.0
  let dy = place.1 -. hunt.target.1
  let dz = place.2 -. hunt.target.2
  dx *. dx +. dy *. dy +. dz *. dz <=. hunt.range *. hunt.range
}

/// Whether the millisecond is an entry: within range, and not the millisecond before.
fn entered(hunt hunt: Hunt, at at: Int) -> Bool {
  at >= 1 && within(hunt:, at:) && !within(hunt:, at: at - 1)
}

/// The squared distance between the sphere's centre and the target.
fn squared_from(hunt hunt: Hunt, sphere sphere: Sphere) -> Float {
  let delta = minus(sphere.centre, hunt.target)
  dot(delta, delta)
}

/// Whether no place the sphere holds, drawn with the offset, can be within range.
fn out_of_reach(hunt hunt: Hunt, sphere sphere: Sphere) -> Bool {
  let reach = sphere.radius +. hunt.spread +. hunt.range
  squared_from(hunt:, sphere:) >. reach *. reach
}

/// Whether every place the sphere holds, drawn with the offset, is within range.
fn all_in_reach(hunt hunt: Hunt, sphere sphere: Sphere) -> Bool {
  let margin = hunt.range -. sphere.radius -. hunt.spread
  margin >=. 0.0 && squared_from(hunt:, sphere:) <=. margin *. margin
}

/// The first entry in the run among the sample pieces `wanted` (first and last), found in the tree of spheres
/// (node `key` holds pieces `lo` to `hi`) in the order the run walks them.
fn pieces(
  hunt hunt: Hunt,
  run run: Run,
  key key: Int,
  lo lo: Int,
  hi hi: Int,
  wanted wanted: #(Int, Int),
) -> Result(Int, Nil) {
  use <- bool.guard(when: hi < wanted.0 || lo > wanted.1, return: Error(Nil))
  let sphere =
    result.unwrap(
      dict.get(hunt.route.holds, key),
      Sphere(#(0.0, 0.0, 0.0), 0.0),
    )
  use <- bool.guard(when: out_of_reach(hunt:, sphere:), return: Error(Nil))
  case lo >= hi {
    True -> piece(hunt:, run:, index: lo)
    False -> {
      let middle = { lo + hi } / 2
      let left = fn() {
        pieces(hunt:, run:, key: key * 2, lo:, hi: middle, wanted:)
      }
      let right = fn() {
        pieces(hunt:, run:, key: key * 2 + 1, lo: middle + 1, hi:, wanted:)
      }
      case run.slope >. 0.0 {
        True -> result.lazy_or(left(), right)
        False -> result.lazy_or(right(), left)
      }
    }
  }
}

/// A part of a sample piece the walk spends with one rule: the parameters q it covers and the curve
/// parameters at its two ends (equal for a pause).
type Phase {
  Phase(from_q: Float, to_q: Float, from_t: Float, to_t: Float)
}

/// The phases of sample piece `index`, in the order of q (`locate`: a pause at the piece's start node, a
/// run to its end, a pause there; a piece that does not run, or the end pause of the last piece, is only pauses).
fn phases(route route: Route, index index: Int) -> List(Phase) {
  let from = sample_at(route.samples, index)
  let to = sample_at(route.samples, index + 1)
  let to_t = case to.node == from.node {
    True -> to.t
    False -> 1.0
  }
  let arrival = dict_float(route.arrivals, index)
  let next = dict_float(route.arrivals, index + 1)
  let start = route.rate *. from.delay +. arrival
  let stop =
    next
    -. case index + 1 == route.sample_count - 1 {
      True -> route.rate *. to.delay
      False -> 0.0
    }
  case stop -. start >. 0.0 {
    True -> [
      Phase(from_q: arrival, to_q: start, from_t: from.t, to_t: from.t),
      Phase(from_q: start, to_q: stop, from_t: from.t, to_t:),
      Phase(from_q: stop, to_q: next, from_t: to_t, to_t:),
    ]
    False -> {
      let cut = float.max(arrival, float.min(stop, next))
      [
        Phase(from_q: arrival, to_q: cut, from_t: from.t, to_t: from.t),
        Phase(from_q: cut, to_q: next, from_t: to_t, to_t:),
      ]
    }
  }
}

/// The first entry in one sample piece of the run.
fn piece(hunt hunt: Hunt, run run: Run, index index: Int) -> Result(Int, Nil) {
  let all = phases(route: hunt.route, index:)
  let ordered = case run.slope >. 0.0 {
    True -> all
    False -> list.reverse(all)
  }
  list.find_map(ordered, fn(phase) { phase_entry(hunt:, run:, index:, phase:) })
}

/// The first entry in a phase of a piece, within the run.
fn phase_entry(
  hunt hunt: Hunt,
  run run: Run,
  index index: Int,
  phase phase: Phase,
) -> Result(Int, Nil) {
  use <- bool.guard(when: phase.to_q <=. phase.from_q, return: Error(Nil))
  let one = moment_of(run:, q: phase.from_q)
  let other = moment_of(run:, q: phase.to_q)
  let from_ms = float.max(float.min(one, other), run.from_ms)
  let to_ms = float.min(float.max(one, other), run.to_ms)
  let first = int.max(run.first, ceil_int(from_ms -. time_slack))
  let last = int.min(run.last, floor_int(to_ms +. time_slack))
  use <- bool.guard(when: first > last, return: Error(Nil))
  case phase.from_t == phase.to_t {
    True -> held(hunt:, first:, last:)
    False -> {
      let route = hunt.route
      let curve =
        control_points(
          curve: route.curve,
          points: route.points,
          tangents: route.tangents,
          node: sample_at(route.samples, index).node,
        )
      let curve_at = fn(ms) {
        let q =
          clamp(
            parameter_of(run:, ms: int.to_float(ms)),
            phase.from_q,
            phase.to_q,
          )
        phase.from_t
        +. { phase.to_t -. phase.from_t }
        *. { q -. phase.from_q }
        /. { phase.to_q -. phase.from_q }
      }
      running(hunt:, curve:, curve_at:, first:, last:)
    }
  }
}

/// The first entry among whole milliseconds `first` to `last` of a moving piece whose place is the Bezier
/// `curve` at the parameter `curve_at` gives: a few milliseconds are scanned; more are held by the curve
/// between their parameters and skipped when it lies out of reach, or only the first two checked when it lies
/// all within range (the first of them may belong to the walk before); otherwise halved in time, the earlier
/// half first.
fn running(
  hunt hunt: Hunt,
  curve curve: Bezier,
  curve_at curve_at: fn(Int) -> Float,
  first first: Int,
  last last: Int,
) -> Result(Int, Nil) {
  case last - first < scan_span {
    True -> scanned(hunt:, first:, last:)
    False -> {
      let one = curve_at(first)
      let other = curve_at(last)
      let part =
        bezier_between(
          curve:,
          from: clamp(float.min(one, other), 0.0, 1.0),
          to: clamp(float.max(one, other), 0.0, 1.0),
        )
      let #(shift, stray) = offset_over(hunt:, curve:, part:)
      let sphere = sphere_of(part)
      let sphere = Sphere(..sphere, centre: plus(sphere.centre, shift))
      let hunt = Hunt(..hunt, spread: stray)
      case out_of_reach(hunt:, sphere:), all_in_reach(hunt:, sphere:) {
        True, _ -> Error(Nil)
        _, True -> held(hunt:, first:, last:)
        _, _ -> {
          let middle = first + { last - first } / 2
          result.lazy_or(
            running(hunt:, curve:, curve_at:, first:, last: middle),
            fn() { running(hunt:, curve:, curve_at:, first: middle + 1, last:) },
          )
        }
      }
    }
  }
}

/// Where the drawn offset lies while the walk is on `part`, a piece of the leg `curve` (a moving walk): a shift,
/// and how far the offset may stray from it. The offset turns with the route's horizontal direction, which is
/// held by the hull of the piece's derivative control points: when those three directions lie within a quarter
/// turn the direction is between the two farthest apart, and the offset (a turn of it, of the offset's length)
/// strays from its value at their mean by no more than the distance between those two. Otherwise (a leg too
/// short to give a direction, or a direction that turns further) the offset may be anywhere on its circle.
fn offset_over(
  hunt hunt: Hunt,
  curve curve: Bezier,
  part part: Bezier,
) -> #(Vector, Float) {
  let #(offset_x, _, offset_z) = hunt.route.offset
  let length = hypot(offset_x, offset_z)
  use <- bool.guard(when: length == 0.0, return: #(
    #(0.0, 0.0, 0.0),
    hunt.spread,
  ))
  let chord = minus(curve.3, curve.0)
  let #(a, b, c, d) = part
  let directions =
    list.filter_map([minus(b, a), minus(c, b), minus(d, c)], fn(slope) {
      let horizontal = hypot(slope.0, slope.2)
      case horizontal >. 0.000001 {
        True -> Ok(#(slope.0 /. horizontal, slope.2 /. horizontal))
        False -> Error(Nil)
      }
    })
  case dot(chord, chord) >=. smallest_chord_squared, directions {
    True, [first, second, third] -> {
      let pairs = [#(first, second), #(first, third), #(second, third)]
      let quarter_turn =
        list.all(pairs, fn(pair) {
          pair.0.0 *. pair.1.0 +. pair.0.1 *. pair.1.1 >. 0.0
        })
      case quarter_turn {
        False -> #(#(0.0, 0.0, 0.0), hunt.spread)
        True -> {
          let widest =
            list.fold(pairs, 0.0, fn(widest, pair) {
              float.max(
                widest,
                hypot(pair.0.0 -. pair.1.0, pair.0.1 -. pair.1.1),
              )
            })
          let sum_x = first.0 +. second.0 +. third.0
          let sum_z = first.1 +. second.1 +. third.1
          let mean = hypot(sum_x, sum_z)
          let forward_x = sum_x /. mean
          let forward_z = sum_z /. mean
          #(
            #(
              offset_x
                *. { 0.0 -. forward_z }
                +. offset_z
                *. { 0.0 -. forward_x },
              0.0,
              offset_x *. forward_x +. offset_z *. { 0.0 -. forward_z },
            ),
            length *. widest +. position_slack,
          )
        }
      }
    }
    _, _ -> #(#(0.0, 0.0, 0.0), hunt.spread)
  }
}

fn scanned(
  hunt hunt: Hunt,
  first first: Int,
  last last: Int,
) -> Result(Int, Nil) {
  case first > last {
    True -> Error(Nil)
    False ->
      case entered(hunt:, at: first) {
        True -> Ok(first)
        False -> scanned(hunt:, first: first + 1, last:)
      }
  }
}

// ---------------------------------------------------------------- the spheres that hold the curve

/// The four control points of a cubic Bezier curve.
type Bezier =
  #(Vector, Vector, Vector, Vector)

/// The Bezier form of the leg that starts at node `node`: the Hermite curve of `leg_point` (a straight
/// leg is the line through its ends).
fn control_points(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  node node: Int,
) -> Bezier {
  let from = point_of(points, node)
  let to = point_of(points, node + 1)
  case curve {
    Straight -> {
      let chord = minus(to, from)
      #(
        from,
        plus(from, times(chord, 1.0 /. 3.0)),
        plus(from, times(chord, 2.0 /. 3.0)),
        to,
      )
    }
    Curved -> #(
      from,
      plus(from, times(tangent_out(tangents, node), 1.0 /. 3.0)),
      minus(to, times(tangent_in(tangents, node + 1), 1.0 /. 3.0)),
      to,
    )
  }
}

fn between(a: Vector, b: Vector, u: Float) -> Vector {
  plus(a, times(minus(b, a), u))
}

/// A Bezier curve cut at parameter `u`: the part before it and the part after it.
fn bezier_cut(curve curve: Bezier, at u: Float) -> #(Bezier, Bezier) {
  let #(a, b, c, d) = curve
  let ab = between(a, b, u)
  let bc = between(b, c, u)
  let cd = between(c, d, u)
  let abc = between(ab, bc, u)
  let bcd = between(bc, cd, u)
  let abcd = between(abc, bcd, u)
  #(#(a, ab, abc, abcd), #(abcd, bcd, cd, d))
}

/// The part of a Bezier curve between parameters `from` and `to` (from at most to).
fn bezier_between(
  curve curve: Bezier,
  from from: Float,
  to to: Float,
) -> Bezier {
  use <- bool.guard(when: to <=. 0.0, return: {
    #(curve.0, curve.0, curve.0, curve.0)
  })
  let #(before, _) = bezier_cut(curve:, at: to)
  let #(_, part) = bezier_cut(curve: before, at: from /. to)
  part
}

/// A sphere that holds the four control points (and so the curve, which lies in their hull).
fn sphere_of(curve: Bezier) -> Sphere {
  let #(a, b, c, d) = curve
  let centre = times(plus(plus(a, b), plus(c, d)), 0.25)
  let radius =
    float.max(
      float.max(distance(a, centre), distance(b, centre)),
      float.max(distance(c, centre), distance(d, centre)),
    )
  Sphere(centre:, radius:)
}

/// The sphere that holds two spheres.
fn enclosing(first: Sphere, second: Sphere) -> Sphere {
  let centre = times(plus(first.centre, second.centre), 0.5)
  Sphere(
    centre:,
    radius: float.max(
      distance(centre, first.centre) +. first.radius,
      distance(centre, second.centre) +. second.radius,
    ),
  )
}

/// The tree of spheres over the sample pieces (a piece runs from one sample to the next): node 1 holds them
/// all, node k holds a range and nodes 2k and 2k+1 its first and second half.
fn holds_of(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  samples samples: Dict(Int, Sample),
  sample_count sample_count: Int,
) -> Dict(Int, Sphere) {
  grow(
    curve:,
    points:,
    tangents:,
    samples:,
    key: 1,
    lo: 0,
    hi: sample_count - 2,
    held: dict.new(),
  ).0
}

fn grow(
  curve curve: Kind,
  points points: Dict(Int, Vector),
  tangents tangents: Dict(Int, #(Vector, Vector)),
  samples samples: Dict(Int, Sample),
  key key: Int,
  lo lo: Int,
  hi hi: Int,
  held held: Dict(Int, Sphere),
) -> #(Dict(Int, Sphere), Sphere) {
  case lo >= hi {
    True -> {
      let from = sample_at(samples, lo)
      let to = sample_at(samples, lo + 1)
      let to_t = case to.node == from.node {
        True -> to.t
        False -> 1.0
      }
      let sphere =
        sphere_of(bezier_between(
          curve: control_points(curve:, points:, tangents:, node: from.node),
          from: float.min(from.t, to_t),
          to: float.max(from.t, to_t),
        ))
      #(dict.insert(held, key, sphere), sphere)
    }
    False -> {
      let middle = { lo + hi } / 2
      let #(held, first) =
        grow(
          curve:,
          points:,
          tangents:,
          samples:,
          key: key * 2,
          lo:,
          hi: middle,
          held:,
        )
      let #(held, second) =
        grow(
          curve:,
          points:,
          tangents:,
          samples:,
          key: key * 2 + 1,
          lo: middle + 1,
          hi:,
          held:,
        )
      let sphere = enclosing(first, second)
      #(dict.insert(held, key, sphere), sphere)
    }
  }
}

/// The place a located unit is drawn at: the point and the offset applied in the frame of the route's
/// horizontal direction (`movement_command.kind_5.offset_axes`): x along (-F.z, 0, F.x) and z along
/// -F, F being the route's horizontal direction at the point; the height is the point's.
pub fn drawn(route route: Route, located located: Located) -> Vector {
  let at = point(route:, node: located.node, t: located.t)
  let #(offset_x, _, offset_z) = route.offset
  use <- bool.guard(when: offset_x == 0.0 && offset_z == 0.0, return: at)
  let slope = direction_at(route:, located:)
  let horizontal = hypot(slope.0, slope.2)
  use <- bool.guard(when: horizontal <=. 0.0, return: at)
  let forward_x = slope.0 /. horizontal
  let forward_z = slope.2 /. horizontal
  // b = -F, r = normalise(up x b) = (-F.z, 0, F.x)
  #(
    at.0 +. offset_x *. { 0.0 -. forward_z } +. offset_z *. { 0.0 -. forward_x },
    at.1,
    at.2 +. offset_x *. forward_x +. offset_z *. { 0.0 -. forward_z },
  )
}

/// The direction the unit faces after `elapsed_ms` of the route: the route's direction at the point times the
/// mode's facing sign (the travel sign for most modes, always forward for 6 and 10, always backward for 7 and 9;
/// `movement_command.kind_5.pace_and_facing`, read, not run), the zero vector where the route has no direction.
pub fn heading_at(route route: Route, elapsed_ms elapsed_ms: Int) -> Vector {
  let located = locate(route:, p: raw_position(route:, elapsed_ms:))
  let slope = direction_at(route:, located:)
  let sign = case route.mode.facing {
    ByTravel ->
      case located.walked.sign == 0.0 {
        True -> 1.0
        False -> located.walked.sign
      }
    AlwaysForward -> 1.0
    AlwaysBackward -> -1.0
  }
  #(slope.0 *. sign, slope.1 *. sign, slope.2 *. sign)
}

/// The route's direction at a located point: the leg's slope there, or for a leg of no length the
/// direction of the nearest leg that has one.
fn direction_at(route route: Route, located located: Located) -> Vector {
  let slope =
    leg_slope(
      curve: route.curve,
      points: route.points,
      tangents: route.tangents,
      index: located.node,
      t: located.t,
    )
  let chord =
    minus(
      point_of(route.points, located.node + 1),
      point_of(route.points, located.node),
    )
  case dot(chord, chord) >=. smallest_chord_squared {
    True -> slope
    False -> nearest_direction(route:, node: located.node)
  }
}

/// The chord of the leg nearest to leg `node` that has a squared chord of at least 0.0001; no
/// direction when the route has none.
fn nearest_direction(route route: Route, node node: Int) -> Vector {
  let legs = span(1, route.count - 3)
  let valid =
    list.filter(legs, fn(leg) {
      let chord =
        minus(point_of(route.points, leg + 1), point_of(route.points, leg))
      dot(chord, chord) >=. smallest_chord_squared
    })
  case
    list.sort(valid, fn(first, second) {
      int.compare(
        int.absolute_value(first - node),
        int.absolute_value(second - node),
      )
    })
  {
    [leg, ..] ->
      minus(point_of(route.points, leg + 1), point_of(route.points, leg))
    [] -> #(0.0, 0.0, 0.0)
  }
}

// ---------------------------------------------------------------- the route's own numbers

/// The offset the route is drawn beside, as the half floats a kind 5 carries it in.
pub fn offset_of(route route: Route) -> Vector {
  route.offset
}

/// The offset's three half floats as the bits a kind 5 carries (`offset_of` is their values).
pub fn offset_bits(route route: Route) -> #(Int, Int, Int) {
  route.offset_bits
}

/// The seconds of one pass of the route, travel and pauses (`T + D`).
pub fn seconds(route route: Route) -> Float {
  route.seconds
}

/// The route's walk mode.
pub fn mode_of(route route: Route) -> Mode {
  route.mode
}

/// The milliseconds after which a loop or a back-and-forth route repeats, or none for a one-way route:
/// a pass for the loops, two passes for the back-and-forth modes 1, 4, 6 and 7, and
/// `2 - d1 - dL` passes for mode 8 (each end pause once a visit).
pub fn period_ms(route route: Route) -> Option(Float) {
  let pass = route.seconds *. 1000.0
  case route.mode.course {
    LoopForward | LoopBackward -> Some(pass)
    BackAndForth | BackAndForthFromEnd -> Some(2.0 *. pass)
    BackAndForthPausedOnce ->
      Some({ 2.0 -. route.first_pause -. route.last_pause } *. pass)
    OnceForward | OnceBackward | OnceForwardUnflagged -> None
  }
}

/// The milliseconds of a one-way route's pass, or none for the others.
pub fn cycle_ms(route route: Route) -> Option(Float) {
  case is_one_way(route.mode) {
    True -> Some(route.seconds *. 1000.0)
    False -> None
  }
}

/// The travelled nodes' places in order (the first and last nodes of the spline only shape it).
pub fn travelled(route route: Route) -> List(Vector) {
  span(0, route.count - 1)
  |> list.map(fn(index) { point_of(route.points, index) })
  |> travelled_places
}

/// The places of a spline's nodes in order without the first and the last, which only shape the curve; none for fewer
/// than 3 nodes. The one rule of which nodes are travelled, for the route's own places and for the book's nodes.
pub fn travelled_places(places places: List(Vector)) -> List(Vector) {
  list.drop(places, 1)
  |> list.reverse
  |> list.drop(1)
  |> list.reverse
}

/// The distance from the first of these travelled places to the last, in three dimensions; 0 for fewer than two.
pub fn join_of(places places: List(Vector)) -> Float {
  case places, list.last(places) {
    [first, ..], Ok(last) -> distance(first, last)
    _, _ -> 0.0
  }
}

// ---------------------------------------------------------------- the bound

/// A sphere that holds every place the route's walk reaches, offset included.
pub type Bound {
  Bound(centre: Vector, radius: Float)
}

/// The sphere that holds the route: the box of the travelled nodes, grown on every side by a third of
/// the longest travelled leg for a curve (a Hermite curve lies in the hull of its Bezier points, which lie
/// within a third of the chord of the nodes), then the sphere around that box, grown by the
/// offset's horizontal length. Computed from the nodes, never by sampling.
pub fn bound(route route: Route) -> Bound {
  let nodes = travelled(route:)
  let axis = fn(read: fn(Vector) -> Float) {
    let values = list.map(nodes, read)
    #(
      list.fold(values, 1.0e308, float.min),
      list.fold(values, -1.0e308, float.max),
    )
  }
  let #(low_x, high_x) = axis(fn(node) { node.0 })
  let #(low_y, high_y) = axis(fn(node) { node.1 })
  let #(low_z, high_z) = axis(fn(node) { node.2 })
  let longest =
    list.window_by_2(nodes)
    |> list.fold(0.0, fn(most, leg) { float.max(most, distance(leg.0, leg.1)) })
  let grow = case route.curve {
    Straight -> 0.0
    Curved -> longest /. 3.0
  }
  let half_x = { high_x -. low_x } /. 2.0 +. grow
  let half_y = { high_y -. low_y } /. 2.0 +. grow
  let half_z = { high_z -. low_z } /. 2.0 +. grow
  Bound(
    centre: #(
      { low_x +. high_x } /. 2.0,
      { low_y +. high_y } /. 2.0,
      { low_z +. high_z } /. 2.0,
    ),
    radius: size(#(half_x, half_y, half_z))
      +. hypot(route.offset.0, route.offset.2),
  )
}

/// The route time in milliseconds at which the walk reaches travelled node `node`, before its pause,
/// by the mode's own timeline (the first time it does, for a mode that returns). In the forward timeline the walk
/// arrives at the node's arrival parameter (the last node's is 1 less its pause's share of a pass, not 1:
/// `movement_command.kind_5.timing`) and holds the node for the pause; a backward mode runs that timeline reversed,
/// so it arrives where the occupancy ends reversed. A node of no sample (not travelled) is at 0.
pub fn arrival_ms(route route: Route, node node: Int) -> Float {
  let last = route.sample_count - 1
  let #(arrival, pause) =
    list.find(span(0, last), fn(position) {
      let sample = sample_at(route.samples, position)
      sample.node == node && sample.t == 0.0
    })
    |> result.map(fn(position) {
      case position == last {
        True -> #(1.0 -. route.last_pause, route.last_pause)
        False -> #(
          dict_float(route.arrivals, position),
          sample_at(route.samples, position).delay *. route.rate,
        )
      }
    })
    |> result.unwrap(#(0.0, 0.0))
  let p = case route.mode.course {
    OnceForward | OnceForwardUnflagged | LoopForward | BackAndForth -> arrival
    BackAndForthPausedOnce -> float.max(0.0, arrival -. route.first_pause)
    OnceBackward | BackAndForthFromEnd | LoopBackward ->
      float.max(0.0, 1.0 -. arrival -. pause)
  }
  p /. route.rate *. 1000.0
}

/// The place of a node of the spline, by its index (0 for an index it has none).
pub fn node_place(route route: Route, node node: Int) -> Vector {
  point_of(route.points, node)
}

/// The nearest travelled node to a place and its distance: its index in the spline (the lowest when several are
/// as near), or none for a spline with no travelled node.
pub fn nearest_node(
  route route: Route,
  place place: Vector,
) -> Option(#(Int, Float)) {
  list.fold(span(1, route.count - 2), None, fn(nearest, index) {
    let far = distance(point_of(route.points, index), place)
    case nearest {
      Some(#(_, best)) if best <=. far -> nearest
      _ -> Some(#(index, far))
    }
  })
}

/// The nearest travelled node to a place, within `within` units: its index in the spline (the lowest
/// when several are as near), or none.
pub fn node_at(
  route route: Route,
  place place: Vector,
  within within: Float,
) -> Option(Int) {
  case nearest_node(route:, place:) {
    Some(#(index, far)) if far <=. within -> Some(index)
    _ -> None
  }
}

/// How many spawn routes of the world database are open loops (data mode 2 or 5 whose first and last travelled node
/// are 1 unit or more apart): they jump from the last point back to the first, as the client draws them. The gap
/// states it and the world-data test counts it.
pub const jumping_open_loops = 148

/// How many platforms (entity type 11) of the world database with a path stand still, since the path turns them or
/// runs one way. The gap states it and the world-data test counts it.
pub const standing_platforms = 20

/// What the walking of routes leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Creature routes",
      missing: "a patroller that fought runs back to where its route has reached; the client has no rule for it. One that no runner of its speed can catch within 60 seconds (a route that moves away faster than it runs) walks to its spawn point and stands there",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: int.to_string(standing_platforms)
        <> " platforms (entity type 11) of the world database with a path stand still, since their route turns them or runs one way, and nothing is known of what starts the ones that run one way; the spawns of the world database's spawn mode table stand where they are",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a platform runs its route by itself for ever, which is the server's guess: no data says which of them wait for a rider",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "while a player rides a platform the server holds them where they stepped on: sight, aggro, the range of a press, a fall, a quest's place and the save read that place until the player steps off. Six platforms of Grimvault rise to a control panel (Creature2 50300, spawns 45195 to 45200), so a rider who stepped on at the far end of one is judged too far from its panel to press it",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a player who comes into sight of a rider is told where the rider stepped on and of no platform; once the rider moves, the position sent on is in the platform's own frame, so that player's client draws the rider near the world's origin until the rider steps off",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a client draws a lift late by the time the lift's first message waited before the client handled it; the message written again at the first terrain-ready report corrects the lifts seen at the entry, and a lift that comes into sight during a later move inside the same map (a pad) stays late",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "no lift stands on the two paths of Level 3 of the Phagelabs (Spline2 12498 and 12499), since where the pad they lead to sets a player down is not known",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a player sees a walking creature whenever the player is within sight range of the sphere that holds the whole route, not of the creature's own place at that moment: the server does not track where a walking creature is",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a creature thrown further than the sphere that holds its route is related to the players who see its spawn's route, not to those who see where it landed",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a player who stands near a patroller that has been thrown (once, or again and again while it rested) beyond its route's sphere padded by the aggro and leash ranges is not told of it, so it does not notice that player: the gate stays on the spawn's route and does not move with the creature",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "the height of a place shifted by a route's offset is the height the route's curve has there; the client takes the height of the nearest route point",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "the curve of a route of the second leg type is the server's own copy of the client's subdivision: no run of the client's code has shown it",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a walking creature's facing and speed are the server's reading of the walk modes: the client's code that draws them was not run",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a route's offset is applied by the decoder's reading of the client: the function that applies it was not run, and a leg of almost no length takes the direction of the nearest leg that has one, which is the server's guess",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a spline of the client that has nodes but no row in its Spline2 table (90 of them) is not a route: its nodes are dropped, as the client drops them",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a pause of 5,000 seconds or more on a route (the longest is 30,000 seconds) is honoured as sent, so such a creature stands for hours",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a creature on a route of data mode 0 or 3 does not stand at the node where the client's one-way walk ends and holds it (the last node for mode 0, the first for mode 3): an open route (first and last travelled node 1 unit or more apart) is walked back and forth (mode 1 or 4) and a closed one as a loop (mode 2 or 5). The server chose this walk; the client has no rule for it",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: int.to_string(jumping_open_loops)
        <> " spawns whose route is an open loop (data mode 2 or 5, first and last travelled node 1 unit or more apart) jump from the last point back to the first, as the client draws it",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "a loop whose pass is a whole number of milliseconds is at a whole raw position on one exact millisecond, and which millisecond it wraps on depends on the last bit of the server's product of elapsed time and rate; the client's own order of that product (its sampler) was not run at such a position, so the millisecond a walker wraps at may differ from the client's by one",
    ),
    gap.Entry(
      area: "Creature routes",
      missing: "the sampler walks the modes 9 to 15 as one-way routes (9 and 10 as the walks of modes 0 and 3 with a fixed facing, 11 to 15 as the client does), and the route book refuses a spawn route in them at load: no route in the world database uses them, so no client run or recording shows them",
    ),
  ]
}
