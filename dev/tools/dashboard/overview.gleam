//// The Overview page: a monitor of the play server, as of the latest reading the
//// poller sent.

import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import lustre
import lustre/attribute
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import tools/dashboard/connection_picture
import tools/dashboard/fact_view
import tools/dashboard/history
import tools/dashboard/host
import tools/dashboard/host_reading.{type Reading}
import tools/dashboard/load_chart
import tools/dashboard/monitor_status
import tools/dashboard/page.{type Page, OverviewKey, Page}
import tools/dashboard/read_poll
import tools/dashboard/subscription

/// What the Overview holds: the latest reading, once there is one.
pub type Model {
  Model(reading: Option(Reading))
}

/// What the Overview is told: the poller sent a reading, or the page is to join
/// the poller from its runtime's own process (`join`, see `subscription`).
pub type Message {
  Received(reading: Reading)
  Joining(join: fn() -> Nil)
}

/// The Overview as an entry of the page list.
pub fn page() -> Page {
  Page(key: OverviewKey, title: "Overview", path: "/")
}

/// The Overview as a server component: its start argument is the poller it
/// subscribes to.
pub fn app() -> lustre.App(Subject(host.Message), Model, Message) {
  lustre.application(init, update, view)
}

fn init(poller: Subject(host.Message)) -> #(Model, Effect(Message)) {
  #(
    Model(reading: None),
    subscription.open(
      join: fn(subject) {
        read_poll.subscribe(poll: poller, subscriber: subject)
      },
      received: Received,
      joining: Joining,
    ),
  )
}

fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  case message {
    Received(reading:) -> #(Model(reading: Some(reading)), effect.none())
    Joining(join:) -> #(model, subscription.joined(join))
  }
}

/// The Overview's content: the one word, the problems behind it, the facts that
/// tell most at a glance, the picture and the charts; or the words that there is
/// no reading yet.
pub fn view(model: Model) -> Element(Message) {
  html.section([], [
    html.h2([], [html.text("Overview")]),
    case model.reading {
      None -> html.p([attribute.class("empty")], [html.text("No reading yet")])
      Some(reading) ->
        html.div([attribute.class("monitor")], [
          status_card(reading),
          html.div([attribute.class("card")], [
            html.div([attribute.class("label")], [html.text("Connections")]),
            connection_picture.view(reading:),
          ]),
          charts_card(reading),
        ])
    },
  ])
}

/// The status word with the problems behind it, then the uptime, the players in
/// the world and the game connections. A problem that a supervisor restarted
/// flashes.
fn status_card(reading: Reading) -> Element(Message) {
  let verdict = monitor_status.judge(reading:)
  html.div([attribute.class("card")], [
    html.div(
      [
        attribute.class(
          "status " <> fact_view.role_class(word_role(verdict.word)),
        ),
      ],
      [
        html.span([attribute.class("word")], [
          html.text(monitor_status.word_text(word: verdict.word)),
        ]),
      ],
    ),
    case verdict.problems {
      [] ->
        html.p([attribute.class("empty")], [html.text("No problems found.")])
      problems -> {
        let restarts = monitor_status.supervisors_restarted(reading:)
        html.ul(
          [attribute.class("problems")],
          list.map(problems, fn(problem) {
            let flash = case list.contains(restarts, problem) {
              True -> [attribute.class("flash")]
              False -> []
            }
            html.li(flash, [html.text(problem)])
          }),
        )
      }
    },
    fact_view.uptime(reading),
    fact_view.players(reading),
    fact_view.connections(
      reading,
      "Game connections",
      Some(
        "Sockets on port 24000 as this Mac sees them; a client on this Mac counts twice.",
      ),
    ),
  ])
}

fn word_role(word: monitor_status.Word) -> fact_view.Role {
  case word {
    monitor_status.Up -> fact_view.RoleOk
    monitor_status.NeedsALook -> fact_view.RoleWarn
    monitor_status.Down -> fact_view.RoleBad
  }
}

/// The two charts, when they began and when they record.
fn charts_card(reading: Reading) -> Element(Message) {
  html.div([attribute.class("card")], [
    html.div([attribute.class("label")], [html.text("Last hour")]),
    html.p([attribute.class("empty")], [
      html.text(
        case history.window(reading.history, now_ms: reading.composed_ms) {
          [history.Segment(samples: [oldest, ..], ..), ..] ->
            "The charts began "
            <> fact_view.duration_words(reading.composed_ms - oldest.at_ms)
            <> " ago."
          _ -> "The charts have no sample yet."
        },
      ),
    ]),
    load_chart.busy(history: reading.history, now_ms: reading.composed_ms),
    load_chart.size(history: reading.history, now_ms: reading.composed_ms),
    html.p([attribute.class("empty")], [
      html.text(
        "The charts record only while an Overview or Developer tab is open. A break in a line means no tab was open, the server or its sampler restarted, or no new report came for 15 s.",
      ),
    ]),
  ])
}
