//// Checks 1, 3, 4, 10 and 12b of the combat sitting for the sitting bot: a creature's new walk starts where its old
//// one stood (check 1), a loop's next lap begins at its first point with no jump (check 3), a back-and-forth walk
//// goes to one end, turns and comes back on the same line with no jump (check 4), a hound walks beside its
//// houndmaster along the same path (check 10) and two creatures on one loop walk the lap and keep their gap (the
//// walk half of check 12b).
////
//// ```text
//// 0x0638 commands of a unit ─▶ took_move ─▶ Watch ─▶ verdict, line                          (check 1)
////                                  │                 route_line                              (checks 3 and 4)
////                                  │                 pair_line                               (checks 10 and 12b)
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
////   unit makes is built and scanned once (`route_scanned`, then `walk_scan.scan`): the route's place every 100
////   ms from its own elapsed time 0 over one period (a loop's one pass and one step more, so the step over the
////   lap's end is taken; a back-and-forth route's two passes). Check 3 passes when no step is over the speed's
////   travel in a step plus 0.5 units. Check 4 passes when that holds and the retrace gap is within 0.5 units:
////   the mirror of the outward pass against the return pass about the far turn (a mode 1 route is a triangle
////   wave in raw position, so the place after the turn is the place before it, as far from it in time). The
////   scan starts at the route's own time 0, not at the walk's Time, so that the mirror is about the turn. A
////   loop is scanned for its steps only: check 3 never reads a retrace gap.
//// - **Checks 10 and 12b judge two creatures each**, the hound 25676 with its houndmaster 25677 and the
////   Bruiser 11945 with the crash survivor 51912. A unit held as one of them keeps its last kind 5 as its
////   walker, and a line pairs the walkers of the two creatures that share a spline and a walk mode. The pair is
////   read at equal server times from the later of the two Times, every 100 ms over one period of the route
////   (`walk_scan.pair_gap`): it passes when the smallest and the biggest gap are within 0.5 units of the gap the
////   check expects (the distance of the offsets on the ground, since a route's drawing keeps its height) and each
////   walker's own steps are within the limit of check 3. A walker's route is scanned for its steps only, even in
////   mode 1: no pair check reads a retrace gap.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/creature_book
import bots/sitting_bot/walk_scan
import genesis_prime/data/gap
import genesis_prime/data/kind/spline_kind
import genesis_prime/data/message/float32
import genesis_prime/data/message/half_float
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/movement_time
import genesis_prime/data/message/relayed_movement.{
  type RelayedMovement, FacePoint, FaceUnit, Mode, MoveAsked, MoveDefault, Path,
  Platform, Position, Rotation, Spin, RotationDefault, SplineWalk, StateDefault,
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

/// The Creature2 ids of a pair check's two creatures.
fn pair_ids(check check: PairCheck) -> #(Int, Int) {
  case check {
    HoundBesideMaster -> #(hound, houndmaster)
    BruiserWithSurvivor -> #(bruiser, crash_survivor)
  }
}

/// The Creature2 ids whose units a pair check reads: the two creatures of each check.
fn pair_creatures() -> List(Int) {
  list.flat_map([HoundBesideMaster, BruiserWithSurvivor], fn(check) {
    let ids = pair_ids(check:)
    [ids.0, ids.1]
  })
}

/// The spline check 12b admits: the loop of the Bruiser and the crash survivor.
const survivor_spline = 2810

/// The offset the hound of check 10 is drawn with, in units: the offset of the hounds of the play database's spawns
/// 58746 to 58753, which the issue names as its evidence, as the kind 5 carries it in the half floats 0x4000, 0 and
/// 0x4400. Its master has none.
const hound_offset = #(2.0, 0.0, 4.0)

/// No offset.
const no_offset = #(0.0, 0.0, 0.0)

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

/// What the watch has read and judged. `kind_5s` counts the kind 5s of units held as the
/// Explosives Expert; `elsewhere` counts the kind 5s of units held as another creature or not in
/// the bot's book, which are not read further for check 1.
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
type RouteKey =
  #(Int, Int, Int, #(Int, Int, Int))

/// What one scan of a route is: the route's kind 5s and how the scan reads it (`Error` for a walk mode no check
/// scans). A route read for its steps only and the same route read for its retrace gap too are two scans.
type ScanKey =
  #(RouteKey, Result(walk_scan.Reading, Nil))

/// A distinct route, built and scanned once: the route, the speed its kind 5 carries, its period in whole
/// milliseconds and what the scan of that period found.
type Scanned {
  Scanned(route: Route, speed: Float, period_ms: Int, scan: walk_scan.Scan)
}

/// Why a kind 5 has no scanned route.
type NotScanned {
  /// No route is built from the kind 5.
  NoRouteBuilt
  /// A route is built but its walk mode is one no check scans.
  ModeNotScanned
}

/// What the watch has read of the kind 5s of the units held as one creature a walk check judges: those read, why
/// some were refused, and the kind 5s whose route was built, counted by walk mode.
type Tally {
  Tally(kind_5s: Int, refused: Dict(Unjudged, Int), built_modes: Dict(Int, Int))
}

/// A unit held as a creature of a pair check, at its last kind 5: where it walks, the Time and the time offset
/// of that kind 5 and the scanned route it makes.
type Walker {
  Walker(
    creature_id: Int,
    spline_id: Int,
    mode: Int,
    time: Int,
    time_offset: Int,
    scanned: Scanned,
  )
}

/// What the bot has read of the walks of creatures: the summary and the last walk of each unit that holds one
/// (check 1), each distinct route scanned and how many kind 5s of units held as Creature2 24054 made each (checks
/// 3 and 4), the last kind 5 of each unit held as a creature of a pair check (checks 10 and 12b) and what was read of
/// each creature's kind 5s.
pub opaque type Watch {
  Watch(
    summary: Summary,
    walks: Dict(Int, Walk),
    routes_scanned: Dict(ScanKey, Scanned),
    striker_routes: Dict(RouteKey, Lap),
    walkers: Dict(Int, Walker),
    tallies: Dict(Int, Tally),
  )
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
    routes_scanned: dict.new(),
    striker_routes: dict.new(),
    walkers: dict.new(),
    tallies: dict.new(),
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
        | Spin(_)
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

/// The watch after the 0x0638 commands of a unit. The bot's book says what the unit is: the kind 5s of the
/// Explosives Expert are read for check 1, those of a Scrab Striker for checks 3 and 4, those of a creature of a
/// pair check for check 10 or check 12b, and those of any other unit are only counted. A 0x0638 with no kind 5
/// marks the unit's last walk as interrupted, so the pair after it is a return pair.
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
            took_striker(watch: elsewhere(watch:), routes:, kind_5: one.1)
          Ok(creature_id) ->
            took_paired(
              watch: elsewhere(watch:),
              routes:,
              creature_id:,
              unit_id:,
              time: one.0,
              kind_5: one.1,
            )
          Error(Nil) -> elsewhere(watch:)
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

/// The Time of a kind 5 whose place the client's timing gives, or why it gives none: a Time must come before the
/// kind 5 and its start position must be 0 (either sign).
fn timed(
  time time: Option(Int),
  kind_5 kind_5: MovementKind5,
) -> Result(Int, Unjudged) {
  use time <- result.try(option.to_result(time, NoTime))
  use <- bool.guard(
    when: int.bitwise_and(kind_5.start_position, 0x7FFFFFFF) != 0,
    return: Error(StartNotZero),
  )
  Ok(time)
}

/// The walk a kind 5 with this Time makes, or why it is not one: its Time and start position must give a place
/// and a route must exist.
fn walk_of(
  routes routes: Routes,
  time time: Option(Int),
  kind_5 kind_5: MovementKind5,
) -> Result(Walk, Unjudged) {
  use time <- result.try(timed(time:, kind_5:))
  use route <- result.map(
    route_of(routes:, kind_5:) |> result.replace_error(NoRoute),
  )
  Walk(time:, offset: kind_5.time_offset, route:, interrupted: False)
}

/// The counts with one more under this key.
fn count_up(counts counts: Dict(key, Int), key key: key) -> Dict(key, Int) {
  dict.upsert(counts, key, fn(held) { option.unwrap(held, 0) + 1 })
}

/// The summary with one more of this kind not judged.
fn not_judged(summary summary: Summary, why why: Unjudged) -> Summary {
  Summary(..summary, not_judged: count_up(counts: summary.not_judged, key: why))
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

/// A key of the route a kind 5 makes: the spline, the mode, the speed and the offset it carries.
fn route_key(kind_5 kind_5: MovementKind5) -> RouteKey {
  #(
    kind_5.spline_id,
    kind_5.mode,
    kind_5.speed,
    #(kind_5.offset_x, kind_5.offset_y, kind_5.offset_z),
  )
}

/// How a creature's route in a walk mode is scanned: a loop (mode 2 or 5) for its steps; a back-and-forth route
/// (mode 1) for its steps and its retrace gap when the creature is the Scrab Striker (check 4 reads the retrace
/// gap) and for its steps only when it is a creature of a pair check; no other mode is scanned.
fn reading_of(
  creature_id creature_id: Int,
  mode mode: Int,
) -> Result(walk_scan.Reading, Nil) {
  use <- bool.guard(
    when: list.contains(loop_modes, mode),
    return: Ok(walk_scan.Steps),
  )
  use <- bool.guard(when: mode != trip_mode, return: Error(Nil))
  case creature_id == scrab_striker {
    True -> Ok(walk_scan.StepsAndRetrace)
    False -> Ok(walk_scan.Steps)
  }
}

/// The period of a route walked in `mode`, in whole milliseconds, with the scan of it read as `reading` says, or
/// `Error` for a route with no period. The scan runs from the route's own time 0 so that a back-and-forth route's
/// middle is its far turn; a loop's takes one step more, so the step over the lap's end is taken.
fn route_scan(
  route route: Route,
  mode mode: Int,
  reading reading: walk_scan.Reading,
) -> Result(#(Int, walk_scan.Scan), Nil) {
  use period <- result.map(
    creature_route.period_ms(route:) |> option.to_result(Nil),
  )
  let period_ms = float.round(period)
  let scan =
    walk_scan.scan(
      place_at: fn(elapsed_ms) { creature_route.drawn_at(route:, elapsed_ms:) },
      from_ms: 0,
      until_ms: case list.contains(loop_modes, mode) {
        True -> period_ms + walk_scan.scan_step_ms
        False -> period_ms
      },
      step_ms: walk_scan.scan_step_ms,
      reading:,
    )
  #(period_ms, scan)
}

/// The route a kind 5 of a unit held as the creature makes with its scan, built and scanned once for each distinct
/// route and reading (the spline, the mode, the speed and the offset it carries, and how the creature's check reads
/// it): a kind 5 of a route the watch holds is given what it holds.
fn route_scanned(
  watch watch: Watch,
  routes routes: Routes,
  creature_id creature_id: Int,
  kind_5 kind_5: MovementKind5,
) -> #(Watch, Result(Scanned, NotScanned)) {
  let reading = reading_of(creature_id:, mode: kind_5.mode)
  let key = #(route_key(kind_5:), reading)
  case dict.get(watch.routes_scanned, key) {
    Ok(scanned) -> #(watch, Ok(scanned))
    Error(Nil) -> {
      let found = {
        use #(route, speed) <- result.try(
          built(routes:, kind_5:) |> result.replace_error(NoRouteBuilt),
        )
        use reading <- result.try(result.replace_error(reading, ModeNotScanned))
        route_scan(route:, mode: kind_5.mode, reading:)
        |> result.map(fn(scanned) {
          Scanned(route:, speed:, period_ms: scanned.0, scan: scanned.1)
        })
        |> result.replace_error(ModeNotScanned)
      }
      case found {
        Ok(scanned) -> #(
          Watch(
            ..watch,
            routes_scanned: dict.insert(watch.routes_scanned, key, scanned),
          ),
          found,
        )
        Error(NoRouteBuilt) | Error(ModeNotScanned) -> #(watch, found)
      }
    }
  }
}

/// The watch with this change made to the tally of the creature's kind 5s.
fn tallied(
  watch watch: Watch,
  creature_id creature_id: Int,
  change change: fn(Tally) -> Tally,
) -> Watch {
  Watch(
    ..watch,
    tallies: dict.upsert(watch.tallies, creature_id, fn(held) {
      change(option.unwrap(held, no_tally()))
    }),
  )
}

/// What the watch has tallied of the creature's kind 5s.
fn tally_of(watch watch: Watch, creature_id creature_id: Int) -> Tally {
  dict.get(watch.tallies, creature_id) |> result.unwrap(no_tally())
}

/// The tally of a creature none of whose kind 5s was read.
fn no_tally() -> Tally {
  Tally(kind_5s: 0, refused: dict.new(), built_modes: dict.new())
}

/// The watch with one more kind 5 of the creature read.
fn read(watch watch: Watch, creature_id creature_id: Int) -> Watch {
  tallied(watch:, creature_id:, change: fn(tally) {
    Tally(..tally, kind_5s: tally.kind_5s + 1)
  })
}

/// The watch with one more kind 5 of the creature refused for this reason.
fn refused(
  watch watch: Watch,
  creature_id creature_id: Int,
  why why: Unjudged,
) -> Watch {
  tallied(watch:, creature_id:, change: fn(tally) {
    Tally(..tally, refused: count_up(counts: tally.refused, key: why))
  })
}

/// The route a kind 5 of a unit held as the creature makes, with its scan, and the watch that tallies it: a kind
/// 5 that makes no route is a refused one, and any other counts under its walk mode.
fn took_route(
  watch watch: Watch,
  routes routes: Routes,
  creature_id creature_id: Int,
  kind_5 kind_5: MovementKind5,
) -> #(Watch, Result(Scanned, Nil)) {
  let #(watch, found) = route_scanned(watch:, routes:, creature_id:, kind_5:)
  let built_mode = fn(watch) {
    tallied(watch:, creature_id:, change: fn(tally) {
      Tally(
        ..tally,
        built_modes: count_up(counts: tally.built_modes, key: kind_5.mode),
      )
    })
  }
  case found {
    Ok(scanned) -> #(built_mode(watch), Ok(scanned))
    Error(ModeNotScanned) -> #(built_mode(watch), Error(Nil))
    Error(NoRouteBuilt) -> #(
      refused(watch:, creature_id:, why: NoRoute),
      Error(Nil),
    )
  }
}

/// The watch after a kind 5 of a unit held as Creature2 24054: its route is scanned once for each distinct route,
/// and the kind 5 counts for the route it makes.
fn took_striker(
  watch watch: Watch,
  routes routes: Routes,
  kind_5 kind_5: MovementKind5,
) -> Watch {
  case
    took_route(
      watch: read(watch:, creature_id: scrab_striker),
      routes:,
      creature_id: scrab_striker,
      kind_5:,
    )
  {
    #(watch, Ok(scanned)) ->
      Watch(
        ..watch,
        striker_routes: dict.upsert(
          watch.striker_routes,
          route_key(kind_5:),
          fn(held) {
            let kind_5s = option.map(held, fn(lap) { lap.kind_5s })
            Lap(
              spline_id: kind_5.spline_id,
              mode: kind_5.mode,
              kind_5s: option.unwrap(kind_5s, 0) + 1,
              scanned:,
            )
          },
        ),
      )
    #(watch, Error(Nil)) -> watch
  }
}

/// The watch after a kind 5 of a unit held as another creature: one of a creature of a pair check becomes the
/// unit's walker, in place of its last; a kind 5 that gives no walker leaves the unit with none.
fn took_paired(
  watch watch: Watch,
  routes routes: Routes,
  creature_id creature_id: Int,
  unit_id unit_id: Int,
  time time: Option(Int),
  kind_5 kind_5: MovementKind5,
) -> Watch {
  use <- bool.guard(
    when: !list.contains(pair_creatures(), creature_id),
    return: watch,
  )
  let watch =
    Watch(
      ..read(watch:, creature_id:),
      walkers: dict.delete(watch.walkers, unit_id),
    )
  case timed(time:, kind_5:) {
    Error(why) -> refused(watch:, creature_id:, why:)
    Ok(time) ->
      case took_route(watch:, routes:, creature_id:, kind_5:) {
        #(watch, Ok(scanned)) ->
          Watch(
            ..watch,
            walkers: dict.insert(
              watch.walkers,
              unit_id,
              Walker(
                creature_id:,
                spline_id: kind_5.spline_id,
                mode: kind_5.mode,
                time:,
                time_offset: kind_5.time_offset,
                scanned:,
              ),
            ),
          )
        #(watch, Error(Nil)) -> watch
      }
  }
}

/// A distinct route scanned for check 3 or check 4, with how many kind 5s made it.
type Lap {
  Lap(spline_id: Int, mode: Int, kind_5s: Int, scanned: Scanned)
}

/// The routes of the kind 5s of units held as Creature2 24054 in these modes with how far under their limits
/// each is, the closest to a limit first.
fn closest_first(
  watch watch: Watch,
  modes modes: List(Int),
) -> List(#(Lap, Float)) {
  dict.values(watch.striker_routes)
  |> list.filter(fn(lap) { list.contains(modes, lap.mode) })
  |> list.map(fn(lap) {
    #(lap, walk_scan.margin(scan: lap.scanned.scan, speed: lap.scanned.speed))
  })
  |> list.sort(fn(first, second) {
    float.compare(first.1, second.1)
    |> order.break_tie(int.compare(first.0.spline_id, second.0.spline_id))
    |> order.break_tie(int.compare(first.0.mode, second.0.mode))
    |> order.break_tie(float.compare(
      first.0.scanned.speed,
      second.0.scanned.speed,
    ))
  })
}

/// The watch with the unit's last walk and its walker dropped: a unit id the bot is told is removed starts anew,
/// as the client creates a new unit for it.
pub fn removed(watch watch: Watch, unit_id unit_id: Int) -> Watch {
  Watch(
    ..watch,
    walks: dict.delete(watch.walks, unit_id),
    walkers: dict.delete(watch.walkers, unit_id),
  )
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
        subjects: [#(explosives_expert, expert_named())],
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
  report(
    title:,
    verdict: verdict(watch:),
    sentence:,
    not_judged: not_judged_sentence(summary:),
  )
}

/// The creature check 1 judges, as a line names it.
fn expert_named() -> String {
  creature_named(creature_id: explosives_expert, role: "Explosives Expert")
}

/// The creature checks 3 and 4 judge, as a line names them.
fn striker_named() -> String {
  creature_named(creature_id: scrab_striker, role: "Scrab Striker")
}

/// What a line says when its check judged nothing: that the bot was never shown the first of these creatures it has
/// not been shown, or, when it was shown all, what was not judged of the `kind_5s` read.
fn unseen_sentence(
  creatures creatures: creature_book.Book,
  subjects subjects: List(#(Int, String)),
  judged_nothing judged_nothing: String,
  kind_5s kind_5s: Int,
) -> String {
  let never_shown =
    list.find(subjects, fn(subject) {
      creature_book.first_sighting(book: creatures, creature_id: subject.0)
      |> result.is_error
    })
  case never_shown {
    Ok(#(_, subject)) -> "The bot was never shown " <> subject <> "."
    Error(Nil) ->
      judged_nothing <> "; kind 5s read: " <> int.to_string(kind_5s) <> "."
  }
}

/// A check's line: its title, its verdict, what it found and what it did not judge.
fn report(
  title title: String,
  verdict verdict: Verdict,
  sentence sentence: String,
  not_judged not_judged: String,
) -> String {
  title <> ": " <> cast_checks.word(verdict:) <> ". " <> sentence <> not_judged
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
  not_judged_group(
    unit: "pairs",
    parts: counted_words(
      count: dict.get(summary.not_judged, Backwards) |> result.unwrap(0),
      words: "whose later Time ran backwards",
    ),
  )
  <> not_judged_group(
    unit: "kind 5s",
    parts: list.flatten([
      refused_words(refused: summary.not_judged),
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

/// What was refused of kind 5s, by reason, as parts of a sentence of what was not judged.
fn refused_words(refused refused: Dict(Unjudged, Int)) -> List(String) {
  let counted = fn(why, words) {
    counted_words(count: dict.get(refused, why) |> result.unwrap(0), words:)
  }
  list.flatten([
    counted(StartNotZero, "with a start position other than 0"),
    counted(NoTime, "with no Time before it"),
    counted(NoRoute, "with no route built from it"),
  ])
}

/// What was not judged of the kind 5s of the units held as these creatures, as a sentence that starts with a
/// space, or nothing. Besides the kind 5s refused it counts those whose route was built in a walk mode the check
/// does not read: a mode the other check of the pair judges (`other`, the check's number with its modes) is named
/// with that check, and any other mode is named by the modes the checks judge.
fn kind_5s_not_judged(
  watch watch: Watch,
  creature_ids creature_ids: List(Int),
  judged judged: List(Int),
  other other: Option(#(Int, List(Int))),
) -> String {
  let tallies = list.map(creature_ids, tally_of(watch:, creature_id: _))
  let refused =
    list.fold(tallies, dict.new(), fn(counts, tally) {
      dict.combine(counts, tally.refused, int.add)
    })
  let built =
    list.fold(tallies, dict.new(), fn(counts, tally) {
      dict.combine(counts, tally.built_modes, int.add)
    })
  let built_in = fn(modes) {
    list.fold(modes, 0, fn(total, mode) {
      total + { dict.get(built, mode) |> result.unwrap(0) }
    })
  }
  let others = case other {
    Some(#(_, modes)) -> modes
    None -> []
  }
  let accounted = list.append(judged, others) |> list.sort(int.compare)
  let other_modes =
    dict.keys(built)
    |> list.filter(fn(mode) { !list.contains(accounted, mode) })
  not_judged_group(
    unit: "kind 5s",
    parts: list.flatten([
      refused_words(refused:),
      case other {
        Some(#(number, modes)) ->
          counted_words(
            count: built_in(modes),
            words: "of walk mode "
              <> string.join(list.map(modes, int.to_string), " or ")
              <> ", which check "
              <> int.to_string(number)
              <> " judges",
          )
        None -> []
      },
      counted_words(
        count: built_in(other_modes),
        words: "of a walk mode other than "
          <> string.join(list.map(accounted, int.to_string), ", "),
      ),
    ]),
  )
}

/// The two checks that read the routes of the Scrab Strikers.
pub type RouteCheck {
  /// Check 3: a loop's next lap begins at its first point with no jump.
  LoopClosesItsLap
  /// Check 4: a back-and-forth walk goes to one end, turns and comes back on the same line with no jump.
  TripRetracesItsLine
}

/// What one route check says, as words and the modes it reads.
type RouteSpec {
  RouteSpec(
    title: String,
    number: Int,
    modes: List(Int),
    route: String,
    period: String,
    nothing: String,
    fail_note: String,
  )
}

/// The words and the walk modes of a route check.
fn route_spec(check check: RouteCheck) -> RouteSpec {
  case check {
    LoopClosesItsLap ->
      RouteSpec(
        title: "check 3 (a loop's next lap begins at its first point with no jump)",
        number: 3,
        modes: loop_modes,
        route: "loop route (mode 2 or 5)",
        period: "one lap and a step",
        nothing: "No loop route of",
        fail_note: " A loop whose first and last nodes are 1 unit or more apart jumps at its lap's end as the client draws it ("
          <> int.to_string(creature_route.jumping_open_loops)
          <> " spawn routes of the world database are such loops), so this FAIL can be the data.",
      )
    TripRetracesItsLine ->
      RouteSpec(
        title: "check 4 (a back-and-forth walk goes to one end, turns and comes back on the same line with no jump)",
        number: 4,
        modes: [trip_mode],
        route: "back-and-forth route (mode 1)",
        period: "one period (two passes)",
        nothing: "No back-and-forth route of",
        fail_note: "",
      )
  }
}

/// The route check that reads the walk modes this one does not.
fn other_route_check(check check: RouteCheck) -> RouteCheck {
  case check {
    LoopClosesItsLap -> TripRetracesItsLine
    TripRetracesItsLine -> LoopClosesItsLap
  }
}

/// The line a person reads for check 3 or check 4: this project's own wording (a marked guess), the verdict, how
/// many routes were scanned, the one closest to its limits and what was not judged. A check that scanned no route
/// says so and never passes. A FAIL of check 3 says that an open data loop jumps as the client draws it.
pub fn route_line(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
  check check: RouteCheck,
) -> String {
  let spec = route_spec(check:)
  let other = route_spec(check: other_route_check(check:))
  let closest = closest_first(watch:, modes: spec.modes)
  let verdict = case closest {
    [] -> NotSeen
    [#(_, margin), ..] -> walk_scan.verdict(margin:)
  }
  let sentence = case closest {
    [] ->
      unseen_sentence(
        creatures:,
        subjects: [#(scrab_striker, striker_named())],
        judged_nothing: spec.nothing <> " " <> striker_named() <> " was scanned",
        kind_5s: tally_of(watch:, creature_id: scrab_striker).kind_5s,
      )
    [#(lap, _), ..] ->
      "Each distinct "
      <> spec.route
      <> " of "
      <> striker_named()
      <> " was scanned every "
      <> int.to_string(walk_scan.scan_step_ms)
      <> " ms of the route for "
      <> spec.period
      <> ". Routes scanned: "
      <> int.to_string(list.length(closest))
      <> ", from "
      <> int.to_string(
        list.fold(closest, 0, fn(total, held) { total + { held.0 }.kind_5s }),
      )
      <> " kind 5s. The closest to its limit"
      <> case lap.scanned.scan.retrace_gap {
        Some(_) -> "s"
        None -> ""
      }
      <> ": spline "
      <> int.to_string(lap.spline_id)
      <> " at speed "
      <> float.to_string(lap.scanned.speed)
      <> ", a biggest step of "
      <> step_sentence(scan: lap.scanned.scan, speed: lap.scanned.speed)
      <> case lap.scanned.scan.retrace_gap {
        Some(retrace_gap) ->
          ", and a retrace gap of "
          <> units(retrace_gap)
          <> " units, "
          <> within_or_over(size: retrace_gap, limit: walk_scan.allowed_retrace)
          <> " the "
          <> float.to_string(walk_scan.allowed_retrace)
          <> " allowed."
        None -> "."
      }
      <> case verdict {
        Fail -> spec.fail_note
        Pass | NotSeen -> ""
      }
  }
  report(
    title: spec.title,
    verdict:,
    sentence:,
    not_judged: kind_5s_not_judged(
      watch:,
      creature_ids: [scrab_striker],
      judged: spec.modes,
      other: Some(#(other.number, other.modes)),
    ),
  )
}

/// What a pair check reads: how its line names itself, the two creatures with how a line names each, the one spline
/// it admits (any when none) and the offsets its two creatures are drawn with.
type PairSpec {
  PairSpec(
    title: String,
    first: #(Int, String),
    second: #(Int, String),
    spline: Option(Int),
    offsets: #(Vector, Vector),
  )
}

/// The words, the creatures and the expected offsets of a pair check.
fn pair_spec(check check: PairCheck) -> PairSpec {
  let #(first, second) = pair_ids(check:)
  case check {
    HoundBesideMaster ->
      PairSpec(
        title: "check 10 (a hound walks beside its houndmaster along the same path)",
        first: #(first, creature_named(creature_id: first, role: "hound")),
        second: #(
          second,
          creature_named(creature_id: second, role: "houndmaster"),
        ),
        spline: None,
        offsets: #(hound_offset, no_offset),
      )
    BruiserWithSurvivor ->
      PairSpec(
        title: "check 12b (the walk half: two creatures on one loop walk the lap and keep their gap)",
        first: #(first, creature_named(creature_id: first, role: "Bruiser")),
        second: #(
          second,
          creature_named(creature_id: second, role: "crash survivor"),
        ),
        spline: Some(survivor_spline),
        offsets: #(no_offset, no_offset),
      )
  }
}

/// Two walkers, one of each creature of a pair check, on one spline and walk mode (the first's are the pair's).
type Together {
  Together(first: Walker, second: Walker)
}

/// How the walkers of a pair check's two creatures pair up: the pairs, and the walkers that are in none, by why.
type Pairing {
  Pairing(
    judged: List(Together),
    other_spline: Int,
    no_partner: Int,
    doubled: Int,
    beside_doubled: Int,
  )
}

/// The walkers of a pair check's two creatures, paired by spline and walk mode: a pair is exactly one walker of
/// each creature; a spline and mode with none of one creature, or two of one, is no pair.
fn pairing(watch watch: Watch, spec spec: PairSpec) -> Pairing {
  let walkers =
    dict.values(watch.walkers)
    |> list.filter(fn(walker) {
      walker.creature_id == spec.first.0 || walker.creature_id == spec.second.0
    })
  let #(admitted, other_spline) =
    list.partition(walkers, fn(walker) {
      case spec.spline {
        Some(spline_id) -> walker.spline_id == spline_id
        None -> True
      }
    })
  dict.fold(
    list.group(admitted, fn(walker) { #(walker.spline_id, walker.mode) }),
    Pairing(
      judged: [],
      other_spline: list.length(other_spline),
      no_partner: 0,
      doubled: 0,
      beside_doubled: 0,
    ),
    fn(pairing, _key, group) {
      let of_creature = fn(creature_id) {
        list.filter(group, fn(walker) { walker.creature_id == creature_id })
      }
      case of_creature(spec.first.0), of_creature(spec.second.0) {
        [first], [second] ->
          Pairing(..pairing, judged: [
            Together(first:, second:),
            ..pairing.judged
          ])
        [], _ | _, [] ->
          Pairing(
            ..pairing,
            no_partner: pairing.no_partner + list.length(group),
          )
        [_], many | many, [_] ->
          Pairing(
            ..pairing,
            doubled: pairing.doubled + list.length(many),
            beside_doubled: pairing.beside_doubled + 1,
          )
        _, _ ->
          Pairing(..pairing, doubled: pairing.doubled + list.length(group))
      }
    },
  )
}

/// A pair read together: the smallest and biggest gap of the two walkers, the gap the check expects and how far
/// under the pair's limits it is.
type Read {
  Read(together: Together, gap: walk_scan.Gap, expected: Float, margin: Float)
}

/// The pair's gap at equal server times from the later of the two Times, every 100 ms over one period of the first
/// walker's route, against the gap the check expects (the distance of the offsets), and how far under its limits
/// it is: the band round the expected gap and each walker's own steps.
fn read_together(spec spec: PairSpec, together together: Together) -> Read {
  let first = together.first
  let second = together.second
  // A walker is `since` ms into its route at the later Time: the other walker's start is that far before it.
  let apart = wrapped(second.time - first.time)
  let #(since_first, since_second) = case apart >= backwards_from {
    True -> #(0, wrapped(first.time - second.time))
    False -> #(apart, 0)
  }
  let place_of = fn(walker: Walker, since) {
    fn(ms) {
      creature_route.drawn_at(
        route: walker.scanned.route,
        elapsed_ms: wrapped(since + walker.time_offset + ms),
      )
    }
  }
  let gap =
    walk_scan.pair_gap(
      place_a: place_of(first, since_first),
      place_b: place_of(second, since_second),
      from_ms: 0,
      until_ms: first.scanned.period_ms,
      step_ms: walk_scan.scan_step_ms,
    )
  let expected =
    walk_scan.expected_gap(offset_a: spec.offsets.0, offset_b: spec.offsets.1)
  Read(
    together:,
    gap:,
    expected:,
    margin: walk_scan.pair_margin(gap:, expected:, walkers: [
      #(first.scanned.scan, first.scanned.speed),
      #(second.scanned.scan, second.scanned.speed),
    ]),
  )
}

/// The pairs read, the closest to a limit first.
fn closest_pairs(
  spec spec: PairSpec,
  judged judged: List(Together),
) -> List(Read) {
  list.map(judged, read_together(spec:, together: _))
  |> list.sort(fn(first, second) {
    float.compare(first.margin, second.margin)
    |> order.break_tie(int.compare(
      first.together.first.spline_id,
      second.together.first.spline_id,
    ))
    |> order.break_tie(int.compare(
      first.together.first.mode,
      second.together.first.mode,
    ))
  })
}

/// The line a person reads for check 10 or the walk half of check 12b: this project's own wording (a marked guess),
/// the verdict, how many pairs were judged, the one closest to its limits and what was not judged. A check that
/// judged no pair says so and never passes.
pub fn pair_line(
  watch watch: Watch,
  creatures creatures: creature_book.Book,
  check check: PairCheck,
) -> String {
  let spec = pair_spec(check:)
  let pairing = pairing(watch:, spec:)
  let closest = closest_pairs(spec:, judged: pairing.judged)
  let verdict = case closest {
    [] -> NotSeen
    [read, ..] -> walk_scan.verdict(margin: read.margin)
  }
  let creature_ids = [spec.first.0, spec.second.0]
  let other_spline_words = case spec.spline {
    Some(spline_id) -> "on a spline other than " <> int.to_string(spline_id)
    None -> "on another spline"
  }
  let sentence = case closest {
    [] ->
      unseen_sentence(
        creatures:,
        subjects: [spec.first, spec.second],
        judged_nothing: "No pair of "
          <> spec.first.1
          <> " and "
          <> spec.second.1
          <> " was judged",
        kind_5s: list.fold(creature_ids, 0, fn(total, creature_id) {
          total + tally_of(watch:, creature_id:).kind_5s
        }),
      )
    [read, ..] ->
      "Each pair of walkers of "
      <> spec.first.1
      <> " and "
      <> spec.second.1
      <> " on one spline and walk mode was read at equal server times from the later of their Times, every "
      <> int.to_string(walk_scan.scan_step_ms)
      <> " ms over one period of the route. Pairs judged: "
      <> int.to_string(list.length(closest))
      <> ", from "
      <> int.to_string(2 * list.length(closest))
      <> " walks. The closest to its limits: spline "
      <> int.to_string(read.together.first.spline_id)
      <> " (mode "
      <> int.to_string(read.together.first.mode)
      <> "), a gap from "
      <> units(read.gap.smallest)
      <> " to "
      <> units(read.gap.biggest)
      <> " units, against the expected "
      <> units(read.expected)
      <> " and "
      <> within_or_over(
        size: walk_scan.gap_off(gap: read.gap, expected: read.expected),
        limit: walk_scan.allowed_pair_band,
      )
      <> " the "
      <> float.to_string(walk_scan.allowed_pair_band)
      <> " allowed; the biggest step of a walker of the pair, "
      <> {
        let walker = worst_walker(together: read.together)
        step_sentence(scan: walker.scanned.scan, speed: walker.scanned.speed)
      }
      <> "."
  }
  report(
    title: spec.title,
    verdict:,
    sentence:,
    not_judged: kind_5s_not_judged(
      watch:,
      creature_ids:,
      judged: scanned_modes(),
      other: None,
    )
      <> not_judged_group(
      unit: "units",
      parts: list.flatten([
        counted_words(count: pairing.other_spline, words: other_spline_words),
        counted_words(
          count: pairing.no_partner,
          words: "with no partner on its spline and mode",
        ),
        counted_words(
          count: pairing.doubled,
          words: "of a creature that has two units on its spline and mode",
        ),
        counted_words(
          count: pairing.beside_doubled,
          words: "beside a creature that has two units on its spline and mode",
        ),
      ]),
    ),
  )
}

/// The walker of a pair whose biggest step is the closest to its limit, the first when both are as close.
fn worst_walker(together together: Together) -> Walker {
  let margin_of = fn(walker: Walker) {
    walk_scan.step_margin(
      scan: walker.scanned.scan,
      speed: walker.scanned.speed,
    )
  }
  case margin_of(together.second) <. margin_of(together.first) {
    True -> together.second
    False -> together.first
  }
}

/// The biggest step of a scan and where it began, and whether it is within the limit of a walk at `speed`.
fn step_sentence(scan scan: walk_scan.Scan, speed speed: Float) -> String {
  let limit = walk_scan.step_limit(speed:, step_ms: scan.step_ms)
  units(scan.step.size)
  <> " units (from "
  <> int.to_string(scan.step.from_ms)
  <> " ms to "
  <> int.to_string(scan.step.from_ms + scan.step_ms)
  <> " ms of the route), "
  <> within_or_over(size: scan.step.size, limit:)
  <> " the "
  <> units(limit)
  <> " allowed (the speed's travel in a step plus "
  <> float.to_string(walk_scan.jump_margin)
  <> ")"
}

/// "within" for a size not over the limit, "over" for one over it.
fn within_or_over(size size: Float, limit limit: Float) -> String {
  use <- bool.guard(when: size >. limit, return: "over")
  "within"
}

/// The creature as a line names it: its Creature2 id and its role in the sitting.
fn creature_named(creature_id creature_id: Int, role role: String) -> String {
  "Creature2 " <> int.to_string(creature_id) <> " (the " <> role <> ")"
}

/// The walk modes a check scans: 1 (back and forth) and the loops, 2 and 5.
fn scanned_modes() -> List(Int) {
  [trip_mode, ..loop_modes]
}

/// What checks 1, 3, 4, 10 and 12b leave undone.
pub fn gaps() -> List(gap.Entry) {
  let area = "Sitting bot creature walks"
  let splines = string.join(list.map(named_splines, int.to_string), ", ")
  [
    gap.Entry(
      area:,
      missing: "checks 1, 3, 4, 10 and 12b read where the server's own route code draws a creature, not where the client draws it, so a fault the two share is not found by them",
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
      missing: "checks 3 and 4 judge a unit held as Creature2 24054 (the Scrab Striker) by the walk mode its kind 5 carries (2 or 5 for check 3, 1 for check 4), whatever mode the data names; a kind 5 of the other check's mode, or of another mode, is counted as not judged, and its line says which",
    ),
    gap.Entry(
      area:,
      missing: "checks 3, 4, 10 and 12b scan a route every "
        <> int.to_string(walk_scan.scan_step_ms)
        <> " ms of its own time and pass a step up to what the unit travels in one scan step plus "
        <> float.to_string(walk_scan.jump_margin)
        <> " units, and check 4 a retrace gap up to "
        <> float.to_string(walk_scan.allowed_retrace)
        <> " units; a smaller jump is not found, and neither is a creature that stands at a lap's end or at a turn; the retrace gap compares each place with its mirror about the middle of the scan, and the route code draws a back-and-forth walk's return as exactly that mirror, so the gap finds a route drawn another way and cannot fail on a route the server builds from the client's tables",
    ),
    gap.Entry(
      area:,
      missing: "a loop whose first and last nodes are 1 unit or more apart jumps at its lap's end as the client draws it, so check 3 says FAIL for it",
    ),
    gap.Entry(
      area:,
      missing: "checks 10 and 12b read two kind 5s at equal server times from a place the route code draws for each, so they say the server sent the two walkers in step, not that the client draws them in step; a pair is read over one period of the first walker's route, and its gap is passed within "
        <> float.to_string(walk_scan.allowed_pair_band)
        <> " units of the gap the check expects, this tool's own guess",
    ),
    gap.Entry(
      area:,
      missing: "check 10 expects the gap of the offset (2, 0, 4) the play database's spawns 58746 to 58753 give the hound against the houndmaster's none, and check 12b expects a gap of 0 (the issue gives no offset for either creature, so 0 is this tool's own guess)",
    ),
    gap.Entry(
      area:,
      missing: "checks 10 and 12b judge the last kind 5 of each unit held as one of their creatures, paired with one of the other creature on the same spline and walk mode; two units of one creature on a spline and mode are not judged, a later 0x0638 of the unit with no kind 5 is not read, and a pair across a change of world is not told apart from one in a world",
    ),
    gap.Entry(
      area:,
      missing: "check 12b judges the walk of the Bruiser (Creature2 11945) and the crash survivor (Creature2 51912) on spline 2810 only; the half where the Bruiser strikes and returns is not judged, because the bot strikes nothing",
    ),
  ]
}
