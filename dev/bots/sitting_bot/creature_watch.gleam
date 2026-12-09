//// Check 1 of the combat sitting for the sitting bot: a creature's new walk starts where its old one stood.
////
//// ```text
//// 0x0638 commands of a unit ─▶ took_move ─▶ Watch ─▶ verdict, line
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
//// - **Only Creature2 25828.** The bot judges the creature the combat sitting names (the
////   Explosives Expert), and only the route of its spline.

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
import genesis_prime/shared/creature/creature_route.{type Route}
import genesis_prime/shared/creature/creature_route_book
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The Creature2 id check 1 judges: the Explosives Expert of the combat sitting.
pub const explosives_expert = 25_828

/// The creature checks 3 and 4 judge: Creature2 24054, the Scrab Striker.
pub const scrab_striker = 24_054

/// The splines the routes are built of: the Explosives Expert's 7149, then the spawns of the Scrab Striker.
pub const named_splines = [7149, 6705, 6707, 6708, 6706]

/// The milliseconds between two places of a scan.
pub const scan_step_ms = 100

/// The Spline2 id of the Explosives Expert's route, the one spline `routes_read` keeps.
const explosives_expert_spline = 7149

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

/// What the bot has read of the walks of creatures: the summary, and the last walk of each unit
/// that holds one.
pub opaque type Watch {
  Watch(summary: Summary, walks: Dict(Int, Walk))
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

/// The routes of the Explosives Expert's spline, read from the Spline2 and Spline2Node files of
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
    named: [explosives_expert_spline],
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
          Ok(_) | Error(Nil) -> elsewhere(watch:)
        }
      })
  }
}

/// The watch, counting a kind 5 of a unit that is not the Explosives Expert.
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
        summary: not_judged(summary:, why:),
        walks: dict.delete(watch.walks, unit_id),
      )
    Ok(walk) -> {
      let summary = case dict.get(watch.walks, unit_id) {
        Ok(last) -> compared(summary:, last:, walk:)
        Error(Nil) -> summary
      }
      Watch(summary:, walks: dict.insert(watch.walks, unit_id, walk))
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
    None -> unseen_sentence(summary:, creatures:)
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

/// What a line says when no pair was judged.
fn unseen_sentence(
  summary summary: Summary,
  creatures creatures: creature_book.Book,
) -> String {
  let expert = "Creature2 25828 (the Explosives Expert)"
  case
    creature_book.first_sighting(
      book: creatures,
      creature_id: explosives_expert,
    )
  {
    Error(Nil) -> "The bot was never shown " <> expert <> "."
    Ok(_) ->
      "No pair of kind 5s of "
      <> expert
      <> " was judged; kind 5s read: "
      <> int.to_string(summary.kind_5s)
      <> "."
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
    case dict.get(summary.not_judged, why) {
      Ok(count) if count > 0 -> [int.to_string(count) <> " " <> words]
      Ok(_) | Error(Nil) -> []
    }
  }
  let group = fn(unit, parts) {
    case parts {
      [] -> ""
      _ -> " Not judged (" <> unit <> "): " <> string.join(parts, ", ") <> "."
    }
  }
  group("pairs", counted(Backwards, "whose later Time ran backwards"))
  <> group(
    "kind 5s",
    list.flatten([
      counted(StartNotZero, "with a start position other than 0"),
      counted(NoTime, "with no Time before it"),
      counted(NoRoute, "with no route built from it"),
      case summary.elsewhere {
        0 -> []
        count -> [
          int.to_string(count)
          <> " of a unit held as another creature or not shown",
        ]
      },
    ]),
  )
}

/// What check 1 leaves undone.
pub fn gaps() -> List(gap.Entry) {
  let area = "Sitting bot creature walks"
  [
    gap.Entry(
      area:,
      missing: "check 1 reads where the server's own route code draws a creature, not where the client draws it, so a fault the two share is not found by it",
    ),
    gap.Entry(
      area:,
      missing: "check 1 compares two kind 5s of a unit whatever moved the unit between them: it does not measure where a returning creature stands before its new kind 5",
    ),
    gap.Entry(
      area:,
      missing: "check 1 judges Creature2 25828 (the Explosives Expert) only and builds the route of its spline 7149 only, so a kind 5 of another creature is not read and one of another spline is counted as not judged; it does not read the client's own turn at the end of a route",
    ),
    gap.Entry(
      area:,
      missing: "check 1 does not judge a kind 5 with no Time before it, a start position other than 0, or a Time that runs backwards, and a pair across a change of world is not told apart from one in a world",
    ),
  ]
}

/// The biggest step between two places of a scan, and the route's own time of the place it began at.
pub type Step {
  Step(size: Float, from_ms: Int)
}

/// What a scan of a walk found: the biggest step between two places `step_ms` apart, and the retrace gap.
pub type Scan {
  Scan(step_ms: Int, step: Step, retrace_gap: Float)
}

/// What a walk's places show from `from_ms` to `until_ms`, taken every `step_ms`.
pub fn scan(
  place_at _place_at: fn(Int) -> creature_route.Vector,
  from_ms from_ms: Int,
  until_ms _until_ms: Int,
  step_ms step_ms: Int,
) -> Scan {
  Scan(step_ms:, step: Step(size: 0.0, from_ms:), retrace_gap: 0.0)
}

/// What check 3 says of one scan of a walk at `speed`.
pub fn lap_judged(scan _scan: Scan, speed _speed: Float) -> Verdict {
  NotSeen
}

/// What check 4 says of one scan of a walk at `speed`.
pub fn trip_judged(scan _scan: Scan, speed _speed: Float) -> Verdict {
  NotSeen
}

/// What check 3 says of the watch.
pub fn lap_verdict(watch _watch: Watch) -> Verdict {
  NotSeen
}

/// What check 4 says of the watch.
pub fn trip_verdict(watch _watch: Watch) -> Verdict {
  NotSeen
}

/// The line of check 3.
pub fn lap_line(
  watch _watch: Watch,
  creatures _creatures: creature_book.Book,
) -> String {
  ""
}

/// The line of check 4.
pub fn trip_line(
  watch _watch: Watch,
  creatures _creatures: creature_book.Book,
) -> String {
  ""
}
