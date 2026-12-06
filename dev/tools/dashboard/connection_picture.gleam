//// The picture of the client, the play server and its database, with the links
//// between them, drawn as inline SVG from a reading.
////
//// ```text
////                 6600 (STS)   not measured
////  WildStar  ──────────────────────────────►  Play server ──────►  Play database
////  client      24000 (game)   N connections                 not measured
////              23115 (auth)   not measured
//// ```
////
//// A part says what it is in words, and its outline carries the palette role of
//// that state; a link says what it is in its words and its dash style: solid for
//// the one link the host measures (the game connections), dashes of 2 and 4 for
//// that link when its read failed, dashes of 6 and 4 for a link nothing
//// measures. Colour is never the only sign. The whole picture is one image whose
//// `aria-label` says the same in a sentence.

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre/attribute
import lustre/element.{type Element}
import lustre/element/svg
import tools/dashboard/fact_view.{type Role, RoleBad, RoleOk, RoleWarn}
import tools/dashboard/host_reading.{
  type ContainerState, type Database, type Reading, type Section, type Server,
  ContainerRunning, Fresh, Never, NoNewReading, ReadFailed, Server, Stale,
  Unchanged,
}
import tools/dashboard/svg_attribute

/// The picture's width and height in its own units; the page scales it.
const width = 940

const height = 200

/// A box's top, height and the line through its middle.
const box_top = 20

const box_height = 160

const middle = 100

/// A box's left edge and width: the client, the play server, the play database.
const client_left = 10

const client_width = 130

const server_left = 340

const server_width = 220

const database_left = 720

const database_width = 210

/// The dash of a link whose read failed, and of a link nothing measures, as an
/// SVG `stroke-dasharray`.
const unreadable_dash = "2 4"

const unmeasured_dash = "6 4"

/// A part of the picture: the role of its outline and the words of its lines.
type Part {
  Part(role: Role, lines: List(String))
}

/// A container as a part shows it: its state in words, the role of those words,
/// and the section's value when the container runs (a stale read counts).
type Box(value) {
  Box(words: String, role: Role, running: Option(value))
}

/// A link: the class that styles it, the title and the words that say what it
/// is, the name of what it carries, the dash of its line, if dashed, and whether
/// something moves along it (a dot travels it).
type Link {
  Link(
    class: String,
    title: String,
    name: String,
    words: String,
    dash: Option(String),
    travels: Bool,
  )
}

/// The picture of a reading.
pub fn view(reading reading: Reading) -> Element(message) {
  let server = server_part(reading)
  let database = database_part(reading)
  let game = game_link(reading.connections)
  svg.svg(
    [
      attribute.class("picture"),
      attribute.role("img"),
      attribute.aria_label(sentence(
        connections: reading.connections,
        game:,
        server:,
        database:,
      )),
      attribute.attribute(
        "viewBox",
        "0 0 " <> int.to_string(width) <> " " <> int.to_string(height),
      ),
    ],
    [
      part(
        class: "part client",
        left: client_left,
        width: client_width,
        name: "WildStar client",
        lines: case address(reading) {
          Some(address) -> ["connects to", address]
          None -> []
        },
      ),
      part(
        class: "part server " <> fact_view.role_class(server.role),
        left: server_left,
        width: server_width,
        name: "Play server",
        lines: server.lines,
      ),
      part(
        class: "part database " <> fact_view.role_class(database.role),
        left: database_left,
        width: database_width,
        name: "Play database",
        lines: database.lines,
      ),
      link(
        unmeasured("Port 6600 (STS)"),
        from: client_left + client_width,
        to: server_left,
        y: 50,
      ),
      link(game, from: client_left + client_width, to: server_left, y: middle),
      link(
        unmeasured("Port 23115 (auth)"),
        from: client_left + client_width,
        to: server_left,
        y: 150,
      ),
      link(
        unmeasured("Server to database"),
        from: server_left + server_width,
        to: database_left,
        y: middle,
      ),
    ],
  )
}

/// The sentence the picture's `aria-label` holds.
fn sentence(
  connections connections: Section(Int),
  game game: Link,
  server server: Part,
  database database: Part,
) -> String {
  let seen = case connections {
    Fresh(..) -> game.title
    Stale(..) | Never(..) -> "game connections unreadable"
  }
  "Connections: "
  <> seen
  <> ". Play server: "
  <> string.join(server.lines, ", ")
  <> ". Play database: "
  <> string.join(database.lines, ", ")
  <> ". Not measured: port 6600, port 23115, server to database."
}

// THE PARTS -------------------------------------------------------------------

/// The address the play server hands out, which is where the client connects.
fn address(reading: Reading) -> Option(String) {
  case reading.server {
    Fresh(value: Server(address:, ..), ..)
    | Stale(value: Server(address:, ..), ..) -> address
    Never(..) -> None
  }
}

fn server_part(reading: Reading) -> Part {
  let box = container(reading.server, fn(server: Server) { server.state })
  running_part(box, fn(_) { report_line(reading) })
}

fn database_part(reading: Reading) -> Part {
  let box =
    container(reading.database, fn(database: Database) { database.state })
  running_part(box, fn(database: Database) {
    case database.ready {
      True -> #("accepts connections", RoleOk)
      False -> #("does not accept connections", RoleWarn)
    }
  })
}

/// The part of a container: its state, and when it runs, the line `detail`
/// gives for the running value, whose role is the outline's when the state
/// itself is a plain running.
fn running_part(box: Box(value), detail: fn(value) -> #(String, Role)) -> Part {
  case box.running {
    Some(value) -> {
      let #(words, role) = detail(value)
      Part(
        role: case box.role {
          RoleOk -> role
          RoleWarn
          | RoleBad
          | fact_view.RoleRestarted
          | fact_view.RoleIdle
          | fact_view.RoleData
          | fact_view.RolePlain -> box.role
        },
        lines: [box.words, words],
      )
    }
    None -> Part(role: box.role, lines: [box.words])
  }
}

/// A container's state as its box shows it. A read that is stale or was never
/// made is never plain running or plain anything: it is a warning, and says so.
fn container(
  section: Section(value),
  state_of: fn(value) -> ContainerState,
) -> Box(value) {
  case section {
    Never(..) -> Box(words: "unknown", role: RoleWarn, running: None)
    Fresh(value:, ..) -> boxed(value, state_of(value), stale: False)
    Stale(value:, ..) -> boxed(value, state_of(value), stale: True)
  }
}

fn boxed(value: value, state: ContainerState, stale stale: Bool) -> Box(value) {
  let shown = fact_view.container(state)
  let running = case state {
    ContainerRunning -> Some(value)
    host_reading.ContainerStopping
    | host_reading.ContainerCreated
    | host_reading.ContainerExited
    | host_reading.ContainerMissing -> None
  }
  case stale {
    False -> Box(words: shown.words, role: shown.role, running:)
    True ->
      Box(
        words: shown.words <> " (stale)",
        role: case shown.role {
          RoleOk -> RoleWarn
          RoleWarn
          | RoleBad
          | fact_view.RoleRestarted
          | fact_view.RoleIdle
          | fact_view.RoleData
          | fact_view.RolePlain -> shown.role
        },
        running:,
      )
  }
}

/// What the health report says of the server that runs: fresh, unchanged for a
/// time, stale or missing, and the role of that.
fn report_line(reading: Reading) -> #(String, Role) {
  case reading.health {
    Fresh(..) -> #("health report fresh", RoleOk)
    Stale(cause: Unchanged, read_ms:, ..) -> #(
      "health report unchanged for "
        <> fact_view.duration_words(reading.composed_ms - read_ms),
      RoleWarn,
    )
    Stale(cause: ReadFailed(..), ..) | Stale(cause: NoNewReading, ..) -> #(
      "health report stale",
      RoleWarn,
    )
    Never(..) -> #("no health report", RoleWarn)
  }
}

/// One box: its outline, its name and the words of its lines, centred.
fn part(
  class class: String,
  left left: Int,
  width width: Int,
  name name: String,
  lines lines: List(String),
) -> Element(message) {
  let centre = left + width / 2
  svg.g([attribute.class(class)], [
    svg.rect([
      svg_attribute.whole("x", left),
      svg_attribute.whole("y", box_top),
      svg_attribute.whole("width", width),
      svg_attribute.whole("height", box_height),
      svg_attribute.whole("rx", 3),
    ]),
    svg.text(
      [
        attribute.class("name"),
        svg_attribute.whole("x", centre),
        svg_attribute.whole("y", 60),
        attribute.attribute("text-anchor", "middle"),
      ],
      name,
    ),
    ..list.index_map(lines, fn(line, index) {
      svg.text(
        [
          svg_attribute.whole("x", centre),
          svg_attribute.whole("y", 96 + 24 * index),
          attribute.attribute("text-anchor", "middle"),
        ],
        line,
      )
    })
  ])
}

// THE LINKS -------------------------------------------------------------------

/// The game link: solid and counting the connections when they were read, with a
/// dot that travels it while there is a connection to carry, dashed and
/// unreadable when the read failed, has not been renewed or was never made.
fn game_link(connections: Section(Int)) -> Link {
  case connections {
    Fresh(value: 1, ..) ->
      Link(
        class: "link game",
        title: "1 game connection seen at the host",
        name: "Port 24000 (game)",
        words: "1 game connection",
        dash: None,
        travels: True,
      )
    Fresh(value: count, ..) ->
      Link(
        class: "link game",
        title: int.to_string(count) <> " game connections seen at the host",
        name: "Port 24000 (game)",
        words: int.to_string(count) <> " game connections",
        dash: None,
        travels: count > 0,
      )
    Stale(..) | Never(..) ->
      Link(
        class: "link game unreadable",
        title: "Game connections: unreadable",
        name: "Port 24000 (game)",
        words: "unreadable",
        dash: Some(unreadable_dash),
        travels: False,
      )
  }
}

/// A link nothing measures.
fn unmeasured(name: String) -> Link {
  Link(
    class: "link unmeasured",
    title: name <> ": not measured",
    name:,
    words: "not measured",
    dash: Some(unmeasured_dash),
    travels: False,
  )
}

/// One link: a line between two boxes at height `y`, the dot that travels it
/// when something moves along it, its name above and its words below.
fn link(link: Link, from from: Int, to to: Int, y y: Int) -> Element(message) {
  let centre = { from + to } / 2
  svg.g(
    [attribute.class(link.class)],
    list.flatten([
      [
        svg.title([], [element.text(link.title)]),
        svg.line(
          list.flatten([
            [
              svg_attribute.whole("x1", from),
              svg_attribute.whole("y1", y),
              svg_attribute.whole("x2", to),
              svg_attribute.whole("y2", y),
            ],
            case link.dash {
              Some(dash) -> [attribute.attribute("stroke-dasharray", dash)]
              None -> []
            },
          ]),
        ),
      ],
      case link.travels {
        True -> [dot(from:, to:, y:)]
        False -> []
      },
      [
        svg.text(
          [
            svg_attribute.whole("x", centre),
            svg_attribute.whole("y", y - 8),
            attribute.attribute("text-anchor", "middle"),
          ],
          link.name,
        ),
        svg.text(
          [
            svg_attribute.whole("x", centre),
            svg_attribute.whole("y", y + 18),
            attribute.attribute("text-anchor", "middle"),
          ],
          link.words,
        ),
      ],
    ]),
  )
}

/// The dot that travels a link: it starts at the link's left end and moves the
/// link's whole length, which the stylesheet's animation reads from `--dx`.
fn dot(from from: Int, to to: Int, y y: Int) -> Element(message) {
  svg.circle([
    attribute.class("link-dot"),
    svg_attribute.whole("cx", from),
    svg_attribute.whole("cy", y),
    svg_attribute.whole("r", 4),
    attribute.style("--dx", int.to_string(to - from) <> "px"),
  ])
}
