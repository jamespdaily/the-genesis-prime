//// The two charts of what the dashboard has seen of the play server in the last
//// hour, drawn as inline SVG from the history.
////
//// ```text
//// History ──window(now_ms)──► segments ──► runs of samples with a value ──► marks
////                                           │ a run of 2 or more is a polyline, with an
////                                           │ area down to the baseline under a green one,
////                                           │ a run of 1 is a dot,
////                                           ▼ a gap or a cut is the end of a run
////                          x: the sample's age in the hour, 0 to 720 (left is an hour ago)
////                          y: 0 at the top to 100 at the bottom
//// ```
////
//// The scheduler busy chart has the fixed scale 0 to 100 %. The memory and
//// process-count chart draws each of the two on its own range, lowest to highest
//// in the window, and says both ends in words; a range with no width is drawn at
//// the middle. A sample with no value is a gap and never a zero. Each chart is
//// one image whose `aria-label` says the same in a sentence. A raised track is
//// drawn first, behind the plot; the area under a line is shading, and the line
//// and its words carry the meaning.

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import lustre/attribute
import lustre/element.{type Element}
import lustre/element/svg
import tools/dashboard/history.{type History, type Sample, type Segment}
import tools/dashboard/svg_attribute

/// The window's width in chart units: an hour is 720, so a sample is 5 s from
/// the next one at 1 unit.
const width = 720.0

/// The scale's height in chart units.
const height = 100.0

/// The radius of a dot, in chart units.
const dot_radius = "2"

/// One MiB in bytes.
const mib = 1_048_576.0

/// A point of a line: its x and its y in chart units.
type Point =
  #(Float, Float)

/// The scheduler busy chart, on a fixed 0 to 100 % scale, for the window ending
/// at `now_ms`.
pub fn busy(history history: History, now_ms now_ms: Int) -> Element(message) {
  let segments = history.window(history:, now_ms:)
  let marks =
    series(kind: "busy", shaded: True, segments:, point: fn(sample) {
      option.map(sample.busy_share, fn(share) {
        #(
          across(sample, now_ms),
          height -. float.clamp(share, 0.0, 1.0) *. height,
        )
      })
    })
  case list.last(samples_of(segments)) {
    Error(Nil) ->
      chart(label: "Scheduler busy: no sample yet", view_height: 138, body: [
        no_sample(),
        ..scale_labels()
      ])
    Ok(sample) ->
      chart(
        label: "Scheduler busy, last hour, scale 0 to 100 %: newest "
          <> case sample.busy_share {
          Some(share) -> tenths(share *. 100.0) <> " %"
          None -> "not sampled"
        },
        view_height: 138,
        body: list.append(scale_labels(), marks),
      )
  }
}

/// The memory and process-count chart, each on its own range, for the window
/// ending at `now_ms`.
pub fn size(history history: History, now_ms now_ms: Int) -> Element(message) {
  let segments = history.window(history:, now_ms:)
  case samples_of(segments) {
    [] ->
      chart(
        label: "Memory and processes: no sample yet",
        view_height: 172,
        body: [no_sample()],
      )
    [first, ..rest] -> {
      let newest = result.unwrap(list.last(rest), first)
      let memory = fn(sample: Sample) {
        int.to_float(sample.memory_bytes) /. mib
      }
      let processes = fn(sample: Sample) { int.to_float(sample.processes) }
      let memory_range = range(first, rest, memory)
      let processes_range = range(first, rest, processes)
      let memory_words =
        tenths(memory_range.0) <> " to " <> tenths(memory_range.1) <> " MiB"
      let processes_words =
        int.to_string(float.round(processes_range.0))
        <> " to "
        <> int.to_string(float.round(processes_range.1))
      let kinds = [
        #("memory", True, memory, memory_range),
        #("processes", False, processes, processes_range),
      ]
      chart(
        label: "Memory and processes, last hour, each on its own range: memory "
          <> memory_words
          <> ", newest "
          <> tenths(memory(newest))
          <> " MiB; processes "
          <> processes_words
          <> ", newest "
          <> int.to_string(newest.processes)
          <> ".",
        view_height: 172,
        body: list.flatten([
          list.flat_map(kinds, fn(kind) {
            series(kind: kind.0, shaded: kind.1, segments:, point: fn(sample) {
              Some(#(across(sample, now_ms), down(kind.2(sample), kind.3)))
            })
          }),
          legend(kind: "memory", words: "Memory " <> memory_words, y: 134),
          legend(
            kind: "processes",
            words: "Processes " <> processes_words,
            y: 152,
          ),
        ]),
      )
    }
  }
}

/// A chart: the raised track behind the plot, its axes and the labels of its two
/// ends in time, then its body.
fn chart(
  label label: String,
  view_height view_height: Int,
  body body: List(Element(message)),
) -> Element(message) {
  svg.svg(
    [
      attribute.class("chart"),
      attribute.role("img"),
      attribute.aria_label(label),
      attribute.attribute(
        "viewBox",
        "-48 -8 788 " <> int.to_string(view_height),
      ),
    ],
    [
      track(),
      axis(x1: 0, y1: 0, x2: 0, y2: 100),
      axis(x1: 0, y1: 100, x2: 720, y2: 100),
      caption(x: 0, y: 118, anchor: "start", text: "1 h ago"),
      caption(x: 720, y: 118, anchor: "end", text: "now"),
      ..body
    ],
  )
}

/// The raised track under the plot: the whole of it, from the top left corner.
fn track() -> Element(message) {
  svg.rect([
    attribute.class("track"),
    svg_attribute.whole("x", 0),
    svg_attribute.whole("y", 0),
    svg_attribute.whole("width", 720),
    svg_attribute.whole("height", 100),
  ])
}

fn axis(x1 x1: Int, y1 y1: Int, x2 x2: Int, y2 y2: Int) -> Element(message) {
  svg.line([
    attribute.class("axis"),
    svg_attribute.whole("x1", x1),
    svg_attribute.whole("y1", y1),
    svg_attribute.whole("x2", x2),
    svg_attribute.whole("y2", y2),
  ])
}

/// The two ends of the busy scale.
fn scale_labels() -> List(Element(message)) {
  [
    caption(x: -6, y: 4, anchor: "end", text: "100 %"),
    caption(x: -6, y: 104, anchor: "end", text: "0 %"),
  ]
}

fn no_sample() -> Element(message) {
  caption(x: 360, y: 54, anchor: "middle", text: "No sample yet")
}

fn caption(
  x x: Int,
  y y: Int,
  anchor anchor: String,
  text text: String,
) -> Element(message) {
  svg.text(
    [
      svg_attribute.whole("x", x),
      svg_attribute.whole("y", y),
      attribute.attribute("text-anchor", anchor),
    ],
    text,
  )
}

/// A line of the legend: a short stroke in the series' style, then its words.
fn legend(
  kind kind: String,
  words words: String,
  y y: Int,
) -> List(Element(message)) {
  [
    svg.line([
      attribute.class("series " <> kind),
      svg_attribute.whole("x1", 0),
      svg_attribute.whole("y1", y - 4),
      svg_attribute.whole("x2", 24),
      svg_attribute.whole("y2", y - 4),
    ]),
    caption(x: 32, y:, anchor: "start", text: words),
  ]
}

// THE MARKS -------------------------------------------------------------------

/// Every sample of the segments, oldest first.
fn samples_of(segments: List(Segment)) -> List(Sample) {
  list.flat_map(segments, fn(segment) { segment.samples })
}

/// A sample's place across the window: 0 at its left end, an hour ago, and 720
/// at its right end, now.
fn across(sample: Sample, now_ms: Int) -> Float {
  int.to_float(sample.at_ms - { now_ms - history.window_ms })
  /. int.to_float(history.window_ms)
  *. width
}

/// A value's place down its range: 100 at the lowest and 0 at the highest, and
/// the middle for a range that has no width.
fn down(value: Float, range: #(Float, Float)) -> Float {
  let span = range.1 -. range.0
  case span >. 0.0 {
    True -> height -. { value -. range.0 } /. span *. height
    False -> height /. 2.0
  }
}

/// The lowest and the highest of `value` over the samples.
fn range(
  first: Sample,
  rest: List(Sample),
  value: fn(Sample) -> Float,
) -> #(Float, Float) {
  list.fold(rest, #(value(first), value(first)), fn(range, sample) {
    #(float.min(range.0, value(sample)), float.max(range.1, value(sample)))
  })
}

/// The marks of one series over the segments: a dot or a line for each run of
/// samples that have a point, and an area under each line when the series is
/// `shaded`.
fn series(
  kind kind: String,
  shaded shaded: Bool,
  segments segments: List(Segment),
  point point: fn(Sample) -> Option(Point),
) -> List(Element(message)) {
  list.flat_map(segments, fn(segment) {
    marks(kind:, shaded:, runs: runs(segment, point))
  })
}

/// The runs of one segment's samples that have a point, oldest first: a sample
/// with none ends the run before it.
fn runs(
  segment: Segment,
  point: fn(Sample) -> Option(Point),
) -> List(List(Point)) {
  segment.samples
  |> list.map(point)
  |> list.chunk(by: option.is_some)
  |> list.map(fn(chunk) { list.filter_map(chunk, option.to_result(_, Nil)) })
}

/// A dot for a run of one point, and for a longer run a polyline with, when
/// `shaded`, the area between it and the baseline drawn first.
fn marks(
  kind kind: String,
  shaded shaded: Bool,
  runs runs: List(List(Point)),
) -> List(Element(message)) {
  list.flat_map(runs, fn(run) {
    case run {
      [] -> []
      [#(x, y)] -> [
        svg.circle([
          attribute.class("dot " <> kind),
          attribute.attribute("cx", tenths(x)),
          attribute.attribute("cy", tenths(y)),
          attribute.attribute("r", dot_radius),
        ]),
      ]
      [first, ..rest] -> {
        let line =
          svg.polyline([
            attribute.class("series " <> kind),
            attribute.attribute("points", points_of(run)),
          ])
        case shaded {
          False -> [line]
          True -> [
            area(
              kind:,
              run:,
              first:,
              last: result.unwrap(list.last(rest), first),
            ),
            line,
          ]
        }
      }
    }
  })
}

/// The area of a run of points: the run, then the baseline from the last x back to
/// the first.
fn area(
  kind kind: String,
  run run: List(Point),
  first first: Point,
  last last: Point,
) -> Element(message) {
  svg.polygon([
    attribute.class("area " <> kind),
    attribute.attribute(
      "points",
      points_of(list.append(run, [#(last.0, height), #(first.0, height)])),
    ),
  ])
}

/// The `points` of a line or a shape: "x,y" for each point, set apart by spaces.
fn points_of(points: List(Point)) -> String {
  string.join(
    list.map(points, fn(point) { tenths(point.0) <> "," <> tenths(point.1) }),
    " ",
  )
}

/// A number to one decimal place, as a chart unit: "708.0".
fn tenths(value: Float) -> String {
  float.to_string(int.to_float(float.round(value *. 10.0)) /. 10.0)
}
