//// The Controls page: a button for each action of the play server and the play
//// database where the reading allows it, the plan of an offered action in
//// words with one confirm and one cancel, the state of a running command and
//// the result of the last one.
////
//// ```text
//// poller (host) ──Reading──► runtime (one per tab) ──ask / confirm / cancel──► commander
////                                  ▲                                              │
////                                  └────── Changed(standing) / Refused ───────────┘
//// ```
////
//// - A tab's runtime joins the poller and the commander when it starts. It
////   holds the latest reading, what the commander says it holds for this tab,
////   and the refusal of the tab's last ask or confirm. The page decides
////   nothing: a button is shown where `control.check` offers its action on the
////   reading, and the commander checks again when it is clicked.
//// - The commander tells a refusal and each change of the standing only to the
////   tabs that joined it, so a tab whose join found the commander away (it was
////   restarting) would stay deaf. Each click therefore joins again first; a
////   commander that already holds the tab ignores it.
//// - A refusal is the answer to the tab's last click and stays until its next
////   click: a refused ask may drop the tab's own offer, and the change that
////   says so must not hide why.
//// - The confirm button carries no token. The runtime holds the token of its
////   own offer, which the commander told it, and a click sends that token: an
////   event of a tab that holds no offer asks for nothing.
//// - An action that is not offered says why in a sentence of its own, next to
////   the action's name in words. While an offer or a command stands, no action
////   is asked.
//// - A line that came from a script, and every refusal, is text, never markup.
//// - The layout does not depend on values: where a part may be absent it is the
////   last child of its parent, so the path of a button is the same whatever is
////   shown after it.

import gleam/erlang/process.{type Name, type Subject}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import lustre
import lustre/attribute
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import tools/dashboard/commander
import tools/dashboard/control.{
  type Action, Action, Free, PlayDatabase, PlayServer,
}
import tools/dashboard/host
import tools/dashboard/host_reading.{type Reading}
import tools/dashboard/page.{type Page, ControlsKey, Page}
import tools/dashboard/read_poll
import tools/dashboard/subscription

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
    rejoin: fn() -> Nil,
  )
}

/// What the Controls page is told: the poller sent a reading, the commander told
/// the tab something, the page is to join the poller or the commander from its
/// runtime's own process (`join`, see `subscription`), a button was clicked, or
/// the commander was not there to be asked.
pub type Message {
  Received(reading: Reading)
  Told(told: commander.Told)
  Joining(join: fn() -> Nil)
  JoiningCommander(join: fn() -> Nil)
  Asked(action: Action)
  Confirmed
  Cancelled
  Away
}

/// What the page says when the commander is not running.
const away_sentence =
  "The commander is not running. Nothing was asked. Try again in a moment."

/// The Controls page as an entry of the page list.
pub fn page() -> Page {
  Page(key: ControlsKey, title: "Controls", path: "/controls")
}

/// The Controls page as a server component.
pub fn app() -> lustre.App(Start, Model, Message) {
  lustre.application(init, update, view)
}

fn init(start: Start) -> #(Model, Effect(Message)) {
  #(
    Model(
      reading: None,
      standing: control.Standing(Free, None),
      refusal: None,
      commander: start.commander,
      rejoin: fn() { Nil },
    ),
    effect.batch([
      subscription.open(
        join: fn(subject) {
          read_poll.subscribe(poll: start.poller, subscriber: subject)
        },
        received: Received,
        joining: Joining,
      ),
      subscription.open(
        join: fn(subject) {
          // A commander that is away is joined again at the tab's next click.
          case
            commander.subscribe(commander: start.commander, subscriber: subject)
          {
            Ok(Nil) | Error(commander.NotRunning) -> Nil
          }
        },
        received: Told,
        joining: JoiningCommander,
      ),
    ]),
  )
}

fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  case message {
    Received(reading:) -> #(
      Model(..model, reading: Some(reading)),
      effect.none(),
    )
    Told(told: commander.Changed(standing:)) -> #(
      Model(..model, standing:),
      effect.none(),
    )
    Told(told: commander.Refused(refusal:)) -> #(
      Model(..model, refusal: Some(control.describe_refusal(refusal))),
      effect.none(),
    )
    Joining(join:) -> #(model, subscription.joined(join))
    JoiningCommander(join:) -> #(
      Model(..model, rejoin: join),
      subscription.joined(join),
    )
    Asked(action:) -> #(
      Model(..model, refusal: None),
      calling(model, fn(tab) {
        commander.ask(
          commander: model.commander,
          tab:,
          action:,
          reading: model.reading,
        )
      }),
    )
    Confirmed ->
      case model.standing.held {
        control.YourOffer(token:, plan: _) -> #(
          Model(..model, refusal: None),
          calling(model, fn(tab) {
            commander.confirm(
              commander: model.commander,
              tab:,
              token:,
              reading: model.reading,
            )
          }),
        )
        _ -> #(
          Model(
            ..model,
            refusal: Some(control.describe_refusal(control.NoOffer)),
          ),
          effect.none(),
        )
      }
    Cancelled -> #(
      Model(..model, refusal: None),
      calling(model, fn(tab) {
        commander.cancel(commander: model.commander, tab:)
      }),
    )
    Away -> #(Model(..model, refusal: Some(away_sentence)), effect.none())
  }
}

/// A call to the commander, made from the runtime's own process: the tab is that
/// process, the owner of the subject the commander tells. The tab joins the
/// commander first, so a commander that was away when the tab started tells it
/// from now on, before the call reaches the commander (both come from this
/// process, in this order). A commander that is not running answers the call at
/// once, and the page says so.
fn calling(
  model: Model,
  call: fn(process.Pid) -> Result(Nil, commander.NotRunning),
) -> Effect(Message) {
  effect.from(fn(dispatch) {
    model.rejoin()
    case call(process.self()) {
      Ok(Nil) -> Nil
      Error(commander.NotRunning) -> dispatch(Away)
    }
  })
}

// THE VIEW --------------------------------------------------------------------

/// The ask buttons, in the order the page shows them.
const actions = [
  Action(control.Stop, PlayServer),
  Action(control.Start, PlayServer),
  Action(control.Restart, PlayServer),
  Action(control.Stop, PlayDatabase),
  Action(control.Start, PlayDatabase),
  Action(control.Restart, PlayDatabase),
]

/// The Controls page's content: what the commander holds, the actions, the last
/// result and the last refusal.
pub fn view(model: Model) -> Element(Message) {
  html.section([], [
    html.h2([], [html.text("Controls")]),
    html.div([attribute.class("controls")], [
      now_card(model.standing),
      actions_card(model),
      result_card(model),
    ]),
  ])
}

fn now_card(standing: control.Standing) -> Element(Message) {
  html.div([attribute.class("card")], [
    html.div([attribute.class("label")], [html.text("Now")]),
    html.p([], [html.text(held_sentence(standing.held))]),
    html.div([], held_details(standing.held)),
  ])
}

fn held_sentence(held: control.Held) -> String {
  case held {
    Free -> "Nothing is running and no offer stands."
    control.YourOffer(token: _, plan:) ->
      "Offered: "
      <> control.action_text(plan.action)
      <> ". Click the confirm button to run it, or cancel."
    control.AnotherOffer ->
      "An offer made in another tab stands; wait until it ends or expires."
    control.Underway(action:, overdue_after_ms: _, overdue: _) ->
      "Running: " <> control.action_text(action)
  }
}

/// What follows the sentence: the plan of an offer in words with its buttons, or
/// the notice of a command that is overdue.
fn held_details(held: control.Held) -> List(Element(Message)) {
  case held {
    control.YourOffer(token: _, plan:) -> [
      html.p([], [html.text("Plan: " <> control.plan_text(plan))]),
      html.p([], [html.text(players_sentence(plan.players))]),
      html.p([], [html.text(save_sentence)]),
      html.p([], [html.text(hold_sentence)]),
      html.div([attribute.class("buttons")], [
        html.button(
          [
            attribute.type_("button"),
            attribute.class("danger"),
            event.on_click(Confirmed),
          ],
          [html.text("Confirm")],
        ),
        html.button([attribute.type_("button"), event.on_click(Cancelled)], [
          html.text("Cancel"),
        ]),
      ]),
    ]
    control.Underway(action: _, overdue_after_ms:, overdue: True) -> [
      html.p([attribute.class("empty")], [
        html.text(
          "This is taking longer than "
          <> int.to_string(overdue_after_ms / 1000)
          <> " s; still running on the host.",
        ),
      ]),
    ]
    Free | control.AnotherOffer | control.Underway(..) -> []
  }
}

fn players_sentence(players: Option(Int)) -> String {
  case players {
    Some(count) -> "Players connected: " <> int.to_string(count)
    None -> "Players connected: not known"
  }
}

const save_sentence =
  "Stopping the server asks the save of each connected player to finish first; a save that fails is logged and the stop goes on."

const hold_sentence = "The updater leaves the server stopped until a Start."

/// What the actions card says beside the tab's own offer: the offer is the tab's
/// to confirm or cancel, so it is not "another offer".
const own_offer_sentence = "Confirm or cancel the offer first."

/// The six actions while nothing is held: a button where the reading offers the
/// action, and the reason where it does not. With no reading, one sentence says
/// that nothing is offered. While an offer or a command stands, no action is
/// asked: beside the tab's own offer the card says what to do with it, and
/// beside another tab's offer or a running command that another stands.
fn actions_card(model: Model) -> Element(Message) {
  let label = html.div([attribute.class("label")], [html.text("Actions")])
  html.div([attribute.class("card")], case model.standing.held, model.reading {
    Free, Some(reading) -> [
      label,
      ..list.map(actions, fn(action) { action_slot(reading, action) })
    ]
    Free, None -> [
      label,
      html.p([attribute.class("empty")], [
        html.text(control.describe_refusal(control.NoReading)),
      ]),
    ]
    control.YourOffer(..), _ -> [
      label,
      html.p([attribute.class("empty")], [html.text(own_offer_sentence)]),
    ]
    control.AnotherOffer, _ | control.Underway(..), _ -> [
      label,
      html.p([attribute.class("empty")], [
        html.text(control.describe_refusal(control.Busy)),
      ]),
    ]
  })
}

/// One action's button, or the reason it is not offered. The reading is judged
/// at the time it was composed; the commander judges the ask at its own time.
fn action_slot(reading: Reading, action: Action) -> Element(Message) {
  html.div([attribute.class("action")], [
    case control.check(Some(reading), reading.composed_ms, action) {
      Ok(_) ->
        html.button(
          [
            attribute.type_("button"),
            attribute.class(case action.verb {
              control.Start -> "go"
              control.Stop | control.Restart -> "danger"
            }),
            event.on_click(Asked(action)),
          ],
          [html.text(button_label(action))],
        )
      Error(refusal) ->
        html.p([attribute.class("empty")], [
          html.text(
            control.action_text(action)
            <> ": "
            <> control.describe_refusal(refusal),
          ),
        ])
    },
  ])
}

fn button_label(action: Action) -> String {
  let verb = case action.verb {
    control.Stop -> "Stop"
    control.Start -> "Start"
    control.Restart -> "Restart"
  }
  let target = case action.target {
    PlayServer -> "server"
    PlayDatabase -> "database"
  }
  verb <> " " <> target
}

/// The last command's result and the refusal of the tab's last ask or confirm,
/// which is the card's last child.
fn result_card(model: Model) -> Element(Message) {
  html.div([attribute.class("card")], [
    html.div([attribute.class("label")], [html.text("Last result")]),
    html.p([], [
      html.text(case model.standing.last {
        Some(ended) -> control.describe_ended(ended)
        None -> "No command has run since the dashboard started."
      }),
    ]),
    ..case model.refusal {
      Some(refusal) -> [
        html.p([attribute.class("empty")], [html.text(refusal)]),
      ]
      None -> []
    }
  ])
}
