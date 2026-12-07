//// The Coverage page: the kept coverage run, read-only. Its key, the tool's
//// status in words, its age and the tool's text whole in one block, or what the
//// runner says instead (nothing told, nothing kept, a run in flight, a failed
//// run, a key that could not be read).
////
//// This is the first commit's stub: the page's types and its entry in the page
//// list exist, and the rule, the shell and the view stop where the next commit
//// writes them.

import gleam/erlang/process.{type Name}
import gleam/option.{type Option}
import lustre
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import tools/dashboard/coverage_runner
import tools/dashboard/page.{type Page, CoverageKey, Page}

/// What a Coverage runtime starts with: the runner it joins, the clock that
/// stamps the runs' ends (the runner's own, so ages are measured on one clock)
/// and how long it waits between two reads of that clock.
pub type Start {
  Start(
    runner: Name(coverage_runner.Message),
    clock_ms: fn() -> Int,
    tick_ms: Int,
  )
}

/// What the Coverage page holds: its start, what the runner last told it
/// (nothing before the first word), and the clock it last read.
pub type Model {
  Model(start: Start, held: Option(coverage_runner.Told), now_ms: Int)
}

/// What the Coverage page is told: the runner told what it holds, the page is
/// to join the runner from its runtime's own process (`join`, see
/// `subscription`), or the page's timer came with the clock as it read it.
pub type Message {
  Told(held: coverage_runner.Told)
  Joining(join: fn() -> Nil)
  Ticked(at_ms: Int)
}

/// What the Coverage page's rule asks its shell to carry out: open the
/// subscription to the runner, make the join in the runtime's own process, and
/// arm the timer of the next read of the clock.
pub type Action {
  Subscribe
  Join(join: fn() -> Nil)
  ArmTick
}

/// The Coverage page as an entry of the page list.
pub fn page() -> Page {
  Page(key: CoverageKey, title: "Coverage", path: "/coverage")
}

/// The Coverage page as a server component.
pub fn app() -> lustre.App(Start, Model, Message) {
  lustre.application(init, update, view)
}

/// The model a runtime starts with, the clock as it was read at the start, and
/// what its shell is to do first.
pub fn begin(
  start _start: Start,
  now_ms _now_ms: Int,
) -> #(Model, List(Action)) {
  panic as "the Coverage page's rule is not written yet"
}

/// The model after a message and what the shell is to do.
pub fn decide(
  model _model: Model,
  message _message: Message,
) -> #(Model, List(Action)) {
  panic as "the Coverage page's rule is not written yet"
}

fn init(_start: Start) -> #(Model, Effect(Message)) {
  panic as "the Coverage page's shell is not written yet"
}

fn update(_model: Model, _message: Message) -> #(Model, Effect(Message)) {
  panic as "the Coverage page's shell is not written yet"
}

/// The Coverage page's content.
pub fn view(model _model: Model) -> Element(Message) {
  panic as "the Coverage page's view is not written yet"
}
