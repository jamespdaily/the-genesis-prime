//// The two charts of the history as the SVG text they draw: each sample is
//// placed by the time it was seen (the chart is 720 units wide for the hour
//// that ends now), a line is cut where the history cuts it, a sample with no
//// value is a gap and never a zero, and a chart with no sample says so in
//// words. The busy chart has a fixed 0 to 100 % scale; memory and the process
//// count are each drawn on their own range, with both ends in the label.

import genesis_prime/platform/health/report as health_report
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre/element
import tools/dashboard/history.{
  type History, type Sample, History, Sample, Segment,
}
import tools/dashboard/load_chart
import tools/owned_test

/// The window the charts show: an hour.
const hour_ms = 3_600_000

/// One MiB in bytes.
const mib = 1_048_576

/// A sample seen at `at` with the busy share, memory in MiB and process count
/// given; the rest are the same in every sample.
fn sample(
  at at: Int,
  busy busy: Option(Float),
  mib megabytes: Int,
  processes processes: Int,
) -> Sample {
  Sample(
    at_ms: at,
    generation: 1,
    seq: at / 1000,
    uptime_ms: at,
    busy_share: busy,
    memory_bytes: megabytes * mib,
    processes:,
    log: Some(health_report.Counts(warning: 0, error: 0, critical_or_worse: 0)),
  )
}

/// A sample with a busy share only (memory and processes are not drawn).
fn busy_at(at: Int, busy: Option(Float)) -> Sample {
  sample(at:, busy:, mib: 100, processes: 1000)
}

fn segment(folder: String, samples: List(Sample)) -> history.Segment {
  Segment(folder:, generation: 1, samples:)
}

fn ring(segments: List(history.Segment)) -> History {
  History(segments:)
}

/// What each opening `<tag ` of the picture holds, up to its `>`.
fn opening_tags(svg: String, tag: String) -> List(String) {
  case string.split(svg, "<" <> tag <> " ") {
    [_before, ..after] ->
      list.map(after, fn(piece) {
        case string.split(piece, ">") {
          [inside, ..] -> inside
          [] -> ""
        }
      })
    [] -> []
  }
}

/// The value of the attribute `name` in one opening tag, or "" when it has none.
fn attribute(tag: String, name: String) -> String {
  case string.split(tag, name <> "=\"") {
    [_before, after, ..] ->
      case string.split(after, "\"") {
        [value, ..] -> value
        [] -> ""
      }
    _ -> ""
  }
}

/// Every polyline as its class and its points, in the order drawn.
fn lines(svg: String) -> List(#(String, String)) {
  list.map(opening_tags(svg, "polyline"), fn(tag) {
    #(attribute(tag, "class"), attribute(tag, "points"))
  })
}

/// Every dot as its x and y, in the order drawn.
fn dots(svg: String) -> List(#(String, String)) {
  list.map(opening_tags(svg, "circle"), fn(tag) {
    #(attribute(tag, "cx"), attribute(tag, "cy"))
  })
}

type Chart {
  Busy
  Size
}

/// One chart of a history at a time: the lines and dots it draws, the words it
/// must hold and must not hold, and its `aria-label`.
type Row {
  Row(
    name: String,
    chart: Chart,
    history: History,
    now: Int,
    lines: List(#(String, String)),
    dots: List(#(String, String)),
    has: List(String),
    lacks: List(String),
    label: String,
  )
}

fn drawn(row: Row) -> String {
  case row.chart {
    Busy -> load_chart.busy(history: row.history, now_ms: row.now)
    Size -> load_chart.size(history: row.history, now_ms: row.now)
  }
  |> element.to_string
}

pub fn a_chart_places_each_sample_by_time_and_cuts_its_line_where_the_history_does_test() -> Nil {
  use <- owned_test.run(5000)
  let busy_label = "Scheduler busy, last hour, scale 0 to 100 %"
  let size_label = "Memory and processes, last hour, each on its own range"
  let rows = [
    // Busy: no sample says so in words and draws nothing.
    Row(
      name: "busy with no sample says so and draws nothing",
      chart: Busy,
      history: ring([]),
      now: hour_ms,
      lines: [],
      dots: [],
      has: [">No sample yet<", ">100 %<", ">0 %<"],
      lacks: [],
      label: "Scheduler busy: no sample yet",
    ),
    // Busy: one sample is a dot, placed by its time on the fixed scale.
    Row(
      name: "one busy sample is a dot at its time on the fixed scale",
      chart: Busy,
      history: ring([segment("a", [busy_at(hour_ms, Some(0.25))])]),
      now: hour_ms,
      lines: [],
      dots: [#("720.0", "75.0")],
      has: [">100 %<", ">0 %<"],
      lacks: ["No sample yet"],
      label: busy_label <> ": newest 25.0 %",
    ),
    // Busy: two samples are one line, the older one to the left.
    Row(
      name: "two busy samples are one line",
      chart: Busy,
      history: ring([
        segment("a", [
          busy_at(3_540_000, Some(0.5)),
          busy_at(hour_ms, Some(0.93)),
        ]),
      ]),
      now: hour_ms,
      lines: [#("series busy", "708.0,50.0 720.0,7.0")],
      dots: [],
      has: [],
      lacks: ["No sample yet"],
      label: busy_label <> ": newest 93.0 %",
    ),
    // Busy: the scale is fixed, whatever the samples hold.
    Row(
      name: "the busy scale is 0 to 100 % whatever the samples hold",
      chart: Busy,
      history: ring([
        segment("a", [
          busy_at(3_590_000, Some(0.0)),
          busy_at(hour_ms, Some(1.0)),
        ]),
      ]),
      now: hour_ms,
      lines: [#("series busy", "718.0,100.0 720.0,0.0")],
      dots: [],
      has: [],
      lacks: [],
      label: busy_label <> ": newest 100.0 %",
    ),
    // Busy: a sample with no share is a gap that cuts the line.
    Row(
      name: "a sample with no busy share cuts the line and is never a zero",
      chart: Busy,
      history: ring([
        segment("a", [
          busy_at(3_420_000, Some(0.2)),
          busy_at(3_480_000, Some(0.4)),
          busy_at(3_540_000, None),
          busy_at(hour_ms, Some(0.6)),
        ]),
      ]),
      now: hour_ms,
      lines: [#("series busy", "684.0,80.0 696.0,60.0")],
      dots: [#("720.0", "40.0")],
      has: [],
      lacks: [],
      label: busy_label <> ": newest 60.0 %",
    ),
    Row(
      name: "a newest sample with no busy share says so in the label",
      chart: Busy,
      history: ring([
        segment("a", [
          busy_at(3_540_000, Some(0.5)),
          busy_at(hour_ms, None),
        ]),
      ]),
      now: hour_ms,
      lines: [],
      dots: [#("708.0", "50.0")],
      has: [],
      lacks: [],
      label: busy_label <> ": newest not sampled",
    ),
    // Busy: two segments are two lines, not one joined across the cut.
    Row(
      name: "two segments are two lines",
      chart: Busy,
      history: ring([
        segment("a", [
          busy_at(3_420_000, Some(0.2)),
          busy_at(3_480_000, Some(0.4)),
        ]),
        segment("b", [
          busy_at(3_540_000, Some(0.6)),
          busy_at(hour_ms, Some(0.8)),
        ]),
      ]),
      now: hour_ms,
      lines: [
        #("series busy", "684.0,80.0 696.0,60.0"),
        #("series busy", "708.0,40.0 720.0,20.0"),
      ],
      dots: [],
      has: [],
      lacks: [],
      label: busy_label <> ": newest 80.0 %",
    ),
    // Busy: only samples inside the hour are drawn.
    Row(
      name: "a sample an hour old is not drawn and one just inside is",
      chart: Busy,
      history: ring([
        segment("a", [
          busy_at(400_000, Some(0.5)),
          busy_at(401_000, Some(0.5)),
          busy_at(4_000_000, Some(0.1)),
        ]),
      ]),
      now: 4_000_000,
      lines: [#("series busy", "0.2,50.0 720.0,90.0")],
      dots: [],
      has: [],
      lacks: [],
      label: busy_label <> ": newest 10.0 %",
    ),
    // Size: no sample says so in words and draws nothing.
    Row(
      name: "size with no sample says so and draws nothing",
      chart: Size,
      history: ring([]),
      now: hour_ms,
      lines: [],
      dots: [],
      has: [">No sample yet<"],
      lacks: ["Memory 0", "Processes 0"],
      label: "Memory and processes: no sample yet",
    ),
    // Size: each line on its own min to max range, both ends in the label.
    Row(
      name: "memory and processes are each on their own range",
      chart: Size,
      history: ring([
        segment("a", [
          sample(at: 3_480_000, busy: None, mib: 100, processes: 1000),
          sample(at: 3_540_000, busy: None, mib: 125, processes: 1750),
          sample(at: hour_ms, busy: None, mib: 200, processes: 2000),
        ]),
      ]),
      now: hour_ms,
      lines: [
        #("series memory", "696.0,100.0 708.0,75.0 720.0,0.0"),
        #("series processes", "696.0,100.0 708.0,25.0 720.0,0.0"),
      ],
      dots: [],
      has: [">Memory 100.0 to 200.0 MiB<", ">Processes 1000 to 2000<"],
      lacks: ["No sample yet"],
      label: size_label
        <> ": memory 100.0 to 200.0 MiB, newest 200.0 MiB; processes 1000 to 2000, newest 2000.",
    ),
    // Size: a falling line reads from the top of its range to the bottom.
    Row(
      name: "a falling memory line runs from the top of its range to the bottom",
      chart: Size,
      history: ring([
        segment("a", [
          sample(at: 3_540_000, busy: None, mib: 300, processes: 50),
          sample(at: hour_ms, busy: None, mib: 100, processes: 80),
        ]),
      ]),
      now: hour_ms,
      lines: [
        #("series memory", "708.0,0.0 720.0,100.0"),
        #("series processes", "708.0,100.0 720.0,0.0"),
      ],
      dots: [],
      has: [">Memory 100.0 to 300.0 MiB<", ">Processes 50 to 80<"],
      lacks: [],
      label: size_label
        <> ": memory 100.0 to 300.0 MiB, newest 100.0 MiB; processes 50 to 80, newest 80.",
    ),
    // Size: one sample is a dot at the middle of a range with no width.
    Row(
      name: "one size sample is a dot at the middle of its range",
      chart: Size,
      history: ring([
        segment("a", [
          sample(at: hour_ms, busy: None, mib: 100, processes: 1000),
        ]),
      ]),
      now: hour_ms,
      lines: [],
      dots: [#("720.0", "50.0"), #("720.0", "50.0")],
      has: [">Memory 100.0 to 100.0 MiB<", ">Processes 1000 to 1000<"],
      lacks: [],
      label: size_label
        <> ": memory 100.0 to 100.0 MiB, newest 100.0 MiB; processes 1000 to 1000, newest 1000.",
    ),
    // Size: two segments are two lines of each kind on one range.
    Row(
      name: "two segments are two lines of each kind on one range",
      chart: Size,
      history: ring([
        segment("a", [
          sample(at: 3_420_000, busy: None, mib: 100, processes: 10),
          sample(at: 3_480_000, busy: None, mib: 200, processes: 20),
        ]),
        segment("b", [
          sample(at: 3_540_000, busy: None, mib: 150, processes: 30),
          sample(at: hour_ms, busy: None, mib: 100, processes: 10),
        ]),
      ]),
      now: hour_ms,
      lines: [
        #("series memory", "684.0,100.0 696.0,0.0"),
        #("series memory", "708.0,50.0 720.0,100.0"),
        #("series processes", "684.0,100.0 696.0,50.0"),
        #("series processes", "708.0,0.0 720.0,100.0"),
      ],
      dots: [],
      has: [">Memory 100.0 to 200.0 MiB<", ">Processes 10 to 30<"],
      lacks: [],
      label: size_label
        <> ": memory 100.0 to 200.0 MiB, newest 100.0 MiB; processes 10 to 30, newest 10.",
    ),
  ]
  list.each(rows, fn(row) {
    let svg = drawn(row)
    assert lines(svg) == row.lines as { row.name <> ": the lines" }
    assert dots(svg) == row.dots as { row.name <> ": the dots" }
    assert list.all(opening_tags(svg, "circle"), fn(tag) {
      attribute(tag, "r") == "2"
    })
      as { row.name <> ": every dot has the radius 2" }
    list.each(row.has, fn(piece) {
      assert string.contains(svg, piece) as { row.name <> ": holds " <> piece }
    })
    list.each(row.lacks, fn(piece) {
      assert !string.contains(svg, piece) as { row.name <> ": lacks " <> piece }
    })
    assert string.contains(svg, "role=\"img\"")
      as { row.name <> ": the chart is an image" }
    assert string.contains(svg, "aria-label=\"" <> row.label <> "\"")
      as { row.name <> ": the label is " <> row.label }
  })
}
