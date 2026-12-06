//// The Overview page's view of a reading, read as the HTML text a browser
//// receives. Expected values are the monitor rules: one word that opens the
//// page (Up, Needs a look or Down, in the role that word deserves), the problems
//// behind it in plain words or the words that there are none, the uptime and the
//// game connections as facts that show their age when stale, the picture and the
//// two charts, and when the charts began. A page that has no reading yet says
//// so. The page holds no button, form, input or link, and none of the Developer
//// page's cards.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre/element
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/history.{type History, History, Sample, Segment}
import tools/dashboard/host_reading.{
  type Reading, Fresh, Never, Reading, Stale, UpdateLockRun, Updater,
}
import tools/dashboard/overview.{Model}
import tools/owned_test

fn html_of(reading: Option(Reading)) -> String {
  element.to_string(overview.view(Model(reading:)))
}

/// A ring with one sample, seen at `at`.
fn ring_from(at: Int) -> History {
  History(segments: [
    Segment(folder: "a", generation: 1, samples: [
      Sample(
        at_ms: at,
        generation: 1,
        seq: 1,
        uptime_ms: 5000,
        busy_share: Some(0.1),
        memory_bytes: 100_000_000,
        processes: 1000,
        log: None,
      ),
    ]),
  ])
}

/// The page's message type is a reading or the join, and nothing a part sends.
fn message_kind(message: overview.Message) -> String {
  case message {
    overview.Received(reading: _) -> "a reading"
    overview.Joining(join: _) -> "the join"
  }
}

/// What a page must hold and must not hold for a reading.
type Row {
  Row(
    name: String,
    reading: Option(Reading),
    has: List(String),
    lacks: List(String),
  )
}

pub fn the_overview_shows_the_word_the_problems_the_game_connections_and_when_the_chart_began_test() -> Nil {
  use <- owned_test.run(5000)
  let healthy = support.fresh(10_000)
  let rows = [
    // The word and the problems behind it.
    Row(
      "a healthy reading is Up and says there is no problem",
      Some(healthy),
      [
        "<h2>Overview</h2>", "<div class=\"status role-ok\">",
        "<span class=\"word\">Up</span>",
        "<p class=\"empty\">No problems found.</p>",
      ],
      ["<ul class=\"problems\">", "<li>", "role-warn\">", "role-bad\">"],
    ),
    Row(
      "a health report that is missing needs a look",
      Some(Reading(..healthy, health: Never("no health file"))),
      [
        "<div class=\"status role-warn\">",
        "<span class=\"word\">Needs a look</span>",
        "<ul class=\"problems\"><li>No health report: no health file.</li></ul>",
      ],
      ["No problems found.", "<div class=\"status role-ok\">"],
    ),
    Row(
      "a server that has exited is Down and the problems are in order",
      Some(
        Reading(
          ..healthy,
          server: Fresh(
            host_reading.Server(
              state: host_reading.ContainerExited,
              revision: None,
              address: None,
              ready: False,
            ),
            10_000,
          ),
          updater: Fresh(
            Updater(
              held: False,
              lock: UpdateLockRun(4242),
              last_line: support.last_line,
            ),
            10_000,
          ),
        ),
      ),
      [
        "<div class=\"status role-bad\">", "<span class=\"word\">Down</span>",
        "<ul class=\"problems\"><li>The play server is exited.</li><li>An update is running (process 4242).</li></ul>",
      ],
      ["No problems found.", "<div class=\"status role-warn\">"],
    ),
    Row(
      "a reason that came from a script is text, never markup",
      Some(Reading(..healthy, health: Never("<b>x</b>"))),
      ["&lt;b&gt;x&lt;/b&gt;"],
      ["<b>x"],
    ),
    // The problem that names a supervisor that restarted flashes; no other does.
    Row(
      "a restarted supervisor's line flashes and the other line is plain",
      Some(
        Reading(
          ..healthy,
          health: support.health_with_tree(support.supervision_with_a_restart()),
          connections: Stale(
            3,
            host_reading.ReadFailed("lsof is not there"),
            8000,
          ),
        ),
      ),
      [
        "<li class=\"flash\">Creatures restarted 2 times since the sampler began.</li>",
        "<li>The game connections could not be read: lsof is not there.</li>",
      ],
      ["<li class=\"flash\">The game connections"],
    ),
    Row(
      "a healthy reading holds no flash, and a tree with no restart none",
      Some(
        Reading(
          ..healthy,
          health: support.health_with_tree(support.supervision()),
        ),
      ),
      ["<p class=\"empty\">No problems found.</p>"],
      ["flash"],
    ),
    Row(
      "a reason that came from a script stays escaped text beside a flash",
      Some(
        Reading(
          ..healthy,
          health: support.health_with_tree(support.supervision_with_a_restart()),
          connections: Stale(3, host_reading.ReadFailed("<b>x</b>"), 8000),
        ),
      ),
      [
        "<li class=\"flash\">Creatures restarted 2 times since the sampler began.</li>",
        "<li>The game connections could not be read: &lt;b&gt;x&lt;/b&gt;.</li>",
      ],
      ["<b>x"],
    ),
    // The uptime, from the health report, with its age when that is stale.
    Row(
      "the uptime is a fact of the health report",
      Some(healthy),
      [
        "<span class=\"name\">Uptime</span>",
        "<span class=\"state\">1 min</span>",
      ],
      ["stale"],
    ),
    Row(
      "a report that stopped changing shows the uptime stale",
      Some(
        Reading(
          ..support.fresh(20_000),
          health: Stale(
            support.shown_health(support.healthy_health()),
            host_reading.Unchanged,
            0,
          ),
        ),
      ),
      [
        "<span class=\"name\">Uptime</span>",
        "stale 20 s: the report has not changed for 20 s",
      ],
      [],
    ),
    Row(
      "an uptime never read says why",
      Some(Reading(..healthy, health: Never("no health file"))),
      ["<span class=\"name\">Uptime</span>", "No reading: no health file"],
      [],
    ),
    // The game connections, named as the host sees them.
    Row(
      "the game connections are a fact named Game connections, with its note",
      Some(Reading(..healthy, connections: Fresh(3, 10_000))),
      [
        "<span class=\"name\">Game connections</span>",
        "<span class=\"state\">3</span>",
        "Sockets on port 24000 as this Mac sees them; a client on this Mac counts twice.",
      ],
      ["stale"],
    ),
    Row(
      "game connections never read say why",
      Some(Reading(..healthy, connections: Never("lsof is not there"))),
      [
        "<span class=\"name\">Game connections</span>",
        "No reading: lsof is not there",
      ],
      [],
    ),
    Row(
      "game connections whose read failed show their age and the reason",
      Some(
        Reading(
          ..healthy,
          connections: Stale(
            3,
            host_reading.ReadFailed("lsof is not there"),
            8000,
          ),
        ),
      ),
      [
        "<span class=\"name\">Game connections</span>",
        "stale 2 s: lsof is not there",
      ],
      [],
    ),
    // The charts and when they began.
    Row(
      "with no sample the charts say they have none",
      Some(healthy),
      ["The charts have no sample yet."],
      ["The charts began"],
    ),
    Row(
      "the charts say when they began and the picture and both charts are drawn",
      Some(Reading(..support.fresh(820_000), history: ring_from(100_000))),
      [
        "The charts began 12 min ago.", "aria-label=\"Connections:",
        "aria-label=\"Scheduler busy, last hour",
        "aria-label=\"Memory and processes, last hour",
      ],
      ["The charts have no sample yet."],
    ),
    Row(
      "the page says the charts record only while a tab is open",
      Some(healthy),
      [
        "The charts record only while an Overview or Developer tab is open. A break in a line means no tab was open, the server or its sampler restarted, or no new report came for 15 s.",
      ],
      [],
    ),
    // No reading yet.
    Row(
      "with no reading yet the page says so and shows no word",
      None,
      ["<h2>Overview</h2>", "<p class=\"empty\">No reading yet</p>"],
      ["class=\"status", "<svg", "Game connections", "<ul class=\"problems\">"],
    ),
  ]
  list.each(rows, fn(row) {
    let html = html_of(row.reading)
    list.each(row.has, fn(piece) {
      assert string.contains(html, piece) as { row.name <> ": holds " <> piece }
    })
    list.each(row.lacks, fn(piece) {
      assert !string.contains(html, piece)
        as { row.name <> ": lacks " <> piece }
    })
  })
}

pub fn the_overview_holds_no_developer_card_and_no_button_form_input_or_link_test() -> Nil {
  use <- owned_test.run(5000)
  let healthy = support.fresh(10_000)
  let readings = [
    #("no reading", None),
    #("a healthy reading", Some(healthy)),
    #(
      "a reading of facts never read",
      Some(support.every_fact(
        composed_ms: 10_000,
        freshness: support.AllNever("no reading"),
      )),
    ),
    #(
      "a reading of facts stale since a failed read",
      Some(support.every_fact(
        composed_ms: 10_000,
        freshness: support.AllStale(host_reading.ReadFailed("boom"), 8000),
      )),
    ),
    #(
      "a reading with a ring",
      Some(Reading(..support.fresh(820_000), history: ring_from(100_000))),
    ),
  ]
  // The labels of the Developer page's cards, but "Play database", which is
  // also a box of the picture.
  let card_labels = [
    ">Play service<", ">Updater<", ">Live lock<", ">Supervision<", ">Bots<",
    ">Health<",
  ]
  list.each(readings, fn(entry) {
    let html = html_of(entry.1)
    list.each(support.controls, fn(control) {
      assert !string.contains(html, control)
        as { entry.0 <> ": the page holds no " <> control }
    })
    list.each(card_labels, fn(label) {
      assert !string.contains(html, label)
        as { entry.0 <> ": the page holds no card " <> label }
    })
  })
  // The page's message type is a reading, or the join, and nothing a part sends.
  assert message_kind(overview.Received(reading: healthy)) == "a reading"
  assert message_kind(overview.Joining(join: fn() { Nil })) == "the join"
}
