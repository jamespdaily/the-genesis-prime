//// Checks 1, 3 and 4 of the combat sitting for the sitting bot: a creature's new walk starts where its old
//// one stood (check 1), a loop's next lap begins at its first point with no jump (check 3), and a
//// back-and-forth walk goes to one end, turns and comes back on the same line with no jump (check 4).
////
//// ```text
//// 0x0638 commands of a unit ─▶ took_move ─▶ Watch ─▶ verdict, line            (check 1)
////                                  │                 lap_verdict, lap_line      (check 3)
////                                  │                 trip_verdict, trip_line    (check 4)
////                                  ▲
////        routes (Spline2, Spline2Node rows of the named splines)
//// ```
////
//// - **What is compared.** A 0x0638 carries a Time (kind 0) and then a kind 5, the unit walks one
////   authored spline. The client places the unit at the route's `(S - Time + time_offset)` ms (mod
////   2^32) at server time `S` (`movement_command.kind_5.timing`, valid for start position 0), so a
////   later kind 5 of the same unit is compared with the earlier one at the later one's Time: the
////   unit should stand where the earlier walk had it, or the client shows a jump.
//// - **Entry and return.** Two kind 5s of one unit with no other 0x0638 of that unit between them
////   are an entry pair (the held frame of the unit and the rewrite at the first terrain-ready
////   report). A 0x0638 without a kind 5 between them (a chase, a placement) makes a return pair.
//// - **The route is the server's.** The place of both walks is drawn by `creature_route.drawn_at`
////   from the spline's table rows, the server's own route code, not the client's drawing; a fault
////   the two share is not found here.
//// - **Check 1 judges Creature2 25828 only.** The bot judges the creature the combat sitting names (the
////   Explosives Expert).
//// - **Checks 3 and 4 judge Creature2 24054** (the Scrab Striker), by the mode its kind 5 carries: mode 2 or
////   5 (a loop) for check 3, mode 1 (back and forth) for check 4. Each distinct route a kind 5 of such a
////   unit makes is scanned once (`scan`): the route's place every 100 ms from its own elapsed time 0
////   over one period (a loop's one pass and one step more, so the step over the lap's end is taken; a
////   back-and-forth route's two passes). Check 3 passes when no step is over the speed's travel in a
////   step plus 0.5 units. Check 4 passes when that holds and the retrace gap is within 0.5 units: the
////   mirror of the outward pass against the return pass about the far turn (a mode 1 route is a triangle
////   wave in raw position, so the place after the turn is the place before it, as far from it in time).
////   The scan starts at the route's own time 0, not at the walk's Time, so that the mirror is about the turn.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/creature_book
import genesis_prime/data/gap
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/message/float32
import genesis_prime/data/message/half_float
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/movement_time
import genesis_prime/data/message/relayed_movement.{
  type RelayedMovement, FacePoint, FaceUnit, Mode, MoveAsked, MoveDefault, Path,
  Platform, Position, Rotation, RotationDefault, SplineWalk, StateDefault,
  StateFlags, Time, TimedPath, Velocity, VelocityDefault,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route.{type Route, type Vector}
import genesis_prime/shared/creature/creature_route_book
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string

/// The Creature2 id check 1 judges: the Explosives Expert of the combat sitting.
pub const explosives_expert = 25_828

/// The Creature2 id checks 3 and 4 judge: the Scrab Striker of the combat sitting.
pub const scrab_striker = 24_054

/// The Creature2 id of the hound of check 10.
pub const hound = 25_676

/// The Creature2 id of the houndmaster of check 10.
pub const houndmaster = 25_677

/// The Creature2 id of the Bruiser of check 12b.
pub const bruiser = 11_945

/// The Creature2 id of the crash survivor of check 12b.
pub const crash_survivor = 51_912

/// The Spline2 ids `routes_read` keeps: the Explosives Expert's route (7149) for check 1, the four
/// routes the Scrab Strikers of the sitting walk for checks 3 and 4 (6705 and 6707, mode 2, loops; 6708 and
/// 6706, mode 1, back and forth), the four routes of the hounds beside their masters for check 10 (6882, 6883,
/// 6884 and 6885, mode 1) and the loop of the Bruiser and the crash survivor for check 12b (2810, mode 2).
pub const named_splines = [
  7149, 6705, 6707, 6708, 6706, 6882, 6883, 6884, 6885, 2810,
]

/// The two checks that read two walkers together.
pub type PairCheck {
  /// Check 10: a hound walks beside its houndmaster along the same path.
  HoundBesideMaster
  /// The walk half of check 12b: two creatures on one loop walk the lap and keep their gap.
  BruiserWithSurvivor
}

/// The milliseconds between two places of a route that checks 3 and 4 take. This tool's own guess.
pub const scan_step_ms = 100

/// The units a step may be over what the unit travels in it before check 3 or check 4 says it jumps. This
/// tool's own guess: the client's own drawing of a route has no step of a size near it.
const jump_margin = 0.5

/// The biggest gap between where the outward pass of a back-and-forth walk stood and where the return pass
/// stands at the same distance on the other side of the far turn that check 4 passes, in units. This tool's own
/// guess, the same as `allowed_gap`.
const allowed_retrace = 0.5

/// The walk modes check 3 judges: 2 and 5, the two loops.
const loop_modes = [2, 5]

/// The walk mode check 4 judges: 1, back and forth.
const trip_mode = 1

/// The biggest gap between where the old walk had the unit and where the new walk puts it that
/// check 1 passes, in units. This tool's own guess: the client's own drawing is smooth, and a
/// whole step of a unit is far more than this.
const allowed_gap = 0.5

/// The milliseconds the old walk is shifted by, one way and the other, before the gap is taken:
/// the smallest of the three gaps (shifted back, not shifted, shifted forward) counts. This tool's
/// own guess: the server's Time is a whole number of milliseconds of its clock, but its time offset
/// is rounded to one (`creature_route_phase.time_offset` rounds the elapsed time within a period,
/// and rounds a one-way route's pass up), so two walks of one route can stand a millisecond apart
/// without the client showing a jump.
const shift_ms = 1

/// A 32-bit time: the client's Time and time offset count milliseconds modulo this.
const time_wrap = 4_294_967_296

/// The distance forward from a Time to a later one (modulo the 32-bit wrap) from which the later one
/// is taken as running backwards: half of the wrap. A later Time that is up to half the wrap behind
/// the earlier one is a distance of half the wrap or more.
const backwards_from = 2_147_483_648

/// The two tables' rows a walk is rebuilt from, of the splines the bot names.
pub opaque type Routes {
  Routes(splines: Dict(Int, Spline2), nodes: Dict(Int, List(Spline2Node)))
}

/// Whether the two kind 5s of a pair had another 0x0638 of the unit between them.
pub type Pair {
  Entry
  Return
}

/// Why a kind 5, or a pair of them, was not judged.
pub type Unjudged {
  /// The later Time is behind the earlier one by up to half the 32-bit wrap (1 ms earlier is
  /// behind by 1 ms), so it is not read as a long wait forward.
  Backwards
  /// The kind 5's start position is not 0, which the client's timing (`movement_command.kind_5.timing`)
  /// does not give a place for.
  StartNotZero
  /// No Time command comes before the kind 5 in its 0x0638.
  NoTime
  /// No route is built from the kind 5.
  NoRoute
}

/// Why no route is built from a kind 5.
pub type Unbuilt {
  /// The routes hold no Spline2 row or no node of this spline.
  NotHeld(spline_id: Int)
  /// A speed or an offset that is not a finite number.
  NotANumber
  /// The route code refuses the spline, the mode, the speed or the offset.
  Refused(refusal: creature_route.Refusal)
}

/// The biggest gap of the pairs judged, and the kind of pair that had it.
pub type Biggest {
  Biggest(gap: Float, pair: Pair)
}

/// The biggest step between two places of a scan, and the route's own time of the place it began at.
pub type Step {
  Step(size: Float, from_ms: Int)
}

/// What a scan of one period of a walk found: the biggest step between two places `step_ms` apart, and the
/// retrace gap, the biggest distance between a place and its mirror about the middle of the scan.
pub type Scan {
  Scan(step_ms: Int, step: Step, retrace_gap: Float)
}

/// What the watch has read and judged. `kind_5s` counts the kind 5s of units held as the
/// Explosives Expert; `elsewhere` counts the kind 5s of units held as another creature or not in
/// the bot's book, which are not read further.
pub type Summary {
  Summary(
    kind_5s: Int,
    entry_pairs: Int,
    return_pairs: Int,
    biggest: Option(Biggest),
    elsewhere: Int,
    not_judged: Dict(Unjudged, Int),
  )
}

/// A unit's last walk: the Time and the time offset of its kind 5, the route that kind 5 makes,
/// and whether another 0x0638 of the unit without a kind 5 came after it.
type Walk {
  Walk(time: Int, offset: Int, route: Route, interrupted: Bool)
}

/// The kind 5s that make one route: the spline, the walk mode, the speed's bits and the offset's bits.
type LapKey =
  #(Int, Int, Int, #(Int, Int, Int))

/// A route of a kind 5 of a Scrab Striker, scanned once: the spline and mode it came with, its speed, how
/// many kind 5s made it, and what the scan found.
type Lap {
  Lap(spline_id: Int, mode: Int, speed: Float, kind_5s: Int, scan: Scan)
}

/// What the watch has read of the kind 5s of the units held as Creature2 24054 for checks 3 and 4: those
/// read, those no route is built from, those of a mode neither check judges, and the laps scanned.
type Laps {
  Laps(kind_5s: Int, no_route: Int, other_mode: Int, scanned: Dict(LapKey, Lap))
}

/// What the bot has read of the walks of creatures: the summary, the last walk of each unit that holds
/// one (check 1), and the routes the units held as Creature2 24054 walk (checks 3 and 4).
pub opaque type Watch {
  Watch(summary: Summary, walks: Dict(Int, Walk), laps: Laps)
}

/// The routes of the splines `named` hold, from these rows of the Spline2 and Spline2Node tables.
/// The nodes are kept in row order, as `creature_route_book.ordered_nodes` takes them.
pub fn routes_from(
  splines splines: List(Spline2),
  nodes nodes: List(Spline2Node),
  named named: List(Int),
) -> Routes {
  let kept_splines =
    list.filter(splines, fn(row) { list.contains(named, row.id) })
    |> list.map(fn(row) { #(row.id, row) })
    |> dict.from_list
  let kept_nodes =
    list.fold(nodes, dict.new(), fn(held, row) {
      case list.contains(named, row.spline_id) {
        True ->
          dict.upsert(held, row.spline_id, fn(rows) {
            [row, ..option.unwrap(rows, [])]
          })
        False -> held
      }
    })
    |> dict.map_values(fn(_, rows) { list.reverse(rows) })
  Routes(splines: kept_splines, nodes: kept_nodes)
}

/// The routes of the splines `named_splines` lists, read from the Spline2 and Spline2Node files of
/// the client's table folder and no other table.
pub fn routes_read(
  folder folder: String,
) -> Result(Routes, table_store.LoadError) {
  use tables <- result.map(
    table_store.read(
      from: folder,
      entries: [spline2.entry(), spline2_node.entry()],
      requirements: [],
      derivations: [],
    ),
  )
  routes_from(
    splines: spline2.all(tables),
    nodes: spline2_node.all(tables),
    named: named_splines,
  )
}

/// The splines the routes hold nodes of, with the number of nodes each holds, by spline id.
pub fn nodes_held(routes routes: Routes) -> List(#(Int, Int)) {
  dict.to_list(routes.nodes)
  |> list.map(fn(held) { #(held.0, list.length(held.1)) })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The route a kind 5 names: the spline's rows, walked at the speed the kind 5 carries (a 32-bit
/// float) in its walk mode, drawn with the offset it carries (three 16-bit half floats the way
/// the client reads them), as `movement_command.kind_5.timing` and `.fields` give them.
pub fn route_of(
  routes routes: Routes,
  kind_5 kind_5: MovementKind5,
) -> Result(Route, Unbuilt) {
  use #(route, _) <- result.map(built(routes:, kind_5:))
  route
}

/// The route a kind 5 names and the speed it carries.
fn built(
  routes routes: Routes,
  kind_5 kind_5: MovementKind5,
) -> Result(#(Route, Float), Unbuilt) {
  use spline <- result.try(
    dict.get(routes.splines, kind_5.spline_id)
    |> result.replace_error(NotHeld(spline_id: kind_5.spline_id)),
  )
  use rows <- result.try(
    dict.get(routes.nodes, kind_5.spline_id)
    |> result.replace_error(NotHeld(spline_id: kind_5.spline_id)),
  )
  use speed <- result.try(
    float32.bits(number: kind_5.speed)
    |> result.try(float32.value)
    |> result.replace_error(NotANumber),
  )
  use x <- result.try(half(kind_5.offset_x))
  use y <- result.try(half(kind_5.offset_y))
  use z <- result.try(half(kind_5.offset_z))
  creature_route.build(
    curve: spline_kind.kind_of(spline.spline_type),
    nodes: creature_route_book.ordered_nodes(rows:),
    mode_number: kind_5.mode,
    speed:,
    offset: #(x, y, z),
  )
  |> result.map(fn(route) { #(route, speed) })
  |> result.map_error(fn(refusal) { Refused(refusal:) })
}

/// A half float of an offset as the client reads it.
fn half(bits bits: Int) -> Result(Float, Unbuilt) {
  half_float.client_value(bits:) |> result.replace_error(NotANumber)
}

/// A watch that has read nothing.
pub fn new() -> Watch {
  Watch(
    summary: Summary(
      kind_5s: 0,
      entry_pairs: 0,
      return_pairs: 0,
      biggest: None,
      elsewhere: 0,
      not_judged: dict.new(),
    ),
    walks: dict.new(),
    laps: Laps(kind_5s: 0, no_route: 0, other_mode: 0, scanned: dict.new()),
  )
}

/// The kind 5s of a 0x0638's commands in order, each with the last Time before it in the list. Every
/// kind of command is named: a kind added to the message makes this fail to compile, so the check
/// never reads a new kind as nothing by default.
fn kind_5s(
  commands commands: List(RelayedMovement),
) -> List(#(Option(Int), MovementKind5)) {
  let #(_, found) =
    list.fold(commands, #(None, []), fn(state, command) {
      let #(time, found) = state
      case command {
        Time(movement_time.MovementTime(time: later)) -> #(Some(later), found)
        SplineWalk(kind_5) -> #(time, [#(time, kind_5), ..found])
        Platform(_)
        | Position(_)
        | TimedPath(_)
        | Path(_)
        | Velocity(_)
        | VelocityDefault(_)
        | MoveAsked(_)
        | MoveDefault(_)
        | Rotation(_)
        | FaceUnit(_)
        | FacePoint(_)
        | RotationDefault(_)
        | StateFlags(_)
        | StateDefault(_)
        | Mode(_) -> state
      }
    })
  list.reverse(found)
}

/// The watch after the 0x0638 commands of a unit. The bot's book says what the unit is: the
/// kind 5s of the Explosives Expert are read, those of any other unit are only counted, and a
/// 0x0638 with no kind 5 marks the unit's last walk as interrupted, so the pair after it is a
/// return pair.
pub fn took_move(
  watch watch: Watch,
  routes routes: Routes,
  creatures creatures: creature_book.Book,
  unit_id unit_id: Int,
  commands commands: List(RelayedMovement),
) -> Watch {
  case kind_5s(commands:) {
    [] -> interrupted(watch:, unit_id:)
    walked ->
      list.fold(walked, watch, fn(watch, one) {
        case creature_book.creature_of(book: creatures, unit_id:) {
          Ok(creature_id) if creature_id == explosives_expert ->
            took_walk(watch:, routes:, unit_id:, time: one.0, kind_5: one.1)
          Ok(creature_id) if creature_id == scrab_striker ->
            took_lap(watch: elsewhere(watch:), routes:, kind_5: one.1)
          Ok(_) | Error(Nil) -> elsewhere(watch:)
        }
      })
  }
}

/// The watch, counting a kind 5 of a unit that is not the Explosives Expert (check 1 reads no more of it).
fn elsewhere(watch watch: Watch) -> Watch {
  Watch(
    ..watch,
    summary: Summary(..watch.summary, elsewhere: watch.summary.elsewhere + 1),
  )
}

/// The watch with the unit's last walk marked as followed by a 0x0638 with no kind 5.
fn interrupted(watch watch: Watch, unit_id unit_id: Int) -> Watch {
  case dict.get(watch.walks, unit_id) {
    Ok(last) ->
      Watch(
        ..watch,
        walks: dict.insert(
          watch.walks,
          unit_id,
          Walk(..last, interrupted: True),
        ),
      )
    Error(Nil) -> watch
  }
}

/// The watch after a kind 5 of the Explosives Expert: a kind 5 that cannot be read as a walk is
/// counted as not judged and the unit holds no walk, so the next is compared with nothing; one
/// that can is compared with the unit's last walk, if it holds one, and is the unit's last walk.
fn took_walk(
  watch watch: Watch,
  routes routes: Routes,
  unit_id unit_id: Int,
  time time: Option(Int),
  kind_5 kind_5: MovementKind5,
) -> Watch {
  let summary = Summary(..watch.summary, kind_5s: watch.summary.kind_5s + 1)
  case walk_of(routes:, time:, kind_5:) {
    Error(why) ->
      Watch(
        ..watch,
        summary: not_judged(summary:, why:),
        walks: dict.delete(watch.walks, unit_id),
      )
    Ok(walk) -> {
      let summary = case dict.get(watch.walks, unit_id) {
        Ok(last) -> compared(summary:, last:, walk:)
        Error(Nil) -> summary
      }
      Watch(..watch, summary:, walks: dict.insert(watch.walks, unit_id, walk))
    }
  }
}

/// The walk a kind 5 with this Time makes, or why it is not one: its start position must be 0
/// (either sign) and a Time and a route must exist.
fn walk_of(
  routes routes: Routes,
  time time: Option(Int),
  kind_5 kind_5: MovementKind5,
) -> Result(Walk, Unjudged) {
  use time <- result.try(option.to_result(time, NoTime))
  use <- bool.guard(
    when: int.bitwise_and(kind_5.start_position, 0x7FFFFFFF) != 0,
    return: Error(StartNotZero),
  )
  use route <- result.map(
    route_of(routes:, kind_5:) |> result.replace_error(NoRoute),
  )
  Walk(time:, offset: kind_5.time_offset, route:, interrupted: False)
}

/// The summary with one more of this kind not judged.
fn not_judged(summary summary: Summary, why why: Unjudged) -> Summary {
  Summary(
    ..summary,
    not_judged: dict.upsert(summary.not_judged, why, fn(held) {
      option.unwrap(held, 0) + 1
    }),
  )
}

/// The summary after the new walk is compared with the unit's last one at the new walk's Time.
fn compared(
  summary summary: Summary,
  last last: Walk,
  walk walk: Walk,
) -> Summary {
  let since = wrapped(walk.time - last.time)
  use <- bool.guard(
    when: since >= backwards_from,
    return: not_judged(summary:, why: Backwards),
  )
  let gap = gap_between(last:, walk:, since:)
  let pair = case last.interrupted {
    True -> Return
    False -> Entry
  }
  let counted = case pair {
    Entry -> Summary(..summary, entry_pairs: summary.entry_pairs + 1)
    Return -> Summary(..summary, return_pairs: summary.return_pairs + 1)
  }
  Summary(..counted, biggest: bigger(held: summary.biggest, gap:, pair:))
}

/// The biggest gap after another: the first one found stays when two are equal.
fn bigger(
  held held: Option(Biggest),
  gap gap: Float,
  pair pair: Pair,
) -> Option(Biggest) {
  case held {
    Some(Biggest(gap: before, ..)) if before >=. gap -> held
    Some(_) | None -> Some(Biggest(gap:, pair:))
  }
}

/// The gap in units between where the last walk has the unit `since` ms after its Time, and where
/// the new walk puts it at its own Time (its time offset): the smallest over the shifts of the
/// last walk.
fn gap_between(last last: Walk, walk walk: Walk, since since: Int) -> Float {
  let there =
    creature_route.drawn_at(route: walk.route, elapsed_ms: wrapped(walk.offset))
  let gap_after = fn(shift) {
    let was =
      creature_route.drawn_at(
        route: last.route,
        elapsed_ms: wrapped(since + last.offset + shift),
      )
    creature_route.distance(was, there)
  }
  float.min(gap_after(0), float.min(gap_after(-shift_ms), gap_after(shift_ms)))
}

/// A millisecond count as the client's 32-bit counter holds it.
fn wrapped(ms ms: Int) -> Int {
  int.bitwise_and(ms, time_wrap - 1)
}

/// The watch after a kind 5 of a unit held as Creature2 24054. A kind 5 that makes no route is counted as
/// not judged, so is one of a mode neither check judges, and any other has its route scanned, once for each
/// distinct route (the spline, the mode, the speed and the offset it carries).
fn took_lap(
  watch watch: Watch,
  routes routes: Routes,
  kind_5 kind_5: MovementKind5,
) -> Watch {
  let laps = Laps(..watch.laps, kind_5s: watch.laps.kind_5s + 1)
  let laps = case built(routes:, kind_5:) {
    Error(NotHeld(..)) | Error(NotANumber) | Error(Refused(..)) ->
      Laps(..laps, no_route: laps.no_route + 1)
    Ok(#(route, speed)) -> {
      let key = #(
        kind_5.spline_id,
        kind_5.mode,
        kind_5.speed,
        #(kind_5.offset_x, kind_5.offset_y, kind_5.offset_z),
      )
      case dict.get(laps.scanned, key), period_scan(route:, mode: kind_5.mode) {
        Ok(lap), _ ->
          Laps(
            ..laps,
            scanned: dict.insert(
              laps.scanned,
              key,
              Lap(..lap, kind_5s: lap.kind_5s + 1),
            ),
          )
        Error(Nil), Ok(scan) ->
          Laps(
            ..laps,
            scanned: dict.insert(
              laps.scanned,
              key,
              Lap(
                spline_id: kind_5.spline_id,
                mode: kind_5.mode,
                speed:,
                kind_5s: 1,
                scan:,
              ),
            ),
          )
        Error(Nil), Error(Nil) -> Laps(..laps, other_mode: laps.other_mode + 1)
      }
    }
  }
  Watch(..watch, laps:)
}

/// The scan of one period of a route in a mode check 3 or check 4 judges, or `Error` for another mode (or a
/// route with no period). The scan runs from the route's own time 0 so that a back-and-forth route's middle is
/// its far turn; a loop's takes one step more, so the step over the lap's end is taken.
fn period_scan(route route: Route, mode mode: Int) -> Result(Scan, Nil) {
  let is_loop = list.contains(loop_modes, mode)
  use <- bool.guard(when: !is_loop && mode != trip_mode, return: Error(Nil))
  use period <- result.map(
    creature_route.period_ms(route:) |> option.to_result(Nil),
  )
  scan(
    place_at: fn(elapsed_ms) { creature_route.drawn_at(route:, elapsed_ms:) },
    from_ms: 0,
    until_ms: float.round(period)
      + case is_loop {
      True -> scan_step_ms
      False -> 0
    },
    step_ms: scan_step_ms,
  )
}

/// What a walk's places show from `from_ms` to `until_ms` (to the first whole step at or after it), taken
/// every `step_ms` (at least 1): the biggest step between two places in a row, and the retrace gap, the
/// biggest distance between a place at or before the middle of the scan and the place the same time after the
/// middle (its mirror). The places are `place_at`'s, so a route, or any other walk, is scanned the same way.
pub fn scan(
  place_at place_at: fn(Int) -> Vector,
  from_ms from_ms: Int,
  until_ms until_ms: Int,
  step_ms step_ms: Int,
) -> Scan {
  let step_ms = int.max(step_ms, 1)
  let steps = { int.max(until_ms - from_ms, 0) + step_ms - 1 } / step_ms
  // From the last step down to the first, so that each place is put in front of the later ones.
  let places =
    int.range(from: steps, to: -1, with: [], run: fn(places, index) {
      let ms = from_ms + index * step_ms
      [#(ms, place_at(ms)), ..places]
    })
  let step =
    list.window_by_2(places)
    |> list.fold(Step(size: 0.0, from_ms:), fn(biggest, pair) {
      let #(#(ms, here), #(_, there)) = pair
      let size = creature_route.distance(here, there)
      case size >. biggest.size {
        True -> Step(size:, from_ms: ms)
        False -> biggest
      }
    })
  let retrace_gap =
    list.fold(places, 0.0, fn(biggest, sample) {
      let #(ms, here) = sample
      case 2 * ms <= from_ms + until_ms {
        True ->
          float.max(
            biggest,
            creature_route.distance(here, place_at(from_ms + until_ms - ms)),
          )
        False -> biggest
      }
    })
  Scan(step_ms:, step:, retrace_gap:)
}

/// The most a step of `step_ms` of a walk at `speed` may be before check 3 or check 4 says it jumps: what
/// the unit travels in it, plus the margin.
fn step_limit(speed speed: Float, step_ms step_ms: Int) -> Float {
  speed *. int.to_float(step_ms) /. 1000.0 +. jump_margin
}

/// How far under check 3's limit the biggest step of a scan of a walk at `speed` is; a negative number is over it.
fn lap_margin(scan scan: Scan, speed speed: Float) -> Float {
  step_limit(speed:, step_ms: scan.step_ms) -. scan.step.size
}

/// How far under check 4's limits a scan is: the least of the step's margin and the retrace gap's.
fn trip_margin(scan scan: Scan, speed speed: Float) -> Float {
  float.min(lap_margin(scan:, speed:), allowed_retrace -. scan.retrace_gap)
}

/// PASS for a margin of 0 or more, FAIL for one under 0.
fn judged(margin margin: Float) -> Verdict {
  use <- bool.guard(when: margin <. 0.0, return: Fail)
  Pass
}

/// What check 3 says of one scan of a walk at `speed`: a biggest step over the speed's travel in a step
/// plus 0.5 units is a FAIL, any other a PASS.
pub fn lap_judged(scan scan: Scan, speed speed: Float) -> Verdict {
  judged(margin: lap_margin(scan:, speed:))
}

/// What check 4 says of one scan of a walk at `speed`: a biggest step over the speed's travel in a step plus
/// 0.5 units, or a retrace gap over 0.5, is a FAIL, any other a PASS.
pub fn trip_judged(scan scan: Scan, speed speed: Float) -> Verdict {
  judged(margin: trip_margin(scan:, speed:))
}

/// The routes scanned in these modes with how far under their limits each is, the closest to a limit first.
fn closest_first(
  watch watch: Watch,
  modes modes: List(Int),
  margin margin: fn(Scan, Float) -> Float,
) -> List(#(Lap, Float)) {
  dict.values(watch.laps.scanned)
  |> list.filter(fn(lap) { list.contains(modes, lap.mode) })
  |> list.map(fn(lap) { #(lap, margin(lap.scan, lap.speed)) })
  |> list.sort(fn(first, second) {
    float.compare(first.1, second.1)
    |> order.break_tie(int.compare(first.0.spline_id, second.0.spline_id))
    |> order.break_tie(int.compare(first.0.mode, second.0.mode))
    |> order.break_tie(float.compare(first.0.speed, second.0.speed))
  })
}

/// The verdict of a check from its routes, the closest to a limit first: none is NOT SEEN, the closest
/// over its limit is a FAIL, any other a PASS.
fn closest_verdict(closest closest: List(#(Lap, Float))) -> Verdict {
  case closest {
    [] -> NotSeen
    [#(_, margin), ..] -> judged(margin:)
  }
}

/// What check 3 says: no loop route scanned is NOT SEEN, one with a step over its limit is a FAIL, any other
/// a PASS.
pub fn lap_verdict(watch watch: Watch) -> Verdict {
  closest_verdict(closest: closest_first(
    watch:,
    modes: loop_modes,
    margin: lap_margin,
  ))
}

/// What check 4 says: no back-and-forth route scanned is NOT SEEN, one with a step or a retrace gap over its
/// limit is a FAIL, any other a PASS.
pub fn trip_verdict(watch watch: Watch) -> Verdict {
  closest_verdict(closest: closest_first(
    watch:,
    modes: [trip_mode],
    margin: trip_margin,
  ))
}

/// The watch with the unit's last walk dropped: a unit id the bot is told is removed starts anew,
/// as the client creates a new unit for it.
pub fn removed(watch watch: Watch, unit_id unit_id: Int) -> Watch {
  Watch(..watch, walks: dict.delete(watch.walks, unit_id))
}

/// What the watch has read and judged.
pub fn summary(watch watch: Watch) -> Summary {
  watch.summary
}

/// What check 1 says: no pair judged is NOT SEEN, a biggest gap over the allowed 0.5 units is a
/// FAIL, any other a PASS.
pub fn verdict(watch watch: Watch) -> Verdict {
  case watch.summary.biggest {
    None -> NotSeen
    Some(Biggest(gap:, ..)) ->
      case gap >. allowed_gap {
        True -> Fail
        False -> Pass
      }
  }
}

/// How the check names itself in its line.
const title = "check 1 (a creature's new walk starts where its old one stood)"

/// The line a person reads for check 1: this project's own wording (a marked guess), the verdict,
/// the pairs counted apart, the biggest gap and what was not judged. A check that saw no case says
/// so and never passes.
pub fn line(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
) -> String {
  let summary = watch.summary
  let sentence = case summary.biggest {
    None ->
      unseen_sentence(
        creatures:,
        creature_id: explosives_expert,
        subject: expert_named(),
        judged_nothing: "No pair of kind 5s of "
          <> expert_named()
          <> " was judged",
        kind_5s: summary.kind_5s,
      )
    Some(biggest) ->
      "Compared at the new walk's time: entry pairs "
      <> int.to_string(summary.entry_pairs)
      <> ", return pairs "
      <> int.to_string(summary.return_pairs)
      <> ". The biggest gap was "
      <> units(biggest.gap)
      <> " units ("
      <> pair_name(biggest.pair)
      <> "), "
      <> case verdict(watch:) {
        Fail -> "over"
        Pass | NotSeen -> "within"
      }
      <> " the "
      <> float.to_string(allowed_gap)
      <> " allowed."
  }
  title
  <> ": "
  <> cast_checks.word(verdict: verdict(watch:))
  <> ". "
  <> sentence
  <> not_judged_sentence(summary:)
}

/// The creature check 1 judges, as a line names it.
fn expert_named() -> String {
  "Creature2 " <> int.to_string(explosives_expert) <> " (the Explosives Expert)"
}

/// The creature checks 3 and 4 judge, as a line names them.
fn striker_named() -> String {
  "Creature2 " <> int.to_string(scrab_striker) <> " (the Scrab Striker)"
}

/// What a line says when its check judged nothing: that the bot was never shown the creature (`subject`), or
/// what was not judged of the `kind_5s` read.
fn unseen_sentence(
  creatures creatures: creature_book.Book,
  creature_id creature_id: Int,
  subject subject: String,
  judged_nothing judged_nothing: String,
  kind_5s kind_5s: Int,
) -> String {
  case creature_book.first_sighting(book: creatures, creature_id:) {
    Error(Nil) -> "The bot was never shown " <> subject <> "."
    Ok(_) ->
      judged_nothing <> "; kind 5s read: " <> int.to_string(kind_5s) <> "."
  }
}

/// The units of a gap to two decimals.
fn units(gap gap: Float) -> String {
  float.to_string(float.to_precision(gap, 2))
}

/// How a line names a kind of pair.
fn pair_name(pair pair: Pair) -> String {
  case pair {
    Entry -> "an entry pair"
    Return -> "a return pair"
  }
}

/// What was not judged, as sentences that start with a space, or nothing when all was. A pair that
/// ran backwards is one pair; every other reason counts kind 5s, so each group names its own unit
/// and no count is added to or set beside one of another unit.
fn not_judged_sentence(summary summary: Summary) -> String {
  let counted = fn(why, words) {
    counted_words(
      count: dict.get(summary.not_judged, why) |> result.unwrap(0),
      words:,
    )
  }
  not_judged_group(
    unit: "pairs",
    parts: counted(Backwards, "whose later Time ran backwards"),
  )
  <> not_judged_group(
    unit: "kind 5s",
    parts: list.flatten([
      counted(StartNotZero, "with a start position other than 0"),
      counted(NoTime, "with no Time before it"),
      counted(NoRoute, "with no route built from it"),
      counted_words(
        count: summary.elsewhere,
        words: "of a unit held as another creature or not shown",
      ),
    ]),
  )
}

/// A count and what it counts as one part of a sentence of what was not judged, or none for a count of 0.
fn counted_words(count count: Int, words words: String) -> List(String) {
  case count > 0 {
    True -> [int.to_string(count) <> " " <> words]
    False -> []
  }
}

/// A sentence that starts with a space: what was not judged of a unit, or nothing when no part is given.
fn not_judged_group(unit unit: String, parts parts: List(String)) -> String {
  case parts {
    [] -> ""
    _ -> " Not judged (" <> unit <> "): " <> string.join(parts, ", ") <> "."
  }
}

/// The line a person reads for check 3: this project's own wording (a marked guess), the verdict, how many
/// routes were scanned, the one closest to its limit and what was not judged. A check that scanned no route
/// says so and never passes. A FAIL says that an open data loop jumps as the client draws it.
pub fn lap_line(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
) -> String {
  let closest = closest_first(watch:, modes: loop_modes, margin: lap_margin)
  let verdict = closest_verdict(closest:)
  let sentence = case closest {
    [] -> unseen_laps(watch:, creatures:, nothing: "No loop route of")
    [#(lap, _), ..] ->
      scanned_sentence(
        closest:,
        route: "loop route (mode 2 or 5)",
        period: "one lap and a step",
      )
      <> " The closest to its limit: spline "
      <> int.to_string(lap.spline_id)
      <> " at speed "
      <> float.to_string(lap.speed)
      <> ", a biggest step of "
      <> step_sentence(lap:)
      <> "."
      <> case verdict {
        Fail ->
          " A loop whose first and last nodes are 1 unit or more apart jumps at its lap's end as the client draws it ("
          <> int.to_string(creature_route.jumping_open_loops)
          <> " spawn routes of the world database are such loops), so this FAIL can be the data."
        Pass | NotSeen -> ""
      }
  }
  "check 3 (a loop's next lap begins at its first point with no jump): "
  <> cast_checks.word(verdict:)
  <> ". "
  <> sentence
  <> laps_not_judged_sentence(laps: watch.laps)
}

/// The line a person reads for check 4: this project's own wording (a marked guess), the verdict, how many
/// routes were scanned, the one closest to its limits and what was not judged. A check that scanned no
/// route says so and never passes.
pub fn trip_line(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
) -> String {
  let closest = closest_first(watch:, modes: [trip_mode], margin: trip_margin)
  let verdict = closest_verdict(closest:)
  let sentence = case closest {
    [] -> unseen_laps(watch:, creatures:, nothing: "No back-and-forth route of")
    [#(lap, _), ..] ->
      scanned_sentence(
        closest:,
        route: "back-and-forth route (mode 1)",
        period: "one period (two passes)",
      )
      <> " The closest to its limits: spline "
      <> int.to_string(lap.spline_id)
      <> " at speed "
      <> float.to_string(lap.speed)
      <> ", a biggest step of "
      <> step_sentence(lap:)
      <> ", and a retrace gap of "
      <> units(lap.scan.retrace_gap)
      <> " units, "
      <> within_or_over(size: lap.scan.retrace_gap, limit: allowed_retrace)
      <> " the "
      <> float.to_string(allowed_retrace)
      <> " allowed."
  }
  "check 4 (a back-and-forth walk goes to one end, turns and comes back on the same line with no jump): "
  <> cast_checks.word(verdict:)
  <> ". "
  <> sentence
  <> laps_not_judged_sentence(laps: watch.laps)
}

/// What a line of check 3 or check 4 says when it scanned no route.
fn unseen_laps(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
  nothing nothing: String,
) -> String {
  unseen_sentence(
    creatures:,
    creature_id: scrab_striker,
    subject: striker_named(),
    judged_nothing: nothing <> " " <> striker_named() <> " was scanned",
    kind_5s: watch.laps.kind_5s,
  )
}

/// What was scanned, and how many routes the kind 5s made.
fn scanned_sentence(
  closest closest: List(#(Lap, Float)),
  route route: String,
  period period: String,
) -> String {
  "Each distinct "
  <> route
  <> " of "
  <> striker_named()
  <> " was scanned every "
  <> int.to_string(scan_step_ms)
  <> " ms of the route for "
  <> period
  <> ". Routes scanned: "
  <> int.to_string(list.length(closest))
  <> ", from "
  <> int.to_string(
    list.fold(closest, 0, fn(total, held) { total + { held.0 }.kind_5s }),
  )
  <> " kind 5s."
}

/// The biggest step of a route and where it began, and whether it is within the limit.
fn step_sentence(lap lap: Lap) -> String {
  let step = lap.scan.step
  let limit = step_limit(speed: lap.speed, step_ms: lap.scan.step_ms)
  units(step.size)
  <> " units (from "
  <> int.to_string(step.from_ms)
  <> " ms to "
  <> int.to_string(step.from_ms + lap.scan.step_ms)
  <> " ms of the route), "
  <> within_or_over(size: step.size, limit:)
  <> " the "
  <> units(limit)
  <> " allowed (the speed's travel in a step plus "
  <> float.to_string(jump_margin)
  <> ")"
}

/// "within" for a size not over the limit, "over" for one over it.
fn within_or_over(size size: Float, limit limit: Float) -> String {
  use <- bool.guard(when: size >. limit, return: "over")
  "within"
}

/// What was not judged of the kind 5s of Creature2 24054, as a sentence that starts with a space, or nothing.
fn laps_not_judged_sentence(laps laps: Laps) -> String {
  not_judged_group(
    unit: "kind 5s",
    parts: list.flatten([
      counted_words(count: laps.no_route, words: "with no route built from it"),
      counted_words(
        count: laps.other_mode,
        words: "of a walk mode other than "
          <> string.join(
          list.map([trip_mode, ..loop_modes], int.to_string),
          ", ",
        ),
      ),
    ]),
  )
}

/// The line a person reads for check 10 or the walk half of check 12b.
pub fn pair_line(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
  check check: PairCheck,
) -> String {
  let _ = #(watch, creatures, check)
  ""
}

/// What checks 1, 3 and 4 leave undone.
pub fn gaps() -> List(gap.Entry) {
  let area = "Sitting bot creature walks"
  let splines = string.join(list.map(named_splines, int.to_string), ", ")
  [
    gap.Entry(
      area:,
      missing: "checks 1, 3 and 4 read where the server's own route code draws a creature, not where the client draws it, so a fault the two share is not found by them",
    ),
    gap.Entry(
      area:,
      missing: "check 1 compares two kind 5s of a unit whatever moved the unit between them: it does not measure where a returning creature stands before its new kind 5",
    ),
    gap.Entry(
      area:,
      missing: "check 1 judges Creature2 25828 (the Explosives Expert) only, and the bot builds the routes of splines "
        <> splines
        <> " only, so a kind 5 of another creature is not read for check 1 and one of another spline is counted as not judged; it does not read the client's own turn at the end of a route",
    ),
    gap.Entry(
      area:,
      missing: "check 1 does not judge a kind 5 with no Time before it, a start position other than 0, or a Time that runs backwards, and a pair across a change of world is not told apart from one in a world",
    ),
    gap.Entry(
      area:,
      missing: "checks 3 and 4 judge a unit held as Creature2 24054 (the Scrab Striker) by the walk mode its kind 5 carries (2 or 5 for check 3, 1 for check 4), whatever mode the data names; a kind 5 of another mode is counted as not judged",
    ),
    gap.Entry(
      area:,
      missing: "checks 3 and 4 scan a route every "
        <> int.to_string(scan_step_ms)
        <> " ms of its own time and pass a step up to what the unit travels in one scan step plus "
        <> float.to_string(jump_margin)
        <> " units, and check 4 a retrace gap up to "
        <> float.to_string(allowed_retrace)
        <> " units; a smaller jump is not found, and neither is a creature that stands at a lap's end or at a turn; the retrace gap compares each place with its mirror about the middle of the scan, and the route code draws a back-and-forth walk's return as exactly that mirror, so the gap finds a route drawn another way and cannot fail on a route the server builds from the client's tables",
    ),
    gap.Entry(
      area:,
      missing: "a loop whose first and last nodes are 1 unit or more apart jumps at its lap's end as the client draws it, so check 3 says FAIL for it",
    ),
  ]
}
