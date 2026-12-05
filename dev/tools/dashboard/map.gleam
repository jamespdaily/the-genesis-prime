//// The Map page: the zones that have ground, and the ground of the chosen one
//// drawn as a picture shaded by height.
////
//// ```text
////                          ┌──────── rule: begin, decide (pure) ────────┐
//// a click ─► Chose ───────►│ model, [AskAbout, ArmDeadline, Join] ──────┼─► shell: init, update
//// the cache's answer ─────►│                                            │     AskAbout ─► subscription.open ─► ground_cache.about
//// the deadline ───────────►└────────────────────────────────────────────┘     ArmDeadline ─► send_after ─► AskLate
//// ```
////
//// - The page starts on the first zone and asks the cache for its figures; a
////   click on a zone drops what was shown and asks for that zone's. A zone the
////   page was not started with is refused.
//// - Each ask makes its own reply subject whose message carries the asset, so an
////   answer is known by the zone it was asked for, and one for a zone that is no
////   longer chosen is dropped. The join of the subject is made in the runtime's
////   own process (`subscription`), so an answer the cache gives at once is kept.
//// - Each ask adds a reply handler and a deadline handler to the runtime's
////   selector, and they stay for the runtime's life (about 94 bytes each, so about
////   0.2 MB for a thousand clicks) because lustre 5.7.1 has no call that drops a
////   handler. They are freed when the tab closes or the cache restarts.
//// - An ask also arms the page's deadline (`Start.deadline_ms`): a zone still
////   awaited when it comes says "no answer", and the next choice, or an answer
////   that does come late for the zone still chosen, replaces that.
//// - The picture is the PNG the cache made, drawn as a CSS mask of the data
////   colour (`var(--data)`) at the address `ground/<asset>.png`, relative to the
////   document so it stays under the key's prefix; the lowest and highest height
////   it is shaded from are written beside it. A zone that has no picture says
////   why in the cache's words and draws no frame.

import gleam/erlang/process.{type Name}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre
import lustre/attribute
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import lustre/server_component
import tools/dashboard/ground_cache.{type Failure, type Figures}
import tools/dashboard/ground_zones.{type Zone}
import tools/dashboard/page.{type Page, MapKey, Page}
import tools/dashboard/subscription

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

/// The model a runtime starts with and what its shell is to do first: the first
/// zone is chosen and asked for, and with no zone nothing is.
pub fn begin(start start: Start) -> #(Model, List(Action)) {
  case start.zones {
    [] -> #(Model(start:, chosen: None, shown: NothingChosen), [])
    [first, ..] -> #(
      Model(start:, chosen: Some(first.folder), shown: Asking),
      asking(first.folder),
    )
  }
}

/// What the shell does to ask for a zone's figures: the ask, and its deadline.
fn asking(asset: String) -> List(Action) {
  [AskAbout(asset:), ArmDeadline(asset:)]
}

/// The model after a message and what the shell is to do.
pub fn decide(
  model model: Model,
  message message: Message,
) -> #(Model, List(Action)) {
  let chosen = model.chosen
  case message {
    Chose(asset:) ->
      case list.any(model.start.zones, fn(zone) { zone.folder == asset }) {
        True -> #(
          Model(..model, chosen: Some(asset), shown: Asking),
          asking(asset),
        )
        False -> #(model, [])
      }
    Joining(join:) -> #(model, [Join(join:)])
    AboutAnswered(asset:, answer:) if chosen == Some(asset) -> #(
      Model(..model, shown: case answer {
        Ok(figures) -> Drawn(figures:)
        Error(failure) -> Unmade(failure:)
      }),
      [],
    )
    AskLate(asset:) if chosen == Some(asset) && model.shown == Asking -> #(
      Model(..model, shown: Unmade(failure: ground_cache.NoAnswer)),
      [],
    )
    AboutAnswered(..) | AskLate(..) -> #(model, [])
  }
}

fn init(start: Start) -> #(Model, Effect(Message)) {
  let #(model, actions) = begin(start:)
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
        AskAbout(asset:) ->
          subscription.open(
            join: fn(reply) {
              ground_cache.about(cache: start.cache, asset:, reply:)
            },
            received: fn(answer) { AboutAnswered(asset:, answer:) },
            joining: Joining,
          )
        ArmDeadline(asset:) ->
          server_component.select(fn(_dispatch, deadline) {
            let _timer =
              process.send_after(deadline, start.deadline_ms, AskLate(asset:))
            process.new_selector() |> process.select(deadline)
          })
        Join(join:) -> subscription.joined(join:)
      }
    }),
  )
}

/// The Map page's content: the zones, and the chosen zone's picture or what it
/// is waiting for.
pub fn view(model model: Model) -> Element(Message) {
  html.section([], [
    html.h2([], [html.text("Map")]),
    case model.start.zones {
      [] ->
        html.p([attribute.class("empty")], [
          html.text(
            "There is no ground to show: the terrain folder holds no zone folder.",
          ),
        ])
      zones ->
        html.div([attribute.class("map")], [
          html.ul(
            [attribute.class("zones")],
            list.map(zones, zone_view(_, model.chosen)),
          ),
          html.div([attribute.class("zone-picture")], [shown_view(model)]),
        ])
    },
  ])
}

/// One zone: a button that chooses it, with its folder and the names of its
/// worlds.
fn zone_view(zone: Zone, chosen: Option(String)) -> Element(Message) {
  let is_chosen = chosen == Some(zone.folder)
  html.li([], [
    html.button(
      [
        attribute.type_("button"),
        attribute.classes([#("zone", True), #("chosen", is_chosen)]),
        attribute.attribute("aria-pressed", case is_chosen {
          True -> "true"
          False -> "false"
        }),
        event.on_click(Chose(asset: zone.folder)),
      ],
      [
        html.span([attribute.class("zone-name")], [html.text(zone.folder)]),
        html.span([attribute.class("worlds")], [
          html.text(
            zone.worlds
            |> list.map(fn(world) { world.name })
            |> string.join(", "),
          ),
        ]),
      ],
    ),
  ])
}

fn shown_view(model: Model) -> Element(Message) {
  case model.chosen, model.shown {
    Some(asset), Asking ->
      html.p([attribute.class("empty")], [
        html.text("Reading the ground of " <> asset <> "..."),
      ])
    Some(asset), Unmade(failure:) ->
      html.p([attribute.classes([#("status", True), #("role-bad", True)])], [
        html.text(
          "No picture of " <> asset <> ": " <> ground_cache.describe(failure),
        ),
      ])
    Some(asset), Drawn(figures:) -> picture_view(asset, figures)
    None, _ | _, NothingChosen -> element.none()
  }
}

/// The picture as a frame of the picture's own proportions whose colour is the
/// data role, cut to the picture's alpha, and the heights it is shaded from.
fn picture_view(asset: String, figures: Figures) -> Element(Message) {
  html.div([], [
    html.div(
      [
        attribute.class("ground"),
        attribute.styles([
          #(
            "aspect-ratio",
            int.to_string(figures.width)
              <> " / "
              <> int.to_string(figures.height),
          ),
          #("background", "var(--data)"),
          #(
            "mask-image",
            "url(" <> page.relative_link(page.picture_path(asset)) <> ")",
          ),
        ]),
      ],
      [],
    ),
    html.div([attribute.class("scale")], [
      height_fact("Lowest", figures.lowest),
      height_fact("Highest", figures.highest),
    ]),
    html.p([attribute.class("empty")], [
      html.text(
        "Heights are in world units. The picture is faint at the lowest place and solid at the highest.",
      ),
    ]),
  ])
}

fn height_fact(name: String, height: Float) -> Element(Message) {
  html.p([attribute.classes([#("fact", True), #("role-data", True)])], [
    html.span([attribute.class("name")], [html.text(name)]),
    html.span([attribute.class("state")], [
      html.text(float.to_string(float.to_precision(height, 1))),
    ]),
  ])
}
