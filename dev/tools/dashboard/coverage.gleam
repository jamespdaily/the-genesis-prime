//// The Coverage page: the kept coverage run, read-only. Its key, the tool's
//// status in words, its age and the tool's text whole in one block, or what the
//// runner says instead (nothing told, nothing kept, a run in flight, a failed
//// run, a key that could not be read).
////
//// ```text
////                          ┌──────── rule: begin, decide (pure) ────────┐
//// the runner's word ──────►│ Told ─► held                               │
//// a join ─────────────────►│ Joining ─► [Join]                          ├─► shell: init, update
//// the page's timer ───────►│ Ticked ─► now, [ArmTick]                   │     Subscribe ─► subscription.open ─► coverage_runner.subscribe
////                          └────────────────────────────────────────────┘     ArmTick ─► a sleeper that reads the clock
//// ```
////
//// - The page holds what the runner last told it. The runner tells a page what
////   it holds when the page joins and again at each change, never between two
////   changes, so a run's age is not read from the runner: the page reads the
////   clock itself, the runner's own (`Start.clock_ms`), every `Start.tick_ms`,
////   and says how long ago the run ended on that clock.
//// - The timer is a process that waits one period, reads the clock and sends the
////   reading to the runtime, and the next is armed when that one is handled. It
////   is linked to the runtime, so a crash of the runtime ends it, and it
////   watches the runtime, so a runtime stopped the usual way (reason `normal`,
////   which a link does not carry) ends it at once. A selector handler
////   for each period would stay for the runtime's life (lustre 5.7.1 has no
////   call that drops one), about 0.8 MB a day for an open tab.
//// - The status is the script's raw number. 0 is no breach and 1 is the tool's
////   breach or the script's missing password (`coverage.sh run`), the text says
////   which; any other number is shown as a number, with no word guessed for it.
//// - The text of the run is one block, as text (the view escapes it, so markup
////   in it stays text), drawn only for a run that ended with text. A text the
////   runner cut says the cap and the size in bytes above the block.
//// - The page holds no button, form, input or link: the runner starts the runs.

import gleam/erlang/process.{type Name}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import lustre
import lustre/attribute
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import tools/dashboard/coverage_reading.{
  type Cut, type Held, type Kept, type Key, Failed, Held, Kept, Ran,
}
import tools/dashboard/coverage_runner
import tools/dashboard/fact_view
import tools/dashboard/page.{type Page, CoverageKey, Page}
import tools/dashboard/subscription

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

// THE RULE --------------------------------------------------------------------

/// The model a runtime starts with, the clock as it was read at the start, and
/// what its shell is to do first: join the runner and arm the timer.
pub fn begin(start start: Start, now_ms now_ms: Int) -> #(Model, List(Action)) {
  #(Model(start:, held: None, now_ms:), [Subscribe, ArmTick])
}

/// The model after a message and what the shell is to do. What the runner tells
/// replaces what was held and leaves the clock as it was read; a reading of the
/// clock leaves what was held and arms the next.
pub fn decide(
  model model: Model,
  message message: Message,
) -> #(Model, List(Action)) {
  case message {
    Told(held:) -> #(Model(..model, held: Some(held)), [])
    Joining(join:) -> #(model, [Join(join:)])
    Ticked(at_ms:) -> #(Model(..model, now_ms: at_ms), [ArmTick])
  }
}

// THE SHELL -------------------------------------------------------------------

fn init(start: Start) -> #(Model, Effect(Message)) {
  let #(model, actions) = begin(start:, now_ms: start.clock_ms())
  #(model, carry_out(start, actions))
}

fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  let #(model, actions) = decide(model:, message:)
  #(model, carry_out(model.start, actions))
}

/// The effects of the rule's actions, in order.
fn carry_out(start: Start, actions: List(Action)) -> Effect(Message) {
  effect.batch(
    list.map(actions, fn(action) {
      case action {
        Subscribe ->
          subscription.open(
            join: fn(subject) {
              // A runner that is away tells nothing; the supervisor that
              // restarts it restarts this page after it (`dashboard`), and the
              // tab connects again.
              case
                coverage_runner.subscribe(
                  runner: start.runner,
                  subscriber: subject,
                )
              {
                Ok(Nil) | Error(coverage_runner.NotRunning) -> Nil
              }
            },
            received: Told,
            joining: Joining,
          )
        Join(join:) -> subscription.joined(join:)
        ArmTick ->
          // The effect runs in the runtime's own process, so `self` is the
          // runtime the sleeper watches.
          effect.from(fn(dispatch) {
            let runtime = process.self()
            let _sleeper =
              process.spawn(fn() {
                wait_one_period(start:, runtime:, dispatch:)
              })
            Nil
          })
      }
    }),
  )
}

/// What the timer's process does: wait one period for the runtime to end, and
/// if it has not, send the runtime the clock as it reads it now. The link
/// carries a crash of the runtime to the timer, but a runtime that is stopped
/// the usual way ends with the reason `normal`, which a linked process that
/// does not trap exits ignores, so the timer watches the runtime too.
fn wait_one_period(
  start start: Start,
  runtime runtime: process.Pid,
  dispatch dispatch: fn(Message) -> Nil,
) -> Nil {
  let runtime_ended =
    process.new_selector()
    |> process.select_specific_monitor(process.monitor(runtime), fn(_down) {
      Nil
    })
  case process.selector_receive(from: runtime_ended, within: start.tick_ms) {
    Ok(Nil) -> Nil
    Error(Nil) -> dispatch(Ticked(at_ms: start.clock_ms()))
  }
}

// THE VIEW --------------------------------------------------------------------

/// The Coverage page's content: what the runner holds in a few lines, and the
/// kept run's text in one block when there is text to show.
pub fn view(model model: Model) -> Element(Message) {
  let #(lines, text) = case model.held {
    None -> #([line("The runner has not told this page anything yet.")], None)
    Some(held) -> held_lines(held:, now_ms: model.now_ms)
  }
  let block = case text {
    Some(text) -> [
      html.pre([attribute.class("coverage-text")], [html.text(text)]),
    ]
    None -> []
  }
  html.section([attribute.class("coverage")], [
    html.h2([], [html.text("Coverage")]),
    html.div([attribute.class("coverage-head")], lines),
    ..block
  ])
}

/// What the runner holds, as the lines of the head and the text of the block
/// when there is one: the note first, then the run in flight, then the kept run.
fn held_lines(
  held held: Held,
  now_ms now_ms: Int,
) -> #(List(Element(Message)), Option(String)) {
  let Held(running:, kept:, note:) = held
  let note_lines = case note {
    Some(note) -> [line("The runner reports a problem: " <> note)]
    None -> []
  }
  let running_lines = case running, kept {
    Some(key), Some(_) -> [
      line("A newer run is in flight: " <> key_words(key) <> "."),
    ]
    Some(key), None -> [line("A run is in flight: " <> key_words(key) <> ".")]
    None, _ -> []
  }
  let #(kept_lines, text) = case kept, running {
    Some(kept), _ -> kept_lines(kept:, now_ms:)
    None, Some(_) -> #([line("No run is kept yet.")], None)
    None, None -> #([line("No run is kept and none is running.")], None)
  }
  #(list.flatten([note_lines, running_lines, kept_lines]), text)
}

/// The kept run's lines and its text: the key, then the status, the age and the
/// cut for a run that ended, or the reason for one that failed.
fn kept_lines(
  kept kept: Kept,
  now_ms now_ms: Int,
) -> #(List(Element(Message)), Option(String)) {
  let Kept(key:, outcome:) = kept
  let key_line = line("Kept run: " <> key_words(key) <> ".")
  case outcome {
    Failed(reason:) -> #([key_line, line("The run failed: " <> reason)], None)
    Ran(text:, cut:, status:, ended_ms:) -> #(
      list.flatten([
        [
          key_line,
          status_line(status:),
          line(
            "Ended "
            <> fact_view.duration_words(ms: now_ms - ended_ms)
            <> " ago.",
          ),
        ],
        case cut {
          Some(cut) -> [cut_line(cut:)]
          None -> []
        },
      ]),
      Some(text),
    )
  }
}

fn line(text: String) -> Element(Message) {
  html.p([], [html.text(text)])
}

/// The key as the checkout it names: the commit, and the hash of the tracked
/// changes or the words that there are none.
fn key_words(key: Key) -> String {
  "commit "
  <> key.commit
  <> case key.changes {
    Some(hash) -> ", tracked changes " <> hash
    None -> ", no tracked changes"
  }
}

/// The status in words, as its own paragraph. Its class is the colour's role,
/// and the words carry the meaning on their own.
fn status_line(status status: Int) -> Element(Message) {
  let #(class, words) = case status {
    0 -> #("coverage-status coverage-clean", "the tool found no breach.")
    1 -> #(
      "coverage-status coverage-breach",
      "the tool found a breach, or the script found the password missing in env.sh. The text below says which.",
    )
    _ -> #("coverage-status", "this page has no word for it.")
  }
  html.p([attribute.class(class)], [
    html.text("Status " <> int.to_string(status) <> ": " <> words),
  ])
}

fn cut_line(cut cut: Cut) -> Element(Message) {
  line(
    "The text is cut: the first "
    <> int.to_string(cut.cap_bytes)
    <> " bytes of "
    <> int.to_string(cut.size_bytes)
    <> " bytes are shown.",
  )
}
