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
import bots/sitting_bot/walk_scan
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_kind_5.{
  type MovementKind5, MovementKind5,
}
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

/// The route a kind 5 names, which the fixture's rows make.
fn route_of_kind_5(
  routes routes: creature_watch.Routes,
  kind_5 kind_5: MovementKind5,
) -> creature_route.Route {
  let assert Ok(route) = creature_watch.route_of(routes:, kind_5:)
    as "the fixture's rows make a route"
  route
}

/// The route of spline 7149 a kind 5 in `mode` names.
fn route_in_mode(
  routes routes: creature_watch.Routes,
  mode mode: Int,
) -> creature_route.Route {
  route_of_kind_5(
    routes:,
    kind_5: walks.kind_5(spline_id: walks.spline, mode:, time_offset: 0),
  )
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

/// The nodes the fixture holds of the ten splines the bot names, by spline id: the loop of the Bruiser and the crash
/// survivor, 2810 (87 nodes); Creature2 24054's 6705 (19 nodes), 6706 (10), 6707 (15) and 6708 (10); the hounds' and
/// their masters' 6882 (9), 6883 (9), 6884 (11) and 6885 (7); and the Explosives Expert's 7149 (8).
const named_nodes = [
  #(2810, 87),
  #(6705, 19),
  #(6706, 10),
  #(6707, 15),
  #(6708, 10),
  #(6882, 9),
  #(6883, 9),
  #(6884, 11),
  #(6885, 7),
  #(7149, 8),
]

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
  assert creature_watch.nodes_held(routes:) == named_nodes
    as "the ten named splines' nodes and none of spline 22868's"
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
  assert creature_watch.nodes_held(routes: read) == named_nodes
    as "the read keeps the ten named splines' nodes and none of spline 22868's"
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

// ---------------------------------------------------------------- B1 and B2

/// What the tests of checks 3 and 4 read their expected values from.
/// - The scan rows: the splines' fixture rows (Spline2 6705, 6707, 6708 and 6706, the routes of the spawns 58080, 58081,
///   58094 and 58104 of Creature2 24054 in the play database, all walked at 2.5 units a second), the client's route
///   drawn by `creature_route.drawn_at`, and straight walks whose every step is known.
/// - The limits of the checks are this project's marked guesses: a step of 100 ms, at most the speed's travel in a
///   step plus 0.5 units, and at most 0.5 units between a place and its mirror about the middle of a trip.
const step_ms = 100

/// The route of one of Creature2 24054's splines, walked in `mode` at the speed its spawns use.
fn striker_route(
  routes routes: creature_watch.Routes,
  spline_id spline_id: Int,
  mode mode: Int,
) -> creature_route.Route {
  route_of_kind_5(
    routes:,
    kind_5: walks.kind_5_at(
      spline_id:,
      mode:,
      time_offset: 0,
      speed: walks.striker_speed,
    ),
  )
}

/// The milliseconds a route repeats after.
fn period_of(route route: creature_route.Route) -> Float {
  let assert Some(period) = creature_route.period_ms(route:)
    as "a loop and a back-and-forth route have a period"
  period
}

/// A walk straight along x at `rate` units a second that jumps `jump` units further at `jump_at` ms.
fn straight(
  rate rate: Float,
  jump_at jump_at: Int,
  jump jump: Float,
) -> fn(Int) -> creature_route.Vector {
  fn(elapsed_ms) {
    let jumped = case elapsed_ms >= jump_at {
      True -> jump
      False -> 0.0
    }
    #(rate *. int.to_float(elapsed_ms) /. 1000.0 +. jumped, 0.0, 0.0)
  }
}

/// A trip along x at 2.5 units a second, out for 10 s and back for 10 s: the unit holds at the turn for `hold_ms`
/// before it comes back, every place after the turn is `jump` units further along x, and the way back drifts a
/// further `drift` units by 10 s after the turn.
fn trip(
  hold_ms hold_ms: Int,
  jump jump: Float,
  drift drift: Float,
) -> fn(Int) -> creature_route.Vector {
  fn(elapsed_ms) {
    case elapsed_ms <= 10_000 {
      True -> #(0.0025 *. int.to_float(elapsed_ms), 0.0, 0.0)
      False -> {
        let after = int.to_float(elapsed_ms - 10_000)
        let back = int.to_float(int.max(elapsed_ms - 10_000 - hold_ms, 0))
        #(
          25.0 -. 0.0025 *. back +. jump +. drift *. after /. 10_000.0,
          0.0,
          0.0,
        )
      }
    }
  }
}

/// A walk to scan: its places by the milliseconds since its start, and the time its scan runs to.
type Walked {
  Walked(place_at: fn(Int) -> creature_route.Vector, until_ms: Int)
}

/// A row of what a scan of a walk finds. `source` says where the expected step comes from; `join`, for a loop, is the
/// distance of its first and last travelled nodes, with which the step over the lap's end agrees to within a step's
/// travel.
type ScanRow {
  ScanRow(
    name: String,
    walk: Walked,
    reading: walk_scan.Reading,
    verdict: Verdict,
    step: #(Float, Float),
    from_ms: Option(Int),
    retrace: Option(#(Float, Float)),
    join: Option(Float),
    source: String,
  )
}

/// The most a step over a loop's lap end is from the loop's join: a step's travel at the speed 2.5 of the spawns of
/// Creature2 24054 (0.25 units in 100 ms) with the curve's excess over it, which the biggest step of spline 6705
/// (a join of 0.04, so a step inside the lap) shows at up to 0.29.
const join_slack = 0.29

/// The time the last place of a scan from 0 to `until_ms` is at: the scan takes whole steps up to the first at or after
/// `until_ms`.
fn scanned_until(until_ms until_ms: Int) -> Int {
  { until_ms + step_ms - 1 } / step_ms * step_ms
}

/// Each row's scan holds the step and the gap it is written with, its verdict is the row's, and a loop over the same
/// places written apart from `walk_scan` (`route_support.biggest_step`) finds the same biggest step.
fn assert_scan_rows(rows rows: List(ScanRow)) -> Nil {
  list.each(rows, fn(row) {
    let scan =
      walk_scan.scan(
        place_at: row.walk.place_at,
        from_ms: 0,
        until_ms: row.walk.until_ms,
        step_ms:,
        reading: row.reading,
      )
    assert scan.step_ms == step_ms as { row.name <> ": the scan's step" }
    assert walk_scan.verdict(margin: walk_scan.margin(
        scan:,
        speed: walks.striker_speed,
      ))
      == row.verdict
      as {
        row.name
        <> ": the verdict, of a biggest step "
        <> float.to_string(scan.step.size)
        <> " and a retrace gap "
        <> string.inspect(scan.retrace_gap)
      }
    assert scan.step.size >=. row.step.0 && scan.step.size <=. row.step.1
      as {
        row.name
        <> ": the biggest step "
        <> float.to_string(scan.step.size)
        <> " is between "
        <> float.to_string(row.step.0)
        <> " and "
        <> float.to_string(row.step.1)
        <> " ("
        <> row.source
        <> ")"
      }
    let independent =
      route_support.biggest_step(
        place_at: row.walk.place_at,
        step_ms:,
        until_ms: scanned_until(until_ms: row.walk.until_ms),
      )
    assert place_support.near(left: scan.step.size, right: independent)
      as {
        row.name
        <> ": a loop over the same places finds a biggest step of "
        <> float.to_string(independent)
        <> ", the scan "
        <> float.to_string(scan.step.size)
      }
    case row.join {
      Some(join) -> {
        assert float.absolute_value(scan.step.size -. join) <=. join_slack
          as {
            row.name
            <> ": the step over the lap's end "
            <> float.to_string(scan.step.size)
            <> " is within "
            <> float.to_string(join_slack)
            <> " of the join "
            <> float.to_string(join)
          }
        Nil
      }
      None -> Nil
    }
    case row.from_ms {
      Some(from_ms) -> {
        assert scan.step.from_ms == from_ms
          as {
            row.name
            <> ": the biggest step begins at "
            <> int.to_string(scan.step.from_ms)
            <> " ms"
          }
        Nil
      }
      None -> Nil
    }
    case row.retrace, scan.retrace_gap {
      None, None -> Nil
      Some(#(least, most)), Some(retrace_gap) -> {
        assert retrace_gap >=. least && retrace_gap <=. most
          as {
            row.name
            <> ": the retrace gap "
            <> float.to_string(retrace_gap)
            <> " is between "
            <> float.to_string(least)
            <> " and "
            <> float.to_string(most)
          }
        Nil
      }
      None, Some(_) | Some(_), None ->
        panic as {
          row.name <> ": a loop's scan has no retrace gap, a trip's has one"
        }
    }
  })
}

/// A row of what a line says of the kind 5s the bot is sent for units it holds as a creature (or never shows).
type LineRow {
  LineRow(
    name: String,
    held_as: Option(Int),
    kind_5s: List(#(Int, Int)),
    verdict: Verdict,
    words: List(String),
    absent: List(String),
  )
}

/// The watch after the unit is sent a kind 5 of each spline and mode in turn, at the speed of Creature2 24054's
/// spawns.
fn striker_walks(
  routes routes: creature_watch.Routes,
  creatures creatures: creature_book.Book,
  kind_5s kind_5s: List(#(Int, Int)),
) -> creature_watch.Watch {
  watched(
    routes:,
    creatures:,
    steps: list.index_map(kind_5s, fn(spline_and_mode, index) {
      walks.walk(
        time: t0 + index * 1000,
        kind_5: walks.kind_5_at(
          spline_id: spline_and_mode.0,
          mode: spline_and_mode.1,
          time_offset: 0,
          speed: walks.striker_speed,
        ),
      )
    }),
  )
}

/// Each row's line starts with `prefix`, names the row's verdict, holds the row's words and none of its absent ones.
fn assert_line_rows(
  rows rows: List(LineRow),
  prefix prefix: String,
  check check: creature_watch.RouteCheck,
) -> Nil {
  let routes = walks.fixture_routes()
  list.each(rows, fn(row) {
    let creatures = case row.held_as {
      Some(creature_id) -> holding(creature_id:)
      None -> creature_book.new()
    }
    let watch = striker_walks(routes:, creatures:, kind_5s: row.kind_5s)
    assert_line_says(
      name: row.name,
      line: creature_watch.route_line(watch:, creatures:, check:),
      prefix:,
      verdict: row.verdict,
      words: row.words,
      absent: row.absent,
    )
  })
}

/// A row's line starts with `prefix`, names the row's verdict, holds the row's words and none of its absent ones.
fn assert_line_says(
  name name: String,
  line line: String,
  prefix prefix: String,
  verdict verdict: Verdict,
  words words: List(String),
  absent absent: List(String),
) -> Nil {
  assert string.starts_with(line, prefix)
    as { name <> ": the line starts with " <> prefix <> ": " <> line }
  let verdict_words = "): " <> cast_checks.word(verdict:) <> ". "
  assert string.contains(line, verdict_words)
    as { name <> ": the verdict is " <> verdict_words <> ": " <> line }
  list.each(words, fn(word) {
    assert string.contains(line, word)
      as { name <> ": the line holds \"" <> word <> "\": " <> line }
  })
  list.each(absent, fn(word) {
    assert !string.contains(line, word)
      as { name <> ": the line holds no \"" <> word <> "\": " <> line }
  })
}

/// The rows both checks share: what each says when it scanned no route of Creature2 24054, by the kind 5s of
/// the modes the other check judges (`others` says why they are not judged here), of another walk mode, with no
/// route, and of a unit held as another creature.
fn unscanned_rows(
  nothing nothing: String,
  other_check other_check: #(Int, Int),
  others others: String,
) -> List(LineRow) {
  let never = "The bot was never shown Creature2 24054 (the Scrab Striker)."
  let shown = Some(creature_watch.scrab_striker)
  [
    LineRow(
      name: "the creature never shown and no kind 5",
      held_as: None,
      kind_5s: [],
      verdict: NotSeen,
      words: ["): NOT SEEN. ", never],
      absent: ["): PASS", "): FAIL"],
    ),
    LineRow(
      name: "the creature shown and no kind 5",
      held_as: shown,
      kind_5s: [],
      verdict: NotSeen,
      words: [
        "): NOT SEEN. ",
        nothing
          <> " Creature2 24054 (the Scrab Striker) was scanned; kind 5s read: 0.",
      ],
      absent: ["Not judged"],
    ),
    LineRow(
      name: "only kind 5s of the other check's mode",
      held_as: shown,
      kind_5s: [other_check, other_check],
      verdict: NotSeen,
      words: ["): NOT SEEN. ", "kind 5s read: 2.", others],
      absent: ["): PASS", "): FAIL"],
    ),
    LineRow(
      name: "a kind 5 of a walk mode no check judges (mode 4)",
      held_as: shown,
      kind_5s: [#(6705, 4)],
      verdict: NotSeen,
      words: [
        "): NOT SEEN. ",
        "kind 5s read: 1.",
        " Not judged (kind 5s): 1 of a walk mode other than 1, 2, 5.",
      ],
      absent: [],
    ),
    LineRow(
      name: "a kind 5 of a spline the bot holds no route of",
      held_as: shown,
      kind_5s: [#(99_999, 2)],
      verdict: NotSeen,
      words: [
        "): NOT SEEN. ",
        "kind 5s read: 1.",
        " Not judged (kind 5s): 1 with no route built from it.",
      ],
      absent: [],
    ),
    LineRow(
      name: "a kind 5 of a unit held as the Explosives Expert",
      held_as: Some(creature_watch.explosives_expert),
      kind_5s: [other_check, #(6705, 2)],
      verdict: NotSeen,
      words: ["): NOT SEEN. ", never],
      absent: ["Not judged"],
    ),
  ]
}

/// The route of one of Creature2 24054's splines, walked in `mode`, scanned from its time 0 for its period and
/// `extra_ms` more.
fn route_walked(
  spline_id spline_id: Int,
  mode mode: Int,
  extra_ms extra_ms: Int,
) -> Walked {
  let route = striker_route(routes: walks.fixture_routes(), spline_id:, mode:)
  Walked(
    place_at: fn(elapsed_ms) { creature_route.drawn_at(route:, elapsed_ms:) },
    until_ms: float.round(period_of(route:)) + extra_ms,
  )
}

pub fn a_loop_walked_one_lap_with_no_step_over_speed_times_step_plus_0_5_passes_check_3_test() -> Nil {
  use <- owned_test.run(60_000)
  let lap_of = fn(spline_id) {
    route_walked(spline_id:, mode: 2, extra_ms: step_ms)
  }
  // The step over the lap's end begins at the last whole 100 ms of the lap.
  let lap_end = fn(spline_id) {
    { lap_of(spline_id).until_ms - step_ms } / step_ms * step_ms
  }
  let on_the_spot =
    "a straight walk at 2.5 units a second travels 0.25 in 100 ms"
  assert_scan_rows(rows: [
    ScanRow(
      name: "real 6705 (a join of 0.04) as mode 2",
      walk: lap_of(6705),
      reading: walk_scan.Steps,
      verdict: Pass,
      step: #(0.27, 0.29),
      from_ms: None,
      retrace: None,
      join: Some(0.04),
      source: "the speed's travel in a step, 0.25, with the curve's excess; the join of the first and last travelled nodes, 0.04, is the root comment of Spline2 6705",
    ),
    ScanRow(
      name: "real 6707 (a join of 0.31) as mode 2",
      walk: lap_of(6707),
      reading: walk_scan.Steps,
      verdict: Pass,
      step: #(0.44, 0.47),
      from_ms: Some(lap_end(6707)),
      retrace: None,
      join: Some(0.31),
      source: "the join of the first and last travelled nodes, 0.31 (the root comment of Spline2 6707), with part of the 0.25 travelled in the step",
    ),
    ScanRow(
      name: "real 6708 (a join of 56.48) sent as mode 2",
      walk: lap_of(6708),
      reading: walk_scan.Steps,
      verdict: Fail,
      step: #(56.38, 56.58),
      from_ms: Some(lap_end(6708)),
      retrace: None,
      join: Some(56.48),
      source: "the join of the first and last travelled nodes, 56.48 (the root comment of Spline2 6708), with part of the 0.25 travelled in the step",
    ),
    ScanRow(
      name: "a walk at the speed with no jump",
      walk: Walked(place_at: straight(2.5, 5000, 0.0), until_ms: 10_100),
      reading: walk_scan.Steps,
      verdict: Pass,
      step: #(0.249, 0.251),
      from_ms: None,
      retrace: None,
      join: None,
      source: on_the_spot,
    ),
    ScanRow(
      name: "a jump of 0.49 beyond the speed's step",
      walk: Walked(place_at: straight(2.5, 5000, 0.49), until_ms: 10_100),
      reading: walk_scan.Steps,
      verdict: Pass,
      step: #(0.73, 0.75),
      from_ms: Some(4900),
      retrace: None,
      join: None,
      source: on_the_spot <> ", and the walk jumps 0.49 more at 5000 ms",
    ),
    ScanRow(
      name: "a jump of 0.51 beyond the speed's step",
      walk: Walked(place_at: straight(2.5, 5000, 0.51), until_ms: 10_100),
      reading: walk_scan.Steps,
      verdict: Fail,
      step: #(0.75, 0.77),
      from_ms: Some(4900),
      retrace: None,
      join: None,
      source: on_the_spot <> ", and the walk jumps 0.51 more at 5000 ms",
    ),
    ScanRow(
      name: "a jump only in the last step",
      walk: Walked(place_at: straight(2.5, 10_100, 5.0), until_ms: 10_100),
      reading: walk_scan.Steps,
      verdict: Fail,
      step: #(5.2, 5.3),
      from_ms: Some(10_000),
      retrace: None,
      join: None,
      source: on_the_spot <> ", and the walk jumps 5 more at 10100 ms",
    ),
    ScanRow(
      name: "a jump only in the last step, the scan's end inside it",
      walk: Walked(place_at: straight(2.5, 10_100, 5.0), until_ms: 10_050),
      reading: walk_scan.Steps,
      verdict: Fail,
      step: #(5.2, 5.3),
      from_ms: Some(10_000),
      retrace: None,
      join: None,
      source: on_the_spot <> ", and the walk jumps 5 more at 10100 ms",
    ),
    ScanRow(
      name: "2.0 units in 100 ms at a speed of 2.5",
      walk: Walked(place_at: straight(20.0, 100_000, 0.0), until_ms: 10_100),
      reading: walk_scan.Steps,
      verdict: Fail,
      step: #(1.99, 2.01),
      from_ms: None,
      retrace: None,
      join: None,
      source: "a straight walk at 20 units a second travels 2.0 in 100 ms",
    ),
  ])
  // The bot's own scan of the same routes, through the kind 5s it is sent.
  assert_line_rows(
    rows: list.append(
      unscanned_rows(
        nothing: "No loop route of",
        other_check: #(6708, 1),
        others: " Not judged (kind 5s): 2 of walk mode 1, which check 4 judges.",
      ),
      [
        LineRow(
          name: "6705 as mode 2",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6705, 2)],
          verdict: Pass,
          words: [
            "): PASS. ",
            "Each distinct loop route (mode 2 or 5) of Creature2 24054 (the Scrab Striker) was scanned every 100 ms of the route for one lap and a step.",
            "Routes scanned: 1, from 1 kind 5s.",
            "spline 6705 at speed 2.5, a biggest step of 0.28 units (from ",
            " ms of the route), within the 0.75 allowed (the speed's travel in a step plus 0.5)",
          ],
          absent: ["jumps at its lap's end", "Not judged"],
        ),
        LineRow(
          name: "6705 as mode 5",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6705, 5)],
          verdict: Pass,
          words: [
            "): PASS. ",
            "Routes scanned: 1, from 1 kind 5s.",
            "spline 6705 at speed 2.5",
          ],
          absent: ["jumps at its lap's end"],
        ),
        LineRow(
          name: "6705 and 6707 as mode 2, 6705 sent twice, 6707 the closest",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6705, 2), #(6707, 2), #(6705, 2)],
          verdict: Pass,
          words: [
            "): PASS. ",
            "Routes scanned: 2, from 3 kind 5s.",
            "spline 6707 at speed 2.5, a biggest step of 0.46 units (from "
              <> int.to_string(79_400)
              <> " ms to 79500 ms of the route), within the 0.75 allowed",
          ],
          absent: ["jumps at its lap's end"],
        ),
        LineRow(
          name: "6708 as mode 2",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6708, 2)],
          verdict: Fail,
          words: [
            "): FAIL. ",
            "spline 6708 at speed 2.5, a biggest step of 56.54 units (from 46600 ms to 46700 ms of the route), over the 0.75 allowed",
            "jumps at its lap's end as the client draws it ("
              <> int.to_string(creature_route.jumping_open_loops)
              <> " spawn routes of the world database are such loops), so this FAIL can be the data.",
          ],
          absent: ["Not judged"],
        ),
        LineRow(
          name: "6708 among two loops that pass",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6705, 2), #(6708, 2), #(6707, 2)],
          verdict: Fail,
          words: [
            "): FAIL. ",
            "Routes scanned: 3, from 3 kind 5s.",
            "spline 6708 at speed 2.5",
          ],
          absent: [],
        ),
      ],
    ),
    prefix: "check 3 (a loop's next lap begins at its first point with no jump): ",
    check: creature_watch.LoopClosesItsLap,
  )
}

pub fn a_back_and_forth_walk_retraces_the_same_line_and_does_not_jump_and_passes_check_4_test() -> Nil {
  use <- owned_test.run(60_000)
  let trip_of = fn(spline_id) { route_walked(spline_id:, mode: 1, extra_ms: 0) }
  let on_the_spot = "a trip at 2.5 units a second travels 0.25 in 100 ms"
  assert_scan_rows(rows: [
    ScanRow(
      name: "real 6708 as mode 1",
      walk: trip_of(6708),
      reading: walk_scan.StepsAndRetrace,
      verdict: Pass,
      step: #(0.26, 0.28),
      from_ms: None,
      retrace: Some(#(0.0, 0.005)),
      join: None,
      source: "the speed's travel in a step, 0.25, with the curve's excess (6705's steps show up to 0.29); the way back is the mirror of the way out, which the route code draws",
    ),
    ScanRow(
      name: "real 6706 as mode 1",
      walk: trip_of(6706),
      reading: walk_scan.StepsAndRetrace,
      verdict: Pass,
      step: #(0.27, 0.29),
      from_ms: None,
      retrace: Some(#(0.0, 0.005)),
      join: None,
      source: "the speed's travel in a step, 0.25, with the curve's excess (6705's steps show up to 0.29); the way back is the mirror of the way out, which the route code draws",
    ),
    ScanRow(
      name: "a trip with no fault",
      walk: Walked(place_at: trip(0, 0.0, 0.0), until_ms: 20_000),
      reading: walk_scan.StepsAndRetrace,
      verdict: Pass,
      step: #(0.249, 0.251),
      from_ms: None,
      retrace: Some(#(0.0, 0.001)),
      join: None,
      source: on_the_spot,
    ),
    ScanRow(
      name: "a jump of 5 units back at the turn",
      walk: Walked(place_at: trip(0, -5.0, 0.0), until_ms: 20_000),
      reading: walk_scan.StepsAndRetrace,
      verdict: Fail,
      step: #(5.2, 5.3),
      from_ms: Some(10_000),
      retrace: Some(#(4.99, 5.01)),
      join: None,
      source: on_the_spot <> ", and the way back is 5 behind its mirror",
    ),
    ScanRow(
      name: "a hold of 2 s at the turn, which no step shows",
      walk: Walked(place_at: trip(2000, 0.0, 0.0), until_ms: 20_000),
      reading: walk_scan.StepsAndRetrace,
      verdict: Fail,
      step: #(0.249, 0.251),
      from_ms: None,
      retrace: Some(#(4.99, 5.01)),
      join: None,
      source: on_the_spot
        <> ", and the unit holds 2000 ms, 5 units of travel, at the turn",
    ),
    ScanRow(
      name: "a way back that drifts 0.49 units",
      walk: Walked(place_at: trip(0, 0.0, 0.49), until_ms: 20_000),
      reading: walk_scan.StepsAndRetrace,
      verdict: Pass,
      step: #(0.249, 0.26),
      from_ms: None,
      retrace: Some(#(0.489, 0.491)),
      join: None,
      source: on_the_spot <> ", and the way back drifts 0.49 by its end",
    ),
    ScanRow(
      name: "a way back that drifts 0.51 units",
      walk: Walked(place_at: trip(0, 0.0, 0.51), until_ms: 20_000),
      reading: walk_scan.StepsAndRetrace,
      verdict: Fail,
      step: #(0.249, 0.26),
      from_ms: None,
      retrace: Some(#(0.509, 0.511)),
      join: None,
      source: on_the_spot <> ", and the way back drifts 0.51 by its end",
    ),
  ])
  assert_line_rows(
    rows: list.append(
      unscanned_rows(
        nothing: "No back-and-forth route of",
        other_check: #(6705, 2),
        others: " Not judged (kind 5s): 2 of walk mode 2 or 5, which check 3 judges.",
      ),
      [
        LineRow(
          name: "6708 as mode 1",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6708, 1)],
          verdict: Pass,
          words: [
            "): PASS. ",
            "Each distinct back-and-forth route (mode 1) of Creature2 24054 (the Scrab Striker) was scanned every 100 ms of the route for one period (two passes).",
            "Routes scanned: 1, from 1 kind 5s.",
            "spline 6708 at speed 2.5, a biggest step of 0.27 units (from ",
            " ms of the route), within the 0.75 allowed (the speed's travel in a step plus 0.5), and a retrace gap of 0.0 units, within the 0.5 allowed.",
          ],
          absent: ["Not judged"],
        ),
        LineRow(
          name: "6708 and 6706 as mode 1, 6706 the closest",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6708, 1), #(6706, 1)],
          verdict: Pass,
          words: [
            "): PASS. ",
            "Routes scanned: 2, from 2 kind 5s.",
            "spline 6706 at speed 2.5, a biggest step of 0.28 units",
          ],
          absent: [],
        ),
        LineRow(
          name: "a loop kind 5 is not a trip",
          held_as: Some(creature_watch.scrab_striker),
          kind_5s: [#(6708, 2), #(6705, 5)],
          verdict: NotSeen,
          words: [
            "): NOT SEEN. ",
            "kind 5s read: 2.",
            " Not judged (kind 5s): 2 of walk mode 2 or 5, which check 3 judges.",
          ],
          absent: [],
        ),
      ],
    ),
    prefix: "check 4 (a back-and-forth walk goes to one end, turns and comes back on the same line with no jump): ",
    check: creature_watch.TripRetracesItsLine,
  )
}

// ---------------------------------------------------------------- C1 and C2

// What the tests of checks 10 and 12b read their expected values from.
// - The rows: the fixture rows of Spline2 6882, 6883, 6884 and 6885 (the routes of Creature2 25676, the hound, and
//   25677, its houndmaster, walked back and forth at 3.0 units a second; the hound's offset is (2, 0, 4), the
//   half floats' bits 0x4000, 0 and 0x4400, and the master's is 0) and of Spline2 2810 (the loop of Creature2 11945
//   and 51912, walked at 10.0 units a second with no offset). The play database's spawns 58746 to 58753 and 18138 and
//   18685 are the issue's evidence for them.
// - 4.4721 is the distance of (2, 0, 4), the square root of 20: two walkers on one route at equal times stand that
//   far apart.
// - The limits are this project's marked guesses: a gap within 0.5 of the expected one, a step of 100 ms and at
//   most the speed's travel in a step plus 0.5 units, and the expected gap of 0 for check 12b.

/// The speed of the walks of Creature2 11945's and 51912's spawns 18138 and 18685 in the play database, 10.0 units a
/// second.
const loop_speed = 10.0

/// The Time of a kind 5 of a walker that starts late in a row: 1000 ms after the first walker's.
const late_ms = 1000

/// A kind 5 the bot is sent for a unit held as a creature.
type Sent {
  Sent(
    unit_id: Int,
    creature_id: Int,
    spline_id: Int,
    mode: Int,
    time: Int,
    speed: Float,
    offset: #(Int, Int, Int),
  )
}

const no_offset = #(0, 0, 0)

/// A hound of Creature2 25676 on a back-and-forth route, drawn beside the route by the offset.
fn hound_sent(
  unit_id unit_id: Int,
  spline_id spline_id: Int,
  offset offset: #(Int, Int, Int),
) -> Sent {
  Sent(
    unit_id:,
    creature_id: creature_watch.hound,
    spline_id:,
    mode: 1,
    time: t0,
    speed: walks.pair_speed,
    offset:,
  )
}

/// A houndmaster of Creature2 25677 on the same kind of route, with no offset.
fn master_sent(unit_id unit_id: Int, spline_id spline_id: Int) -> Sent {
  Sent(
    unit_id:,
    creature_id: creature_watch.houndmaster,
    spline_id:,
    mode: 1,
    time: t0,
    speed: walks.pair_speed,
    offset: no_offset,
  )
}

/// A creature on a loop at the speed of spawns 18138 and 18685, with no offset, whose walk starts at `time`.
fn looper_sent(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  spline_id spline_id: Int,
  time time: Int,
) -> Sent {
  Sent(
    unit_id:,
    creature_id:,
    spline_id:,
    mode: 2,
    time:,
    speed: loop_speed,
    offset: no_offset,
  )
}

/// The four routes of the hounds beside their masters.
const hound_splines = [6885, 6883, 6882, 6884]

/// A hound and its master on each of the four splines, the hound of `bad_spline` drawn with no offset and every
/// other with the real one.
fn hound_pairs(bad_spline bad_spline: Int) -> List(Sent) {
  list.index_map(hound_splines, fn(spline_id, index) {
    let offset = case spline_id == bad_spline {
      True -> no_offset
      False -> walks.hound_offset
    }
    [
      hound_sent(unit_id: 7001 + 2 * index, spline_id:, offset:),
      master_sent(unit_id: 7002 + 2 * index, spline_id:),
    ]
  })
  |> list.flatten
}

/// The bot's book of the creatures shown and the watch after the kind 5s are sent, each as a walk at its Time.
fn sent_watch(
  routes routes: creature_watch.Routes,
  sent sent: List(Sent),
) -> #(creature_watch.Watch, creature_book.Book) {
  let creatures =
    list.fold(sent, creature_book.new(), fn(book, one) {
      let #(book, _) =
        creature_book.shown(
          book:,
          unit_id: one.unit_id,
          creature_id: one.creature_id,
        )
      creature_book.sighted(book:, creature_id: one.creature_id, at_ms: 0)
    })
  let watch =
    list.fold(sent, creature_watch.new(), fn(watch, one) {
      creature_watch.took_move(
        watch:,
        routes:,
        creatures:,
        unit_id: one.unit_id,
        commands: walks.walk(
          time: one.time,
          kind_5: walks.kind_5_beside(
            spline_id: one.spline_id,
            mode: one.mode,
            time_offset: 0,
            speed: one.speed,
            offset: one.offset,
          ),
        ),
      )
    })
  #(watch, creatures)
}

/// A row of what a pair check's line says of the kind 5s the bot is sent.
type TogetherRow {
  TogetherRow(
    name: String,
    sent: List(Sent),
    verdict: Verdict,
    words: List(String),
    absent: List(String),
  )
}

/// Each row's line starts with `prefix`, says the row's verdict, holds the row's words and none of its absent ones.
fn assert_together_rows(
  rows rows: List(TogetherRow),
  check check: creature_watch.PairCheck,
  prefix prefix: String,
) -> Nil {
  let routes = walks.fixture_routes()
  list.each(rows, fn(row) {
    let #(watch, creatures) = sent_watch(routes:, sent: row.sent)
    assert_line_says(
      name: row.name,
      line: creature_watch.pair_line(watch:, creatures:, check:),
      prefix:,
      verdict: row.verdict,
      words: row.words,
      absent: row.absent,
    )
  })
}

/// A gap that stays `size` units apart at every step.
fn steady_gap(size size: Float) -> walk_scan.Gap {
  walk_scan.Gap(smallest: size, smallest_ms: 0, biggest: size, biggest_ms: 0)
}

/// The verdict of a pair whose gap is `gap`, against the expected gap and with no walker's own steps in it.
fn gap_verdict(gap gap: walk_scan.Gap, expected expected: Float) -> Verdict {
  walk_scan.verdict(margin: walk_scan.pair_margin(gap:, expected:, walkers: []))
}

pub fn a_hound_beside_its_master_keeps_4_47_within_0_5_for_a_whole_trip_and_does_not_snap_at_a_turn_and_passes_check_10_test() -> Nil {
  use <- owned_test.run(60_000)
  let prefix =
    "check 10 (a hound walks beside its houndmaster along the same path): "
  let hound = "Creature2 25676 (the hound)"
  let master = "Creature2 25677 (the houndmaster)"
  assert_together_rows(check: creature_watch.HoundBesideMaster, prefix:, rows: [
    TogetherRow(
      name: "the four real routes, each hound 4.47 from its master",
      sent: hound_pairs(bad_spline: 0),
      verdict: Pass,
      words: [
        "): PASS. ",
        "Pairs judged: 4, from 8 walks.",
        "a gap from 4.47 to 4.47 units, against the expected 4.47 and within the 0.5 allowed",
        "within the 0.8 allowed",
      ],
      absent: ["Not judged"],
    ),
    TogetherRow(
      name: "a hound drawn with offset 0 stands on its master",
      sent: hound_pairs(bad_spline: 6885),
      verdict: Fail,
      words: [
        "): FAIL. ",
        "Pairs judged: 4, from 8 walks.",
        "spline 6885 (mode 1), a gap from 0.0 to 0.0 units, against the expected 4.47 and over the 0.5 allowed",
      ],
      absent: ["): PASS"],
    ),
    TogetherRow(
      name: "four pairs with one bad name its spline",
      sent: hound_pairs(bad_spline: 6882),
      verdict: Fail,
      words: [
        "): FAIL. ",
        "Pairs judged: 4, from 8 walks.",
        "spline 6882 (mode 1)",
      ],
      absent: ["): PASS"],
    ),
    TogetherRow(
      name: "a hound with no master",
      sent: [
        hound_sent(unit_id: 7001, spline_id: 6885, offset: walks.hound_offset),
      ],
      verdict: NotSeen,
      words: ["): NOT SEEN. ", "The bot was never shown " <> master <> "."],
      absent: ["): PASS", "): FAIL"],
    ),
    TogetherRow(
      name: "a master on another spline",
      sent: [
        hound_sent(unit_id: 7001, spline_id: 6885, offset: walks.hound_offset),
        master_sent(unit_id: 7002, spline_id: 6883),
      ],
      verdict: NotSeen,
      words: [
        "): NOT SEEN. ",
        "No pair of "
          <> hound
          <> " and "
          <> master
          <> " was judged; kind 5s read: 2.",
        " Not judged (units): 2 with no partner on its spline and mode.",
      ],
      absent: ["): PASS", "): FAIL"],
    ),
  ])
  // The expected gap is the distance of the two offsets, a constant of the check and not what a kind 5 carries.
  let master_offset = #(0.0, 0.0, 0.0)
  let expected =
    walk_scan.expected_gap(offset_a: #(2.0, 0.0, 4.0), offset_b: master_offset)
  let assert Ok(root_of_20) = float.square_root(20.0)
  assert place_support.near(left: expected, right: root_of_20)
    as "the expected gap of offsets (2, 0, 4) and (0, 0, 0) is the square root of 20"
  // The band: 4.97 is 0.4979 from 4.4721 and passes, 4.98 is 0.5079 from it and fails, on both sides of it.
  assert gap_verdict(gap: steady_gap(size: 4.97), expected:) == Pass
    as "a gap of 4.97 passes"
  assert gap_verdict(gap: steady_gap(size: 4.98), expected:) == Fail
    as "a gap of 4.98 fails"
  assert gap_verdict(gap: steady_gap(size: 3.98), expected:) == Pass
    as "a gap of 3.98 passes"
  assert gap_verdict(gap: steady_gap(size: 3.96), expected:) == Fail
    as "a gap of 3.96 fails"
  // A hound that stands 4.4721 from a master that stands still keeps its gap whichever side it is on, so a hound
  // whose offset flips at the turn keeps the gap; it is its own step across the turn, 2 times 4.4721, that fails.
  let master_place = fn(_) { master_offset }
  let hound_place = fn(turn_ms) {
    fn(elapsed_ms) {
      case elapsed_ms > turn_ms {
        True -> #(-2.0, 0.0, -4.0)
        False -> #(2.0, 0.0, 4.0)
      }
    }
  }
  let judged = fn(place_at) {
    let gap =
      walk_scan.pair_gap(
        place_a: place_at,
        place_b: master_place,
        from_ms: 0,
        until_ms: 20_000,
        step_ms:,
      )
    let hound_scan =
      walk_scan.scan(
        place_at:,
        from_ms: 0,
        until_ms: 20_000,
        step_ms:,
        reading: walk_scan.Steps,
      )
    let margin =
      walk_scan.pair_margin(gap:, expected:, walkers: [
        #(hound_scan, walks.pair_speed),
      ])
    #(gap, hound_scan, walk_scan.verdict(margin:))
  }
  let #(gap, hound_scan, verdict) = judged(hound_place(100_000))
  assert verdict == Pass as "a hound that keeps its side of the route passes"
  assert place_support.near(left: gap.smallest, right: root_of_20)
    && place_support.near(left: gap.biggest, right: root_of_20)
    as "the gap stays 4.4721 at every step"
  assert place_support.near(left: hound_scan.step.size, right: 0.0)
    as "a hound that stands has no step"
  let #(gap, hound_scan, verdict) = judged(hound_place(10_000))
  assert verdict == Fail as "a hound whose offset flips at the turn fails"
  assert place_support.near(left: gap.biggest, right: root_of_20)
    as "the flip leaves the gap at 4.4721"
  let assert Ok(root_of_80) = float.square_root(80.0)
  assert place_support.near(left: hound_scan.step.size, right: root_of_80)
    as "the flip is a step of 8.94, the distance of (2, 0, 4) and (-2, 0, -4)"
  assert hound_scan.step.from_ms == 10_000
    as "the flip's step begins at the last place before the turn"
}

pub fn the_two_walkers_of_spline_2810_close_their_lap_and_stay_together_and_pass_the_walk_half_of_check_12b_test() -> Nil {
  use <- owned_test.run(60_000)
  let prefix =
    "check 12b (the walk half: two creatures on one loop walk the lap and keep their gap): "
  let bruiser = "Creature2 11945 (the Bruiser)"
  let survivor = "Creature2 51912 (the crash survivor)"
  let on_2810 = fn(time) {
    [
      looper_sent(
        unit_id: 7001,
        creature_id: creature_watch.bruiser,
        spline_id: 2810,
        time: t0,
      ),
      looper_sent(
        unit_id: 7002,
        creature_id: creature_watch.crash_survivor,
        spline_id: 2810,
        time:,
      ),
    ]
  }
  assert_together_rows(
    check: creature_watch.BruiserWithSurvivor,
    prefix:,
    rows: [
      TogetherRow(
        name: "both walk the real 2810 together",
        sent: on_2810(t0),
        verdict: Pass,
        words: [
          "): PASS. ",
          "Pairs judged: 1, from 2 walks.",
          "spline 2810 (mode 2), a gap from 0.0 to 0.0 units, against the expected 0.0 and within the 0.5 allowed",
          "within the 1.5 allowed",
        ],
        absent: ["Not judged"],
      ),
      TogetherRow(
        name: "a second walker 1000 ms late",
        sent: on_2810(t0 + late_ms),
        verdict: Fail,
        words: [
          "): FAIL. ",
          "Pairs judged: 1, from 2 walks.",
          "spline 2810 (mode 2)",
          "over the 0.5 allowed",
        ],
        absent: ["): PASS"],
      ),
      TogetherRow(
        name: "one walker only",
        sent: [
          looper_sent(
            unit_id: 7001,
            creature_id: creature_watch.bruiser,
            spline_id: 2810,
            time: t0,
          ),
        ],
        verdict: NotSeen,
        words: ["): NOT SEEN. ", "The bot was never shown " <> survivor <> "."],
        absent: ["): PASS", "): FAIL"],
      ),
      TogetherRow(
        name: "a 11945 on spline 2787 with a 51912 on 2810",
        sent: [
          looper_sent(
            unit_id: 7001,
            creature_id: creature_watch.bruiser,
            spline_id: 2787,
            time: t0,
          ),
          looper_sent(
            unit_id: 7002,
            creature_id: creature_watch.crash_survivor,
            spline_id: 2810,
            time: t0,
          ),
        ],
        verdict: NotSeen,
        words: [
          "): NOT SEEN. ",
          "No pair of "
            <> bruiser
            <> " and "
            <> survivor
            <> " was judged; kind 5s read: 2.",
          " Not judged (kind 5s): 1 with no route built from it.",
          " Not judged (units): 1 with no partner on its spline and mode.",
        ],
        absent: ["): PASS", "): FAIL"],
      ),
      TogetherRow(
        name: "a pair on a loop other than 2810",
        sent: [
          looper_sent(
            unit_id: 7001,
            creature_id: creature_watch.bruiser,
            spline_id: 6705,
            time: t0,
          ),
          looper_sent(
            unit_id: 7002,
            creature_id: creature_watch.crash_survivor,
            spline_id: 6705,
            time: t0,
          ),
        ],
        verdict: NotSeen,
        words: [
          "): NOT SEEN. ",
          " Not judged (units): 2 on a spline other than 2810.",
        ],
        absent: ["): PASS", "): FAIL"],
      ),
    ],
  )
  // The expected gap of two walkers with no offset is 0, a marked guess of the check (the list gives none).
  assert place_support.near(
    left: walk_scan.expected_gap(offset_a: #(0.0, 0.0, 0.0), offset_b: #(
      0.0,
      0.0,
      0.0,
    )),
    right: 0.0,
  )
    as "the expected gap of two walkers with no offset is 0"
}

pub fn the_expected_gap_of_two_offsets_is_their_horizontal_distance_since_the_route_draws_no_offset_height_test() -> Nil {
  use <- owned_test.run(60_000)
  // `creature_route.drawn` keeps the route's height and ignores the offset's y, so two walkers at one place of one
  // route stand apart by the horizontal distance of their offsets only.
  assert place_support.near(
    left: walk_scan.expected_gap(offset_a: #(0.0, 0.0, 0.0), offset_b: #(
      3.0,
      5.0,
      4.0,
    )),
    right: 5.0,
  )
    as "offsets (0, 0, 0) and (3, 5, 4) are 5 apart on the ground, not 7.07"
  assert place_support.near(
    left: walk_scan.expected_gap(offset_a: #(2.0, 0.0, 4.0), offset_b: #(
      2.0,
      3.0,
      4.0,
    )),
    right: 0.0,
  )
    as "offsets that differ in y only are 0 apart"
}

pub fn a_unit_beside_two_of_its_partners_kind_is_counted_as_beside_them_and_not_as_having_two_test() -> Nil {
  use <- owned_test.run(60_000)
  let prefix =
    "check 10 (a hound walks beside its houndmaster along the same path): "
  assert_together_rows(check: creature_watch.HoundBesideMaster, prefix:, rows: [
    TogetherRow(
      name: "two hounds and one master on one spline and mode",
      sent: [
        hound_sent(unit_id: 7001, spline_id: 6885, offset: walks.hound_offset),
        master_sent(unit_id: 7002, spline_id: 6885),
        hound_sent(unit_id: 7003, spline_id: 6885, offset: walks.hound_offset),
      ],
      verdict: NotSeen,
      words: [
        " Not judged (units): 2 of a creature that has two units on its spline and mode, 1 beside a creature that has two units on its spline and mode.",
      ],
      absent: ["): PASS", "): FAIL", "3 of a creature"],
    ),
    TogetherRow(
      name: "two hounds and two masters on one spline and mode",
      sent: [
        hound_sent(unit_id: 7001, spline_id: 6885, offset: walks.hound_offset),
        master_sent(unit_id: 7002, spline_id: 6885),
        hound_sent(unit_id: 7003, spline_id: 6885, offset: walks.hound_offset),
        master_sent(unit_id: 7004, spline_id: 6885),
      ],
      verdict: NotSeen,
      words: [
        " Not judged (units): 4 of a creature that has two units on its spline and mode.",
      ],
      absent: ["): PASS", "): FAIL", "beside a creature"],
    ),
    TogetherRow(
      name: "two hounds on one spline and a master on another",
      sent: [
        hound_sent(unit_id: 7001, spline_id: 6885, offset: walks.hound_offset),
        hound_sent(unit_id: 7003, spline_id: 6885, offset: walks.hound_offset),
        master_sent(unit_id: 7002, spline_id: 6883),
      ],
      verdict: NotSeen,
      words: [" Not judged (units): 3 with no partner on its spline and mode."],
      absent: ["): PASS", "): FAIL", "of a creature that has two units"],
    ),
  ])
}

pub fn a_pair_whose_unit_is_removed_is_no_pair_and_a_unit_shown_again_is_judged_anew_test() -> Nil {
  use <- owned_test.run(60_000)
  let routes = walks.fixture_routes()
  let #(watch, creatures) =
    sent_watch(routes:, sent: [
      hound_sent(unit_id: 7001, spline_id: 6885, offset: walks.hound_offset),
      master_sent(unit_id: 7002, spline_id: 6885),
    ])
  let line = fn(watch) {
    creature_watch.pair_line(
      watch:,
      creatures:,
      check: creature_watch.HoundBesideMaster,
    )
  }
  assert string.contains(line(watch), "): PASS. ") as line(watch)
  let alone = creature_watch.removed(watch:, unit_id: 7001)
  assert string.contains(line(alone), "): NOT SEEN. ") as line(alone)
  assert string.contains(
    line(alone),
    " Not judged (units): 1 with no partner on its spline and mode.",
  )
    as line(alone)
}

pub fn a_master_and_a_striker_on_one_route_keep_what_each_checks_line_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  let routes = walks.fixture_routes()
  // The same route key (spline, mode, speed, offset): the master's walk is read for its steps by check 10, the
  // striker's for its steps and its retrace gap by check 4.
  let on_one_route = fn(creature_id, unit_id) {
    Sent(
      unit_id:,
      creature_id:,
      spline_id: 6885,
      mode: 1,
      time: t0,
      speed: walks.pair_speed,
      offset: no_offset,
    )
  }
  let #(watch, creatures) =
    sent_watch(routes:, sent: [
      on_one_route(creature_watch.houndmaster, 7001),
      on_one_route(creature_watch.scrab_striker, 7002),
    ])
  let line =
    creature_watch.route_line(
      watch:,
      creatures:,
      check: creature_watch.TripRetracesItsLine,
    )
  assert string.contains(line, "a retrace gap of") as line
}
