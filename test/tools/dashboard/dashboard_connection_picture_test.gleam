//// The connection picture as the SVG text a reading draws: the client, the play
//// server and the play database as parts, and the links between them. What
//// each part and link means rides on its class, its dash style and its words
//// (never colour alone), and the whole picture is one `role="img"` with a
//// sentence for a screen reader. A link nothing measures is drawn as not
//// measured, never as healthy.

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import lustre/element
import tools/dashboard/connection_picture
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/host_reading.{
  type Reading, Database, Fresh, Never, Reading, Server, Stale,
}
import tools/owned_test

/// The picture of a reading as text.
fn drawn(reading: Reading) -> String {
  element.to_string(connection_picture.view(reading:))
}

/// The inside of every group of the class `class`, in the order drawn: each
/// part and each link is a `<g>` that holds its title, its shape and its words.
fn groups(svg: String, class: String) -> List(String) {
  case string.split(svg, "<g class=\"" <> class <> "\">") {
    [_before, ..after] ->
      list.map(after, fn(piece) {
        case string.split(piece, "</g>") {
          [inside, ..] -> inside
          [] -> ""
        }
      })
    [] -> []
  }
}

/// A healthy reading read at 10 s with 3 game connections.
fn with_3_connections() -> Reading {
  Reading(..support.fresh(10_000), connections: Fresh(3, 10_000))
}

fn server_in(
  state: host_reading.ContainerState,
) -> host_reading.Section(host_reading.Server) {
  Fresh(
    Server(
      state:,
      revision: Some("9d2015a0"),
      address: Some("192.168.1.5"),
      ready: state == host_reading.ContainerRunning,
    ),
    10_000,
  )
}

fn database_in(
  state: host_reading.ContainerState,
  ready: Bool,
) -> host_reading.Section(host_reading.Database) {
  Fresh(Database(state:, ready:), 10_000)
}

/// One group of a picture: the class that names it and what its text holds and
/// does not hold.
type Row {
  Row(
    name: String,
    reading: Reading,
    class: String,
    has: List(String),
    lacks: List(String),
  )
}

pub fn the_picture_names_each_part_and_link_by_class_dash_and_words_test() -> Nil {
  use <- owned_test.run(5000)
  let unreadable = host_reading.ReadFailed("lsof is not there")
  let rows = [
    // The game link: one solid line that counts the connections.
    Row(
      "the game link counts 3 connections and is solid",
      with_3_connections(),
      "link game",
      [
        "<title>3 game connections seen at the host</title>",
        ">3 game connections<",
      ],
      ["stroke-dasharray", "unreadable"],
    ),
    Row(
      "the game link says one connection in the singular",
      Reading(..with_3_connections(), connections: Fresh(1, 10_000)),
      "link game",
      [
        "<title>1 game connection seen at the host</title>",
        ">1 game connection<",
      ],
      ["stroke-dasharray", "unreadable"],
    ),
    Row(
      "the game link says unreadable and is dashed when the read failed",
      Reading(..with_3_connections(), connections: Stale(3, unreadable, 8000)),
      "link game unreadable",
      [
        "<title>Game connections: unreadable</title>", ">unreadable<",
        "stroke-dasharray=\"2 4\"",
      ],
      ["3 game connections"],
    ),
    Row(
      "the game link says unreadable when no new read came",
      Reading(
        ..with_3_connections(),
        connections: Stale(3, host_reading.NoNewReading, 4000),
      ),
      "link game unreadable",
      [
        "<title>Game connections: unreadable</title>",
        "stroke-dasharray=\"2 4\"",
      ],
      ["3 game connections"],
    ),
    Row(
      "the game link says unreadable when it was never read",
      Reading(..with_3_connections(), connections: Never("lsof is not there")),
      "link game unreadable",
      [
        "<title>Game connections: unreadable</title>",
        "stroke-dasharray=\"2 4\"",
      ],
      ["game connections seen"],
    ),
    // The dot that travels the game link, 200 units from the client's box to
    // the server's: drawn when the link is measured and has a connection to
    // show, never on an unreadable link or on one that counts none.
    Row(
      "the game link with 3 connections holds one dot that travels its 200 units",
      with_3_connections(),
      "link game",
      ["<circle", "class=\"link-dot\"", "--dx:200px"],
      [],
    ),
    Row(
      "the game link with 1 connection holds the dot too",
      Reading(..with_3_connections(), connections: Fresh(1, 10_000)),
      "link game",
      ["<circle", "class=\"link-dot\"", "--dx:200px"],
      [],
    ),
    Row(
      "the game link with no connection holds no dot, since nothing moves",
      Reading(..with_3_connections(), connections: Fresh(0, 10_000)),
      "link game",
      [">0 game connections<"],
      ["link-dot", "<circle"],
    ),
    Row(
      "a stale game link holds no dot",
      Reading(..with_3_connections(), connections: Stale(3, unreadable, 8000)),
      "link game unreadable",
      [">unreadable<"],
      ["link-dot", "<circle"],
    ),
    Row(
      "a game link never read holds no dot",
      Reading(..with_3_connections(), connections: Never("lsof is not there")),
      "link game unreadable",
      [">unreadable<"],
      ["link-dot", "<circle"],
    ),
    // The client: no state, only the address the server hands out.
    Row(
      "the client box is labelled and says it connects to the address",
      with_3_connections(),
      "part client",
      [">WildStar client<", ">connects to<", ">192.168.1.5<"],
      ["role-"],
    ),
    Row(
      "the client box shows no address when the server has none",
      Reading(
        ..with_3_connections(),
        server: Fresh(
          Server(
            state: host_reading.ContainerRunning,
            revision: None,
            address: None,
            ready: True,
          ),
          10_000,
        ),
      ),
      "part client",
      [">WildStar client<"],
      ["192."],
    ),
    // The server box: the container's state, then the health report's.
    Row(
      "the server box is running and its report fresh",
      with_3_connections(),
      "part server role-ok",
      [">Play server<", ">running<", ">health report fresh<"],
      ["(stale)"],
    ),
    Row(
      "the server box says the report has not changed for 20 s",
      Reading(
        ..support.fresh(20_000),
        health: Stale(
          support.shown_health(support.healthy_health()),
          host_reading.Unchanged,
          0,
        ),
      ),
      "part server role-warn",
      [">running<", ">health report unchanged for 20 s<"],
      ["health report fresh"],
    ),
    Row(
      "the server box says the report is stale when its read failed",
      Reading(
        ..support.fresh(10_000),
        health: Stale(
          support.shown_health(support.healthy_health()),
          unreadable,
          8000,
        ),
      ),
      "part server role-warn",
      [">running<", ">health report stale<"],
      ["health report fresh"],
    ),
    Row(
      "the server box says there is no health report",
      Reading(..support.fresh(10_000), health: Never("no health file")),
      "part server role-warn",
      [">running<", ">no health report<"],
      ["health report fresh"],
    ),
    Row(
      "the server box says stale when no new read came",
      Reading(
        ..support.fresh(10_000),
        server: Stale(support.running_server(), host_reading.NoNewReading, 4000),
      ),
      "part server role-warn",
      [">running (stale)<"],
      [],
    ),
    Row(
      "the server box says unknown when the server was never read",
      Reading(..support.fresh(10_000), server: Never("podman is not there")),
      "part server role-warn",
      [">unknown<"],
      ["health report"],
    ),
    Row(
      "a stopping server is a warning and says nothing of the report",
      Reading(
        ..support.fresh(10_000),
        server: server_in(host_reading.ContainerStopping),
      ),
      "part server role-warn",
      [">stopping<"],
      ["health report"],
    ),
    Row(
      "a created server is a warning and says nothing of the report",
      Reading(
        ..support.fresh(10_000),
        server: server_in(host_reading.ContainerCreated),
      ),
      "part server role-warn",
      [">created<"],
      ["health report"],
    ),
    Row(
      "an exited server is bad and says nothing of the report",
      Reading(
        ..support.fresh(10_000),
        server: server_in(host_reading.ContainerExited),
      ),
      "part server role-bad",
      [">exited<"],
      ["health report"],
    ),
    Row(
      "a missing server is bad and says nothing of the report",
      Reading(
        ..support.fresh(10_000),
        server: server_in(host_reading.ContainerMissing),
      ),
      "part server role-bad",
      [">missing<"],
      ["health report"],
    ),
    // The database box: the container's state, then whether it accepts.
    Row(
      "the database box is running and accepts connections",
      with_3_connections(),
      "part database role-ok",
      [">Play database<", ">running<", ">accepts connections<"],
      ["does not accept"],
    ),
    Row(
      "the database box says it does not accept connections",
      Reading(
        ..with_3_connections(),
        database: database_in(host_reading.ContainerRunning, False),
      ),
      "part database role-warn",
      [">running<", ">does not accept connections<"],
      [">accepts connections<"],
    ),
    Row(
      "an exited database is bad and says nothing of accepting",
      Reading(
        ..with_3_connections(),
        database: database_in(host_reading.ContainerExited, False),
      ),
      "part database role-bad",
      [">exited<"],
      ["accept"],
    ),
    Row(
      "a missing database is bad",
      Reading(
        ..with_3_connections(),
        database: database_in(host_reading.ContainerMissing, False),
      ),
      "part database role-bad",
      [">missing<"],
      ["accept"],
    ),
    Row(
      "a created database is a warning",
      Reading(
        ..with_3_connections(),
        database: database_in(host_reading.ContainerCreated, False),
      ),
      "part database role-warn",
      [">created<"],
      ["accept"],
    ),
    Row(
      "a stopping database is a warning",
      Reading(
        ..with_3_connections(),
        database: database_in(host_reading.ContainerStopping, False),
      ),
      "part database role-warn",
      [">stopping<"],
      ["accept"],
    ),
    Row(
      "the database box says stale when no new read came",
      Reading(
        ..with_3_connections(),
        database: Stale(
          support.ready_database(),
          host_reading.NoNewReading,
          4000,
        ),
      ),
      "part database role-warn",
      [">running (stale)<"],
      [],
    ),
    Row(
      "the database box says unknown when it was never read",
      Reading(..with_3_connections(), database: Never("podman is not there")),
      "part database role-warn",
      [">unknown<"],
      ["accept"],
    ),
  ]
  list.each(rows, fn(row) {
    let found = groups(drawn(row.reading), row.class)
    assert list.length(found) == 1
      as { row.name <> ": exactly one group of the class " <> row.class }
    let text = string.concat(found)
    list.each(row.has, fn(piece) {
      assert string.contains(text, piece) as { row.name <> ": holds " <> piece }
    })
    list.each(row.lacks, fn(piece) {
      assert !string.contains(text, piece)
        as { row.name <> ": lacks " <> piece }
    })
  })
  check_the_unmeasured_links()
  check_the_sentence()
}

/// The three links nothing measures: dashed, titled and worded as not measured,
/// and nothing but the game link drawn as measured.
fn check_the_unmeasured_links() -> Nil {
  let svg = drawn(with_3_connections())
  let titles = [
    "<title>Port 6600 (STS): not measured</title>",
    "<title>Port 23115 (auth): not measured</title>",
    "<title>Server to database: not measured</title>",
  ]
  let found = groups(svg, "link unmeasured")
  assert list.length(found) == 3 as "three links are drawn as not measured"
  assert list.map(found, fn(group) {
      list.map(titles, string.contains(group, _))
    })
    == [
      [True, False, False],
      [False, True, False],
      [False, False, True],
    ]
    as "the links are the STS port, the auth port and the database link, in that order"
  list.each(found, fn(group) {
    assert string.contains(group, "stroke-dasharray=\"6 4\"")
      as "an unmeasured link is dashed"
    assert string.contains(group, ">not measured<")
      as "an unmeasured link says so in its words"
  })
  // The picture draws nothing as measured but the game link, and no dot but
  // the game link's: one dot in the whole picture, none on a link that nothing
  // measures.
  assert list.length(string.split(svg, "class=\"link-dot\"")) == 2
    as "the picture holds exactly one dot"
  list.each(found, fn(group) {
    assert !string.contains(group, "link-dot")
      as "a link that nothing measures has no dot"
  })
  assert list.length(groups(svg, "link game")) == 1
    as "one game link is drawn as measured"
  assert groups(svg, "link game")
    |> string.concat
    |> string.contains("stroke-dasharray")
    == False
    as "the measured link is solid"
}

/// The `aria-label` attribute a picture carries: what the connections, the
/// server and the database are, then the links nothing measures.
fn aria_sentence(
  first first: String,
  server server: String,
  database database: String,
) -> String {
  "aria-label=\""
  <> first
  <> " Play server: "
  <> server
  <> ". Play database: "
  <> database
  <> ". Not measured: port 6600, port 23115, server to database.\""
}

/// The picture is one image whose label says the same in a sentence.
fn check_the_sentence() -> Nil {
  let rows = [
    #(
      "a healthy reading",
      with_3_connections(),
      aria_sentence(
        first: "Connections: 3 game connections seen at the host.",
        server: "running, health report fresh",
        database: "running, accepts connections",
      ),
    ),
    #(
      "unreadable connections",
      Reading(
        ..with_3_connections(),
        connections: Stale(3, host_reading.ReadFailed("boom"), 8000),
      ),
      aria_sentence(
        first: "Connections: game connections unreadable.",
        server: "running, health report fresh",
        database: "running, accepts connections",
      ),
    ),
    #(
      "a server that has exited and a database that does not accept",
      Reading(
        ..with_3_connections(),
        server: server_in(host_reading.ContainerExited),
        database: database_in(host_reading.ContainerRunning, False),
      ),
      aria_sentence(
        first: "Connections: 3 game connections seen at the host.",
        server: "exited",
        database: "running, does not accept connections",
      ),
    ),
    #(
      "a report that has not changed",
      Reading(
        ..support.fresh(20_000),
        connections: Fresh(3, 20_000),
        health: Stale(
          support.shown_health(support.healthy_health()),
          host_reading.Unchanged,
          0,
        ),
      ),
      aria_sentence(
        first: "Connections: 3 game connections seen at the host.",
        server: "running, health report unchanged for 20 s",
        database: "running, accepts connections",
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let svg = drawn(row.1)
    assert string.contains(svg, "role=\"img\"")
      as { row.0 <> ": the picture is an image" }
    assert string.contains(svg, row.2)
      as { row.0 <> ": the sentence is " <> row.2 }
    assert list.length(string.split(svg, "role=\"img\"")) == 2
      as { row.0 <> ": one image, not one for each part" }
  })
}
