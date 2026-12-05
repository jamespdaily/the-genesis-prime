//// The Map page: the zones that have ground, and the ground of the chosen one
//// drawn as a picture shaded by height.

import gleam/erlang/process.{type Name}
import gleam/option.{type Option}
import lustre
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import tools/dashboard/ground_cache.{type Failure, type Figures}
import tools/dashboard/ground_zones.{type Zone}
import tools/dashboard/page.{type Page, MapKey, Page}

/// What a Map runtime starts with: the zones, the cache it asks, and how long
/// it waits for an answer.
pub type Start {
  Start(zones: List(Zone), cache: Name(ground_cache.Message), deadline_ms: Int)
}

/// What the chosen zone shows.
pub type Shown {
  NothingChosen
  Asking
  Drawn(figures: Figures)
  Unmade(failure: Failure)
}

/// What the Map page holds: its start, the chosen zone's asset, and what that
/// zone shows.
pub type Model {
  Model(start: Start, chosen: Option(String), shown: Shown)
}

/// What the Map page is told: a zone was chosen, the page is to join the
/// cache's answer from its runtime's own process (`join`, see `subscription`),
/// the cache answered for an asset, or the page's deadline for an asset came.
pub type Message {
  Chose(asset: String)
  Joining(join: fn() -> Nil)
  AboutAnswered(asset: String, answer: Result(Figures, Failure))
  AskLate(asset: String)
}

/// What the Map page's rule asks its shell to carry out.
pub type Action {
  AskAbout(asset: String)
  ArmDeadline(asset: String)
  Join(join: fn() -> Nil)
}

/// The Map page as an entry of the page list.
pub fn page() -> Page {
  Page(key: MapKey, title: "Map", path: "/map")
}

/// The Map page as a server component.
pub fn app() -> lustre.App(Start, Model, Message) {
  lustre.application(init, update, view)
}

/// The model a runtime starts with and what its shell is to do first.
pub fn begin(start _start: Start) -> #(Model, List(Action)) {
  panic as "the page's start"
}

/// The model after a message and what the shell is to do.
pub fn decide(
  model _model: Model,
  message _message: Message,
) -> #(Model, List(Action)) {
  panic as "the page's rule"
}

fn init(_start: Start) -> #(Model, Effect(Message)) {
  panic as "the page's init"
}

fn update(_model: Model, _message: Message) -> #(Model, Effect(Message)) {
  panic as "the page's update"
}

/// The Map page's content.
pub fn view(model _model: Model) -> Element(Message) {
  panic as "the page's view"
}
