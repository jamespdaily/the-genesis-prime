//// How a fact of the reading is shown, for the pages that show facts: a name, a
//// value in words and the palette role those words deserve, with the age and the
//// reason when the fact is stale, or why it was never read. The Overview and the
//// Developer page both draw their facts through this module.

import genesis_prime/platform/health/report as health_report
import genesis_prime/platform/health/tree
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import lustre/attribute
import lustre/element.{type Element}
import lustre/element/html
import tools/dashboard/host_reading.{
  type ContainerState, type Reading, type Section,
}

/// How a state looks: the palette role its words are shown in. `RoleRestarted`
/// is a warning that also flashes, for a supervisor the sampler has seen restart.
pub type Role {
  RoleOk
  RoleWarn
  RoleRestarted
  RoleBad
  RoleIdle
  RoleData
  RolePlain
}

/// A fact's value as the page shows it: its words, their role, and a detail.
pub type Shown {
  Shown(words: String, role: Role, detail: Option(String))
}

/// The class a role is drawn with.
pub fn role_class(role role: Role) -> String {
  case role {
    RoleOk -> "role-ok"
    RoleWarn -> "role-warn"
    RoleRestarted -> "role-warn flash"
    RoleBad -> "role-bad"
    RoleIdle -> "role-idle"
    RoleData -> "role-data"
    RolePlain -> "role-text"
  }
}

/// What a container's state says, in words and in the role that state deserves.
pub fn container(state state: ContainerState) -> Shown {
  case state {
    host_reading.ContainerRunning -> Shown("running", RoleOk, None)
    host_reading.ContainerStopping -> Shown("stopping", RoleWarn, None)
    host_reading.ContainerCreated -> Shown("created", RoleWarn, None)
    host_reading.ContainerExited -> Shown("exited", RoleBad, None)
    host_reading.ContainerMissing -> Shown("missing", RoleBad, None)
  }
}

/// One fact, from its section of the reading: its value in words, with its age
/// and reason when it is stale, or why it was never read.
pub fn fact(
  reading reading: Reading,
  name name: String,
  section section: Section(a),
  show show: fn(a) -> Shown,
) -> Element(message) {
  case section {
    host_reading.Never(reason:) ->
      html.div([attribute.class("fact")], [
        html.span([attribute.class("name")], [html.text(name)]),
        html.span([attribute.class("empty")], [
          html.text("No reading: " <> reason),
        ]),
      ])
    host_reading.Fresh(value:, ..) ->
      shown(name:, shown: show(value), stale: None)
    host_reading.Stale(value:, cause:, read_ms:) -> {
      let age = reading.composed_ms - read_ms
      shown(name:, shown: show(value), stale: Some(stale_words(cause, age)))
    }
  }
}

/// One fact that reads the health report: it is read from the health section, so
/// it is stale, or never read, exactly when that section is.
pub fn report_fact(
  reading reading: Reading,
  name name: String,
  show show: fn(health_report.Report) -> Shown,
) -> Element(message) {
  fact(reading, name, reading.health, fn(health: host_reading.Health) {
    show(health.report)
  })
}

/// How long the server has run, a fact of the health report.
pub fn uptime(reading reading: Reading) -> Element(message) {
  report_fact(reading, "Uptime", fn(report) {
    Shown(duration_words(report.uptime_ms), RoleData, None)
  })
}

/// The game connections the host counts, under `name`, with `detail` beside
/// the count.
pub fn connections(
  reading reading: Reading,
  name name: String,
  detail detail: Option(String),
) -> Element(message) {
  fact(reading, name, reading.connections, fn(count) {
    Shown(int.to_string(count), RoleData, detail)
  })
}

/// The players in the world, a fact of the health report: the units supervisor's count of active
/// children, one unit for each player's stay, as of the sampler's last tick.
pub fn players(reading reading: Reading) -> Element(message) {
  report_fact(reading, "Players in the world", players_shown)
}

/// What the players fact says of a report: the units supervisor's count in the data role, or why
/// there is none, in the idle role: `not counted` when the supervisor gave no answer at that tick (a
/// zero would say there is no player), `not listed` when the report holds no tree or no units row.
///
/// Gaps: a player is counted from the start of its unit until the unit ends, so a player who has
/// asked to camp (0xBF) is counted until the client's 0xC0 ends the stay
/// (`unit/player/camp.gleam`), as a player in the world is. The count is the one of the sampler's
/// last tick (`period_ms: 5000`, `genesis_prime.gleam`), up to 5 s old, and the fact shows stale
/// after 15 s with no change in the report. A bot is a unit like a player, and nothing here tells
/// them apart.
pub fn players_shown(report report: health_report.Report) -> Shown {
  let detail =
    Some("Player units alive in the play server, counted every 5 seconds.")
  case option.map(report.tree, dict.get(_, tree.Units)) {
    Some(Ok(Some(counted))) ->
      Shown(int.to_string(counted.active), RoleData, detail)
    Some(Ok(None)) -> Shown("not counted", RoleIdle, detail)
    Some(Error(Nil)) | None -> Shown("not listed", RoleIdle, detail)
  }
}

fn shown(
  name name: String,
  shown shown: Shown,
  stale stale: Option(String),
) -> Element(message) {
  html.div(
    [
      attribute.classes([
        #("fact", True),
        #("stale", option.is_some(stale)),
        #(role_class(shown.role), True),
      ]),
    ],
    list.flatten([
      [
        html.span([attribute.class("name")], [html.text(name)]),
        html.span([attribute.class("state")], [html.text(shown.words)]),
      ],
      case shown.detail {
        Some(detail) -> [
          html.span([attribute.class("detail")], [html.text(detail)]),
        ]
        None -> []
      },
      case stale {
        Some(words) -> [html.span([attribute.class("why")], [html.text(words)])]
        None -> []
      },
    ]),
  )
}

/// A supervisor's name.
pub fn supervisor_name(key key: tree.Key) -> String {
  case key {
    tree.Store -> "Store"
    tree.Writers -> "Writers"
    tree.Creatures -> "Creatures"
    tree.Units -> "Units"
    tree.Maps -> "Maps"
  }
}

/// "stale 12 s: the reason".
pub fn stale_words(
  cause cause: host_reading.Cause,
  age_ms age_ms: Int,
) -> String {
  let reason = case cause {
    host_reading.ReadFailed(reason:) -> reason
    host_reading.NoNewReading ->
      "no new reading for " <> int.to_string(int.max(0, age_ms) / 1000) <> " s"
    host_reading.Unchanged ->
      "the report has not changed for " <> duration_words(age_ms)
  }
  "stale " <> duration_words(age_ms) <> ": " <> reason
}

/// A length of time in the largest whole unit: "5 s", "3 min", "138 h".
pub fn duration_words(ms ms: Int) -> String {
  case int.max(0, ms) / 1000 {
    seconds if seconds < 60 -> int.to_string(seconds) <> " s"
    seconds if seconds < 3600 -> int.to_string(seconds / 60) <> " min"
    seconds -> int.to_string(seconds / 3600) <> " h"
  }
}
