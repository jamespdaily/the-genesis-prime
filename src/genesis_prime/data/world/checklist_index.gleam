//// The checklist index of each spawn: the unit's bit in the mask of every checklist
//// objective, every path mission checklist and every event goal of type 4 that counts it.
////
//// The client tests a unit against an objective's mask by `mask & (1 << index)` and counts
//// an index of 32 or more as never counted (`0x140611680`), and the server's mask has 32
//// bits (`opcode.0x361`), so the targets of one objective must hold distinct indexes in
//// 0 to 31 for the objective to reach its count. The world data's indexes do not: all
//// three spawns of Creature2 73500 carry 0. So the index is worked out from the client's
//// tables and the spawn list. In spawn order, each target spawn takes the lowest index
//// that no target spawn already given one holds in any of its objectives. With none
//// free (an objective of more than 32 targets holds all 32), it takes an index free in
//// every one of its objectives of 32 targets or fewer, which can still be distinct, and
//// of those the least held in all its objectives, so a big objective still completes on
//// distinct targets up to its count. A spawn that no checklist counts takes 0, the
//// index the client reads of a unit no objective counts.
////
//// The indexes are given in three runs of that rule: first to the targets of the quests'
//// checklists, then to the targets of path mission checklists alone, then to those of
//// event goals alone (`0x1405f5860`). So a quest's target holds the index it would with no
//// path mission and no event, since a saved quest mask is read by it. A spawn that two
//// runs count keeps the earlier run's index, which the later one's checklist may share
//// with another of its targets. An event's goal counts only spawns of its event's own
//// world, and only the goals the server runs, those of a dungeon's record
//// (genesis_prime/data/world/dungeon_event), give indexes.

import genesis_prime/data/kind/objective_kind.{
  type Kind, UnitOfSoldier, UnitsOfGroup,
}
import genesis_prime/data/table/id.{
  type TargetGroupId, Creature2Id, QuestObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission
import genesis_prime/data/table/path_soldier_activate
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/dungeon_event
import genesis_prime/data/world/pane_checklist
import genesis_prime/data/world/path_mission_target
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/target_group.{type Unit}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/result
import gleam/set.{type Set}

/// The bits of the server's mask.
const mask_bits = 32

/// A spawn the index may be given to, and the unit as the client's group test reads
/// it.
pub type Candidate {
  Candidate(spawn: SpawnId, world_id: Int, unit: Unit)
}

/// What reads a checklist's mask.
pub type Counter {
  /// One checklist objective (a QuestObjective row) of a quest.
  QuestCounter(quest_id: Int, objective_id: Int)
  /// A path mission (a PathMission row) that keeps a checklist.
  PathMissionCounter(path_mission_id: Int)
  /// A goal (a PublicEventObjective row) of type 4 that the server runs.
  EventCounter(objective_id: Int)
}

/// One checklist and the spawns that are its targets, in spawn order.
pub type Checklist {
  Checklist(counter: Counter, count: Int, targets: List(SpawnId))
}

/// The checklists, the quests' first and the events' last, each with the candidates that are
/// its targets. The quests' are their objectives of types 14, 18, 27 and 28, type 10 with
/// data, and those of `counted`: for types 10, 14 and 18 the members of the objective's
/// TargetGroup, and for type 14 the units its reward pane adds (`pane_checklist`), for types
/// 27 and 28 the unit of its PathSoldierActivate row. `counted` is the
/// group of each place-counted objective (`place_count.counted_groups`, which `data/` cannot
/// ask), read for an objective whose kind names no unit: a type 10 one with data 0, whose
/// units are its reward pane's. The path missions' are those that
/// count by checklist (`path_mission_target`), each with the units its target names. The
/// events' are the used goals of type 4 of the dungeons' records, each with the units its
/// row's TargetGroup holds in its event's world.
pub fn checklists(
  tables tables: table_store.Tables,
  candidates candidates: List(Candidate),
  counted counted: Dict(Int, TargetGroupId),
) -> List(Checklist) {
  let units = units_of(candidates)
  list.flatten([
    quest_checklists(tables:, units:, counted:),
    path_checklists(tables:, units:),
    event_checklists(tables:, candidates:),
  ])
}

/// Each unit of the candidates with its spawns.
fn units_of(candidates: List(Candidate)) -> List(#(Unit, List(SpawnId))) {
  list.group(candidates, fn(candidate) { candidate.unit })
  |> dict.map_values(fn(_, found) {
    list.map(found, fn(candidate) { candidate.spawn })
  })
  |> dict.to_list
}

fn event_checklists(
  tables tables: table_store.Tables,
  candidates candidates: List(Candidate),
) -> List(Checklist) {
  use record <- list.flat_map(dungeon_event.all(tables:))
  use goal <- list.filter_map(dungeon_event.goals(record))
  case goal {
    dungeon_event.Used(objective:) -> {
      use event <- result.try(public_event.get(tables:, id: record.event_id))
      use row <- result.try(public_event_objective.get(tables:, id: objective))
      use <- bool.guard(
        when: row.public_event_objective_type_enum
          != dungeon_event.activate_checklist,
        return: Error(Nil),
      )
      let tree =
        target_group.load(
          group: row.object_id,
          rows: target_group.rows_of(tables:),
        )
      let here =
        list.filter(candidates, fn(candidate) {
          candidate.world_id == event.world_id
        })
      let targets =
        targets_of(units: units_of(here), is_target: target_group.holds(tree, _))
      Ok(Checklist(
        counter: EventCounter(objective_id: objective.value),
        count: row.count,
        targets:,
      ))
    }
    _ -> Error(Nil)
  }
}

/// The objectives of the quest, in the order of its six slots, left out where a
/// slot is empty (0).
pub fn objective_ids(quest quest: Quest2) -> List(Int) {
  [
    quest.objective0,
    quest.objective01,
    quest.objective02,
    quest.objective03,
    quest.objective04,
    quest.objective05,
  ]
  |> list.filter(fn(objective) { objective != 0 })
}

fn quest_checklists(
  tables tables: table_store.Tables,
  units units: List(#(Unit, List(SpawnId))),
  counted counted: Dict(Int, TargetGroupId),
) -> List(Checklist) {
  quest2.all(tables)
  |> list.flat_map(fn(quest) {
    objective_ids(quest:)
    |> list.filter_map(fn(objective_id) {
      use row <- result.try(quest_objective.get(
        tables:,
        id: QuestObjectiveId(objective_id),
      ))
      use is_target <- result.try(
        target_test(tables:, kind: objective_kind.of_row(row))
        |> result.lazy_or(fn() {
          dict.get(counted, objective_id)
          |> result.map(group_test(tables:, group: _))
        }),
      )
      let pane = pane_checklist.added(tables:, objective_id:)
      Ok(Checklist(
        counter: QuestCounter(quest_id: quest.id, objective_id:),
        count: row.count,
        targets: targets_of(units:, is_target: fn(unit) {
          is_target(unit) || list.contains(pane, unit.creature_id)
        }),
      ))
    })
  })
}

fn path_checklists(
  tables tables: table_store.Tables,
  units units: List(#(Unit, List(SpawnId))),
) -> List(Checklist) {
  path_mission.all(tables)
  |> list.filter_map(fn(mission) {
    case path_mission_target.of_mission(tables:, mission:) {
      Ok(target) if target.counting == path_mission_target.Checklist ->
        Ok(Checklist(
          counter: PathMissionCounter(path_mission_id: mission.id),
          count: target.count,
          targets: targets_of(units:, is_target: fn(unit) {
            path_mission_target.names(tables:, target:, unit:)
          }),
        ))
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
}

/// The spawns of the units the test takes, in spawn order.
fn targets_of(
  units units: List(#(Unit, List(SpawnId))),
  is_target is_target: fn(Unit) -> Bool,
) -> List(SpawnId) {
  list.filter(units, fn(found) { is_target(found.0) })
  |> list.flat_map(fn(found) { found.1 })
  |> list.sort(by: spawn_id.compare)
}

/// How to tell a unit that the checklist objective of this kind counts: a unit of its
/// TargetGroup for types 14 and 18 and for type 10 with data, the unit of its
/// PathSoldierActivate row for types 27 and 28. No test for an objective that is no
/// checklist (`objective_kind.is_checklist`) or whose kind names no unit (type 13 and type 10
/// with data 0).
fn target_test(
  tables tables: table_store.Tables,
  kind kind: Kind,
) -> Result(fn(Unit) -> Bool, Nil) {
  case objective_kind.checklist_target(kind) {
    Ok(UnitsOfGroup(target_group_id:)) ->
      Ok(group_test(tables:, group: target_group_id))
    Ok(UnitOfSoldier(path_soldier_activate_id:)) -> {
      use <- bool.guard(
        when: !objective_kind.is_checklist(tables:, kind:),
        return: Error(Nil),
      )
      use row <- result.map(path_soldier_activate.get(
        tables:,
        id: path_soldier_activate_id,
      ))
      fn(unit: Unit) { unit.creature_id == Creature2Id(row.creature2_id) }
    }
    Error(Nil) -> Error(Nil)
  }
}

/// How to tell a unit the TargetGroup holds.
fn group_test(
  tables tables: table_store.Tables,
  group group: TargetGroupId,
) -> fn(Unit) -> Bool {
  let tree =
    target_group.load(group: group.value, rows: target_group.rows_of(tables:))
  target_group.holds(tree, _)
}

/// The index of each target spawn of the checklists, by the rule above. A spawn that is
/// no target is not in the result.
pub fn indexes(checklists checklists: List(Checklist)) -> Dict(SpawnId, Int) {
  use given, run <- list.fold([0, 1, 2], dict.new())
  spread(
    checklists: list.filter(checklists, fn(checklist) {
      run_of(checklist.counter) == run
    }),
    given:,
  )
}

/// The run, of the three in their order, that gives a checklist of this counter its indexes.
fn run_of(counter: Counter) -> Int {
  case counter {
    QuestCounter(..) -> 0
    PathMissionCounter(..) -> 1
    EventCounter(..) -> 2
  }
}

/// `given` with an index for every target of the checklists that has none in it.
fn spread(
  checklists checklists: List(Checklist),
  given given: Dict(SpawnId, Int),
) -> Dict(SpawnId, Int) {
  let memberships =
    list.index_fold(checklists, dict.new(), fn(found, checklist, at) {
      list.fold(checklist.targets, found, fn(found, spawn) {
        dict.upsert(found, spawn, fn(before) {
          [at, ..option.unwrap(before, [])]
        })
      })
    })
  let small =
    list.index_fold(checklists, set.new(), fn(found, checklist, at) {
      case list.length(checklist.targets) <= mask_bits {
        True -> set.insert(found, at)
        False -> found
      }
    })
  let #(given_here, free) =
    dict.keys(memberships)
    |> list.sort(by: spawn_id.compare)
    |> list.partition(dict.has_key(given, _))
  let held =
    list.fold(given_here, dict.new(), fn(held, spawn) {
      let in = result.unwrap(dict.get(memberships, spawn), or: [])
      let index = result.unwrap(dict.get(given, spawn), or: 0)
      holding(held:, in:, index:)
    })
  let #(indexes, _) =
    list.fold(free, #(given, held), fn(state, spawn) {
      let #(indexes, held) = state
      let in = result.unwrap(dict.get(memberships, spawn), or: [])
      let index = pick(in:, held:, small:)
      #(dict.insert(indexes, spawn, index), holding(held:, in:, index:))
    })
  indexes
}

/// `held` with one more target of each of the checklists `in` at `index`.
fn holding(
  held held: Dict(Int, Dict(Int, Int)),
  in checklists: List(Int),
  index index: Int,
) -> Dict(Int, Dict(Int, Int)) {
  list.fold(checklists, held, fn(held, checklist) {
    dict.upsert(held, checklist, fn(before) {
      option.unwrap(before, dict.new())
      |> dict.upsert(index, fn(count) { option.unwrap(count, 0) + 1 })
    })
  })
}

/// The index for a spawn in the checklists `in`: the lowest that none holds, else the
/// lowest that none of the `small` checklists (32 targets or fewer) holds and, of those,
/// the least held in all of them, else the least held one. `held` is, for each
/// checklist, how many of its targets hold each index.
fn pick(
  in checklists: List(Int),
  held held: Dict(Int, Dict(Int, Int)),
  small small: Set(Int),
) -> Int {
  let counts = held_by(checklists:, held:)
  let small_counts =
    held_by(checklists: list.filter(checklists, set.contains(small, _)), held:)
  let #(_, _, index) =
    int.range(from: 0, to: mask_bits, with: #(2, 0, 0), run: fn(best, index) {
      let in_small = case dict.has_key(small_counts, index) {
        True -> 1
        False -> 0
      }
      let used = result.unwrap(dict.get(counts, index), or: 0)
      let against_best =
        int.compare(in_small, best.0)
        |> order.break_tie(int.compare(used, best.1))
      case best.0 == 2 || against_best == order.Lt {
        True -> #(in_small, used, index)
        False -> best
      }
    })
  index
}

/// How many targets of the checklists hold each index, summed over the checklists.
fn held_by(
  checklists checklists: List(Int),
  held held: Dict(Int, Dict(Int, Int)),
) -> Dict(Int, Int) {
  list.fold(checklists, dict.new(), fn(counts, checklist) {
    dict.get(held, checklist)
    |> result.unwrap(or: dict.new())
    |> dict.fold(counts, fn(counts, index, count) {
      dict.upsert(counts, index, fn(before) { option.unwrap(before, 0) + count })
    })
  })
}

/// The index of each candidate a checklist counts; a candidate on no list is not in the
/// result. `counted` is `checklists`'.
pub fn listed(
  tables tables: table_store.Tables,
  candidates candidates: List(Candidate),
  counted counted: Dict(Int, TargetGroupId),
) -> Dict(SpawnId, Int) {
  indexes(checklists: checklists(tables:, candidates:, counted:))
}

/// The index of each candidate, as its 0x262 sends it: its checklist index when a
/// checklist counts it, else 0. `counted` is `checklists`'.
pub fn assign(
  tables tables: table_store.Tables,
  candidates candidates: List(Candidate),
  counted counted: Dict(Int, TargetGroupId),
) -> Dict(SpawnId, Int) {
  let targets = listed(tables:, candidates:, counted:)
  list.fold(candidates, targets, fn(found, candidate) {
    case dict.has_key(found, candidate.spawn) {
      True -> found
      False -> dict.insert(found, candidate.spawn, 0)
    }
  })
}
