//// The goals, timer, medals, windows, doors and landings a place's event describes, as
//// the server's dungeon rows.

import genesis_prime/data/world/dungeon_rows
import genesis_prime/map/public_event
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/import_place/facts.{type Facts, type Objective, Objective}
import tools/import_place/place_file.{
  type Event, type Missing, type Place, type Stand, type Teleport,
  type Thresholds, Missing,
}

/// A goal's row with its objective, and the source of the row and of the creatures
/// it names.
pub type Goal {
  Goal(row: dungeon_rows.GoalRow, objective: Objective, source: String)
}

pub type Timer {
  Timer(objective_id: Int, within_ms: Int, source: String)
}

/// What keeps the event from being written.
pub type Stop {
  GoalTwice(objective_id: Int)
  /// More than one type 25 row with no count, so none is its timer.
  TimerRows(ids: List(Int))
  NotOfEvent(objective_id: Int)
  /// The timer's row has no time and the file gives none.
  NoTimerTime(objective_id: Int)
}

pub type Goals {
  Goals(
    /// The source of what the event's file gives.
    source: String,
    goals: List(Goal),
    /// The source of the goals' landings, which the place's file gives.
    landing_source: String,
    landings: List(Landing),
    /// None where the event has no type 25 row.
    timer: Option(Timer),
    medals: Option(Thresholds),
    windows: List(dungeon_rows.WindowRow),
    /// The phases that wait for a goal that is not run, with that goal.
    waiting: Dict(Int, Int),
    not_run: List(Int),
    /// The main goals with no home that no one named to leave out.
    homeless: List(Int),
    missing: List(Missing),
  )
}

/// A goal that takes the group to a place when it opens.
pub type Landing {
  Landing(
    goal: Int,
    location_id: Int,
    /// The goal that opens it in the event's file, when that one is not run.
    instead_of: Option(Int),
  )
}

/// The type of a timer's row, which counts nothing.
const timer_type = 25

/// The types of a kill goal that counts the units its TargetGroup holds.
const group_kill_types = [0, 14]

const arrival_type = 6

const timed_win_type = 13

const exterminate_type = 20

/// The types one participant does, whatever the row's count.
const one_participant_types = [5, 9]

/// The types of a use goal that may name its units by its TargetGroup.
const use_types = [3, 4, 17]

/// The `source` a value of the file is stored with.
pub fn source(mark mark: place_file.Mark) -> String {
  case mark {
    place_file.Guess -> "bezgelor_guess"
    place_file.Derived | place_file.Reference -> "bezgelor"
  }
}

/// The event's goals. `leave_out` are the goals a person takes out of the run.
pub fn goals(
  event event: Event,
  place place: Place,
  facts facts: Facts,
  leave_out leave_out: List(Int),
) -> Result(Goals, Stop) {
  let objectives =
    list.map(facts.objectives, fn(one) { #(one.id, one) }) |> dict.from_list
  let listed = list.append(list.flatten(event.sequence), event.bonus)
  use Nil <- result.try(
    case
      list.find(listed, fn(id) {
        list.count(listed, fn(other) { other == id }) > 1
      })
    {
      Ok(id) -> Error(GoalTwice(id))
      Error(Nil) -> Ok(Nil)
    },
  )
  use listed_rows <- result.try(
    list.try_map(listed, fn(id) {
      dict.get(objectives, id) |> result.replace_error(NotOfEvent(id))
    }),
  )
  let timers =
    dict.values(objectives)
    |> list.filter(fn(one) { one.type_number == timer_type && one.count == 0 })
    |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  use timer <- result.try(case timers {
    [] -> Ok(None)
    [one] -> timer_of(one, place) |> result.map(Some)
    _ -> Error(TimerRows(list.map(timers, fn(one) { one.id })))
  })
  let timer_ids =
    option.values([option.map(timer, fn(one) { one.objective_id })])

  let homes =
    list.filter(listed_rows, fn(one) {
      !list.contains(timer_ids, one.id) && !list.contains(leave_out, one.id)
    })
    |> list.filter_map(fn(objective) {
      home(objective, event, place)
      |> result.map(fn(goal) { #(objective.id, goal) })
    })
    |> dict.from_list
  let steps =
    list.filter_map(event.sequence, fn(step) {
      case list.filter_map(step, dict.get(homes, _)) {
        [] -> Error(Nil)
        run -> Ok(run)
      }
    })
  let main =
    list.index_map(steps, fn(step, index) {
      list.index_map(step, fn(goal, position) {
        at_step(goal, Some(index + 1), position + 1)
      })
    })
    |> list.flatten
  let bonus =
    list.filter_map(event.bonus, dict.get(homes, _))
    |> list.index_map(fn(goal, position) { at_step(goal, None, position + 1) })
  let run = list.append(main, bonus)
  let run_ids =
    list.map(run, fn(goal) { goal.row.objective_id }) |> set.from_list
  let #(running, not_running) =
    dict.values(objectives)
    |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
    |> list.partition(fn(one) {
      list.contains(timer_ids, one.id) || set.contains(run_ids, one.id)
    })
  let not_run = list.map(not_running, fn(one) { one.id })
  let homeless =
    list.flatten(event.sequence)
    |> list.filter(fn(id) {
      list.contains(not_run, id) && !list.contains(leave_out, id)
    })
  let bonus_missing =
    list.filter(not_running, fn(one) { list.contains(event.bonus, one.id) })
    |> list.map(fn(one) {
      Missing(
        "bonus goal",
        int.to_string(one.id) <> " of type " <> int.to_string(one.type_number),
      )
    })

  let rules =
    list.map(event.phases, fn(rule) {
      #(rule.0, opening(rule.1, event, run_ids))
    })
  let #(windows, waiting, phase_missing) = windows(event, place, rules)
  let #(run, landings, landing_missing) = landed(run, place.teleports, rules)
  let points = list.map(running, fn(one) { one.medal_points }) |> int.sum
  let #(medals, medal_missing) = medals(event, points)
  Ok(Goals(
    source: source(event.mark),
    goals: run,
    landing_source: case place.teleports {
      [one, ..] -> source(one.mark)
      [] -> source(event.mark)
    },
    landings:,
    timer:,
    medals:,
    windows:,
    waiting:,
    not_run:,
    homeless:,
    missing: list.flatten([
      bonus_missing,
      phase_missing,
      landing_missing,
      medal_missing,
      counts(event, place, run),
      unwritten_places(event, run),
      early_kills(event, place, run, windows),
    ]),
  ))
}

fn timer_of(row: Objective, place: Place) -> Result(Timer, Stop) {
  case row.failure_time_ms > 0, place.timer_bonus_minutes {
    True, _ -> Ok(Timer(row.id, row.failure_time_ms, "client"))
    False, Some(minutes) -> Ok(Timer(row.id, minutes * 60_000, "bezgelor"))
    False, None -> Error(NoTimerTime(row.id))
  }
}

fn at_step(goal: Goal, step: Option(Int), position: Int) -> Goal {
  Goal(..goal, row: dungeon_rows.GoalRow(..goal.row, step:, position:))
}

/// The goal the server's rules can run, or `Error(Nil)` for one with no home.
fn home(objective: Objective, event: Event, place: Place) -> Result(Goal, Nil) {
  let id = objective.id
  use <- bool.guard(
    objective.count < 0
      || objective.type_number == timer_type
      || objective.type_number == timed_win_type
      || !list.contains(public_event.handled_types(), objective.type_number),
    Error(Nil),
  )
  let row =
    dungeon_rows.GoalRow(
      objective_id: id,
      event_id: event.id,
      step: None,
      position: 0,
      kind: dungeon_rows.Arrival,
      creature_ids: [],
      creature_weights: None,
      location_id: None,
      landing_location_id: None,
      area_zone_id: None,
      area_x: None,
      area_z: None,
      area_radius: None,
      spent: False,
      held: False,
      walker_id: None,
      walk_mark: None,
      opens_with_id: None,
      opens_after_id: None,
      spell_ids: [],
      opens_near_radius: None,
      opens_near_location_id: None,
      opens_near_x: None,
      opens_near_z: None,
    )
  let made = fn(kind, creature_ids, source) {
    Goal(
      row: dungeon_rows.GoalRow(..row, kind:, creature_ids:),
      objective:,
      source:,
    )
  }
  let filed = source(event.mark)
  let kills_its_group = list.contains(group_kill_types, objective.type_number)
  let is_group = fn(ids) {
    set.from_list(ids) == set.from_list(objective.group)
  }
  case
    list.contains(event.enter, id) || objective.type_number == arrival_type,
    dict.get(event.credit, id)
  {
    True, _ -> Ok(arrival(made(dungeon_rows.Arrival, [], filed), event))
    // Only a goal that names its creatures holds weights, so one with weights names them
    // even where they are its TargetGroup's.
    False, Ok(place_file.WeighedKill(weighed)) -> {
      let #(ids, weights) = list.unzip(weighed)
      let named = made(dungeon_rows.DeathsOfNamed, ids, filed)
      Ok(
        Goal(
          ..named,
          row: dungeon_rows.GoalRow(
            ..named.row,
            creature_weights: Some(weights),
          ),
        ),
      )
    }
    False, Ok(place_file.Kill(ids)) ->
      case kills_its_group && is_group(ids) {
        True -> Ok(made(dungeon_rows.KillsOfItsGroup, [], filed))
        False -> Ok(made(dungeon_rows.DeathsOfNamed, ids, filed))
      }
    False, Ok(place_file.Use(ids)) ->
      case is_group(ids) {
        True -> Ok(made(dungeon_rows.UsesOfItsGroup, [], filed))
        False -> Ok(made(dungeon_rows.UsesOfNamed, ids, filed))
      }
    False, Error(Nil) -> {
      let bosses =
        list.filter(place.encounters, fn(one) { one.objective_id == Some(id) })
      let ids =
        list.filter_map(bosses, fn(one) {
          option.to_result(one.creature_id, Nil)
        })
        |> list.unique
      case ids {
        [_, ..] ->
          case
            kills_its_group && list.all(ids, list.contains(objective.group, _))
          {
            True -> Ok(made(dungeon_rows.KillsOfItsGroup, [], filed))
            False -> Ok(made(dungeon_rows.DeathsOfNamed, ids, "server_choice"))
          }
        [] ->
          case
            objective.group,
            kills_its_group,
            list.contains(use_types, objective.type_number)
          {
            [], _, _ -> Error(Nil)
            _, True, _ -> Ok(made(dungeon_rows.KillsOfItsGroup, [], filed))
            _, _, True -> Ok(made(dungeon_rows.UsesOfItsGroup, [], filed))
            _, _, _ -> Error(Nil)
          }
      }
    }
  }
}

/// A go-to goal with the place and the area the event gives it.
fn arrival(goal: Goal, event: Event) -> Goal {
  let id = goal.row.objective_id
  let location_id = option.from_result(dict.get(event.locations, id))
  let area_zone_id = option.from_result(dict.get(event.enter_zones, id))
  let circle = case
    area_zone_id,
    dict.get(event.centers, id),
    dict.get(event.radii, id)
  {
    None, Ok(centre), Ok(radius) -> Some(#(centre, radius))
    _, _, _ -> None
  }
  let row =
    dungeon_rows.GoalRow(
      ..goal.row,
      location_id:,
      area_zone_id:,
      area_x: option.map(circle, fn(one) { { one.0 }.x }),
      area_z: option.map(circle, fn(one) { { one.0 }.z }),
      area_radius: option.map(circle, fn(one) { one.1 }),
    )
  Goal(..goal, row:)
}

/// The creatures a goal counts: the ones it names, or its TargetGroup's.
pub fn creatures(goal goal: Goal) -> List(Int) {
  case goal.row.kind {
    dungeon_rows.KillsOfItsGroup | dungeon_rows.UsesOfItsGroup ->
      goal.objective.group
    dungeon_rows.DeathsOfNamed
    | dungeon_rows.UsesOfNamed
    | dungeon_rows.WalkToMark -> goal.row.creature_ids
    dungeon_rows.Arrival | dungeon_rows.NoHitBySpells -> []
  }
}

/// Whether the goal counts deaths.
pub fn kills(goal goal: Goal) -> Bool {
  case goal.row.kind {
    dungeon_rows.KillsOfItsGroup | dungeon_rows.DeathsOfNamed -> True
    dungeon_rows.UsesOfItsGroup
    | dungeon_rows.UsesOfNamed
    | dungeon_rows.WalkToMark
    | dungeon_rows.Arrival
    | dungeon_rows.NoHitBySpells -> False
  }
}

/// How much the server's rule needs for the goal with stored units worth `stands`
/// (`genesis_prime/map/public_event`).
pub fn needed(goal goal: Goal, stands stands: Int) -> Int {
  let Objective(type_number:, count:, ..) = goal.objective
  case goal.row.kind {
    dungeon_rows.KillsOfItsGroup ->
      case public_event.is_squad(type_number:, count:) {
        True -> int.max(stands, 1)
        False -> count
      }
    dungeon_rows.DeathsOfNamed ->
      case type_number == exterminate_type && count == 0 {
        True -> int.max(stands, 1)
        False -> int.max(count, 1)
      }
    dungeon_rows.UsesOfItsGroup
    | dungeon_rows.UsesOfNamed
    | dungeon_rows.WalkToMark
    | dungeon_rows.NoHitBySpells -> int.max(count, 1)
    dungeon_rows.Arrival ->
      case list.contains(one_participant_types, type_number) {
        True -> int.max(count, 1)
        False -> count
      }
  }
}

/// What the file's stands of the goal's creatures are worth, each by its weight.
pub fn worth(goal goal: Goal, stands stands: List(Stand)) -> Int {
  case goal.row.creature_weights {
    None -> standing(stands, creatures(goal:))
    Some(weights) ->
      list.zip(goal.row.creature_ids, weights)
      |> list.map(fn(one) { standing(stands, [one.0]) * one.1 })
      |> int.sum
  }
}

/// How many of the file's stands name one of the creatures.
pub fn standing(
  stands stands: List(Stand),
  creature_ids creature_ids: List(Int),
) -> Int {
  list.count(stands, fn(stand) {
    case stand.creature_id {
      Some(id) -> list.contains(creature_ids, id)
      None -> False
    }
  })
}

fn counts(event: Event, place: Place, run: List(Goal)) -> List(Missing) {
  list.filter_map(run, fn(goal) {
    let id = goal.row.objective_id
    use says <- result.try(dict.get(event.counts, id))
    let ours = needed(goal:, stands: worth(goal:, stands: place.stands))
    use <- bool.guard(ours == says, Error(Nil))
    Ok(Missing(
      "counts",
      int.to_string(id)
        <> ": the file says "
        <> int.to_string(says)
        <> ", our rule "
        <> int.to_string(ours),
    ))
  })
}

/// What the event says of the place of a goal that is run and its row does not
/// hold: of a goal that is no arrival, or half a circle.
fn unwritten_places(event: Event, run: List(Goal)) -> List(Missing) {
  let unwritten = fn(key, said, held: fn(dungeon_rows.GoalRow) -> Bool) {
    list.filter(run, fn(goal) {
      list.contains(said, goal.row.objective_id) && !held(goal.row)
    })
    |> list.map(fn(goal) { Missing(key, int.to_string(goal.row.objective_id)) })
  }
  let has_circle = fn(row: dungeon_rows.GoalRow) { row.area_radius != None }
  list.flatten([
    unwritten("centers", dict.keys(event.centers), has_circle),
    unwritten("radii", dict.keys(event.radii), has_circle),
    unwritten("locations", dict.keys(event.locations), fn(row) {
      row.location_id != None
    }),
    unwritten("enter_zones", dict.keys(event.enter_zones), fn(row) {
      row.area_zone_id != None
    }),
  ])
}

fn medals(event: Event, points: Int) -> #(Option(Thresholds), List(Missing)) {
  case event.thresholds {
    None -> #(None, [])
    Some(place_file.Thresholds(bronze:, silver:, gold:)) ->
      case points >= gold {
        True -> #(event.thresholds, [])
        False -> #(None, [
          Missing(
            "thresholds",
            string.join(list.map([bronze, silver, gold], int.to_string), ", ")
              <> " but the goals run give "
              <> int.to_string(points)
              <> " points",
          ),
        ])
      }
  }
}

/// The goals with the landing of each teleport on the goal that opens its phase, those
/// landings, and the teleports no goal of a step takes.
fn landed(
  run: List(Goal),
  teleports: List(Teleport),
  rules: List(#(Int, Opening)),
) -> #(List(Goal), List(Landing), List(Missing)) {
  let #(run, landings, missing) =
    list.fold(teleports, #(run, [], []), fn(found, teleport) {
      let #(run, landings, missing) = found
      let taken = case list.key_find(rules, teleport.phase) {
        Ok(From(goal:, instead_of:)) ->
          with_landing(run, goal, teleport.location_id)
          |> result.map(fn(run) {
            #(
              run,
              Landing(goal:, location_id: teleport.location_id, instead_of:),
            )
          })
        Ok(Waits(goal)) -> Error(GoalNotRun(goal))
        Ok(Homeless(why)) -> Error(NoOpening(why))
        Error(Nil) -> Error(NoRule)
      }
      case taken {
        Ok(#(run, landing)) -> #(run, [landing, ..landings], missing)
        Error(why) -> #(run, landings, [untaken_line(teleport, why), ..missing])
      }
    })
  #(run, list.reverse(landings), list.reverse(missing))
}

/// Why no goal takes a teleport.
type Untaken {
  GoalNotRun(goal: Int)
  BonusGoal(goal: Int)
  LandsAlready(goal: Int)
  NoRule
  /// The phase's rule has no goal of its own (`Homeless`).
  NoOpening(why: String)
}

fn untaken_line(teleport: Teleport, untaken: Untaken) -> Missing {
  let named = fn(goal) { "goal " <> int.to_string(goal) }
  let why = case untaken {
    GoalNotRun(goal) -> named(goal) <> " is not run"
    BonusGoal(goal) -> named(goal) <> " is a bonus goal"
    LandsAlready(goal) -> named(goal) <> " has a landing already"
    NoRule -> "no rule for the phase"
    NoOpening(why) -> why
  }
  Missing(
    "shiphand.teleports",
    "phase "
      <> int.to_string(teleport.phase)
      <> " to WorldLocation2 "
      <> int.to_string(teleport.location_id)
      <> ": "
      <> why,
  )
}

/// The goals with the landing on `goal`, or why it takes none.
fn with_landing(
  run: List(Goal),
  goal: Int,
  location_id: Int,
) -> Result(List(Goal), Untaken) {
  use found <- result.try(
    list.find(run, fn(one) { one.row.objective_id == goal })
    |> result.replace_error(GoalNotRun(goal)),
  )
  case found.row.step, found.row.landing_location_id {
    None, _ -> Error(BonusGoal(goal))
    Some(_), Some(_) -> Error(LandsAlready(goal))
    Some(_), None ->
      Ok(
        list.map(run, fn(one) {
          case one.row.objective_id == goal {
            True ->
              Goal(
                ..one,
                row: dungeon_rows.GoalRow(
                  ..one.row,
                  landing_location_id: Some(location_id),
                ),
              )
            False -> one
          }
        }),
      )
  }
}

/// The creatures' windows, the phases whose goal is not run, and the phases the
/// server has no home for.
fn windows(
  event: Event,
  place: Place,
  rules: List(#(Int, Opening)),
) -> #(List(dungeon_rows.WindowRow), Dict(Int, Int), List(Missing)) {
  let waiting =
    list.filter_map(rules, fn(rule) {
      case rule.1 {
        Waits(goal) -> Ok(#(rule.0, goal))
        From(..) | Homeless(_) -> Error(Nil)
      }
    })
    |> dict.from_list
  let phases =
    list.fold(place.stands, dict.new(), fn(found, stand) {
      case stand.creature_id {
        None -> found
        Some(id) ->
          dict.upsert(found, id, fn(before) {
            set.insert(option.unwrap(before, set.new()), stand.phase)
          })
      }
    })
    |> dict.to_list
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  let #(windows, missing) =
    list.fold(phases, #([], []), fn(found, entry) {
      let #(windows, missing) = found
      let #(creature_id, phases) = entry
      let creature = "Creature2 " <> int.to_string(creature_id)
      case set.to_list(phases) |> list.sort(int.compare) {
        [0] -> found
        [phase] ->
          case list.key_find(rules, phase) {
            Ok(From(goal:, ..)) -> #(
              [
                dungeon_rows.WindowRow(event.id, creature_id, Some(goal), None),
                ..windows
              ],
              missing,
            )
            Ok(Waits(_)) -> found
            Ok(Homeless(why)) -> #(windows, [
              Missing("phase_on", creature <> ": " <> why),
              ..missing
            ])
            Error(Nil) -> #(windows, [
              Missing(
                "phase_on",
                creature <> ": no rule for phase " <> int.to_string(phase),
              ),
              ..missing
            ])
          }
        several -> #(windows, [
          Missing(
            "two phases",
            creature
              <> " stands in phases "
              <> string.join(list.map(several, int.to_string), ", "),
          ),
          ..missing
        ])
      }
    })
  #(list.reverse(windows), waiting, list.reverse(missing))
}

/// What a phase's rule comes to in our windows.
type Opening {
  /// `instead_of` is the goal the file means, when it is not run and `goal`, the next one
  /// run, opens the phase in its place.
  From(goal: Int, instead_of: Option(Int))
  /// Its goal is not run, so what stands in it never comes.
  Waits(goal: Int)
  Homeless(why: String)
}

fn opening(
  trigger: place_file.Trigger,
  event: Event,
  run_ids: Set(Int),
) -> Opening {
  case trigger {
    place_file.Active(goal) ->
      case set.contains(run_ids, goal) {
        True -> From(goal:, instead_of: None)
        False -> Waits(goal)
      }
    place_file.Succeeded(goal) -> {
      let #(_, after) =
        list.split_while(event.sequence, fn(step) { !list.contains(step, goal) })
      case after {
        [[_], ..rest] ->
          case
            list.flatten(rest)
            |> list.split_while(fn(next) { !set.contains(run_ids, next) })
          {
            #(skipped, [next, ..]) ->
              From(
                goal: next,
                instead_of: option.from_result(list.first(skipped)),
              )
            #(_, []) -> Waits(goal)
          }
        _ ->
          Homeless(
            "succeeded:" <> int.to_string(goal) <> " is not alone in a step",
          )
      }
    }
  }
}

/// The kill goals that open after their creatures stand, and that the file does
/// not list in `early_kills`: our rule counts those kills all the same.
fn early_kills(
  event: Event,
  place: Place,
  run: List(Goal),
  windows: List(dungeon_rows.WindowRow),
) -> List(Missing) {
  let step_of = fn(id) {
    list.find(run, fn(goal) { goal.row.objective_id == id })
    |> result.try(fn(goal) { option.to_result(goal.row.step, Nil) })
  }
  list.filter_map(run, fn(goal) {
    let id = goal.row.objective_id
    use step <- result.try(option.to_result(goal.row.step, Nil))
    let opens_before = fn(creature) {
      let from =
        list.find(windows, fn(window) { window.creature_id == creature })
        |> result.try(fn(window) { option.to_result(window.from_goal_id, Nil) })
      case from {
        Error(Nil) -> True
        Ok(from) ->
          step_of(from) |> result.map(int.compare(_, step)) == Ok(order.Lt)
      }
    }
    let before =
      list.any(creatures(goal:), fn(creature) {
        standing(place.stands, [creature]) > 0 && opens_before(creature)
      })
    use <- bool.guard(
      !kills(goal:)
        || step == 1
        || !before
        || list.contains(event.early_kills, id),
      Error(Nil),
    )
    Ok(Missing(
      "early_kills",
      int.to_string(id)
        <> " opens after its creatures stand, and our rule counts those kills",
    ))
  })
}
