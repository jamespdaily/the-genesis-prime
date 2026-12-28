//// The report of one place: every row taken, guessed, moved or left out.

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import tools/import_place/goals
import tools/import_place/grade
import tools/import_place/place_file.{type Point, type Stand}
import tools/import_place/plan.{type Plan}

/// What stands round the plan in the report.
pub type Context {
  Context(
    slug: String,
    event_id: Int,
    commit: String,
    /// The name of a Creature2 row.
    creature_name: fn(Int) -> String,
    /// The lines of the walk over the client's floors.
    walk: List(String),
  )
}

/// The `spawns` or `doors` section: its count line and a line for every guess, move
/// and row left out.
pub fn rows(label label: String, graded graded: grade.Graded) -> List(String) {
  let grades =
    list.map(graded.placed, fn(one) { grade.source_name(one.source) })
  let count = fn(source) {
    int.to_string(list.count(grades, fn(one) { one == source }))
    <> " "
    <> source
  }
  let read = list.length(graded.placed) + list.length(graded.left_out)
  let head =
    string.pad_end(label, 9, " ")
    <> int.to_string(read)
    <> " read: "
    <> string.join(
      list.map(["client", "bezgelor", "bezgelor_guess", "retail_record"], count),
      ", ",
    )
    <> "; "
    <> int.to_string(list.length(graded.left_out))
    <> " left out"
  let guesses =
    list.filter_map(graded.placed, fn(one) {
      case one.source {
        grade.BezgelorGuess ->
          Ok(
            entry("guess", [
              named(one.stand),
              at(one.at),
              case one.seen_off {
                Some(off) -> "nearest sighting " <> short(off) <> " away"
                None -> "no sighting"
              },
            ]),
          )
        _ -> Error(Nil)
      }
    })
  let moved =
    list.filter_map(graded.placed, fn(one) {
      case one.source {
        grade.RetailRecord(sighting) ->
          Ok(
            entry("moved", [
              named(one.stand),
              "from " <> at(one.stand.at),
              "to " <> at(one.at),
              sighting.page_url,
            ]),
          )
        _ -> Error(Nil)
      }
    })
  let left =
    list.map(graded.left_out, fn(one) {
      entry("left out", [
        named(one.stand),
        at(one.stand.at),
        case one.reason {
          grade.NoNormalCreature -> "no Normal creature"
          grade.WaitsFor(goal) ->
            "waits for goal " <> int.to_string(goal) <> ", which is not run"
          grade.NoFloor(Some(floor)) ->
            "no floor within 2 of its height, the nearest at " <> short(floor)
          grade.NoFloor(None) -> "no floor there"
        },
      ])
    })
  list.flatten([[head], guesses, moved, left])
}

fn entry(label: String, parts: List(String)) -> String {
  "  " <> string.pad_end(label <> " ", 11, " ") <> string.join(parts, ", ")
}

fn named(stand: Stand) -> String {
  case stand.creature_id {
    Some(id) -> int.to_string(id) <> " " <> stand.name
    None -> stand.name
  }
  <> " ("
  <> stand.id
  <> ")"
}

fn at(point: Point) -> String {
  "(" <> short(point.x) <> " " <> short(point.y) <> " " <> short(point.z) <> ")"
}

fn short(value: Float) -> String {
  float.to_string(float.to_precision(value, 2))
}

fn counted(count: fn(Option(Int)) -> Bool, run: List(goals.Goal)) -> String {
  int.to_string(list.count(run, fn(goal) { count(goal.row.step) }))
}

pub fn text(plan plan: Plan, context context: Context) -> String {
  let found = plan.goals
  let ids = fn(ids) { string.join(list.map(ids, int.to_string), ", ") }
  let name = fn(id) { int.to_string(id) <> " " <> context.creature_name(id) }
  let head = [
    context.slug
    <> ", world "
    <> int.to_string(plan.world_id)
    <> ", event "
    <> int.to_string(context.event_id)
    <> ", from bezgelor "
    <> context.commit,
  ]
  let doors = case plan.doors.placed, plan.doors.left_out {
    [], [] -> []
    _, _ -> rows("doors", plan.doors)
  }
  let timers = list.length(option.values([found.timer]))
  let goal_lines = [
    "goals    "
      <> int.to_string(
      list.length(found.goals) + timers + list.length(found.not_run),
    )
      <> " rows of the event: "
      <> counted(option.is_some, found.goals)
      <> " steps, "
      <> counted(option.is_none, found.goals)
      <> " bonus, "
      <> int.to_string(timers)
      <> " timer, "
      <> int.to_string(list.length(found.not_run))
      <> " not run: "
      <> ids(found.not_run),
    ..list.flatten([
      landings(found),
      list.map(plan.short, fn(one) {
        entry("short", [
          int.to_string(one.objective_id)
          <> ": needs "
          <> int.to_string(one.needed)
          <> ", stands "
          <> int.to_string(one.stands),
        ])
      }),
      list.map(plan.unattackable, fn(one) {
        entry("unattackable", [
          name(one.creature_id),
          "goal " <> int.to_string(one.objective_id),
          "by players of faction " <> int.to_string(one.faction_id),
        ])
      }),
    ])
  ]
  let kits = [
    "kits     "
      <> int.to_string(
      list.length(
        list.unique(list.map(plan.kit.rows, fn(row) { row.creature_id })),
      ),
    )
      <> " bosses: "
      <> int.to_string(plan.kit.autos.taken)
      <> " of "
      <> int.to_string(plan.kit.autos.read)
      <> " autos, "
      <> int.to_string(plan.kit.specials.taken)
      <> " of "
      <> int.to_string(plan.kit.specials.read)
      <> " specials",
    ..list.map(plan.kit.refused, fn(one) {
      entry("refused", [
        one.encounter,
        "Spell4 " <> int.to_string(one.spell4_id),
        one.reason,
      ])
    })
  ]
  let stops =
    list.map(plan.stops, fn(stop) {
      "stops    "
      <> case stop {
        plan.NoExit -> "no exit portal: name one with --exit <Creature2>"
        plan.NoEntrance -> "no entrance: name one with --entrance <Creature2>"
        plan.NoHome(goal) ->
          "goal "
          <> int.to_string(goal)
          <> " has no home: name it with --leave-out "
          <> int.to_string(goal)
      }
    })
  let missing =
    list.map(plan.missing, fn(one) { one.key })
    |> list.unique
    |> list.map(fn(key) {
      let whats =
        list.filter(plan.missing, fn(one) { one.key == key })
        |> list.map(fn(one) { one.what })
      case list.unique(whats) |> list.filter(fn(what) { what != "" }) {
        [] -> "missing  " <> key <> ": the server has no home for it"
        distinct ->
          "missing  "
          <> key
          <> " ("
          <> int.to_string(list.length(whats))
          <> "): "
          <> string.join(distinct, "; ")
      }
    })
  let roots = client_rows(plan)
  let rows_lines = [
    "rows     "
      <> int.to_string(list.length(roots))
      <> " client rows the place's tests need, the [roots] of test/fixture/client_topics/"
      <> context.slug
      <> ".tsv:",
    ..list.map(roots, fn(root) {
      "  "
      <> root.0
      <> "\t"
      <> int.to_string(root.1)
      <> "\t"
      <> case root.0 {
        "Creature2" -> context.creature_name(root.1)
        _ -> ""
      }
      <> "\timport "
      <> context.slug
    })
  ]
  string.join(
    list.flatten([
      head,
      stops,
      rows("spawns", plan.spawns),
      doors,
      goal_lines,
      context.walk,
      kits,
      rows_lines,
      missing,
      [
        "read not bezgelor's scripts: a mechanic it keeps only in code is not in this list",
      ],
    ]),
    "\n",
  )
  <> "\n"
}

/// A line for each goal that moves the group: a guess, and one more when the goal that the
/// event's file means is not run.
pub fn landings(found: goals.Goals) -> List(String) {
  list.map(found.landings, fn(one) {
    let taken = [
      "goal " <> int.to_string(one.goal),
      "to WorldLocation2 " <> int.to_string(one.location_id),
      found.landing_source,
    ]
    entry(
      "landing",
      list.append(taken, case one.instead_of {
        Some(goal) -> [
          "in place of goal " <> int.to_string(goal) <> ", which is not run",
        ]
        None -> []
      }),
    )
  })
}

/// The client rows the written place names, by table and id.
fn client_rows(plan: Plan) -> List(#(String, Int)) {
  let creatures =
    list.flatten([
      list.map(list.append(plan.spawns.placed, plan.doors.placed), fn(one) {
        one.creature.id
      }),
      list.map(plan.rows.dungeons, fn(row) { row.exit_creature_id }),
      list.map(plan.rows.entrances, fn(row) { row.creature_id }),
    ])
  let locations =
    list.flatten([
      list.map(plan.rows.dungeons, fn(row) { row.start_location_id }),
      list.map(plan.rows.entrances, fn(row) { row.return_location_id }),
      list.filter_map(plan.rows.goals, fn(row) {
        option.to_result(row.location_id, Nil)
      }),
      list.map(plan.goals.landings, fn(one) { one.location_id }),
    ])
  let of = fn(table, ids) {
    list.unique(ids)
    |> list.sort(int.compare)
    |> list.map(fn(id) { #(table, id) })
  }
  list.flatten([
    of("Creature2", creatures),
    of("WorldLocation2", locations),
    of("PublicEvent", list.map(plan.rows.events, fn(row) { row.event_id })),
    of(
      "MatchingGameMap",
      list.filter_map(plan.rows.dungeons, fn(row) {
        option.to_result(row.finder_map_id, Nil)
      }),
    ),
    of("Spell4", list.map(plan.kit.rows, fn(row) { row.spell4_id })),
  ])
}
