//// Which stands of bezgelor's files a zone's place file holds, and each one's place,
//// creature and source. The rows go through these lines in turn:
////
//// ```
//// row ─▶ Creature2 ─▶ floor ─▶ namesake ─▶ stored ─▶ person ─▶ one of a name ─▶ step ─▶ source
////         left out     left out   swapped    left out   left out      left out        left out
//// ```
////
//// Two units are seen together unless each is hidden from the other's players
//// (`Creature2.prerequisiteIdVisibility`). They are at one place where they are seen
//// together within 3, or within 4 where both are of `CreationTypeEnum` 0.
////
//// 1. No Creature2 row, levels 1 to 99, or a unit the command names as one that does
////    not stand: left out.
//// 2. Under every client floor by more than 2, or with none: left out. A stand
////    within 2 of a floor goes on it; a higher one keeps its height (`grade`).
//// 3. The pick disagrees with the page's friend-or-foe mark and exactly one other
////    row of the name agrees: that row (`Faction2Relationship`). A creature that a
////    quest or a path mission names keeps its row, since it counts or offers that
////    row and no other. A quest names the creatures of its givers, receivers and of
////    the steps the rule reads: a creature that only a click step's reward pane
////    names, or a step with no circle in the world, is not one, as the command reads
////    no click row. A row that `Creature2.prerequisiteIdVisibility` hides is swapped
////    only for one hidden in the same way.
//// 4. A stored stand of the row's name is at one place with it: left out, unless a
////    step, path mission or person of a quest names the row's creature and not the
////    stored one. Then both stand.
//// 5. A creature (`CreationTypeEnum` 0) that a quest gives, receives, talks to or
////    uses, and none kills or lists in a checklist, and that already stands in the
////    zone: left out where a unit of its name, seen together with it, is within 150.
//// 6. A creature (`CreationTypeEnum` 0) that gives, receives or is talked to stands
////    once in each area and never twice within 150, nearest its own circle first,
////    else in the files' order. A guess. An object keeps each of its places.
//// 7. Two new rows of a name at one place: one stands. One that a step, a path
////    mission or a person's circle of this world names comes before a person of
////    another world's quest alone, and that before one nothing names. Between equals
////    the second file's stands (it is worked out for that place) as long as the
////    other still stands somewhere else; if it does not, both stand.
//// 8. A step with no stored stand of its creatures, whose new stands are all over 50
////    from its circle or fewer than its checklist counts: those creatures' stands
////    are left out where no other step or person needs them, so the server's circle
////    units stay. A step with a stored stand takes every new one.
//// 9. The source: `retail_record` where a page of the name is within 2, else
////    `client` at a WorldLocation2 row, else `bezgelor`, or `bezgelor_guess` for a
////    row bezgelor marks as a guess.
////
//// The limits 2, 3, 4, 50 and 150 are this server's guesses.

import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam_community/maths
import tools/import_place/facts.{type Creature, type Facts}
import tools/import_place/grade
import tools/import_place/place_file.{type Point}
import tools/import_zone/zone_file.{type Row, Designed}
import tools/import_zone/zone_quests.{type Asked}

/// What the zone asks of one Creature2 row. `hidden_by` is its
/// `prerequisiteIdVisibility`, 0 for none.
pub type Known {
  Known(
    creature: Creature,
    min_level: Int,
    max_level: Int,
    hidden_by: Int,
    /// Whether its `CreationTypeEnum` is 0: a creature that fights and moves, not an
    /// object.
    non_player: Bool,
  )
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
    /// The creatures a path mission names.
    path_named: Set(Int),
    /// The creatures of the files that do not stand, each with why.
    unstood: Dict(Int, Reason),
    /// The stands the database holds before the file.
    stored: List(Stored),
    /// Whether an area lies in the zone the file is for.
    in_zone: fn(Int) -> Bool,
    /// The creatures a quest gives, receives, talks to or uses, and none kills or
    /// lists (`used`).
    used: Set(Int),
  )
}

/// A stand the database holds before the file: its creature, World, area and place.
pub type Stored {
  Stored(creature_id: Int, world_id: Int, area_id: Int, at: Point)
}

/// The creatures a quest gives, receives, talks to or uses, and none kills or counts
/// in a checklist, of the objectives that name creatures and the quests' people.
pub fn used(asked asked: List(Asked), people people: List(Int)) -> Set(Int) {
  let #(hunted, others) =
    list.partition(asked, fn(one) {
      case one.ask {
        zone_quests.Kill | zone_quests.Checklist(_) -> True
        zone_quests.Talk | zone_quests.Use -> False
      }
    })
  let creatures = fn(asked: List(Asked)) {
    list.flat_map(asked, fn(one) { one.creatures }) |> set.from_list
  }
  set.union(creatures(others), set.from_list(people))
  |> set.difference(creatures(hunted))
}

pub type Reason {
  NoCreatureRow
  AnyLevel
  MadeUnit
  UnderFloors(nearest: Option(Float))
  PersonStandsElsewhere
  SameName(kept: Int)
  StandsAlready(there: Int)
  PersonBeside(there: Int)
  PlacedInAnotherWorld
  CircleKeeps(objective_id: Int)
}

pub type LeftOut {
  LeftOut(row: Row, reason: Reason)
}

/// What the rule changed, for the report.
pub type Changed {
  Swapped(stand: String, from: Int, to: Int)
  QuestNames(creature: Int)
  MissionNames(creature: Int)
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

/// The same for two creatures that fight and move (`CreationTypeEnum` 0).
const same_place_of_people = 4.0

/// How far apart two stands of one person are at least: this project's guess.
const person_apart = 150.0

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
  let stored = stored_there(namesakes.standing, zone)
  let beside = beside_a_namesake(stored.standing, zone)
  let people = people_once(beside.standing, zone)
  let names = one_of_a_name(people.standing, zone)
  let circles = keep_circles(names.standing, zone)
  let placed = list.map(circles.standing, place(_, zone))
  Ruled(
    placed:,
    left_out: list.flatten([
      refused,
      stored.left_out,
      beside.left_out,
      people.left_out,
      names.left_out,
      circles.left_out,
    ]),
    changed: list.flatten([
      namesakes.changed,
      stored.changed,
      names.changed,
      circles.changed,
    ]),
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
      case any_level(known), dict.get(zone.unstood, known.creature.id) {
        True, _ -> out(AnyLevel)
        False, Ok(reason) -> out(reason)
        False, Error(Nil) -> {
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
              let area =
                option.lazy_unwrap(row.area_id, fn() {
                  grade.area(at:, facts: zone.facts)
                })
              Ok(Standing(row:, known:, at:, area:))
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
  case set.contains(named, id(one)), set.contains(zone.path_named, id(one)) {
    True, _ -> #(one, Some(QuestNames(id(one))))
    False, True -> #(one, Some(MissionNames(id(one))))
    False, False -> {
      let fits =
        dict.get(zone.namesakes, name(one))
        |> result.unwrap([])
        |> list.filter_map(dict.get(zone.creatures, _))
        |> list.filter(fn(known) {
          known.creature.id != id(one)
          && !any_level(known)
          // A row that a prerequisite hides from some players is swapped only for
          // one hidden from the same.
          && {
            one.known.hidden_by == 0 || known.hidden_by == one.known.hidden_by
          }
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

/// The stored stands of the zone's world whose creature the files name, by plain
/// name, each with its place.
fn stored_by_name(zone: Zone) -> Dict(String, List(#(Known, Point))) {
  list.filter_map(zone.stored, fn(stored) {
    use <- bool.guard(stored.world_id != zone.facts.world_id, Error(Nil))
    dict.get(zone.creatures, stored.creature_id)
    |> result.map(fn(known) { #(known, stored.at) })
  })
  |> list.group(fn(one) { grade.key({ one.0 }.creature.name) })
}

/// Whether a step or a path mission names the first creature and not the second, or the
/// first is a person of a quest, whatever the second is.
fn names_only(zone: Zone, named: Int, other: Int) -> Bool {
  named != other
  && {
    dict.has_key(zone.people, named)
    || list.any(zone.steps, fn(step) {
      list.contains(step.creatures, named)
      && !list.contains(step.creatures, other)
    })
    || {
      set.contains(zone.path_named, named)
      && !set.contains(zone.path_named, other)
    }
  }
}

/// Line 4.
fn stored_there(standing: List(Standing), zone: Zone) -> Line {
  let stored = stored_by_name(zone)
  let judged =
    list.map(standing, fn(one) {
      let there =
        dict.get(stored, name(one))
        |> result.unwrap([])
        |> list.filter(fn(other) {
          at_one_place(one.known, one.at, other.0, other.1)
        })
        |> list.map(fn(other) { { other.0 }.creature.id })
      let unneeded =
        list.find(there, fn(other) { !names_only(zone, id(one), other) })
      case there, unneeded {
        [], _ -> #(Ok(one), None)
        _, Ok(other) -> #(Error(LeftOut(one.row, StandsAlready(other))), None)
        [first, ..], Error(Nil) -> #(Ok(one), Some(BothStand(id(one), first)))
      }
    })
  let #(standing, left_out) = split(list.map(judged, fn(one) { one.0 }))
  Line(
    standing:,
    left_out:,
    changed: list.filter_map(judged, fn(one) { option.to_result(one.1, Nil) })
      |> list.unique,
  )
}

/// Line 5, over the rows in the files' order, so of two new rows of one person the
/// first is left out and the second stays.
fn beside_a_namesake(standing: List(Standing), zone: Zone) -> Line {
  let stored = stored_by_name(zone)
  let in_zone =
    list.filter_map(zone.stored, fn(one) {
      case one.world_id == zone.facts.world_id && zone.in_zone(one.area_id) {
        True -> Ok(one.creature_id)
        False -> Error(Nil)
      }
    })
    |> set.from_list
  let new = list.group(standing, name)
  let #(gone, left_out) =
    list.fold(standing, #(set.new(), []), fn(state, one) {
      let #(gone, left_out) = state
      let asked =
        one.known.non_player
        && set.contains(zone.used, id(one))
        && set.contains(in_zone, id(one))
      use <- bool.guard(!asked, state)
      let others =
        dict.get(new, name(one))
        |> result.unwrap([])
        |> list.filter(fn(other) {
          other.row.stand.id != one.row.stand.id
          && !set.contains(gone, other.row.stand.id)
        })
        |> list.map(fn(other) { #(other.known, other.at) })
      let beside =
        dict.get(stored, name(one))
        |> result.unwrap([])
        |> list.append(others)
        |> list.find(fn(other) {
          seen_together(one.known, other.0)
          && within(one.at, other.1, person_apart)
        })
      case beside {
        Error(Nil) -> state
        Ok(other) -> #(set.insert(gone, one.row.stand.id), [
          LeftOut(one.row, PersonBeside({ other.0 }.creature.id)),
          ..left_out
        ])
      }
    })
  Line(
    standing: list.filter(standing, fn(one) {
      !set.contains(gone, one.row.stand.id)
    }),
    left_out: list.reverse(left_out),
    changed: [],
  )
}

/// Line 6.
fn people_once(standing: List(Standing), zone: Zone) -> Line {
  // An object does not walk, so each of its places is one more of it.
  let once = fn(one: Standing) {
    one.known.non_player && dict.has_key(zone.people, id(one))
  }
  let kept =
    list.filter(standing, once)
    |> list.group(id)
    |> dict.values
    // `list.group` gives a group last first.
    |> list.flat_map(fn(group) { one_in_a_camp(list.reverse(group), zone) })
    |> list.map(fn(one) { one.row.stand.id })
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

/// The stands of one person that are kept: the nearest its own circle first, else
/// in the files' order, each in another area than those kept and farther from them
/// than `person_apart`.
fn one_in_a_camp(stands: List(Standing), zone: Zone) -> List(Standing) {
  let circles =
    list.first(stands)
    |> result.try(fn(one) { dict.get(zone.people, id(one)) })
    |> result.unwrap([])
  let away = fn(one: Standing) {
    list.map(circles, fn(at) { grade.ground(one.at, at.x, at.z) })
    |> list.sort(float.compare)
    |> list.first
    |> result.unwrap(0.0)
  }
  list.sort(stands, fn(a, b) { float.compare(away(a), away(b)) })
  |> list.fold([], fn(kept, one) {
    let held =
      list.any(kept, fn(other: Standing) {
        other.area == one.area
        || grade.ground(one.at, other.at.x, other.at.z) <=. person_apart
      })
    case held {
      True -> kept
      False -> [one, ..kept]
    }
  })
}

/// The creatures a quest names.
fn named(zone: Zone) -> Set(Int) {
  list.flat_map(zone.steps, fn(step) { step.creatures })
  |> list.append(dict.keys(zone.people))
  |> set.from_list
}

/// How strongly a creature is one this world needs: 2 where a step, a path mission or
/// a person's circle of this world names it, 1 for a person of another world's quest
/// alone, else 0.
fn claim(zone: Zone) -> fn(Int) -> Int {
  let here =
    list.flat_map(zone.steps, fn(step) { step.creatures })
    |> list.append(
      dict.to_list(zone.people)
      |> list.filter_map(fn(person) {
        case person.1 {
          [] -> Error(Nil)
          _ -> Ok(person.0)
        }
      }),
    )
    |> set.from_list
    |> set.union(zone.path_named)
  fn(creature) {
    case set.contains(here, creature), dict.has_key(zone.people, creature) {
      True, _ -> 2
      False, True -> 1
      False, False -> 0
    }
  }
}

/// Line 7, over the pairs in the files' order.
fn one_of_a_name(standing: List(Standing), zone: Zone) -> Line {
  let claim = claim(zone)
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
            int.compare(claim(id(first)), claim(id(second)))
          {
            order.Gt -> #(first, second, False)
            order.Lt -> #(second, first, False)
            order.Eq ->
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

/// Whether two rows of a name, of different creatures, stand at one place.
fn together(one: Standing, other: Standing) -> Bool {
  id(one) != id(other) && at_one_place(one.known, one.at, other.known, other.at)
}

/// Whether one player sees both.
fn seen_together(one: Known, other: Known) -> Bool {
  one.hidden_by == 0 || other.hidden_by == 0 || one.hidden_by == other.hidden_by
}

/// Whether two points are within `limit` of each other.
fn within(one: Point, other: Point, limit: Float) -> Bool {
  let up = one.y -. other.y
  let across = grade.ground(one, other.x, other.z)
  across *. across +. up *. up <=. limit *. limit
}

/// Whether two units of a name are at one place.
fn at_one_place(one: Known, at: Point, other: Known, there: Point) -> Bool {
  let limit = case one.non_player && other.non_player {
    True -> same_place_of_people
    False -> same_place
  }
  seen_together(one, other) && within(at, there, limit)
}

/// Line 8.
fn keep_circles(standing: List(Standing), zone: Zone) -> Line {
  let by_creature = list.group(standing, id)
  let stored =
    list.map(zone.stored, fn(one) { one.creature_id }) |> set.from_list
  let stands_of = fn(step: Step) {
    list.flat_map(step.creatures, fn(creature) {
      dict.get(by_creature, creature) |> result.unwrap([])
    })
  }
  let #(failing, passing) =
    list.partition(zone.steps, fn(step) {
      let stands = stands_of(step)
      stands != []
      && !list.any(step.creatures, set.contains(stored, _))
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
    grade.ground(one.at, circle.at.x, circle.at.z) -. circle.radius
    <=. near_circle
  })
}

/// Line 9: the stand as it is written.
fn place(one: Standing, zone: Zone) -> grade.Placed {
  let stand = one.row.stand
  let seen =
    zone.facts.sightings(name(one))
    |> list.map(fn(sighting) {
      #(grade.ground(stand.at, sighting.x, sighting.z), sighting)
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

/// The report's lines: how many rows, how many of each source and reason, every
/// step, person and namesake the rule changed, and a line for each row.
pub fn report(ruled ruled: Ruled) -> List(String) {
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
    // The stands a namesake took, and those a person lost.
    counted("namesake stands, ", list.filter_map(ruled.changed, swap_word)),
    list.filter_map(ruled.changed, change_line),
    counted(
      "stands left out of person ",
      list.filter_map(ruled.left_out, person_word),
    ),
    list.map(ruled.placed, fn(placed) {
      row_line(
        placed.stand.id,
        Some(placed.creature.id),
        grade.source_name(placed.source),
      )
    }),
    list.map(ruled.left_out, fn(left) {
      row_line(
        left.row.stand.id,
        left.row.stand.creature_id,
        "left out, " <> reason_word(left.reason),
      )
    }),
  ])
}

fn row_line(row: String, creature: Option(Int), what: String) -> String {
  let creature = case creature {
    Some(creature) -> int.to_string(creature)
    None -> "none"
  }
  "row " <> row <> ": creature " <> creature <> ", " <> what
}

/// A line for each different word, with how often it is there.
fn counted(start: String, words: List(String)) -> List(String) {
  list.group(words, fn(word) { word })
  |> dict.to_list
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.map(fn(entry) {
    start <> entry.0 <> ": " <> int.to_string(list.length(entry.1))
  })
}

fn swap_word(changed: Changed) -> Result(String, Nil) {
  case changed {
    Swapped(from:, to:, ..) ->
      Ok(int.to_string(to) <> " for " <> int.to_string(from))
    _ -> Error(Nil)
  }
}

fn person_word(left: LeftOut) -> Result(String, Nil) {
  case left.reason, left.row.stand.creature_id {
    PersonStandsElsewhere, Some(creature) -> Ok(int.to_string(creature))
    _, _ -> Error(Nil)
  }
}

fn reason_word(reason: Reason) -> String {
  case reason {
    NoCreatureRow -> "no Creature2 row"
    AnyLevel -> "levels 1 to 99"
    MadeUnit -> "an ability or a drop makes the unit"
    UnderFloors(_) -> "under every floor"
    PersonStandsElsewhere -> "a person stands once in an area"
    SameName(_) -> "a row of its name stands there"
    StandsAlready(_) -> "a stored stand is there"
    PersonBeside(_) -> "a person who stands already, beside one of the name"
    PlacedInAnotherWorld -> "its direction places it in another world"
    CircleKeeps(_) -> "the circle's units stay"
  }
}

fn change_line(changed: Changed) -> Result(String, Nil) {
  let number = int.to_string
  let numbers = fn(ids) { string.join(list.map(ids, number), ", ") }
  case changed {
    // `swap_word` counts them.
    Swapped(..) -> Error(Nil)
    MissionNames(creature:) ->
      Ok(
        "namesake: "
        <> number(creature)
        <> " does not agree with its page, and stands as a path mission names it",
      )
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
