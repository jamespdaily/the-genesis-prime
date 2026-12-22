//// A character's path mission progress: a pure rule over its stored rows, the episodes its
//// client holds, its kills and uses and the client's mission rows (`path_target`).
////
//// ```
//// kill, use ─▶ missions of the held episodes, of the character's path, not completed
////                 │
////                 ├─▶ the use is a mission's beacon: state word 1, the use counts no more
////                 └─▶ else the mission names the unit: count + 1, or the checklist bit
//// ```
////
//// - **Kills** (types 4 and 7) add one to the objective word, up to the count.
//// - **Uses** (types 5 and 6, mode 0) add one to it, up to the count.
//// - **Checklists** (types 5 and 6, modes 1 and 2, and 17) set the bit at the unit's
////   checklist index (`0x14056b260`) and are done at `count` bits (`0x14056d0d0`).
//// - **A beacon** (`0x140570810`) starts its mission; a mission of types 4 to 7 whose beacon
////   a creature of this server's world is counts nothing before that (`0x140570990` offers a
////   use target only at state word 1). A mission whose beacon no creature of the world is, or
////   that names none, counts without being started (a marked guess).
//// - A completed mission is never counted again or set back (a marked guess).
//// - **Experience** is `GameFormula` 378's `dataint0` for each completed mission
////   (`0x14067c010`).

import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{type HeldPathMission, HeldPathMission}
import genesis_prime/shared/player/path_log
import genesis_prime/shared/player/path_target
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The `GameFormula` row whose `dataint0` is one completed mission's path experience.
const experience_formula = 378

/// The client reads a checklist as the 32 bits of the objective word.
const highest_checklist_index = 31

/// The character's path mission rows, the episodes its client holds and the kills and uses not
/// yet counted.
pub type Book {
  Book(rows: List(HeldPathMission), held: Set(Int), owed: List(Subject))
}

/// A kill or a use that may count.
pub type Subject {
  Killed(unit: target_group.Unit)
  Used(unit: target_group.Unit, checklist_index: Int)
}

/// The rows the subjects change, by mission id, and how many of them they complete.
pub type Advanced {
  Advanced(changes: List(HeldPathMission), completed: Int)
}

/// What the subjects, in order, change of the book's rows, for a character of the path and
/// faction in a world whose beacons start the missions `beaconed`.
pub fn advance(
  tables tables: table_store.Tables,
  path path: Int,
  faction faction: Int,
  book book: Book,
  beaconed beaconed: Set(Int),
  subjects subjects: List(Subject),
) -> Advanced {
  let missions =
    set.to_list(book.held)
    |> list.flat_map(fn(path_episode_id) {
      path_log.listed(tables:, path_episode_id:, faction:)
    })
    |> list.filter(fn(mission) { mission.path_type_enum == path })
    |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  let before = by_mission(book.rows)
  let after =
    list.fold(subjects, before, fn(rows, subject) {
      counted(tables:, missions:, rows:, beaconed:, subject:)
    })
  let changes =
    list.filter_map(missions, fn(mission) {
      let row = row_of(rows: after, mission:)
      case row == row_of(rows: before, mission:) {
        True -> Error(Nil)
        False -> Ok(row)
      }
    })
  Advanced(changes:, completed: list.count(changes, fn(row) { row.completed }))
}

/// The rows with each change in the place of its mission's row.
pub fn applied(
  rows rows: List(HeldPathMission),
  changes changes: List(HeldPathMission),
) -> List(HeldPathMission) {
  list.fold(changes, by_mission(rows), fn(rows, row) {
    dict.insert(rows, row.path_mission_id, row)
  })
  |> dict.values
  |> list.sort(fn(a, b) { int.compare(a.path_mission_id, b.path_mission_id) })
}

fn by_mission(rows: List(HeldPathMission)) -> Dict(Int, HeldPathMission) {
  list.fold(rows, dict.new(), fn(rows, row) {
    dict.insert(rows, row.path_mission_id, row)
  })
}

/// The mission's row, or the one a mission with none holds.
fn row_of(
  rows rows: Dict(Int, HeldPathMission),
  mission mission: PathMission,
) -> HeldPathMission {
  case dict.get(rows, mission.id) {
    Ok(row) -> row
    Error(Nil) ->
      HeldPathMission(
        path_mission_id: mission.id,
        completed: False,
        objective_word: 0,
        state_word: 0,
      )
  }
}

/// The rows after one subject: the mission a used beacon starts, and each other mission that
/// names the unit counted once.
fn counted(
  tables tables: table_store.Tables,
  missions missions: List(PathMission),
  rows rows: Dict(Int, HeldPathMission),
  beaconed beaconed: Set(Int),
  subject subject: Subject,
) -> Dict(Int, HeldPathMission) {
  let beacon = case subject {
    Killed(..) -> Error(Nil)
    Used(unit:, ..) ->
      path_target.beacon_mission(tables:, creature_id: unit.creature_id.value)
  }
  list.fold(missions, rows, fn(rows, mission) {
    let row = row_of(rows:, mission:)
    let started = int.bitwise_and(row.state_word, 1) == 1
    let starts =
      !started && result.map(beacon, fn(found) { found.id }) == Ok(mission.id)
    let waits = !started && set.contains(beaconed, mission.id)
    case row.completed, starts, waits {
      True, _, _ -> rows
      False, True, _ ->
        dict.insert(rows, mission.id, HeldPathMission(..row, state_word: 1))
      False, False, True -> rows
      False, False, False ->
        case path_target.of_mission(tables:, mission:) {
          Ok(target) ->
            case added(tables:, target:, row:, subject:) {
              Ok(row) -> dict.insert(rows, mission.id, row)
              Error(Nil) -> rows
            }
          Error(Nil) -> rows
        }
    }
  })
}

/// The row with the subject counted, or `Error(Nil)` when the target does not count it: a
/// kill for a use target or the other way, a unit it does not name, and a unit with no place
/// in a checklist.
fn added(
  tables tables: table_store.Tables,
  target target: path_target.Target,
  row row: HeldPathMission,
  subject subject: Subject,
) -> Result(HeldPathMission, Nil) {
  use #(word, done) <- result.try(case target.counting, subject {
    path_target.Kills, Killed(..) | path_target.Uses, Used(..) -> {
      let word = int.min(row.objective_word + 1, target.count)
      Ok(#(word, word))
    }
    path_target.Checklist, Used(checklist_index:, ..)
      if checklist_index >= 0 && checklist_index <= highest_checklist_index
    -> {
      let word =
        int.bitwise_or(
          row.objective_word,
          int.bitwise_shift_left(1, checklist_index),
        )
      Ok(#(word, bits_set(word)))
    }
    _, _ -> Error(Nil)
  })
  case path_target.names(tables:, target:, unit: subject.unit) {
    True ->
      Ok(
        HeldPathMission(
          ..row,
          objective_word: word,
          completed: done >= target.count,
        ),
      )
    False -> Error(Nil)
  }
}

fn bits_set(word: Int) -> Int {
  int.to_base2(word)
  |> string.to_graphemes
  |> list.count(fn(digit) { digit == "1" })
}

/// The path experience of one completed mission. The load's requirement holds the row.
pub fn experience(tables tables: table_store.Tables) -> Int {
  let assert Ok(row) =
    game_formula.get(tables:, id: GameFormulaId(experience_formula))
    as "the load checked GameFormula 378"
  row.dataint0
}

/// What the load must hold for the rule.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "the path mission's experience",
      column: "GameFormula id",
      to_table: "GameFormula",
      missing: fn(tables) {
        case game_formula.get(tables:, id: GameFormulaId(experience_formula)) {
          Ok(_) -> []
          Error(Nil) -> [experience_formula]
        }
      },
    ),
  ]
}

/// The name of the save of the rows, for the log.
pub fn save_named(missions missions: List(HeldPathMission)) -> String {
  "the save of the progress of path missions "
  <> list.map(missions, fn(row) { int.to_string(row.path_mission_id) })
  |> string.join(", ")
}
