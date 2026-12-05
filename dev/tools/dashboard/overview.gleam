//// The Overview page: a monitor of the play server, as of the latest reading the
//// poller sent.

import gleam/erlang/process.{type Subject}
import gleam/option.{type Option, None, Some}
import lustre
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import tools/dashboard/host
import tools/dashboard/host_reading.{type Reading}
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

/// The Overview's content.
pub fn view(model: Model) -> Element(Message) {
  let _ = model
  panic as "the monitor Overview is not built yet"
}
