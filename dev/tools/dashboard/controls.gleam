//// The Controls page: a button for each action of the play server and the play
//// database where the reading allows it, the plan of an offered action in
//// words with one confirm and one cancel, the state of a running command and
//// the result of the last one.

import gleam/erlang/process.{type Name, type Subject}
import gleam/option.{type Option}
import lustre
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import tools/dashboard/commander
import tools/dashboard/control
import tools/dashboard/host
import tools/dashboard/host_reading.{type Reading}
import tools/dashboard/page.{type Page, ControlsKey, Page}

/// What a Controls runtime starts with: the poller it takes readings from and
/// the commander it asks.
pub type Start {
  Start(poller: Subject(host.Message), commander: Name(commander.Message))
}

/// What the Controls page holds: the latest reading, what the commander says it
/// holds for this tab, and the refusal of the tab's last ask or confirm.
pub type Model {
  Model(
    reading: Option(Reading),
    standing: control.Standing,
    refusal: Option(String),
    commander: Name(commander.Message),
  )
}

/// What the Controls page is told.
pub type Message {
  Received(reading: Reading)
  Told(told: commander.Told)
  Joining(join: fn() -> Nil)
  Asked(action: control.Action)
  Confirmed
  Cancelled
}

/// The Controls page as an entry of the page list.
pub fn page() -> Page {
  Page(key: ControlsKey, title: "Controls", path: "/controls")
}

/// The Controls page as a server component.
pub fn app() -> lustre.App(Start, Model, Message) {
  lustre.application(init, update, view)
}

fn init(_start: Start) -> #(Model, Effect(Message)) {
  panic as "controls.init is not built"
}

fn update(_model: Model, _message: Message) -> #(Model, Effect(Message)) {
  panic as "controls.update is not built"
}

/// The Controls page's content.
pub fn view(_model: Model) -> Element(Message) {
  panic as "controls.view is not built"
}
