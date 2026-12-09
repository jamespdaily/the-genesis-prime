//// What the sitting bot's rule for check 1 of the combat sitting (`bots/sitting_bot/creature_watch`) says of the
//// kind 5s a creature is sent: a creature's new walk starts where its old one stood. Expected values come from these
//// places.
//// - The client's kind 5 (`movement_command.kind_5.timing`): a walk's place at a server time S is the route's place
////   after `(S - Time + time offset)` ms, so the old walk's place at the new walk's Time is
////   `creature_route.drawn_at(old route, T2 - T1 + old offset)`.
//// - Spline2 7149 and its Spline2Node rows 243876 to 243883 (the fixture rows): travelled nodes 243877 and 243882
////   are 96.40 apart and the route between them is 99.63 units long, so a walk at 10 units a second takes 9.96 s,
////   and a restart of the pass is a gap of 96.4.
//// - The marked guesses of the check: the 0.5 units allowed, the plus or minus 1 ms around the new Time, the compare
////   at the new walk's Time, and the kind 5s that are not judged.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/creature_book
import bots/sitting_bot/creature_watch.{
  Backwards, NoRoute, NoTime, NotANumber, NotHeld, StartNotZero,
}
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_kind_5.{MovementKind5}
import genesis_prime/data/message/relayed_movement.{
  type RelayedMovement, SplineWalk,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{OwnEvent, Started}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book.{RouteKey, SpawnRoute}
import genesis_prime/shared/unit/unit_news.{type PeerNews}
import genesis_prime/unit/creature/creature
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/out
import genesis_prime/unit/sight/frames
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import root/unit_take_support
import support/connection_rule_support as support
import support/creature_news_support
import support/fixture_tables
import support/owned_key
import support/place_support
import support/planted_table
import support/route_walk_support as route_support
import support/sitting_walk_support as walks
import tools/owned_test

const unit_id = 7001

/// The Time of the first walk of a row.
const t0 = 1000

/// The 0x0638 commands of a walk of spline 7149 in mode 1 (back and forth) at this Time and time offset.
fn walk(time time: Int, offset offset: Int) -> List(RelayedMovement) {
  walk_in_mode(mode: 1, time:, offset:)
}

fn walk_in_mode(
  mode mode: Int,
  time time: Int,
  offset offset: Int,
) -> List(RelayedMovement) {
  walks.walk(
    time:,
    kind_5: walks.kind_5(spline_id: walks.spline, mode:, time_offset: offset),
  )
}

/// A book that shows the unit as the creature, as the bot's book is after the creature's 0x0262.
fn holding(creature_id creature_id: Int) -> creature_book.Book {
  let #(book, _) =
    creature_book.shown(book: creature_book.new(), unit_id:, creature_id:)
  creature_book.sighted(book:, creature_id:, at_ms: 0)
}

/// The watch after each of the unit's 0x0638 commands in turn.
fn watched(
  routes routes: creature_watch.Routes,
  creatures creatures: creature_book.Book,
  steps steps: List(List(RelayedMovement)),
) -> creature_watch.Watch {
  list.fold(steps, creature_watch.new(), fn(watch, commands) {
    creature_watch.took_move(watch:, routes:, creatures:, unit_id:, commands:)
  })
}

/// The routes the bot holds of the fixture's two splines.
fn both_splines() -> creature_watch.Routes {
  let #(splines, nodes) = walks.fixture_rows()
  creature_watch.routes_from(splines:, nodes:, named: [walks.spline, 22_868])
}

fn biggest_gap(watch watch: creature_watch.Watch) -> Float {
  let assert Some(creature_watch.Biggest(gap:, ..)) =
    creature_watch.summary(watch:).biggest
    as "a pair was judged"
  gap
}

/// The route of spline 7149 a kind 5 in `mode` names.
fn route_in_mode(
  routes routes: creature_watch.Routes,
  mode mode: Int,
) -> creature_route.Route {
  let assert Ok(route) =
    creature_watch.route_of(
      routes:,
      kind_5: walks.kind_5(spline_id: walks.spline, mode:, time_offset: 0),
    )
    as "the fixture's rows make a route"
  route
}

/// The milliseconds of one pass of spline 7149 at 10 units a second, rounded down.
fn pass_ms(routes routes: creature_watch.Routes) -> Int {
  float.truncate(
    creature_route.seconds(route: route_in_mode(routes:, mode: 1)) *. 1000.0,
  )
}

// ---------------------------------------------------------------- A1

type Case {
  Case(
    name: String,
    steps: List(List(RelayedMovement)),
    verdict: Verdict,
    gap: #(Float, Float),
  )
}

fn gap_cases(pass pass: Int) -> List(Case) {
  let loop = fn(time, offset) { walk_in_mode(mode: 2, time:, offset:) }
  let across = 4_294_966_000
  [
    Case(
      name: "five seconds on with the offset five seconds on",
      steps: [walk(t0, 0), walk(t0 + 5000, 5000)],
      verdict: Pass,
      gap: #(0.0, 0.01),
    ),
    Case(
      name: "a whole pass on with the offset a pass",
      steps: [walk(t0, 0), walk(t0 + pass, pass)],
      verdict: Pass,
      gap: #(0.0, 0.01),
    ),
    Case(
      name: "a whole pass on with the offset 0, the old restart",
      steps: [walk(t0, 0), walk(t0 + pass, 0)],
      verdict: Fail,
      gap: #(96.38, 96.42),
    ),
    Case(
      name: "an offset 50 ms behind, 0.49 units",
      steps: [walk(t0, 0), walk(t0 + 5000, 4950)],
      verdict: Pass,
      gap: #(0.45, 0.5),
    ),
    Case(
      name: "an offset 50 ms ahead, 0.49 units",
      steps: [walk(t0, 0), walk(t0 + 5000, 5050)],
      verdict: Pass,
      gap: #(0.45, 0.5),
    ),
    Case(
      name: "an offset 53 ms behind, 0.52 units",
      steps: [walk(t0, 0), walk(t0 + 5000, 4947)],
      verdict: Fail,
      gap: #(0.5, 0.56),
    ),
    Case(
      name: "an offset 53 ms ahead, 0.52 units",
      steps: [walk(t0, 0), walk(t0 + 5000, 5053)],
      verdict: Fail,
      gap: #(0.5, 0.56),
    ),
    Case(
      name: "a good pair and then a bad one",
      steps: [walk(t0, 0), walk(t0 + 5000, 5000), walk(t0 + 10_000, 0)],
      verdict: Fail,
      gap: #(40.0, 100.0),
    ),
    Case(
      name: "a bad pair and then a good one",
      steps: [walk(t0, 0), walk(t0 + 5000, 0), walk(t0 + 10_000, 5000)],
      verdict: Fail,
      gap: #(40.0, 100.0),
    ),
    Case(
      name: "Times across 2^32",
      steps: [walk(across, 0), walk({ across + 5000 } % 4_294_967_296, 5000)],
      verdict: Pass,
      gap: #(0.0, 0.01),
    ),
    Case(
      name: "a loop's new walk where the old one wrapped, a pass on",
      steps: [loop(t0, 0), loop(t0 + pass, 0)],
      verdict: Pass,
      gap: #(0.0, 0.02),
    ),
    Case(
      name: "a loop's new walk 1 ms after the wrap",
      steps: [loop(t0, 0), loop(t0 + pass + 1, 0)],
      verdict: Pass,
      gap: #(0.0, 0.02),
    ),
    Case(
      name: "a loop's new walk 2 ms before the wrap",
      steps: [loop(t0, 0), loop(t0 + pass - 2, 0)],
      verdict: Fail,
      gap: #(96.3, 96.45),
    ),
  ]
}

pub fn a_second_kind_5_within_0_5_of_where_the_first_had_the_unit_passes_check_1_and_one_that_restarts_the_pass_fails_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let routes = walks.fixture_routes()
  let creatures = holding(creature_id: creature_watch.explosives_expert)
  list.each(gap_cases(pass: pass_ms(routes:)), fn(row) {
    let watch = watched(routes:, creatures:, steps: row.steps)
    assert creature_watch.verdict(watch:) == row.verdict
      as { row.name <> ": the verdict" }
    let found = biggest_gap(watch:)
    assert found >=. row.gap.0 && found <=. row.gap.1
      as {
        row.name
        <> ": the biggest gap "
        <> float.to_string(found)
        <> " is between "
        <> float.to_string(row.gap.0)
        <> " and "
        <> float.to_string(row.gap.1)
      }
  })
}

// ---------------------------------------------------------------- A2

type Counted {
  Counted(
    entry: Int,
    returned: Int,
    backwards: Int,
    start_not_zero: Int,
    no_time: Int,
    no_route: Int,
    elsewhere: Int,
  )
}

type PairRow {
  PairRow(
    name: String,
    held_as: Option(Int),
    routes: creature_watch.Routes,
    steps: List(List(RelayedMovement)),
    counted: Counted,
    verdict: Verdict,
  )
}

fn no_count() -> Counted {
  Counted(
    entry: 0,
    returned: 0,
    backwards: 0,
    start_not_zero: 0,
    no_time: 0,
    no_route: 0,
    elsewhere: 0,
  )
}

/// A row of the Explosives Expert, whose unit the bot holds, over the routes of spline 7149.
fn held_row(
  name name: String,
  steps steps: List(List(RelayedMovement)),
  counted counted: Counted,
  verdict verdict: Verdict,
) -> PairRow {
  PairRow(
    name:,
    held_as: Some(creature_watch.explosives_expert),
    routes: walks.fixture_routes(),
    steps:,
    counted:,
    verdict:,
  )
}

/// The kind 5 of a walk with this start position (the float's bits).
fn started_at(
  commands commands: List(RelayedMovement),
  start_position start_position: Int,
) -> List(RelayedMovement) {
  list.map(commands, fn(command) {
    case command {
      SplineWalk(kind_5) -> SplineWalk(MovementKind5(..kind_5, start_position:))
      other -> other
    }
  })
}

/// A walk of spline 22868 in mode 1.
fn other_spline_walk(
  time time: Int,
  offset offset: Int,
) -> List(RelayedMovement) {
  walks.walk(
    time:,
    kind_5: walks.kind_5(spline_id: 22_868, mode: 1, time_offset: offset),
  )
}

/// A kind 5 with no Time before it.
fn untimed() -> List(RelayedMovement) {
  [SplineWalk(walks.kind_5(spline_id: walks.spline, mode: 1, time_offset: 0))]
}

fn pair_rows() -> List(PairRow) {
  [
    held_row(
      name: "two kind 5s with no other 0x0638 between are an entry pair",
      steps: [walk(t0, 0), walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), entry: 1),
      verdict: Pass,
    ),
    held_row(
      name: "an entry pair that restarts fails",
      steps: [walk(t0, 0), walk(t0 + 5000, 0)],
      counted: Counted(..no_count(), entry: 1),
      verdict: Fail,
    ),
    held_row(
      name: "a kind 2 between the two makes a return pair",
      steps: [walk(t0, 0), walks.placed(t0 + 2000), walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), returned: 1),
      verdict: Pass,
    ),
    held_row(
      name: "a kind 4 between the two makes a return pair",
      steps: [walk(t0, 0), walks.ran(t0 + 2000), walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), returned: 1),
      verdict: Pass,
    ),
    held_row(
      name: "a return pair that restarts fails",
      steps: [walk(t0, 0), walks.ran(t0 + 2000), walk(t0 + 5000, 0)],
      counted: Counted(..no_count(), returned: 1),
      verdict: Fail,
    ),
    held_row(
      name: "an entry pair and then a return pair are counted apart",
      steps: [
        walk(t0, 0),
        walk(t0 + 5000, 5000),
        walks.ran(t0 + 7000),
        walk(t0 + 10_000, 10_000),
      ],
      counted: Counted(..no_count(), entry: 1, returned: 1),
      verdict: Pass,
    ),
    held_row(
      name: "a Time 1 ms earlier is not judged, and its walk is the one the next is judged against",
      steps: [walk(t0, 0), walk(t0 - 1, 0), walk(t0 + 4999, 5000)],
      counted: Counted(..no_count(), entry: 1, backwards: 1),
      verdict: Pass,
    ),
    held_row(
      name: "a start position other than 0 is not judged",
      steps: [
        walk(t0, 0),
        started_at(walk(t0 + 5000, 5000), float32.to_bits(0.5)),
      ],
      counted: Counted(..no_count(), start_not_zero: 1),
      verdict: NotSeen,
    ),
    PairRow(
      name: "a kind 5 for another spline is judged by its gap",
      held_as: Some(creature_watch.explosives_expert),
      routes: both_splines(),
      steps: [walk(t0, 0), other_spline_walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), entry: 1),
      verdict: Fail,
    ),
    PairRow(
      name: "a spline the routes do not hold is not judged",
      held_as: Some(creature_watch.explosives_expert),
      routes: walks.fixture_routes(),
      steps: [other_spline_walk(t0, 0), other_spline_walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), no_route: 2),
      verdict: NotSeen,
    ),
    held_row(
      name: "a kind 5 with no Time before it is not judged",
      steps: [untimed(), untimed()],
      counted: Counted(..no_count(), no_time: 2),
      verdict: NotSeen,
    ),
    held_row(
      name: "a kind 5 that cannot be read leaves the next with no walk to compare",
      steps: [walk(t0, 0), untimed(), walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), no_time: 1),
      verdict: NotSeen,
    ),
    held_row(
      name: "one kind 5 only is no pair",
      steps: [walk(t0, 0)],
      counted: no_count(),
      verdict: NotSeen,
    ),
    held_row(
      name: "a second move that is no kind 5 is no pair",
      steps: [walk(t0, 0), walks.placed(t0 + 3000)],
      counted: no_count(),
      verdict: NotSeen,
    ),
    PairRow(
      name: "a unit the bot was never shown is not judged",
      held_as: None,
      routes: walks.fixture_routes(),
      steps: [walk(t0, 0), walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), elsewhere: 2),
      verdict: NotSeen,
    ),
    PairRow(
      name: "a unit held as another creature is not judged",
      held_as: Some(24_054),
      routes: walks.fixture_routes(),
      steps: [walk(t0, 0), walk(t0 + 5000, 5000)],
      counted: Counted(..no_count(), elsewhere: 2),
      verdict: NotSeen,
    ),
  ]
}

pub fn the_pairs_of_check_1_are_counted_by_what_came_between_and_a_pair_the_rule_cannot_compare_is_not_judged_test() -> Nil {
  use <- owned_test.run(30_000)
  list.each(pair_rows(), fn(row) {
    let creatures = case row.held_as {
      Some(creature_id) -> holding(creature_id:)
      None -> creature_book.new()
    }
    let watch = watched(routes: row.routes, creatures:, steps: row.steps)
    let summary = creature_watch.summary(watch:)
    let counted =
      Counted(
        entry: summary.entry_pairs,
        returned: summary.return_pairs,
        backwards: unjudged(summary:, why: Backwards),
        start_not_zero: unjudged(summary:, why: StartNotZero),
        no_time: unjudged(summary:, why: NoTime),
        no_route: unjudged(summary:, why: NoRoute),
        elsewhere: summary.elsewhere,
      )
    assert counted == row.counted as { row.name <> ": what was counted" }
    assert creature_watch.verdict(watch:) == row.verdict
      as { row.name <> ": the verdict" }
  })
  // A 0x0638 read before the unit's 0x0262 is not the creature's: the unit is held as it afterwards.
  let routes = walks.fixture_routes()
  let before =
    creature_watch.took_move(
      watch: creature_watch.new(),
      routes:,
      creatures: creature_book.new(),
      unit_id:,
      commands: walk(t0, 0),
    )
  let after =
    creature_watch.took_move(
      watch: before,
      routes:,
      creatures: holding(creature_id: creature_watch.explosives_expert),
      unit_id:,
      commands: walk(t0 + 5000, 5000),
    )
  assert creature_watch.summary(watch: after).elsewhere == 1
    as "the move before the 0x0262 is counted as elsewhere"
  assert creature_watch.summary(watch: after).entry_pairs == 0
    as "and the walk after it has no walk of the creature's to compare with"
  assert creature_watch.verdict(watch: after) == NotSeen
  assert_lines()
}

fn unjudged(
  summary summary: creature_watch.Summary,
  why why: creature_watch.Unjudged,
) -> Int {
  dict.get(summary.not_judged, why) |> result.unwrap(0)
}

/// The line check 1 prints, over the unit held as the Explosives Expert unless a book is given.
fn line_of(
  steps steps: List(List(RelayedMovement)),
  creatures creatures: creature_book.Book,
) -> String {
  creature_watch.line(
    watch: watched(routes: walks.fixture_routes(), creatures:, steps:),
    creatures:,
  )
}

/// The words of the line: its verdict, the pairs counted apart, the biggest gap and the kind of pair that had it,
/// what was not judged, and a check that saw nothing never says PASS.
fn assert_lines() -> Nil {
  let expert = holding(creature_id: creature_watch.explosives_expert)
  let pass = pass_ms(routes: walks.fixture_routes())
  let restart =
    line_of(
      steps: [walk(t0, 0), walks.ran(t0 + 2000), walk(t0 + pass, 0)],
      creatures: expert,
    )
  assert string.starts_with(restart, "check 1 (")
    as "the line names the check as the others do"
  assert string.contains(restart, "FAIL") as "a restart is a FAIL"
  assert string.contains(restart, "return pairs 1")
    as "the line counts the return pairs"
  assert string.contains(restart, "entry pairs 0")
    as "and the entry pairs apart"
  assert string.contains(restart, "biggest gap was 96.39 units")
    as "the line says the biggest gap: the node 1 to node 6 chord is 96.40, and the old walk shifted 1 ms toward the pass end is the smallest of the three gaps"
  assert string.contains(restart, "a return pair")
    as "and the kind of pair that had it"
  let good =
    line_of(
      steps: [
        walk(t0, 0),
        walk(t0 + 5000, 5000),
        walks.ran(t0 + 7000),
        walk(t0 + 10_000, 10_000),
      ],
      creatures: expert,
    )
  assert string.contains(good, "PASS") as "good pairs are a PASS"
  assert string.contains(good, "entry pairs 1")
  assert string.contains(good, "return pairs 1")
  let backwards =
    line_of(steps: [walk(t0, 0), walk(t0 - 1, 0)], creatures: expert)
  assert string.contains(backwards, "NOT SEEN")
    as "a pair that was not judged is not seen"
  assert string.contains(
    backwards,
    "Not judged (pairs): 1 whose later Time ran backwards.",
  )
    as "and the line says what was not judged, counted in pairs"
  assert !string.contains(backwards, "PASS")
    as "a check that judged no pair never says PASS"
  let both =
    line_of(steps: [walk(t0, 0), walk(t0 - 1, 0), untimed()], creatures: expert)
  assert string.contains(
    both,
    "Not judged (pairs): 1 whose later Time ran backwards. Not judged (kind 5s): 1 with no Time before it.",
  )
    as "a pair and a kind 5 are counted apart, each group with its own unit"
  let elsewhere =
    line_of(steps: [walk(t0, 0)], creatures: holding(creature_id: 24_054))
  assert string.contains(
    elsewhere,
    "Not judged (kind 5s): 1 of a unit held as another creature or not shown.",
  )
    as "a kind 5 of another creature is counted in kind 5s"
  assert !string.contains(good, "Not judged")
    as "a sitting that judged all says nothing of what was not judged"
  let never = line_of(steps: [], creatures: creature_book.new())
  assert string.contains(never, "NOT SEEN") && !string.contains(never, "PASS")
    as "a creature never shown is not seen"
  assert string.contains(never, "never shown") as "and the line says so"
  Nil
}

// ---------------------------------------------------------------- A3

pub fn the_route_a_kind_5_names_is_built_from_the_spline_rows_with_the_speed_offset_and_mode_it_carries_and_only_the_named_splines_nodes_are_kept_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(splines, nodes) = walks.fixture_rows()
  let routes = walks.fixture_routes()
  let place_of = fn(id) {
    let assert Ok(row) = list.find(nodes, fn(row) { row.id == id })
      as "the fixture holds the node"
    #(row.position0, row.position1, row.position2)
  }
  // The route stands at node 243877 at elapsed 0 and at node 243882 after one pass.
  let route = route_in_mode(routes:, mode: 1)
  assert creature_route.distance(
      creature_route.drawn_at(route:, elapsed_ms: 0),
      place_of(243_877),
    )
    <. 0.001
    as "at elapsed 0 the route is at the first travelled node"
  assert creature_route.distance(
      creature_route.drawn_at(route:, elapsed_ms: pass_ms(routes:)),
      place_of(243_882),
    )
    <. 0.02
    as "after one pass it is at the last"
  // The speed, the mode and the offset a kind 5 carries are the route's.
  let slower =
    MovementKind5(
      ..walks.kind_5(spline_id: walks.spline, mode: 1, time_offset: 0),
      speed: float32.to_bits(5.0),
    )
  let assert Ok(slow) = creature_watch.route_of(routes:, kind_5: slower)
  assert place_support.near(
    creature_route.seconds(route: slow),
    2.0 *. creature_route.seconds(route:),
  )
    as "half the speed takes twice the time"
  let loop = route_in_mode(routes:, mode: 2)
  assert creature_route.mode_of(route: loop) != creature_route.mode_of(route:)
    as "the mode a kind 5 carries is the route's"
  let offset =
    MovementKind5(
      ..walks.kind_5(spline_id: walks.spline, mode: 1, time_offset: 0),
      offset_x: 0x4000,
      offset_y: 0,
      offset_z: 0x4400,
    )
  let assert Ok(beside) = creature_watch.route_of(routes:, kind_5: offset)
  assert creature_route.offset_of(route: beside) == #(2.0, 0.0, 4.0)
    as "offset bits 0x4000, 0 and 0x4400 are 2.0, 0.0 and 4.0"
  let apart =
    creature_route.distance(
      creature_route.drawn_at(route: beside, elapsed_ms: 5000),
      creature_route.drawn_at(route:, elapsed_ms: 5000),
    )
  assert place_support.near(apart *. apart, 20.0)
    as "the place is the offset's length from the same route with none: 2 squared plus 4 squared"
  // A spline the routes do not hold is refused, and so is a speed that is no number.
  assert creature_watch.route_of(
      routes:,
      kind_5: walks.kind_5(spline_id: 99_999, mode: 1, time_offset: 0),
    )
    == Error(NotHeld(spline_id: 99_999))
    as "an unknown spline is refused"
  assert creature_watch.route_of(
      routes:,
      kind_5: MovementKind5(
        ..walks.kind_5(spline_id: walks.spline, mode: 1, time_offset: 0),
        speed: 0x7FC00000,
      ),
    )
    == Error(NotANumber)
    as "a speed that is not a number is refused"
  // Only the nodes of the named splines are kept.
  assert creature_watch.nodes_held(routes:) == [#(walks.spline, 8)]
    as "spline 7149's eight nodes and none of spline 22868's"
  assert list.sort(
      creature_watch.nodes_held(routes: both_splines()),
      fn(first, second) { int.compare(first.0, second.0) },
    )
    == [#(walks.spline, 8), #(22_868, 300)]
    as "naming both keeps both"
  assert creature_watch.nodes_held(
      routes: creature_watch.routes_from(splines:, nodes:, named: []),
    )
    == []
    as "naming none keeps none"
  // The read of the folder holds the same.
  let entries = [spline2.entry(), spline2_node.entry()]
  let read =
    planted_table.in_folder(
      list.map(entries, fn(entry) { fixture_tables.file(store.schema(entry)) }),
      fn(folder) { creature_watch.routes_read(folder:) },
    )
  let assert Ok(read) = read as "the fixture folder's two tables are read"
  assert creature_watch.nodes_held(routes: read) == [#(walks.spline, 8)]
    as "the read keeps spline 7149's nodes and none of spline 22868's"
  let without_nodes =
    planted_table.in_folder(
      [fixture_tables.file(store.schema(spline2.entry()))],
      fn(folder) { creature_watch.routes_read(folder:) },
    )
  assert result.is_error(without_nodes)
    as "a folder without the node table is an error"
}

// ---------------------------------------------------------------- A5

/// The frames the unit writes for each 0x0638 command list of unit 8, in order.
fn moves_of(frames frames: List(Frame)) -> List(List(RelayedMovement)) {
  list.filter_map(frames, fn(frame) {
    route_support.commands_of(frame:, unit_id: 8)
  })
}

/// What the unit writes when it takes `news` at `at_ms`, one news after the other.
fn taken_at(
  unit unit: unit_state.State,
  news news: List(PeerNews),
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Frame)) {
  list.fold(news, #(unit, []), fn(so_far, peer) {
    let #(unit, written) = so_far
    let #(unit, outs) =
      unit_take_support.take_at(
        state: unit,
        input: unit_input.Sent(
          address: unit.address,
          sent: exchange.SentByPeer(news: peer),
        ),
        monotonic_ms: at_ms,
      )
    #(unit, list.append(written, out.frames(outs:)))
  })
}

/// The creature of spawn 1 on spline 7149 in mode 1, started at `entry_ms`: what its connection writes at entry (the
/// held frame), the rewrite at the first terrain-ready report `ready_ms` later, a chase's kind 4, and the frame after
/// the fight's return to the route.
fn entry_and_return(entry_ms entry_ms: Int) -> List(List(RelayedMovement)) {
  let #(splines, nodes) = walks.fixture_rows()
  let assert Ok(first) = list.find(nodes, fn(row) { row.id == 243_877 })
  let place = #(first.position0, first.position1, first.position2)
  let assert Ok(book) =
    creature_route_book.build(
      routes: [
        SpawnRoute(
          spawn_id: 1,
          world_id: 870,
          spline_id: walks.spline,
          mode: 1,
          speed: 10.0,
          offset: #(0.0, 0.0, 0.0),
        ),
      ],
      places: dict.from_list([#(1, place)]),
      splines:,
      nodes:,
    )
    as "spline 7149 is a route of spawn 1"
  let content = owned_key.new_fixture_key()
  creature_route_book.put(key: content, book:)
  let state =
    route_support.creature(
      book: Some(content),
      x: first.position0,
      unit_id: 8,
      origin_ms: 0,
      viewers: [1],
    )
  let #(state, taken) =
    creature.step(
      state,
      support.input_at_ms(ms: entry_ms, event: OwnEvent(Started)),
    )
  let #(unit, held) =
    taken_at(
      unit: unit_take_support.entered(),
      news: creature_news_support.snapshot_burst(taken),
      at_ms: entry_ms,
    )
  let assert creature_path.Routed(base_ms:, ..) = route_support.path_of(state:)
    as "the started creature walks its route"
  let ready_ms = entry_ms + 1500
  let rewritten =
    frames.moving_creatures_framed(entered: unit, now_ms: ready_ms)
  let chase_ms = entry_ms + 3000
  let assert Some(chase) =
    frames.path_frame(
      entered: unit,
      unit_id: 8,
      path: creature_path.straight(
        from: route_support.at(0.0),
        to: route_support.at(10.0),
        speed: 5.0,
        now_ms: chase_ms,
      ),
      face: None,
      now_ms: chase_ms,
      replaces_route: False,
    )
    as "a run is written as one 0x638"
  let back_ms = entry_ms + 9000
  let assert Some(returned) =
    frames.path_frame(
      entered: unit,
      unit_id: 8,
      path: creature_path.routed_at(
        key: RouteKey(content:, spawn_id: 1),
        home: route_support.at(0.0),
        base_ms:,
        now_ms: back_ms,
      ),
      face: None,
      now_ms: back_ms,
      replaces_route: False,
    )
    as "a route is written as one 0x638"
  moves_of(frames: list.flatten([held, rewritten, [chase, returned]]))
}

pub fn the_two_kind_5s_the_server_writes_for_a_routed_creature_at_entry_and_after_a_fight_agree_within_0_5_test() -> Nil {
  use <- owned_test.run(60_000)
  let routes = walks.fixture_routes()
  let creatures = holding(creature_id: creature_watch.explosives_expert)
  list.each([0, 5000], fn(entry_ms) {
    let moves = entry_and_return(entry_ms:)
    let watch = watched(routes:, creatures:, steps: moves)
    let summary = creature_watch.summary(watch:)
    let name = "the creature started at " <> int.to_string(entry_ms) <> " ms: "
    assert summary.entry_pairs == 1
      as { name <> "the held frame and the rewrite are one entry pair" }
    assert summary.return_pairs == 1
      as { name <> "the chase and the return make one return pair" }
    assert biggest_gap(watch:) <=. 0.5
      as {
        name <> "the biggest gap is " <> float.to_string(biggest_gap(watch:))
      }
    assert creature_watch.verdict(watch:) == Pass as { name <> "the verdict" }
  })
}
