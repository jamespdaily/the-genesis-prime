//// Where the map's time goes, as `load_moves -- 200 meter` prints it (`load/load_work`).
//// Three layers.
//// - The printed figures, from planted counts: a row's time a call and a move sent, the parts
////   of Moved under Moved and out of the total, the share of one core, the nanoseconds a
////   reduction, the reductions a frame of each class and the processes left out of it.
//// - The rows against the map: each row names a function of the compiled map module, and every
////   kind of the map's `Message` has a row.
//// - The meter against a real map and a planted function, in a node where no other test traces
////   (trace patterns are the VM's, so these tests are serial): the calls it counts of `moved`
////   are the moves sent, a function that waits shows no time, and a run without the word sets
////   no pattern.
//// Expected values come from these places.
//// - Erlang's `erlang:trace_pattern` `call_time`: the count of calls and the time a function
////   was running in them, not the time it was scheduled out, and no trace message is sent.
//// - The arithmetic of the examples: 2,500 us over 1,000 calls is 2.5 us a call, over 400 moves
////   6.25 us, which prints as 6.3; 1,800,000 us in a window of 10 s is 18 % of one core; 1.8e9 ns
////   over 150,000,000 reductions is 12 ns a reduction.

import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import load/load_work.{
  type Counted, type Metered, type Row, type Timed, Counted, Pids, Target,
}
import simplifile
import support/planted_work
import support/world_support
import support/world_watch_support
import tools/owned_test
import unitest

fn timed_of(timed timed: List(Timed), kind kind: String) -> Timed {
  let assert Ok(found) = list.find(timed, fn(row) { row.kind == kind })
    as { "a row of the kind " <> kind }
  found
}

pub fn row_prints_calls_microseconds_per_call_and_per_move_sent_test() -> Nil {
  use <- owned_test.run(5000)
  let text =
    load_work.row_text(
      timed: load_work.Timed(kind: "Moved", calls: 1000, us: 2500, parts: []),
      moves_sent: 400,
    )
  assert string.contains(text, "Moved") as "the row names its kind"
  assert string.contains(text, "1000 calls") as "the row prints its calls"
  assert string.contains(text, "2.5 us a call")
    as "2,500 us over 1,000 calls is 2.5 us a call"
  assert string.contains(text, "6.3 us a move sent")
    as "2,500 us over 400 moves sent is 6.25 us, printed 6.3"
}

pub fn row_with_no_calls_prints_a_dash_not_a_division_test() -> Nil {
  use <- owned_test.run(5000)
  let text =
    load_work.row_text(
      timed: load_work.Timed(kind: "Ready", calls: 0, us: 0, parts: []),
      moves_sent: 0,
    )
  assert string.contains(text, "- us a call") as "no calls print a dash"
  assert string.contains(text, "- us a move sent")
    as "no moves sent print a dash"
}

pub fn parts_of_moved_print_under_moved_and_not_in_the_total_test() -> Nil {
  use <- owned_test.run(5000)
  let timed =
    load_work.timed(counted: [
      Counted(function: "moved", arity: 5, calls: 100, us: 900),
      Counted(function: "pair_decided", arity: 4, calls: 19_900, us: 500),
      Counted(function: "ready", arity: 4, calls: 10, us: 50),
    ])
  let moved = timed_of(timed:, kind: "Moved")
  assert moved.calls == 100 as "Moved's calls are its own handler's"
  assert moved.us == 1400
    as "Moved's time is its own 900 us and its part's 500 us"
  assert list.map(moved.parts, fn(part) { part.us }) == [500]
    as "the part is listed with Moved, with its own time"
  assert load_work.total_us(timed:) == 1450
    as "the total counts the part once, inside Moved: 1,400 + 50, not 1,950"
  let lines = load_work.lines(timed:, moves_sent: 100)
  let assert Ok(moved_at) =
    list.index_map(lines, fn(line, at) { #(line, at) })
    |> list.find(fn(pair) { string.starts_with(pair.0, "Moved") })
    |> result.map(fn(pair) { pair.1 })
    as "a line for Moved"
  let assert [part_line, ..] = list.drop(lines, moved_at + 1)
  assert string.starts_with(part_line, "  ")
    as "the part's line is indented beneath Moved's"
}

pub fn work_share_of_a_core_and_ns_per_reduction_are_computed_from_the_rows_test() -> Nil {
  use <- owned_test.run(5000)
  let timed =
    load_work.timed(counted: [
      Counted(function: "moved", arity: 5, calls: 1000, us: 1_800_000),
    ])
  let text =
    load_work.share_line(timed:, window_ms: 10_000, reductions: 150_000_000)
  assert string.contains(text, "18.0%")
    as "1,800,000 us in 10,000 ms is 18 % of one core"
  assert string.contains(text, "12.0 ns")
    as "1.8e9 ns over 150,000,000 reductions is 12 ns a reduction"
}

pub fn reductions_a_frame_counts_each_class_by_the_frames_sent_in_the_window_test() -> Nil {
  use <- owned_test.run(5000)
  let alone = fn(count) { dict.from_list([#("<0.1.0>", count)]) }
  assert string.contains(
    load_work.frame_line(
      class: "units",
      first: alone(1000),
      last: alone(3989),
      frames: 1000,
    ),
    "2.989",
  )
    as "2,989 reductions over 1,000 frames is 2.989, to three decimals under 10"
  let line =
    load_work.frame_line(
      class: "shells",
      first: alone(0),
      last: alone(724_500),
      frames: 1000,
    )
  assert string.contains(line, "724.5")
    as "724,500 reductions over 1,000 frames is 724.5, to one decimal from 10"
  assert string.contains(line, "shells") as "the line names its class"
}

pub fn a_process_missing_at_one_read_is_counted_ended_and_left_out_of_the_figure_test() -> Nil {
  use <- owned_test.run(5000)
  let first = dict.from_list([#("a", 0), #("b", 0), #("gone", 500_000)])
  let last = dict.from_list([#("a", 1000), #("b", 1989), #("new", 77_000)])
  let line = load_work.frame_line(class: "units", first:, last:, frames: 1000)
  assert string.contains(line, "2.989")
    as "only the two processes at both reads count: 1,000 + 1,989 over 1,000 frames"
  assert string.contains(line, "2 processes")
  assert string.contains(line, "1 ended before the second read")
  assert string.contains(line, "1 started after the first")
}

pub fn no_frames_in_the_window_prints_no_figure_test() -> Nil {
  use <- owned_test.run(5000)
  let alone = fn(count) { dict.from_list([#("a", count)]) }
  assert string.contains(
    load_work.frame_line(
      class: "map",
      first: alone(0),
      last: alone(500),
      frames: 0,
    ),
    "no figure",
  )
    as "no frames sent: no division, no figure"
}

@external(erlang, "map_functions_ffi", "functions")
fn functions_of(module: String) -> List(#(String, Int))

pub fn every_handler_row_names_a_function_of_the_compiled_map_module_test() -> Nil {
  use <- owned_test.run(10_000)
  let compiled = functions_of(load_work.map_module())
  let targets = load_work.targets()
  assert targets != [] as "the meter has functions to count"
  list.each(targets, fn(target) {
    assert target.module == load_work.map_module()
    assert list.contains(compiled, #(target.function, target.arity))
      as {
        "the compiled map module has "
        <> target.function
        <> " of arity "
        <> string.inspect(target.arity)
      }
  })
}

/// A variant's line in the type: two spaces in, and a capital letter first.
fn variant_of(line line: String) -> Result(String, Nil) {
  let indented =
    string.starts_with(line, "  ") && !string.starts_with(line, "   ")
  let name = case string.split(string.trim(line), "(") {
    [name, ..] -> name
    [] -> ""
  }
  let capital =
    string.slice(name, 0, 1) != string.lowercase(string.slice(name, 0, 1))
  case indented && capital && !string.starts_with(name, "///") {
    True -> Ok(name)
    False -> Error(Nil)
  }
}

/// The source of the map's message module.
fn map_messages() -> String {
  let assert Ok(source) = simplifile.read("src/genesis_prime/map/message.gleam")
    as "the map's message module"
  source
}

/// The variants of the type `type_name` in `source`.
fn variants_of(
  source source: String,
  type_name type_name: String,
) -> List(String) {
  let assert [_, after] =
    string.split(source, "\npub type " <> type_name <> " {\n")
    as { "the " <> type_name <> " type" }
  let assert [body, ..] = string.split(after, "\n}\n")
  list.filter_map(string.split(body, "\n"), fn(line) { variant_of(line:) })
}

/// The kinds of input the map handles: the variants of its `Message` but `Tells`, which holds
/// the variants of `Told`, and of `Told` but `FromCharacter`, which holds the variants of
/// `CharacterTold`; the two wrappers have no handler of their own.
fn message_variants(source source: String) -> List(String) {
  list.append(
    list.filter(variants_of(source:, type_name: "Message"), fn(variant) {
      variant != "Tells"
    }),
    list.append(
      list.filter(variants_of(source:, type_name: "Told"), fn(variant) {
        variant != "FromCharacter"
      }),
      variants_of(source:, type_name: "CharacterTold"),
    ),
  )
}

/// The types of `types` that the reader finds no variant of in `source`. A stub.
fn types_without_variants(
  source _source: String,
  types _types: List(String),
) -> List(String) {
  []
}

pub fn a_type_the_reader_finds_no_variant_of_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  // The variant of the second type is indented too far for the reader.
  let source =
    "\npub type Told {\n  Moved(x: Int)\n}\n\npub type CharacterTold {\n    Chatted\n}\n"
  assert types_without_variants(source:, types: ["Told", "CharacterTold"])
    == ["CharacterTold"]
}

pub fn every_message_the_rule_handles_has_a_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let source = map_messages()
  let variants = message_variants(source:)
  assert types_without_variants(source:, types: [
      "Message", "Told", "CharacterTold",
    ])
    == []
    as "the reader finds a variant of each type"
  // `TalkedInCopy`, a player's talk that an event's goal holds, makes them 33.
  assert list.length(variants) == 33
    as {
      "the Message, Told and CharacterTold types have 33 variants but Tells and FromCharacter, found "
      <> string.join(variants, " ")
    }
  assert list.contains(variants_of(source:, type_name: "Message"), "Tells")
    as "the Message type holds the tells in Tells"
  assert list.contains(variants_of(source:, type_name: "Told"), "FromCharacter")
    as "the Told type holds the character's tells in FromCharacter"
  let named =
    list.filter_map(load_work.rows(), fn(row: Row) {
      option.to_result(row.variant, Nil)
    })
  list.each(variants, fn(variant) {
    assert list.contains(named, variant)
      as { "a handler row for the message " <> variant }
  })
  list.each(load_work.rows(), fn(row: Row) {
    assert row.handlers != []
      as { "the row " <> row.kind <> " names a handler" }
  })
}

/// A map with five players in sight of each other, and the meter on it while `moves` of
/// moves are sent and the map has taken them all.
fn metered_moves(moves moves: Int) -> Metered {
  let world = world_watch_support.driven_world()
  let run = world_watch_support.started(world)
  list.each([1, 2, 3, 4, 5], fn(id) {
    world_support.connection_that_keeps_nothing(world:, id:)
    let _unit = world_watch_support.join(run:, connection: id)
    Nil
  })
  let meter =
    load_work.start(targets: load_work.targets(), find: fn() {
      Pids(maps: [run.pid], units: [], creatures: [], shells: [])
    })
  list.repeat(Nil, moves)
  |> list.index_map(fn(_, index) {
    let at = index + 1
    world_watch_support.moved_to(
      run:,
      connection: 1 + at % 5,
      x: 100.0 +. int.to_float(at),
      z: 0.0,
      seq: at,
    )
  })
  // The leave is an ask the map answers after every move sent before it.
  world_watch_support.left(run:, connection: 5)
  let metered = load_work.stop(meter)
  world_support.stop(world:)
  metered
}

fn last_counted(
  metered metered: Metered,
  function function: String,
) -> Counted {
  let assert Ok(reading) = list.last(metered.readings) as "a last reading"
  let assert Ok(found) =
    list.find(reading.counted, fn(counted) { counted.function == function })
    as { "a count of " <> function }
  found
}

pub fn moved_calls_counted_equal_the_moves_sent_to_a_real_map_test() -> Nil {
  use <- owned_test.run(60_000)
  // Trace patterns are the VM's: no other test may trace while this one does.
  use <- unitest.tag("serial")
  let metered = metered_moves(moves: 40)
  assert last_counted(metered:, function: "moved").calls == 40
    as "the meter counted one call of the private handler per move the test sent"
  assert metered.trace_messages == 0
    as "call_time sends no trace message to the tracer"
}

pub fn a_function_that_takes_time_shows_time_in_the_meter_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let waits =
    Target(module: "support@planted_work", function: "waits", arity: 1)
  let works =
    Target(module: "support@planted_work", function: "works", arity: 1)
  let rounds = 5_000_000
  let this = process.self()
  let meter =
    load_work.start(targets: [waits, works], find: fn() {
      Pids(maps: [this], units: [], creatures: [], shells: [])
    })
  // Each wait is for a process that works the same rounds the test process works once after:
  // the three waits are blocked for about three times the time of the work, and are not traced.
  list.each([1, 2, 3], fn(_) {
    let answer = process.new_subject()
    let _helper =
      process.spawn_unlinked(fn() {
        process.send(answer, planted_work.works(rounds:))
      })
    let _sum = planted_work.waits(answer:)
    Nil
  })
  let _sum = planted_work.works(rounds:)
  let metered = load_work.stop(meter)
  let waited = last_counted(metered:, function: "waits")
  assert waited.calls == 3 as "the three waits were counted"
  let worked = last_counted(metered:, function: "works")
  assert worked.calls == 1
    as "only the test process is traced: the helpers' own calls are not counted"
  assert worked.us >= 1000
    as "5,000,000 rounds of adding is more than 1 ms of running"
  assert waited.us < worked.us
    as "three waits for as long as the work took read less than the work: the meter counts running time, not waiting"
}

pub fn a_run_without_meter_sets_no_trace_pattern_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("serial")
  let world = world_watch_support.driven_world()
  let _run = world_watch_support.started(world)
  let moved =
    Target(module: load_work.map_module(), function: "moved", arity: 5)
  assert !load_work.counting(target: moved)
    as "a run that does not say meter counts no call of the map's handlers"
  world_support.stop(world:)
  Nil
}
