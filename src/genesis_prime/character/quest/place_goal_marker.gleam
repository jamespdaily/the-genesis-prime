//// The places stored for a quest goal to reach a place (type 22) beside its own markers, as
//// the content load checks them: a goal the client gives no marker, or one whose marker a
//// player cannot be at when the goal is judged.
////
//// ```
//// content.load: rows ─▶ select(rows, tables, exit_goals) ─▶ Dict(goal, places) | refusals
////                         └─▶ ScriptRows.stored_places ─▶ place_objective.places_of
//// ```
////
//// What happens at each failure point:
////
//// | Point | What happens |
//// |---|---|
//// | the goal has no QuestObjective row, or no Quest2 lists it | the load stops, naming the row |
//// | the goal is not type 22, or its count is above 1 | the load stops, naming the row |
//// | a zone_exit row counts the goal: its yes would count it twice over | the load stops, naming the row |
//// | the place has no WorldLocation2 row in a world | the load stops, naming the row |
//// | the row's reach is 0 or less (no reach is none, not 0) | the load stops, naming the row |
//// | the same goal and place twice | the load stops, naming the row |

import genesis_prime/character/quest/objective_row
import genesis_prime/character/quest/place_objective.{
  type StoredPlace, StoredPlace,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/shared/quest/quest_row
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import gleam/string

/// The table's name in a refusal and in the log.
pub const table = "place_goal_marker"

/// What the server leaves undone here, each in plain words.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest goals to reach a place",
      missing: "A goal at a teleporter's landing counts when the client reports its new zone or moves, not when the server places the player there.",
    ),
    gap.Entry(
      area: "Quest goals to reach a place",
      missing: "A goal with a stored place counts within 8 m above or below it, or within its row's reach of it, limits that are guesses of this server.",
    ),
    gap.Entry(
      area: "Quest goals to reach a place",
      missing: "33 goals to reach a place have no marker, no stored place and no exit that counts them, so nothing completes them.",
    ),
  ]
}

/// A row of the place_goal_marker table.
pub type Row {
  Row(objective_id: Int, world_location2_id: Int, reach: Option(Float))
}

/// The places of each goal, in the rows' order, or every row the load refuses. `exit_goals`
/// are the goals a zone_exit row counts.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
  exit_goals exit_goals: Set(Int),
) -> Result(Dict(Int, List(StoredPlace)), List(Refusal)) {
  let listed = case rows {
    [] -> dict.new()
    _ -> quest_log.listed_objectives(tables:)
  }
  let #(places, _seen, refusals) =
    list.fold(rows, #(dict.new(), set.new(), []), fn(done, row) {
      let #(places, seen, refusals) = done
      let pair = #(row.objective_id, row.world_location2_id)
      let broken =
        list.flatten([
          objective_row.rules_broken(
            objective_id: row.objective_id,
            tables:,
            listed:,
            broken: goal_broken,
          ),
          case set.contains(exit_goals, row.objective_id) {
            True -> ["a zone_exit row counts the goal"]
            False -> []
          },
          place_broken(tables:, location_id: row.world_location2_id),
          case row.reach {
            Some(reach) if reach <=. 0.0 -> ["the reach is 0 or less"]
            Some(_) | None -> []
          },
          case set.contains(seen, pair) {
            True -> [
              "the place "
              <> int.to_string(row.world_location2_id)
              <> " is stored twice for the goal",
            ]
            False -> []
          },
        ])
      let seen = set.insert(seen, pair)
      case broken {
        [] -> #(
          dict.upsert(places, row.objective_id, fn(held) {
            list.append(option.unwrap(held, []), [
              StoredPlace(
                world_location2_id: row.world_location2_id,
                reach: row.reach,
              ),
            ])
          }),
          seen,
          refusals,
        )
        _ -> #(places, seen, [
          Refusal(
            table:,
            row: RowId(row.objective_id),
            rule: string.join(broken, "; "),
          ),
          ..refusals
        ])
      }
    })
  case refusals {
    [] -> Ok(places)
    _ -> Error(list.reverse(refusals))
  }
}

/// What is wrong with a goal a row names, at a place a quest lists it.
fn goal_broken(
  _tables: table_store.Tables,
  _quest: quest_row.Quest,
  _index: Int,
  objective: quest_row.Objective,
) -> List(String) {
  list.flatten([
    case objective.kind == objective_kind.ReachPlace {
      True -> []
      False -> ["the goal is not one to reach a place (type 22)"]
    },
    case objective.count > 1 {
      True -> ["the goal counts " <> int.to_string(objective.count) <> " times"]
      False -> []
    },
  ])
}

fn place_broken(
  tables tables: table_store.Tables,
  location_id location_id: Int,
) -> List(String) {
  case start_place.place_of_row(tables:, location_id:) {
    Ok(_) -> []
    Error(Nil) -> [
      "the place "
      <> int.to_string(location_id)
      <> " has no WorldLocation2 row in a world",
    ]
  }
}
