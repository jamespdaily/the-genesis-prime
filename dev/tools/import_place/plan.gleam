//// Everything one place writes and says, from its files and the facts.
////
//// ```
//// place + event + facts ─▶ goals ─▶ the phases that wait ─▶ grade (stands, then doors)
////                                                        └▶ dungeon, entrance, door and window rows
////                        encounters ─▶ kit
//// ```
////
//// A missing exit, entrance or main goal is a `Stop`, which a dry run names and
//// goes on past; anything else that keeps a place from being written whole is a
//// `Failure`.

import genesis_prime/data/world/dungeon_rows
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/import_place/facts.{type Facts}
import tools/import_place/goals
import tools/import_place/grade
import tools/import_place/kit
import tools/import_place/place_file.{
  type Door, type Entrance, type Event, type Missing, type Place, type Point,
  type Stand, Missing,
}

/// What a person settles on the command line.
pub type Options {
  Options(leave_out: List(Int), exit: Option(Int), entrance: Option(Int))
}

/// What ends the run.
pub type Failure {
  /// A client row the file cites is missing, or is another world's or event's.
  NoRow(what: String)
  NoProp(prop: Int, name: String)
  Event(goals.Stop)
}

/// The sentence the command prints for a place it cannot plan.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NoRow(what:) ->
      "a client row is missing, or is of another world or event: " <> what
    NoProp(prop:, name:) ->
      "the claimed prop "
      <> int.to_string(prop)
      <> " of "
      <> name
      <> " is not in the client's area files at its place"
    Event(goals.GoalTwice(id)) ->
      "goal " <> int.to_string(id) <> " is named twice"
    Event(goals.TimerRows(ids)) ->
      "the event has more than one timer, the type 25 rows with no count "
      <> string.join(list.map(ids, int.to_string), ", ")
    Event(goals.NotOfEvent(id)) ->
      "goal " <> int.to_string(id) <> " is no row of the event"
    Event(goals.NoTimerTime(id)) ->
      "the timer "
      <> int.to_string(id)
      <> " has no failure time, and the file gives no timer_bonus_minutes"
  }
}

/// What a dry run names and goes on past, and a written run does not.
pub type Stop {
  NoExit
  NoEntrance
  NoHome(objective_id: Int)
}

/// A creature and the goal it counts for that a faction cannot attack.
pub type Unattackable {
  Unattackable(creature_id: Int, objective_id: Int, faction_id: Int)
}

/// A goal that needs more units than stand.
pub type Short {
  Short(objective_id: Int, needed: Int, stands: Int)
}

pub type Plan {
  Plan(
    world_id: Int,
    /// The dungeon rows with no pads or walks.
    rows: dungeon_rows.Rows,
    goals: goals.Goals,
    /// The sources of the dungeon, of its event and of each door.
    dungeon_source: String,
    circle_source: Option(String),
    event_source: String,
    door_sources: List(#(dungeon_rows.DoorRow, String)),
    spawns: grade.Graded,
    doors: grade.Graded,
    kit: kit.Kit,
    short: List(Short),
    unattackable: List(Unattackable),
    missing: List(Missing),
    stops: List(Stop),
  )
}

/// The match type of a dungeon's MatchingGameType.
const dungeon_match_type = 1

/// The parts of a prop model's name that make its prop a door.
const door_words = ["door", "gate"]

/// Whether a prop of this model is a door.
pub fn is_door(model model: String) -> Bool {
  let name = string.lowercase(model)
  list.any(door_words, string.contains(name, _))
}

/// A claimed door of the file as a stand.
pub fn door_stand(door door: Door) -> Stand {
  place_file.Stand(
    id: "door-"
      <> int.to_string(door.creature_id)
      <> "-"
      <> int.to_string(door.prop),
    creature_id: Some(door.creature_id),
    name: door.name,
    at: door.at,
    yaw: door.yaw,
    mark: door.mark,
    phase: 0,
    keep_height: False,
    prop: door.prop,
    open: False,
  )
}

pub fn plan(
  place place: Place,
  event event: Event,
  facts facts: Facts,
  options options: Options,
) -> Result(Plan, Failure) {
  use found <- result.try(
    goals.goals(event:, place:, facts:, leave_out: options.leave_out)
    |> result.map_error(Event),
  )
  let claimed = list.map(place.stands, fn(one) { #(one.creature_id, one.prop) })
  let door_stands =
    list.map(place.doors, door_stand)
    |> list.filter(fn(one) {
      !list.contains(claimed, #(one.creature_id, one.prop))
    })
  use <- bool.guard(
    facts.event_world_id != place.world_id,
    Error(NoRow(
      "PublicEvent "
      <> int.to_string(event.id)
      <> " of World "
      <> int.to_string(place.world_id),
    )),
  )
  use Nil <- result.try(creatures_exist(place, options, facts))
  use Nil <- result.try(
    list.try_each(list.append(place.stands, door_stands), fn(stand) {
      case stand.prop > 0 && facts.prop_at(stand.prop, stand.at) == None {
        True -> Error(NoProp(stand.prop, stand.name))
        False -> Ok(Nil)
      }
    }),
  )
  let graded = fn(stands, waiting) {
    grade.stands(stands:, waiting:, facts:)
    |> result.map_error(fn(id) { NoRow("Creature2 " <> int.to_string(id)) })
  }
  use spawns <- result.try(graded(place.stands, found.waiting))
  use doors <- result.try(graded(door_stands, dict.new()))
  use start <- result.try(start(place, facts))
  use finder_map <- result.try(finder_map(place, facts))
  let #(exit, exit_missing) = exit(place, options, facts)
  use entry <- result.try(entrances(place, options, facts))
  let #(door_sources, door_goals, door_missing) =
    door_rows(place, event, found, facts)
  let #(dungeons, events) = case exit, entry.rows {
    Some(exit), [_, ..] -> #(
      [
        dungeon_rows.DungeonRow(
          world_id: place.world_id,
          start_location_id: start.0,
          exit_creature_id: exit,
          clicked: entry.clicked,
          circle_x: option.map(entry.circle, fn(one) { one.at.x }),
          circle_z: option.map(entry.circle, fn(one) { one.at.z }),
          circle_radius: option.map(entry.circle, fn(one) { one.radius }),
          fall_height: None,
          finder_map_id: finder_map,
        ),
      ],
      [event_row(place, event, found)],
    )
    _, _ -> #([], [])
  }
  let stops =
    list.flatten([
      case exit {
        Some(_) -> []
        None -> [NoExit]
      },
      case entry.rows {
        [] -> [NoEntrance]
        _ -> []
      },
      list.map(found.homeless, NoHome),
    ])
  let kit = kit.kit(encounters: place.encounters, facts:)
  let placed = list.append(spawns.placed, doors.placed)
  Ok(Plan(
    world_id: place.world_id,
    rows: dungeon_rows.Rows(
      dungeons:,
      entrances: entry.rows,
      events:,
      goals: list.map(found.goals, fn(goal) { goal.row }),
      pads: [],
      doors: list.map(door_sources, fn(one) { one.0 }),
      door_goals:,
      walks: [],
      parts: [],
      ambushes: [],
      windows: list.map(found.windows, fn(window) { window.row }),
    ),
    goals: found,
    dungeon_source: goals.source(start.1),
    circle_source: option.map(entry.circle, fn(one) { goals.source(one.mark) }),
    // Without a timer only the place file says which event the place runs.
    event_source: option.map(found.timer, fn(one) { one.source })
      |> option.unwrap("bezgelor"),
    door_sources:,
    spawns:,
    doors:,
    kit:,
    short: short(found, placed, facts),
    unattackable: unattackable(found, placed, facts),
    missing: list.flatten([
      place.missing,
      event.missing,
      found.missing,
      exit_missing,
      entry.missing,
      door_missing,
      claimed_doors(place, facts),
    ]),
    stops:,
  ))
}

fn creatures_exist(
  place: Place,
  options: Options,
  facts: Facts,
) -> Result(Nil, Failure) {
  list.flatten([
    list.filter_map(place.entrances, fn(one) {
      option.to_result(one.creature_id, Nil)
    }),
    list.filter_map(place.encounters, fn(one) {
      option.to_result(one.creature_id, Nil)
    }),
    list.map(place.doors, fn(one) { one.creature_id }),
    option.values([options.exit, options.entrance]),
  ])
  |> list.try_each(fn(id) {
    case dict.has_key(facts.creatures, id) {
      True -> Ok(Nil)
      False -> Error(NoRow("Creature2 " <> int.to_string(id)))
    }
  })
}

/// The WorldLocation2 row players appear at, and the mark of the file's entry.
fn start(
  place: Place,
  facts: Facts,
) -> Result(#(Int, place_file.Mark), Failure) {
  use entry <- result.try(
    list.find(place.entrances, fn(one) { one.kind == place_file.Start })
    |> result.replace_error(NoRow("a start entrance")),
  )
  let id = option.unwrap(entry.location_id, 0)
  let there =
    dict.get(facts.locations, id)
    |> result.map(fn(location) { location.world_id == place.world_id })
  case there {
    Ok(True) -> Ok(#(id, entry.mark))
    _ ->
      Error(NoRow(
        "WorldLocation2 "
        <> int.to_string(id)
        <> " of World "
        <> int.to_string(place.world_id),
      ))
  }
}

/// The first of the file's finder maps that is a dungeon's queue.
fn finder_map(place: Place, facts: Facts) -> Result(Option(Int), Failure) {
  use maps <- result.try(
    list.try_map(place.finder_map_ids, fn(id) {
      dict.get(facts.finder_maps, id)
      |> result.replace_error(NoRow("MatchingGameMap " <> int.to_string(id)))
    }),
  )
  case list.find(maps, fn(map) { map.match_type == dungeon_match_type }) {
    Error(Nil) -> Ok(None)
    Ok(map) ->
      case map.world_id == place.world_id {
        True -> Ok(Some(map.id))
        False ->
          Error(NoRow(
            "MatchingGameMap "
            <> int.to_string(map.id)
            <> " of World "
            <> int.to_string(place.world_id),
          ))
      }
  }
}

/// The exit's creature: the one a person names, else the file's exit with an
/// activate spell, else its first.
fn exit(
  place: Place,
  options: Options,
  facts: Facts,
) -> #(Option(Int), List(Missing)) {
  let named =
    list.filter(place.entrances, fn(one) { one.kind == place_file.ExitPortal })
    |> list.filter_map(fn(one) { option.to_result(one.creature_id, Nil) })
  let clicked =
    list.find(named, fn(id) {
      dict.get(facts.creatures, id)
      |> result.map(fn(creature) { creature.activates })
      == Ok(True)
    })
  let chosen = case options.exit {
    Some(id) -> Some(id)
    None ->
      result.lazy_or(clicked, fn() { list.first(named) })
      |> option.from_result
  }
  let others =
    list.filter(named, fn(id) { Some(id) != chosen })
    |> list.map(fn(id) {
      Missing(
        "exit_portal",
        "Creature2 " <> int.to_string(id) <> " is a second way out",
      )
    })
  #(chosen, others)
}

/// The entrance rows, and how the first of them is entered.
type Entry {
  Entry(
    rows: List(dungeon_rows.EntranceRow),
    clicked: Bool,
    circle: Option(place_file.Circle),
    missing: List(Missing),
  )
}

/// A portal of the open world: its creature, its world, its place and the circles
/// that enter it.
type Portal {
  Portal(
    creature_id: Int,
    world_id: Int,
    at: Point,
    faction_id: Option(Int),
    triggers: List(place_file.Circle),
  )
}

fn entrances(
  place: Place,
  options: Options,
  facts: Facts,
) -> Result(Entry, Failure) {
  let filed = list.filter_map(place.entrances, portal)
  use portals <- result.try(case options.entrance {
    None -> Ok(filed)
    Some(id) ->
      case list.find(facts.stands_at(id), fn(one) { one.0 != place.world_id }) {
        Ok(#(world_id, at)) ->
          Ok(list.append(filed, [Portal(id, world_id, at, None, [])]))
        Error(Nil) ->
          Error(NoRow("a stored spawn of Creature2 " <> int.to_string(id)))
      }
  })
  use rows <- result.try(
    list.index_map(portals, fn(portal, index) { #(portal, index + 1) })
    |> list.try_map(fn(entry) {
      let #(portal, position) = entry
      use location <- result.try(
        facts.nearest_location(facts, portal.world_id, portal.at)
        |> result.replace_error(NoRow(
          "a WorldLocation2 row of World " <> int.to_string(portal.world_id),
        )),
      )
      Ok(dungeon_rows.EntranceRow(
        creature_id: portal.creature_id,
        world_id: place.world_id,
        position:,
        return_location_id: location.id,
        faction_id: None,
      ))
    }),
  )
  let activates = fn(portal: Portal) {
    dict.get(facts.creatures, portal.creature_id)
    |> result.map(fn(creature) { creature.activates })
    |> result.unwrap(False)
  }
  let clicked =
    list.first(portals) |> result.map(activates) |> result.unwrap(False)
  let circle = case clicked, portals {
    False, [first, ..] -> list.first(first.triggers) |> option.from_result
    _, _ -> None
  }
  let creature = fn(portal: Portal) {
    "Creature2 " <> int.to_string(portal.creature_id)
  }
  let missing =
    list.flatten([
      list.filter(portals, fn(one) { activates(one) != clicked })
        |> list.map(fn(one) {
          Missing(
            "entrances",
            creature(one) <> " is not entered as the first entrance is",
          )
        }),
      case clicked, circle, portals {
        False, None, [first, ..] -> [
          Missing(
            "entrances",
            creature(first) <> " is walked into, and the file gives no circle",
          ),
        ]
        _, _, _ -> []
      },
      list.filter(portals, fn(one) {
        !list.any(facts.stands_at(one.creature_id), fn(stand) {
          stand.0 == one.world_id
        })
      })
        |> list.map(fn(one) {
          Missing(
            "entrances",
            creature(one)
              <> " does not stand in World "
              <> int.to_string(one.world_id),
          )
        }),
      case portals {
        [_, _, ..] ->
          list.filter_map(portals, fn(one) {
            option.to_result(one.faction_id, Nil)
            |> result.map(fn(faction) {
              Missing(
                "entrances.faction",
                creature(one) <> " is for faction " <> int.to_string(faction),
              )
            })
          })
        _ -> []
      },
    ])
  Ok(Entry(rows:, clicked:, circle:, missing:))
}

fn portal(entrance: Entrance) -> Result(Portal, Nil) {
  use <- bool.guard(entrance.kind != place_file.OpenWorldPortal, Error(Nil))
  use creature_id <- result.map(option.to_result(entrance.creature_id, Nil))
  Portal(
    creature_id:,
    world_id: entrance.world_id,
    at: entrance.at,
    faction_id: entrance.faction_id,
    triggers: entrance.triggers,
  )
}

fn event_row(
  place: Place,
  event: Event,
  found: goals.Goals,
) -> dungeon_rows.EventRow {
  dungeon_rows.EventRow(
    event_id: event.id,
    world_id: place.world_id,
    timer_objective_id: option.map(found.timer, fn(one) { one.objective_id }),
    timer_within_ms: option.map(found.timer, fn(one) { one.within_ms }),
    medal_bronze: option.map(found.medals, fn(one) { one.bronze }),
    medal_silver: option.map(found.medals, fn(one) { one.silver }),
    medal_gold: option.map(found.medals, fn(one) { one.gold }),
  )
}

/// The doors with their sources, the goals that open them, and the doors the
/// server has no rule for. A stand with a prop and `open` is a door too, which
/// stands open from the start.
fn door_rows(
  place: Place,
  event: Event,
  found: goals.Goals,
  facts: Facts,
) -> #(
  List(#(dungeon_rows.DoorRow, String)),
  List(dungeon_rows.DoorGoalRow),
  List(Missing),
) {
  let run = list.map(found.goals, fn(goal) { goal.row.objective_id })
  let door = fn(creature_id, prop, mark) {
    #(
      dungeon_rows.DoorRow(event.id, creature_id, prop, None),
      goals.source(mark),
    )
  }
  let listed =
    list.map(place.doors, fn(one) { door(one.creature_id, one.prop, one.mark) })
  let open =
    list.filter_map(place.stands, fn(one) {
      case one.creature_id, one.open && one.prop > 0 {
        Some(id), True -> Ok(door(id, one.prop, one.mark))
        _, _ -> Error(Nil)
      }
    })
    |> list.filter(fn(one) { !list.any(listed, fn(other) { other.0 == one.0 }) })
  let rows = list.unique(list.append(listed, open))
  let goals =
    list.filter_map(place.doors, fn(one) {
      case one.opens_on {
        Some(goal) ->
          case list.contains(run, goal) {
            True ->
              Ok(dungeon_rows.DoorGoalRow(
                event.id,
                one.creature_id,
                one.prop,
                goal,
              ))
            False -> Error(Nil)
          }
        None -> Error(Nil)
      }
    })
  let missing =
    list.filter_map(place.doors, fn(one) {
      let what =
        "Creature2 "
        <> int.to_string(one.creature_id)
        <> ", "
        <> model(facts, one.prop, one.at)
      case one.opens_on {
        None -> Ok(Missing("door with no rule", what))
        Some(goal) ->
          case list.contains(run, goal) {
            True -> Error(Nil)
            False ->
              Ok(Missing(
                "door with no rule",
                what
                  <> ", opens on "
                  <> int.to_string(goal)
                  <> ", which is not run",
              ))
          }
      }
    })
  #(rows, goals, missing)
}

/// The file name of the model at the claimed prop.
fn model(facts: Facts, prop: Int, at: Point) -> String {
  facts.prop_at(prop, at)
  |> option.map(fn(path) {
    string.split(path, "/") |> list.last |> result.unwrap(path)
  })
  |> option.unwrap("no model")
}

/// The claimed doors with no `dungeon_door` row, which stand shut for good.
fn claimed_doors(place: Place, facts: Facts) -> List(Missing) {
  list.filter_map(place.stands, fn(one) {
    use <- bool.guard(one.prop == 0 || one.open, Error(Nil))
    use <- bool.guard(!is_door(model(facts, one.prop, one.at)), Error(Nil))
    Ok(Missing("claimed door", one.id <> " has no dungeon_door row"))
  })
}

/// The kill and use goals that need more units than are written.
fn short(
  found: goals.Goals,
  placed: List(grade.Placed),
  facts: Facts,
) -> List(Short) {
  let stands = list.map(placed, fn(one) { one.stand })
  list.filter_map(found.goals, fn(goal) {
    use objective <- result.try(
      list.find(facts.objectives, fn(one) { one.id == goal.row.objective_id }),
    )
    use <- bool.guard(goal.row.kind == dungeon_rows.Arrival, Error(Nil))
    let standing =
      goals.standing(stands, goals.creatures(goal: goal.row, objective:))
    let needed = goals.needed(goal: goal.row, objective:, stands: standing)
    use <- bool.guard(standing >= needed, Error(Nil))
    Ok(Short(goal.row.objective_id, needed, standing))
  })
}

fn unattackable(
  found: goals.Goals,
  placed: List(grade.Placed),
  facts: Facts,
) -> List(Unattackable) {
  list.flat_map(found.goals, fn(goal) {
    let kills = case goal.row.kind {
      dungeon_rows.KillsOfItsGroup | dungeon_rows.DeathsOfNamed -> True
      _ -> False
    }
    let objective =
      list.find(facts.objectives, fn(one) { one.id == goal.row.objective_id })
    case kills, objective {
      True, Ok(objective) -> {
        let counted = goals.creatures(goal: goal.row, objective:)
        list.filter(placed, fn(one) { list.contains(counted, one.creature.id) })
        |> list.map(fn(one) { one.creature })
        |> list.unique
        |> list.flat_map(fn(creature) {
          list.map(facts.cannot_attack(creature.faction_id), fn(faction) {
            Unattackable(creature.id, goal.row.objective_id, faction)
          })
        })
      }
      _, _ -> []
    }
  })
}
