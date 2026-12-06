//// The Overview's players fact: how many players are in the world, read from the health report's
//// supervision tree as the number of active children of the units supervisor (one unit for each
//// player's stay, `unit/supervisor`). The words and role it shows for each state of that count (a
//// count, zero, no answer, no row), that it is stale or never read exactly when the health report
//// is and not when the game connections are, and that the Overview shows it before the game
//// connections and as its own number: a player is a unit, and a socket on the game port is
//// not one.

import genesis_prime/platform/health/report as health_report
import genesis_prime/platform/health/tree.{type Tree, Counted}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import lustre/element
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/fact_view.{RoleData, RoleIdle, Shown}
import tools/dashboard/host_reading.{type Reading, Fresh, Never, Reading, Stale}
import tools/dashboard/overview.{Model}
import tools/owned_test

const detail = "Player units alive in the play server, counted every 5 seconds."

/// `support.supervision()` (the store 2, the writers 1, the creatures 2400, the units 3, the maps
/// not answering) with the units row set to `units`, so a count read from another supervisor's
/// row is a wrong number.
fn supervision_with_units(units: Option(tree.Counted)) -> Option(Tree) {
  option.map(support.supervision(), dict.insert(_, tree.Units, units))
}

fn report_of(tree: Option(Tree)) -> health_report.Report {
  health_report.Report(..support.healthy_health(), tree:)
}

fn units_counted(active: Int) -> Option(Tree) {
  supervision_with_units(Some(Counted(active:, restarts: 0)))
}

/// A reading composed at 20 s whose health is `health` and whose game connections are
/// `connections`; every other fact is fresh.
fn reading_of(
  health health: host_reading.Section(host_reading.Health),
  connections connections: host_reading.Section(Int),
) -> Reading {
  Reading(..support.fresh(20_000), health:, connections:)
}

fn fresh_health(
  tree: Option(Tree),
) -> host_reading.Section(host_reading.Health) {
  Fresh(support.shown_health(report_of(tree)), 20_000)
}

fn html_of(fact: element.Element(Nil)) -> String {
  element.to_string(fact)
}

/// The name and the words of a fact, as the page writes them side by side.
fn name_and_state(name: String, state: String) -> String {
  "<span class=\"name\">"
  <> name
  <> "</span><span class=\"state\">"
  <> state
  <> "</span>"
}

pub fn a_units_supervisor_with_three_active_children_reads_three_players_in_the_data_role_test() -> Nil {
  use <- owned_test.run(5000)
  assert fact_view.players_shown(report_of(units_counted(3)))
    == Shown("3", RoleData, Some(detail))
}

pub fn a_server_with_no_active_unit_reads_zero_players_not_a_missing_count_test() -> Nil {
  use <- owned_test.run(5000)
  assert fact_view.players_shown(report_of(units_counted(0)))
    == Shown("0", RoleData, Some(detail))
}

pub fn a_units_supervisor_that_gave_no_answer_reads_not_counted_in_the_idle_role_and_never_zero_test() -> Nil {
  use <- owned_test.run(5000)
  let shown = fact_view.players_shown(report_of(supervision_with_units(None)))
  assert shown.words != "0"
    as "a supervisor that did not answer has no count to show"
  assert shown == Shown("not counted", RoleIdle, Some(detail))
}

pub fn a_report_with_no_tree_or_no_units_row_reads_not_listed_in_the_idle_role_test() -> Nil {
  use <- owned_test.run(5000)
  let without_units =
    option.map(support.supervision(), dict.delete(_, tree.Units))
  assert without_units != None
  list.each([None, without_units], fn(listed) {
    assert fact_view.players_shown(report_of(listed))
      == Shown("not listed", RoleIdle, Some(detail))
  })
}

pub fn the_players_fact_is_stale_and_never_read_exactly_when_the_health_report_is_test() -> Nil {
  use <- owned_test.run(5000)
  let tree = units_counted(3)

  // The report stopped changing 20 s ago: the players are stale with the reason, the game
  // connections fresh.
  let stale_health =
    Stale(support.shown_health(report_of(tree)), host_reading.Unchanged, 0)
  let reading = reading_of(health: stale_health, connections: Fresh(5, 20_000))
  let players = html_of(fact_view.players(reading))
  assert string.contains(players, "<div class=\"fact stale role-data")
    as "the players are drawn stale"
  assert string.contains(
    players,
    "stale 20 s: the report has not changed for 20 s",
  )
    as "with the age and the reason"
  assert string.contains(players, name_and_state("Players in the world", "3"))
    as "and still the last count"
  let connections =
    html_of(fact_view.connections(reading, "Game connections", None))
  assert !string.contains(connections, "stale")
    as "the game connections keep their own section: fresh"
  assert string.contains(connections, name_and_state("Game connections", "5"))

  // No health file: the players say why they were never read, the connections have a number.
  let reading =
    reading_of(health: Never("no health file"), connections: Fresh(5, 20_000))
  let players = html_of(fact_view.players(reading))
  assert string.contains(players, "No reading: no health file")
  assert string.contains(
    players,
    "<span class=\"name\">Players in the world</span>",
  )
  assert !string.contains(players, "class=\"state\"") as "no words of a count"
  let connections =
    html_of(fact_view.connections(reading, "Game connections", None))
  assert !string.contains(connections, "No reading")
  assert string.contains(connections, name_and_state("Game connections", "5"))

  // The sockets cannot be read but the report is fresh: the players are a plain count.
  let reading =
    reading_of(
      health: fresh_health(tree),
      connections: Stale(5, host_reading.ReadFailed("lsof is not there"), 8000),
    )
  let players = html_of(fact_view.players(reading))
  assert !string.contains(players, "stale")
    as "the players do not follow the sockets"
  assert !string.contains(players, "No reading")
  assert string.contains(players, name_and_state("Players in the world", "3"))
  let connections =
    html_of(fact_view.connections(reading, "Game connections", None))
  assert string.contains(connections, "stale 12 s: lsof is not there")
  Nil
}

pub fn the_overview_shows_the_players_in_the_world_before_the_game_connections_and_the_two_differ_when_the_units_and_the_sockets_do_test() -> Nil {
  use <- owned_test.run(5000)
  // 3 units and 5 sockets, then 7 units and 2 sockets: neither number is the other's.
  list.each([#(3, 5), #(7, 2)], fn(counts) {
    let #(units, sockets) = counts
    let reading =
      reading_of(
        health: fresh_health(units_counted(units)),
        connections: Fresh(sockets, 20_000),
      )
    let page = element.to_string(overview.view(Model(reading: Some(reading))))
    let players = name_and_state("Players in the world", int.to_string(units))
    let connections = name_and_state("Game connections", int.to_string(sockets))
    assert string.contains(page, players)
    assert string.contains(page, connections)
    let assert [before_players, after_players] =
      string.split(page, "Players in the world")
    assert string.contains(before_players, "<span class=\"name\">Uptime</span>")
      as "the uptime comes first"
    assert !string.contains(before_players, "Game connections")
      as "the players come before the game connections"
    assert string.contains(after_players, "Game connections")
    assert !string.contains(after_players, "Uptime")
  })
}
