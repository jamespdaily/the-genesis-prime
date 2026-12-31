//// Which stands of bezgelor's files a zone's place file holds, and each one's place,
//// creature and source. The rows go through these lines in turn:
////
//// ```
//// row ─▶ Creature2 ─▶ floor ─▶ namesake ─▶ person ─▶ one of a name ─▶ step ─▶ source
////         left out     left out   swapped     left out      left out        left out
//// ```
////
//// 1. No Creature2 row, or levels 1 to 99 (a unit an ability makes): left out.
//// 2. Under every client floor by more than 2, or with none: left out. A stand
////    within 2 of a floor goes on it; a higher one keeps its height (`grade`).
//// 3. The pick disagrees with the page's friend-or-foe mark and exactly one other
////    row of the name agrees: that row (`Faction2Relationship`). A creature a quest
////    names keeps its row, since a quest counts or offers that row and no other.
//// 4. A creature that gives, receives or is talked to stands once in each area,
////    nearest its own circle, else at the files' first place. A guess. One that a
////    checklist counts keeps every stand: a cage door that gives a quest is not a
////    person.
//// 5. Two rows of a name within 3 units that one player sees (not each hidden from
////    the other by `Creature2.prerequisiteIdVisibility`): one stands, the one a
////    quest names. Where quests name both or neither, the second file's stands (it
////    is worked out for that place) as long as the other still stands somewhere
////    else; if it does not, both stand.
//// 6. A step with no stand of its creatures within 50 of its circle, or a checklist
////    with fewer stands than its count: those creatures' stands are left out where no
////    other step or person needs them, so the server's circle units stay.
//// 7. The source: `retail_record` where a page of the name is within 2, else
////    `client` at a WorldLocation2 row, else `bezgelor`, or `bezgelor_guess` for a
////    row bezgelor marks as a guess.
////
//// The limits 2, 3 and 50 are this server's guesses.

import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam_community/maths
import tools/import_place/facts.{type Creature, type Facts}
import tools/import_place/grade
import tools/import_place/place_file.{type Point}
import tools/import_zone/zone_file.{type Row, Designed}

/// What the zone asks of one Creature2 row. `hidden_by` is its
/// `prerequisiteIdVisibility`, 0 for none.
pub type Known {
  Known(creature: Creature, min_level: Int, max_level: Int, hidden_by: Int)
}

/// What a record's page says of one side: the player faction, and whether the creature
/// is friendly to it.
pub type Mark {
  Mark(faction: Int, friendly: Bool)
}

/// A circle of a quest, in the zone's world.
pub type Circle {
  Circle(at: Point, radius: Float)
}

/// A quest objective that asks for creatures: its circles in the zone's world and, for
/// a checklist, how many different units it counts.
pub type Step {
  Step(
    objective_id: Int,
    creatures: List(Int),
    circles: List(Circle),
    count: Option(Int),
  )
}

/// Everything the rule asks. `facts` gives the client's floors and locations and the
/// sightings of a plain name (`grade.key`); its event's parts are empty.
pub type Zone {
  Zone(
    facts: Facts,
    /// The creatures of the files and every row of their names.
    creatures: Dict(Int, Known),
    /// The Creature2 ids of each plain name.
    namesakes: Dict(String, List(Int)),
    marks: fn(String) -> List(Mark),
    /// The level range a plain name's pages give.
    levels: fn(String) -> Option(#(Int, Int)),
    /// Whether a player of the faction (the first) can attack a unit of the faction.
    attackable: fn(Int, Int) -> Bool,
    steps: List(Step),
    /// Each creature that gives, receives or is talked to in a quest, with its own
    /// circles in the zone's world.
    people: Dict(Int, List(Point)),
  )
}

pub type Reason {
  NoCreatureRow
  AnyLevel
  UnderFloors(nearest: Option(Float))
  PersonStandsElsewhere
  SameName(kept: Int)
  CircleKeeps(objective_id: Int)
}

pub type LeftOut {
  LeftOut(row: Row, reason: Reason)
}

/// What the rule changed, for the report.
pub type Changed {
  Swapped(stand: String, from: Int, to: Int)
  QuestNames(creature: Int)
  NoneFits(creature: Int)
  SeveralFit(creature: Int, fits: List(Int))
  BothStand(first: Int, second: Int)
  StepKeepsCircles(objective_id: Int, creatures: List(Int))
}

pub type Ruled {
  Ruled(
    placed: List(grade.Placed),
    left_out: List(LeftOut),
    changed: List(Changed),
    /// Each creature's level where its pages give one.
    levels: List(#(Int, Int)),
  )
}

/// How far outside a circle a stand may be and still serve its step.
const near_circle = 50.0

/// How near two rows of a name stand to be one place.
const same_place = 3.0

/// How near a page's place a stand is for the page to be its source.
const record_within = 2.0

/// A row still standing: the creature it stands, its height on the client's floor
/// and its area.
type Standing {
  Standing(row: Row, known: Known, at: Point, area: Int)
}

/// What a line of the rule leaves: the rows that stand, those left out and what it
/// changed, each in the files' order.
type Line {
  Line(
    standing: List(Standing),
    left_out: List(LeftOut),
    changed: List(Changed),
  )
}

/// The stands the files give that the zone takes, the ones it leaves out and why.
pub fn rule(rows rows: List(Row), zone zone: Zone) -> Ruled {
  let #(standing, refused) = list.map(rows, admit(_, zone)) |> split
  let namesakes = namesakes(standing, zone)
  let people = people_once(namesakes.standing, zone)
  let names = one_of_a_name(people.standing, zone)
  let circles = keep_circles(names.standing, zone)
  let placed = list.map(circles.standing, place(_, zone))
  Ruled(
    placed:,
    left_out: list.flatten([
      refused,
      people.left_out,
      names.left_out,
      circles.left_out,
    ]),
    changed: list.flatten([namesakes.changed, names.changed, circles.changed]),
    levels: levels(circles.standing, zone),
  )
}

/// Each half of the results, in order.
fn split(results: List(Result(a, b))) -> #(List(a), List(b)) {
  #(
    list.filter_map(results, fn(one) { one }),
    list.filter_map(results, fn(one) {
      case one {
        Error(left) -> Ok(left)
        Ok(_) -> Error(Nil)
      }
    }),
  )
}

/// Lines 1 and 2.
fn admit(row: Row, zone: Zone) -> Result(Standing, LeftOut) {
  let out = fn(reason) { Error(LeftOut(row:, reason:)) }
  let stand = row.stand
  case
    option.to_result(stand.creature_id, Nil)
    |> result.try(dict.get(zone.creatures, _))
  {
    Error(Nil) -> out(NoCreatureRow)
    Ok(known) ->
      case any_level(known) {
        True -> out(AnyLevel)
        False -> {
          let height = case stand.keep_height || stand.prop > 0 {
            True -> Ok(stand.at.y)
            False ->
              grade.floor_height(
                at: stand.at.y,
                floors: zone.facts.floors(stand.at.x, stand.at.z),
                off_floor: grade.KeepOverFloor,
              )
          }
          case height {
            Error(nearest) -> out(UnderFloors(nearest))
            Ok(y) -> {
              let at = place_file.Point(..stand.at, y:)
              Ok(Standing(
                row:,
                known:,
                at:,
                area: grade.area(at:, facts: zone.facts),
              ))
            }
          }
        }
      }
  }
}

fn any_level(known: Known) -> Bool {
  known.min_level == 1 && known.max_level == 99
}

fn id(one: Standing) -> Int {
  one.known.creature.id
}

fn name(one: Standing) -> String {
  grade.key(one.known.creature.name)
}

/// Line 3.
fn namesakes(standing: List(Standing), zone: Zone) -> Line {
  let named = named(zone)
  let judged = list.map(standing, judge(_, zone, named))
  let changed =
    list.filter_map(judged, fn(one) { option.to_result(one.1, Nil) })
  Line(
    standing: list.map(judged, fn(one) { one.0 }),
    left_out: [],
    changed: list.unique(changed),
  )
}

/// Whether the creature's faction says what every mark of the page does.
fn agrees(known: Known, marks: List(Mark), zone: Zone) -> Bool {
  list.all(marks, fn(mark) {
    zone.attackable(mark.faction, known.creature.faction_id) != mark.friendly
  })
}

/// Whether the pages of a name say both of one side.
fn split_marks(marks: List(Mark)) -> Bool {
  list.any(marks, fn(mark) {
    list.contains(marks, Mark(..mark, friendly: !mark.friendly))
  })
}

fn judge(
  one: Standing,
  zone: Zone,
  named: Set(Int),
) -> #(Standing, Option(Changed)) {
  let marks = zone.marks(name(one))
  use <- bool.guard(
    marks == [] || split_marks(marks) || agrees(one.known, marks, zone),
    #(one, None),
  )
  case set.contains(named, id(one)) {
    True -> #(one, Some(QuestNames(id(one))))
    False -> {
      let fits =
        dict.get(zone.namesakes, name(one))
        |> result.unwrap([])
        |> list.filter_map(dict.get(zone.creatures, _))
        |> list.filter(fn(known) {
          known.creature.id != id(one)
          && !any_level(known)
          && agrees(known, marks, zone)
        })
      case fits {
        [] -> #(one, Some(NoneFits(id(one))))
        [only] -> #(
          Standing(..one, known: only),
          Some(Swapped(one.row.stand.id, id(one), only.creature.id)),
        )
        several -> #(
          one,
          Some(SeveralFit(
            id(one),
            list.map(several, fn(known) { known.creature.id }),
          )),
        )
      }
    }
  }
}

/// The distance on the ground.
fn ground(a: Point, b: Point) -> Float {
  let east = a.x -. b.x
  let south = a.z -. b.z
  float.square_root(east *. east +. south *. south) |> result.unwrap(0.0)
}

/// Line 4.
fn people_once(standing: List(Standing), zone: Zone) -> Line {
  let counted =
    list.filter(zone.steps, fn(step) { step.count != None })
    |> list.flat_map(fn(step) { step.creatures })
    |> set.from_list
  let once = fn(one: Standing) {
    dict.has_key(zone.people, id(one)) && !set.contains(counted, id(one))
  }
  let kept =
    list.filter(standing, once)
    |> list.group(fn(one) { #(id(one), one.area) })
    |> dict.values
    |> list.filter_map(fn(group) {
      // `list.group` gives a group last first.
      let group = list.reverse(group)
      let circles =
        list.first(group)
        |> result.try(fn(one) { dict.get(zone.people, id(one)) })
        |> result.unwrap([])
      let away = fn(one: Standing) {
        list.map(circles, ground(one.at, _))
        |> list.sort(float.compare)
        |> list.first
        |> result.unwrap(0.0)
      }
      list.sort(group, fn(a, b) { float.compare(away(a), away(b)) })
      |> list.first
      |> result.map(fn(one) { one.row.stand.id })
    })
    |> set.from_list
  let #(standing, others) =
    list.partition(standing, fn(one) {
      !once(one) || set.contains(kept, one.row.stand.id)
    })
  Line(
    standing:,
    left_out: list.map(others, fn(one) {
      LeftOut(one.row, PersonStandsElsewhere)
    }),
    changed: [],
  )
}

/// The creatures a quest names.
fn named(zone: Zone) -> Set(Int) {
  list.flat_map(zone.steps, fn(step) { step.creatures })
  |> list.append(dict.keys(zone.people))
  |> set.from_list
}

/// Line 5, over the pairs in the files' order.
fn one_of_a_name(standing: List(Standing), zone: Zone) -> Line {
  let named = named(zone)
  let by_name = list.group(standing, name)
  let pairs =
    list.flat_map(standing, fn(one) {
      dict.get(by_name, name(one))
      |> result.unwrap([])
      |> list.reverse
      |> list.drop_while(fn(other) { other.row.stand.id != one.row.stand.id })
      |> list.drop(1)
      |> list.filter(fn(other) { together(one, other) })
      |> list.map(fn(other) { #(one, other) })
    })
  // How many stands each creature has.
  let counts =
    list.fold(standing, dict.new(), fn(counts, one) {
      dict.upsert(counts, id(one), fn(before) { option.unwrap(before, 0) + 1 })
    })
  let #(dropped, _, changed) =
    list.fold(pairs, #(dict.new(), counts, []), fn(state, pair) {
      let #(dropped, counts, changed) = state
      let #(first, second) = pair
      case
        dict.has_key(dropped, first.row.stand.id)
        || dict.has_key(dropped, second.row.stand.id)
      {
        True -> state
        False -> {
          let #(stays, goes, needed) = case
            set.contains(named, id(first)),
            set.contains(named, id(second))
          {
            True, False -> #(first, second, False)
            False, True -> #(second, first, False)
            _, _ ->
              case second.row.origin == Designed, first.row.origin == Designed {
                False, True -> #(first, second, True)
                True, False -> #(second, first, True)
                _, _ -> #(first, second, True)
              }
          }
          let held = dict.get(counts, id(goes)) |> result.unwrap(0)
          case needed && held <= 1 {
            True -> #(dropped, counts, [
              BothStand(id(first), id(second)),
              ..changed
            ])
            False -> #(
              dict.insert(dropped, goes.row.stand.id, id(stays)),
              dict.insert(counts, id(goes), held - 1),
              changed,
            )
          }
        }
      }
    })
  let #(standing, others) =
    list.partition(standing, fn(one) {
      !dict.has_key(dropped, one.row.stand.id)
    })
  Line(
    standing:,
    left_out: list.filter_map(others, fn(one) {
      dict.get(dropped, one.row.stand.id)
      |> result.map(fn(kept) { LeftOut(one.row, SameName(kept)) })
    }),
    changed: list.reverse(changed) |> list.unique,
  )
}

/// Whether two rows of a name stand at one place where one player sees both.
fn together(one: Standing, other: Standing) -> Bool {
  let up = one.at.y -. other.at.y
  let across = ground(one.at, other.at)
  let apart =
    one.known.hidden_by != 0
    && other.known.hidden_by != 0
    && one.known.hidden_by != other.known.hidden_by
  id(one) != id(other)
  && !apart
  && across *. across +. up *. up <=. same_place *. same_place
}

/// Line 6.
fn keep_circles(standing: List(Standing), zone: Zone) -> Line {
  let by_creature = list.group(standing, id)
  let stands_of = fn(step: Step) {
    list.flat_map(step.creatures, fn(creature) {
      dict.get(by_creature, creature) |> result.unwrap([])
    })
  }
  let #(failing, passing) =
    list.partition(zone.steps, fn(step) {
      let stands = stands_of(step)
      stands != []
      && {
        { step.circles != [] && !list.any(stands, near(_, step.circles)) }
        || case step.count {
          Some(count) -> list.length(stands) < count
          None -> False
        }
      }
    })
  let needed =
    list.flat_map(passing, fn(step) { step.creatures })
    |> list.append(dict.keys(zone.people))
    |> set.from_list
  let #(dropped, changed) =
    list.fold(failing, #(dict.new(), []), fn(state, step) {
      let #(dropped, changed) = state
      let creatures =
        list.filter(step.creatures, fn(creature) {
          !set.contains(needed, creature) && dict.has_key(by_creature, creature)
        })
      #(
        list.fold(creatures, dropped, fn(dropped, creature) {
          case dict.has_key(dropped, creature) {
            True -> dropped
            False -> dict.insert(dropped, creature, step.objective_id)
          }
        }),
        [StepKeepsCircles(step.objective_id, creatures), ..changed],
      )
    })
  let #(standing, others) =
    list.partition(standing, fn(one) { !dict.has_key(dropped, id(one)) })
  Line(
    standing:,
    left_out: list.filter_map(others, fn(one) {
      dict.get(dropped, id(one))
      |> result.map(fn(objective) { LeftOut(one.row, CircleKeeps(objective)) })
    }),
    changed: list.reverse(changed) |> list.unique,
  )
}

/// Whether the stand is within `near_circle` of one of the circles.
fn near(one: Standing, circles: List(Circle)) -> Bool {
  list.any(circles, fn(circle) {
    ground(one.at, circle.at) -. circle.radius <=. near_circle
  })
}

/// Line 7: the stand as it is written.
fn place(one: Standing, zone: Zone) -> grade.Placed {
  let stand = one.row.stand
  let seen =
    zone.facts.sightings(name(one))
    |> list.map(fn(sighting) {
      #(
        ground(stand.at, place_file.Point(sighting.x, 0.0, sighting.z)),
        sighting,
      )
    })
    |> list.sort(fn(a, b) { float.compare(a.0, b.0) })
    |> list.first
  let at_location =
    list.any(dict.values(zone.facts.locations), fn(location) {
      location.world_id == zone.facts.world_id
      && grade.is_there(location.at, stand.at)
    })
  let source = case seen, at_location, stand.mark {
    Ok(#(off, sighting)), _, _ if off <=. record_within ->
      grade.RetailRecord(sighting)
    _, True, place_file.Derived | _, True, place_file.Reference -> grade.Client
    _, _, place_file.Guess -> grade.BezgelorGuess
    _, False, _ -> grade.Bezgelor
  }
  let rotation = maths.degrees_to_radians(stand.yaw)
  grade.Placed(
    stand:,
    creature: one.known.creature,
    source:,
    at: one.at,
    rotation:,
    // Only a retail row states that its facing is a guess (the spawn table's check).
    facing_guess: case source {
      grade.RetailRecord(_) -> rotation == 0.0
      _ -> False
    },
    area_id: one.area,
    seen_off: seen |> result.map(fn(one) { one.0 }) |> option.from_result,
  )
}

/// The level of each creature that stands whose pages give a range: its middle,
/// rounded up at a half, inside the creature's own range. A guess.
fn levels(standing: List(Standing), zone: Zone) -> List(#(Int, Int)) {
  list.filter_map(standing, fn(one) {
    use #(low, high) <- result.map(option.to_result(zone.levels(name(one)), Nil))
    let middle = int.divide(low + high + 1, 2) |> result.unwrap(low)
    #(id(one), int.clamp(middle, one.known.min_level, one.known.max_level))
  })
  |> list.unique
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The report's lines: how many rows, how many of each source and reason, and every
/// step, person and namesake the rule changed.
pub fn report(ruled ruled: Ruled) -> List(String) {
  let counted = fn(start, words: List(String)) {
    list.group(words, fn(word) { word })
    |> dict.to_list
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    |> list.map(fn(entry) {
      start <> entry.0 <> ": " <> int.to_string(list.length(entry.1))
    })
  }
  list.flatten([
    [
      "rows "
      <> int.to_string(list.length(ruled.placed) + list.length(ruled.left_out))
      <> ": taken "
      <> int.to_string(list.length(ruled.placed))
      <> ", left out "
      <> int.to_string(list.length(ruled.left_out)),
    ],
    counted(
      "source ",
      list.map(ruled.placed, fn(placed) { grade.source_name(placed.source) }),
    ),
    counted(
      "left out ",
      list.map(ruled.left_out, fn(left) { reason_word(left.reason) }),
    ),
    swap_lines(ruled.changed),
    list.filter_map(ruled.changed, change_line),
    people_lines(ruled.left_out),
  ])
}

fn reason_word(reason: Reason) -> String {
  case reason {
    NoCreatureRow -> "no Creature2 row"
    AnyLevel -> "levels 1 to 99"
    UnderFloors(_) -> "under every floor"
    PersonStandsElsewhere -> "a person stands once in an area"
    SameName(_) -> "a row of its name stands there"
    CircleKeeps(_) -> "the circle's units stay"
  }
}

fn change_line(changed: Changed) -> Result(String, Nil) {
  let number = int.to_string
  let numbers = fn(ids) { string.join(list.map(ids, number), ", ") }
  case changed {
    // `swap_lines` counts them.
    Swapped(..) -> Error(Nil)
    QuestNames(creature:) ->
      Ok(
        "namesake: "
        <> number(creature)
        <> " does not agree with its page, and stands as a quest names it",
      )
    NoneFits(creature:) ->
      Ok(
        "namesake: no row of the name of "
        <> number(creature)
        <> " agrees with its page, and it stands",
      )
    SeveralFit(creature:, fits:) ->
      Ok(
        "namesake: "
        <> number(creature)
        <> " stands, though it does not agree with its page and "
        <> number(list.length(fits))
        <> " rows of its name do",
      )
    BothStand(first:, second:) ->
      Ok(
        "same place: "
        <> number(first)
        <> " and "
        <> number(second)
        <> " both stand",
      )
    StepKeepsCircles(objective_id:, creatures: []) ->
      Ok(
        "step "
        <> number(objective_id)
        <> ": its creatures serve another and stand",
      )
    StepKeepsCircles(objective_id:, creatures:) ->
      Ok(
        "step "
        <> number(objective_id)
        <> ": the circle's units stay, creatures "
        <> numbers(creatures)
        <> " do not stand",
      )
  }
}

/// A line for each creature another row of its name stands for, with how many stands.
fn swap_lines(changed: List(Changed)) -> List(String) {
  list.filter_map(changed, fn(one) {
    case one {
      Swapped(from:, to:, ..) -> Ok(#(from, to))
      _ -> Error(Nil)
    }
  })
  |> list.group(fn(pair) { pair })
  |> dict.to_list
  |> list.sort(fn(a, b) { int.compare(a.0.0, b.0.0) })
  |> list.map(fn(entry) {
    let #(#(from, to), stands) = entry
    "namesake: "
    <> int.to_string(to)
    <> " stands and not "
    <> int.to_string(from)
    <> " at "
    <> int.to_string(list.length(stands))
    <> " stands"
  })
}

/// A line for each person some stand of whom was left out.
fn people_lines(left_out: List(LeftOut)) -> List(String) {
  list.filter_map(left_out, fn(left) {
    case left.reason, left.row.stand.creature_id {
      PersonStandsElsewhere, Some(creature) -> Ok(creature)
      _, _ -> Error(Nil)
    }
  })
  |> list.group(fn(creature) { creature })
  |> dict.to_list
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  |> list.map(fn(entry) {
    "person "
    <> int.to_string(entry.0)
    <> ": "
    <> int.to_string(list.length(entry.1))
    <> " stands left out"
  })
}
