//// A character's path mission progress: a pure rule over its stored rows, the episodes its
//// client holds, its kills and uses and the client's mission rows (`path_mission_target`, `path_target`).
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
//// - **Places** (types 3, 15 and 27) set the bit at the node's number and are done when as
////   many bits as the area has nodes are set.
//// - **Bounties** (type 26) set the bit of each quest column whose quest is completed.
//// - A completed mission is never counted again or set back (a marked guess).
//// - **Experience** is `GameFormula` 378's `dataint0` for each completed mission
////   (`0x14067c010`).

import genesis_prime/character/path_place
import genesis_prime/data/kind/path_kind
import genesis_prime/data/kind/path_mission_kind
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, PathSettlerSheriffId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission.{type PathMission}
import genesis_prime/data/table/path_settler_sheriff.{type PathSettlerSheriff}
import genesis_prime/data/world/path_mission_target
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{type HeldPathMission, HeldPathMission}
import genesis_prime/shared/player/path_log
import genesis_prime/shared/player/path_target
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The `GameFormula` row whose `dataint0` is one completed mission's path experience.
const experience_formula = 378

/// The client reads a checklist as the 32 bits of the objective word.
const highest_checklist_index = 31

/// The character's path mission rows, the episodes its client holds, the one of them it was
/// last told is current, and the rows its kills and uses have changed that are not yet saved.
pub type Book {
  Book(
    rows: List(HeldPathMission),
    held: Set(Int),
    current: Option(Int),
    owed: List(HeldPathMission),
  )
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
  let missions = of_path(tables:, path:, faction:, book:)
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
  Advanced(changes:, completed: completions(changes:))
}

/// How many of the changed rows are completed. A completed row never changes again, so each
/// was completed by the change.
pub fn completions(changes changes: List(HeldPathMission)) -> Int {
  list.count(changes, fn(row) { row.completed })
}

/// The book with what the subjects change added to the rows it owes, counted over the rows as
/// they will be once those already owed are saved. So each subject is counted once.
pub fn owing(
  tables tables: table_store.Tables,
  path path: Int,
  faction faction: Int,
  book book: Book,
  beaconed beaconed: Set(Int),
  subjects subjects: List(Subject),
) -> Book {
  let as_saved = Book(..book, rows: pending(book:))
  let advanced =
    advance(tables:, path:, faction:, book: as_saved, beaconed:, subjects:)
  Book(..book, owed: applied(rows: book.owed, changes: advanced.changes))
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
  dict.from_list(list.map(rows, fn(row) { #(row.path_mission_id, row) }))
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
        path_mission_target.of_mission(tables:, mission:)
        |> result.try(added(tables:, target: _, row:, subject:))
        |> result.map(dict.insert(rows, mission.id, _))
        |> result.unwrap(rows)
    }
  })
}

/// The row with the subject counted, or `Error(Nil)` when the target does not count it: a
/// kill for a use target or the other way, a unit it does not name, and a unit with no place
/// in a checklist.
fn added(
  tables tables: table_store.Tables,
  target target: path_mission_target.Target,
  row row: HeldPathMission,
  subject subject: Subject,
) -> Result(HeldPathMission, Nil) {
  use <- bool.guard(
    when: !path_mission_target.names(tables:, target:, unit: subject.unit),
    return: Error(Nil),
  )
  use #(word, done) <- result.map(case target.counting, subject {
    path_mission_target.Kills, Killed(..)
    | path_mission_target.Uses, Used(..)
    -> {
      let word = int.min(row.objective_word + 1, target.count)
      Ok(#(word, word))
    }
    path_mission_target.Checklist, Used(checklist_index:, ..)
      if checklist_index >= 0 && checklist_index <= highest_checklist_index
    -> {
      let word =
        int.bitwise_or(
          row.objective_word,
          int.bitwise_shift_left(1, checklist_index),
        )
      Ok(#(word, quest_row.set_bits(of: word)))
    }
    path_mission_target.Checklist, Used(..)
    | path_mission_target.Checklist, Killed(..)
    | path_mission_target.Kills, Used(..)
    | path_mission_target.Uses, Killed(..)
    -> Error(Nil)
  })
  HeldPathMission(..row, objective_word: word, completed: done >= target.count)
}

/// A place the client says the player claims: a mission and the node's number in its area.
pub type Claim {
  Claim(mission_id: Int, node: Int)
}

/// Why a claimed place is refused.
pub type Refusal {
  /// The mission is of no held episode, another path or another side.
  NotListed
  NotAPlaceMission
  PrerequisiteUnmet
  Completed
  NoSuchPlace
  AlreadyClaimed
  Dead
  TooFar
}

/// The missions of the episodes the client holds that are listed for the side and are of the
/// path.
fn of_path(
  tables tables: table_store.Tables,
  path path: Int,
  faction faction: Int,
  book book: Book,
) -> List(PathMission) {
  path_log.listed_in(tables:, path_episode_ids: book.held, faction:)
  |> list.filter(fn(mission) {
    path_kind.kind_of(number: mission.path_type_enum)
    == path_kind.kind_of(number: path)
  })
}

/// The rows as they will be once those the book owes are saved.
fn pending(book book: Book) -> List(HeldPathMission) {
  applied(rows: book.rows, changes: book.owed)
}

/// Why a claim is refused, for the log.
pub fn refusal_text(refusal refusal: Refusal) -> String {
  case refusal {
    NotListed -> "no held episode lists the mission for the character"
    NotAPlaceMission -> "the mission has no places"
    PrerequisiteUnmet -> "the mission's prerequisite is not met"
    Completed -> "the mission is completed"
    NoSuchPlace -> "the mission's area has no place of that number"
    AlreadyClaimed -> "the place is claimed already"
    Dead -> "the character is dead"
    TooFar -> "the character is not at the place"
  }
}

/// The book with the claimed place added to the rows it owes, or why the claim is refused. The
/// place is of a listed mission of types 3, 15 and 27, whose object is a PathExplorerArea; the
/// mission is completed when as many places are claimed as its area has.
pub fn placed(
  tables tables: table_store.Tables,
  path path: Int,
  faction faction: Int,
  book book: Book,
  claim claim: Claim,
  stand stand: Place,
  dead dead: Bool,
  prerequisite_holds prerequisite_holds: fn(Int) -> Bool,
) -> Result(Book, Refusal) {
  use mission <- result.try(
    of_path(tables:, path:, faction:, book:)
    |> list.find(fn(mission) { mission.id == claim.mission_id })
    |> result.replace_error(NotListed),
  )
  use <- bool.guard(
    when: path_mission_kind.of_mission(mission) != path_mission_kind.Place,
    return: Error(NotAPlaceMission),
  )
  use <- bool.guard(
    when: mission.prerequisite_id > 0
      && !prerequisite_holds(mission.prerequisite_id),
    return: Error(PrerequisiteUnmet),
  )
  let row = row_of(rows: by_mission(pending(book:)), mission:)
  use <- bool.guard(when: row.completed, return: Error(Completed))
  use node <- result.try(
    path_place.node(tables:, area_id: mission.object_id, number: claim.node)
    |> result.replace_error(NoSuchPlace),
  )
  let bit = int.bitwise_shift_left(1, claim.node)
  use <- bool.guard(
    when: int.bitwise_and(row.objective_word, bit) != 0,
    return: Error(AlreadyClaimed),
  )
  use <- bool.guard(when: dead, return: Error(Dead))
  use <- bool.guard(
    when: !path_place.within(node:, stand:),
    return: Error(TooFar),
  )
  let word = int.bitwise_or(row.objective_word, bit)
  let completed =
    quest_row.set_bits(of: word)
    >= path_place.count(tables:, area_id: mission.object_id)
  let claimed = HeldPathMission(..row, objective_word: word, completed:)
  Ok(Book(..book, owed: applied(rows: book.owed, changes: [claimed])))
}

/// The book with the bounties' progress added to the rows it owes: bit `n` of a mission's word
/// is set when the quest in column `n` of its PathSettlerSheriff row is done, and the mission
/// is completed when every column that names a quest is. Only the Settler's path has bounties.
pub fn bounties(
  tables tables: table_store.Tables,
  path path: Int,
  faction faction: Int,
  book book: Book,
  quest_done quest_done: fn(Int) -> Bool,
) -> Book {
  use <- bool.guard(
    when: path_kind.kind_of(number: path) != path_kind.Settler,
    return: book,
  )
  let rows = by_mission(pending(book:))
  let changes =
    of_path(tables:, path:, faction:, book:)
    |> list.filter(fn(mission) {
      path_mission_kind.of_mission(mission) == path_mission_kind.Bounty
    })
    |> list.filter_map(fn(mission) {
      use sheriff <- result.try(path_settler_sheriff.get(
        tables:,
        id: PathSettlerSheriffId(mission.object_id),
      ))
      let row = row_of(rows:, mission:)
      use <- bool.guard(when: row.completed, return: Error(Nil))
      let named =
        sheriff_quests(sheriff)
        |> list.index_map(fn(quest, column) {
          #(int.bitwise_shift_left(1, column), quest)
        })
        |> list.filter(fn(column) { column.1 != 0 })
      let word =
        list.fold(named, row.objective_word, fn(word, column) {
          case quest_done(column.1) {
            True -> int.bitwise_or(word, column.0)
            False -> word
          }
        })
      let completed =
        list.all(named, fn(column) { int.bitwise_and(word, column.0) != 0 })
      let judged = HeldPathMission(..row, objective_word: word, completed:)
      case judged == row {
        True -> Error(Nil)
        False -> Ok(judged)
      }
    })
  Book(..book, owed: applied(rows: book.owed, changes:))
}

/// The quests of a bounty's row in column order, 0 for a column with none.
fn sheriff_quests(sheriff: PathSettlerSheriff) -> List(Int) {
  [
    sheriff.quest2_id_sheriff00,
    sheriff.quest2_id_sheriff01,
    sheriff.quest2_id_sheriff02,
    sheriff.quest2_id_sheriff03,
    sheriff.quest2_id_sheriff04,
    sheriff.quest2_id_sheriff05,
    sheriff.quest2_id_sheriff06,
    sheriff.quest2_id_sheriff07,
  ]
}

/// The path experience of one completed mission. The load's requirement holds the row.
pub fn experience(tables tables: table_store.Tables) -> Int {
  case game_formula.get(tables:, id: GameFormulaId(experience_formula)) {
    Ok(row) -> row.dataint0
    Error(Nil) -> panic as "the table load checks GameFormula 378"
  }
}

/// What the load must hold for the rule.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the path mission's experience",
      id: experience_formula,
    ),
  ]
}

/// The name of the save of the rows, for the log.
pub fn save_named(missions missions: List(HeldPathMission)) -> String {
  "the save of the progress of path missions "
  <> list.map(missions, fn(row) { int.to_string(row.path_mission_id) })
  |> string.join(", ")
}
