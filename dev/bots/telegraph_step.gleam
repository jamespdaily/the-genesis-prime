//// The telegraphs a fight bot is warned of and the step out of them. The rule is pure: the
//// client's rows, the 0x7ff and the places the bot holds go in, the state and what came of
//// each strike go out, and the server's own areas answer whether a place is struck.
////
//// ```
//// 0x7ff ─▶ warning: each strike's time, shapes and centre
////              │ placed (where the units stand now) ─▶ judged (was the bot in it, and in time?)
////              ▼
//// each slice of a fight's wait ─▶ step ─▶ a place to walk to, or none
//// ```
////
//// - **A strike's time is the worst case.** The 0x7ff can be as old as the read before the one
////   that brought it, so the time counts from that read.
//// - **A warning is made** when the caster may strike the bot and is not it, the spell has a
////   drawn row, and its shapes do not follow the bot.
//// - **A child's blow is its parent's strike.** A cast started under a warned one
////   (`parent_spell4_id`) that draws nothing or strikes as it starts gives no warning of its own:
////   its blow marks the parent's, which then outlives the parent's cast by the grace.

import bots/game_client
import genesis_prime/data/message/enter_world
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/combat/area
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/telegraph_entries
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam_community/maths

/// A player's hit radius: the Race hitRadius of each of the eight player races
/// (`shared/combat/hit_radius`).
const player_radius = 1.2

/// How far outside a shape's edge the bot goes beyond its radius: a guess.
const margin = 0.5

/// A player's run, in metres a second: the client's land speed of a unit with no display
/// (`0x1405b4780`), which `unit/summon/drive.run_speed` repeats.
const run_speed = 8.0

/// How long after it reads a warning the bot takes its first step, and how far apart its steps
/// are: the reaction is a guess.
pub const reaction_ms = 250

/// How far and in how many directions the bot looks for a place, and the distance between
/// rings: bounds of this bot's own, guesses.
const directions = 16

const rings = 24

const ring_apart = 1.0

/// How long after a strike's time its blow may still be read, before it counts as missed: a
/// guess over the two reads of a slice.
const grace_ms = 750

/// A place as the bot holds it: x, y, z.
pub type Point =
  #(Float, Float, Float)

/// How one warned strike ended for the bot, or why a spell gave no warning.
pub type Came {
  /// The bot had time to leave its shape and it did not strike the bot.
  LeftIt
  /// The bot had time to leave its shape and it struck the bot.
  HitIt
  /// The bot was in its shape with no time to leave.
  NoTimeFor
  /// The tables' readers refuse the spell, so it gave no warning.
  NotRead
}

/// What the tables say of a spell's telegraph: each go that strikes, its time after the start
/// of the cast and its shapes, how the shapes are anchored and the area's row.
pub type Spec {
  Spec(strikes: List(#(Int, area.Inside)), anchor: area.Anchor, row: area.Row)
}

/// What the tables say of the Spell4: none for a spell with nothing drawn, `Error(Nil)` for
/// one the readers refuse.
pub type Source =
  fn(Int) -> Result(Option(Spec), Nil)

/// One strike of a warning, by the time it falls at (`Env.now`, the earliest it can).
pub type Strike {
  Strike(
    at_ms: Int,
    inside: area.Inside,
    /// Whether the bot was in its shape, and then whether it had time to leave it.
    threatened: Option(Bool),
    hit: Bool,
  )
}

/// One cast that strikes an area.
pub type Warning {
  Warning(
    spell4_id: Int,
    caster_unit_id: Int,
    target_unit_id: Int,
    anchor: area.Anchor,
    row: area.Row,
    /// Where the shapes are centred, none until the bot places it.
    pose: Option(area.Pose),
    strikes: List(Strike),
    /// When the bot read the 0x7ff.
    read_ms: Int,
    /// Whether the bot judged it while it fought.
    judged: Bool,
    ended: Bool,
  )
}

/// The fight the bot steps in: the unit it strikes, the distances it strikes it from, the
/// units not yet fighting and their ring, and the place it may not go far from.
pub type Fight {
  Fight(
    target: Point,
    reach_metres: #(Float, Float),
    idle: List(Point),
    ring_metres: Float,
    held_near: Option(#(Point, Float)),
  )
}

pub type Telegraphs {
  Telegraphs(
    source: Source,
    warnings: Dict(Int, Warning),
    /// Each cast that a warned one started, with that one.
    children: Dict(Int, Int),
    /// When the bot last read.
    read_ms: Int,
    fight: Option(Fight),
  )
}

pub fn new(source source: Source) -> Telegraphs {
  Telegraphs(
    source:,
    warnings: dict.new(),
    children: dict.new(),
    read_ms: 0,
    fight: None,
  )
}

pub fn spec_of(
  tables tables: table_store.Tables,
  sources sources: spell_plan.Sources,
  spell4_id spell4_id: Int,
) -> Result(Option(Spec), Nil) {
  let id = Spell4Id(spell4_id)
  use <- bool.guard(
    when: telegraph_entries.draws_of(tables:, spell4_id: id) == [],
    return: Ok(None),
  )
  use spell <- result.try(
    creature_attack.creature_spell(tables:, sources:, spell4_id:)
    |> result.replace_error(Nil),
  )
  use area <- result.try(
    spell_area.area_of_spell(tables:, spell4_id: id)
    |> result.replace_error(Nil),
  )
  case area {
    None -> Ok(None)
    Some(spell_area.CreatureArea(row:, anchor:, ..)) -> {
      let times = spell_plan.go_times_ms(spell:)
      use shapes <- result.map(
        spell_area.hit_shapes_by_go(tables:, spell4_id: id, go_times_ms: times)
        |> result.replace_error(Nil),
      )
      let strikes =
        list.zip(times, shapes)
        |> list.filter_map(fn(go) {
          case go.1 {
            Some(inside) -> Ok(#(go.0, inside))
            None -> Error(Nil)
          }
        })
      Some(Spec(strikes:, anchor:, row:))
    }
  }
}

/// The warnings after the frames of one read at `now_ms`, and what came of the strikes that are
/// over. `hostile` says which casters may strike the bot `own`.
pub fn heard(
  telegraphs telegraphs: Telegraphs,
  frames frames: List(Frame),
  own own: Int,
  hostile hostile: fn(Int) -> Bool,
  now_ms now_ms: Int,
) -> #(Telegraphs, List(#(Int, Came))) {
  let #(state, over) = expired(telegraphs, now_ms:)
  let #(state, came) =
    list.fold(frames, #(state, over), fn(so_far, frame) {
      let #(state, came) = so_far
      case frame.message_id {
        0x07FF ->
          list.fold(
            game_client.fight_in(frames: [frame]),
            so_far,
            fn(so_far, event) {
              let #(state, came) = so_far
              case event {
                game_client.Started(
                  cast_id:,
                  caster_unit_id:,
                  spell4_id:,
                  parent_spell4_id:,
                  target_unit_id:,
                  places:,
                ) ->
                  case caster_unit_id != own && hostile(caster_unit_id) {
                    False -> so_far
                    True -> {
                      let state =
                        child_of(
                          state,
                          cast_id:,
                          caster: caster_unit_id,
                          parent_spell4_id:,
                        )
                      case state.source(spell4_id) {
                        Error(Nil) -> #(
                          state,
                          list.append(came, [#(spell4_id, NotRead)]),
                        )
                        Ok(None) -> #(state, came)
                        Ok(Some(spec)) -> {
                          let struck_at_once =
                            dict.has_key(state.children, cast_id)
                            && list.any(spec.strikes, fn(strike) {
                              strike.0 == 0
                            })
                          case struck_at_once {
                            True -> #(state, came)
                            False -> #(
                              warned(
                                state,
                                spec:,
                                cast_id:,
                                spell4_id:,
                                caster: caster_unit_id,
                                target: target_unit_id,
                                places:,
                                own:,
                                now_ms:,
                              ),
                              came,
                            )
                          }
                        }
                      }
                    }
                  }
                _ -> so_far
              }
            },
          )
        0x07F4 -> #(struck_by(state, frame:, own:, now_ms:), came)
        0x07FE -> #(
          list.fold(
            game_client.casts_in(frames: [frame]),
            state,
            fn(state, event) {
              case event {
                game_client.CastFinished(cast_id:) ->
                  over_cast(state, fn(id, _) {
                    id == cast_id
                    && !list.contains(dict.values(state.children), id)
                  })
                _ -> state
              }
            },
          ),
          came,
        )
        0x088C -> #(
          list.fold(
            game_client.deaths_in(frames: [frame]),
            state,
            fn(state, death) {
              over_cast(state, fn(_, warning) {
                death.1 && warning.caster_unit_id == death.0
              })
            },
          ),
          came,
        )
        id if id == enter_world.message_id -> #(
          Telegraphs(..state, warnings: dict.new(), children: dict.new()),
          came,
        )
        _ -> so_far
      }
    })
  let children =
    dict.filter(state.children, fn(_, parent) {
      dict.has_key(state.warnings, parent)
    })
  #(Telegraphs(..state, children:, read_ms: now_ms), came)
}

/// The cast kept as a child of the caster's latest warned cast of the parent spell, if any.
fn child_of(
  telegraphs: Telegraphs,
  cast_id cast_id: Int,
  caster caster: Int,
  parent_spell4_id parent_spell4_id: Int,
) -> Telegraphs {
  let parents =
    dict.filter(telegraphs.warnings, fn(_, warning) {
      warning.caster_unit_id == caster && warning.spell4_id == parent_spell4_id
    })
    |> dict.keys
  case list.max(parents, int.compare) {
    Ok(parent) ->
      Telegraphs(
        ..telegraphs,
        children: dict.insert(telegraphs.children, cast_id, parent),
      )
    Error(Nil) -> telegraphs
  }
}

/// The warnings with those of `ends` marked ended.
fn over_cast(
  telegraphs: Telegraphs,
  ends: fn(Int, Warning) -> Bool,
) -> Telegraphs {
  Telegraphs(
    ..telegraphs,
    warnings: dict.map_values(telegraphs.warnings, fn(id, warning) {
      case ends(id, warning) {
        True -> Warning(..warning, ended: True)
        False -> warning
      }
    }),
  )
}

/// The warnings with the warning of a hostile cast added, unless its shapes follow the bot.
fn warned(
  telegraphs: Telegraphs,
  spec spec: Spec,
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  caster caster: Int,
  target target: Int,
  places places: List(#(Int, Float, Float, Float)),
  own own: Int,
  now_ms now_ms: Int,
) -> Telegraphs {
  use <- bool.guard(
    when: spec.anchor == area.FollowsTarget && target == own,
    return: telegraphs,
  )
  // A cast on no one unit is on the caster itself.
  let on = case spec.anchor, target {
    area.FixedAtTarget, target if target != 0 -> target
    _, _ -> caster
  }
  // A shape that follows a unit is where that unit stands at each look.
  let pose = case spec.anchor {
    area.FixedAtCaster | area.FixedAtTarget ->
      list.find(places, fn(place) { place.0 == on })
      |> result.map(fn(place) {
        area.Pose(at: area.Point(x: place.1, z: place.2), yaw: place.3)
      })
      |> option.from_result
    area.FollowsCaster | area.FollowsTarget -> None
  }
  let warning =
    Warning(
      spell4_id:,
      caster_unit_id: caster,
      target_unit_id: target,
      anchor: spec.anchor,
      row: spec.row,
      pose:,
      strikes: list.map(spec.strikes, fn(strike) {
        Strike(
          at_ms: telegraphs.read_ms + strike.0,
          inside: strike.1,
          threatened: None,
          hit: False,
        )
      }),
      read_ms: now_ms,
      judged: False,
      ended: False,
    )
  Telegraphs(
    ..telegraphs,
    warnings: dict.insert(telegraphs.warnings, cast_id, warning),
  )
}

/// The warnings after a 0x7f4 that did damage on the bot: the strike of its cast, or of the
/// warned cast that started it, that has just fallen was hit.
fn struck_by(
  telegraphs: Telegraphs,
  frame frame: Frame,
  own own: Int,
  now_ms now_ms: Int,
) -> Telegraphs {
  list.fold(game_client.fight_in(frames: [frame]), telegraphs, fn(state, event) {
    case event {
      game_client.Went(cast_id:, targets:) -> {
        let cast_id = case dict.has_key(state.warnings, cast_id) {
          True -> cast_id
          False -> dict.get(state.children, cast_id) |> result.unwrap(cast_id)
        }
        case
          list.any(targets, fn(target) { target.0 == own && target.1 != [] }),
          dict.get(state.warnings, cast_id)
        {
          True, Ok(warning) ->
            Telegraphs(
              ..state,
              warnings: dict.insert(
                state.warnings,
                cast_id,
                Warning(..warning, strikes: hit_one(warning.strikes, now_ms)),
              ),
            )
          _, _ -> state
        }
      }
      _ -> state
    }
  })
}

/// The strikes with the latest one due and not yet hit marked hit, or the first not yet hit
/// where none is due.
fn hit_one(strikes: List(Strike), now_ms: Int) -> List(Strike) {
  let waiting = list.filter(strikes, fn(strike) { !strike.hit })
  let due = list.filter(waiting, fn(strike) { strike.at_ms <= now_ms })
  case result.lazy_or(list.last(due), fn() { list.first(waiting) }) {
    Error(Nil) -> strikes
    Ok(chosen) ->
      list.map(strikes, fn(strike) {
        case strike == chosen {
          True -> Strike(..strike, hit: True)
          False -> strike
        }
      })
  }
}

/// The warnings without the strikes that are over, and what came of each the bot judged.
fn expired(
  telegraphs: Telegraphs,
  now_ms now_ms: Int,
) -> #(Telegraphs, List(#(Int, Came))) {
  let #(warnings, came) =
    dict.to_list(telegraphs.warnings)
    |> list.sort(fn(left, right) { int.compare(left.0, right.0) })
    |> list.fold(#(telegraphs.warnings, []), fn(so_far, entry) {
      let #(warnings, came) = so_far
      let #(cast_id, warning) = entry
      let #(over, waiting) =
        list.partition(warning.strikes, fn(strike) {
          strike.at_ms + grace_ms < now_ms
          || warning.ended
          && strike.at_ms <= now_ms
        })
      // A cast that ended strikes no more.
      let waiting = case warning.ended {
        True -> []
        False -> waiting
      }
      let told = case warning.judged {
        True ->
          list.filter_map(over, fn(strike) {
            case strike.threatened, strike.hit {
              Some(True), True -> Ok(#(warning.spell4_id, HitIt))
              Some(True), False -> Ok(#(warning.spell4_id, LeftIt))
              Some(False), _ -> Ok(#(warning.spell4_id, NoTimeFor))
              None, True -> Ok(#(warning.spell4_id, HitIt))
              None, False -> Error(Nil)
            }
          })
        False -> []
      }
      let warnings = case waiting {
        [] -> dict.delete(warnings, cast_id)
        _ ->
          dict.insert(warnings, cast_id, Warning(..warning, strikes: waiting))
      }
      #(warnings, list.append(came, told))
    })
  #(Telegraphs(..telegraphs, warnings:), came)
}

/// The warnings with their shapes where the units stand now: a shape fixed at a unit with no
/// place in the 0x7ff is fixed where the unit stands the first time, one that follows a unit
/// goes with it. A creature turns to its target just before the 0x7ff and holds that facing,
/// so a shape faces the bearing to the target at the first look.
pub fn placed(
  telegraphs telegraphs: Telegraphs,
  own own: Int,
  at at: Point,
  place_of place_of: fn(Int) -> Result(Point, Nil),
) -> Telegraphs {
  let stands = fn(unit_id) {
    case unit_id == own {
      True -> Ok(at)
      False -> place_of(unit_id)
    }
  }
  Telegraphs(
    ..telegraphs,
    warnings: dict.map_values(telegraphs.warnings, fn(_, warning) {
      let caster = stands(warning.caster_unit_id)
      let target = case warning.target_unit_id {
        0 -> caster
        unit_id -> stands(unit_id)
      }
      let yaw = case warning.pose, caster, target {
        Some(pose), _, _ -> pose.yaw
        None, Ok(from), Ok(to) ->
          area.bearing(from: point(from), target: point(to), yaw: 0.0)
        None, _, _ -> 0.0
      }
      let on = case warning.anchor, warning.pose {
        area.FixedAtCaster, None -> caster
        area.FixedAtTarget, None -> target
        area.FixedAtCaster, Some(_) | area.FixedAtTarget, Some(_) -> Error(Nil)
        area.FollowsCaster, _ -> caster
        area.FollowsTarget, _ -> target
      }
      case on {
        Ok(place) ->
          Warning(..warning, pose: Some(area.Pose(at: point(place), yaw:)))
        Error(Nil) -> warning
      }
    }),
  )
}

fn point(place: Point) -> area.Point {
  area.Point(x: place.0, z: place.2)
}

/// Whether the shapes of the strike hold the place, with the bot's radius and the margin.
pub fn covered(
  warning warning: Warning,
  strike strike: Strike,
  at at: Point,
) -> Bool {
  case warning.pose {
    None -> False
    Some(centre) ->
      area.select_ordered(
        candidates: [
          area.Candidate(
            unit_id: 0,
            at: point(at),
            hit_radius: player_radius +. margin,
            health: 0,
            missing_health: 0,
          ),
        ],
        centre:,
        row: warning.row,
        inside: strike.inside,
        seed: 0,
      )
      != []
  }
}

/// Each strike not yet over, with its warning.
fn open(
  telegraphs: Telegraphs,
  now_ms now_ms: Int,
) -> List(#(Warning, Strike)) {
  dict.values(telegraphs.warnings)
  |> list.flat_map(fn(warning) {
    list.filter(warning.strikes, fn(strike) { strike.at_ms > now_ms })
    |> list.map(fn(strike) { #(warning, strike) })
  })
}

/// Whether a strike still to come holds the place.
pub fn holds(
  telegraphs telegraphs: Telegraphs,
  at at: Point,
  now_ms now_ms: Int,
) -> Bool {
  list.any(open(telegraphs, now_ms:), fn(one) {
    covered(warning: one.0, strike: one.1, at:)
  })
}

/// The places the bot looks at from `at`, nearest first, each with its distance.
fn places(telegraphs: Telegraphs, at: Point) -> List(#(Point, Float)) {
  let kept = fn(place: Point) {
    case telegraphs.fight {
      Some(Fight(held_near: Some(#(near, metres)), ..)) ->
        flat_distance(place, near) <=. metres
      _ -> True
    }
  }
  list.repeat(Nil, rings)
  |> list.index_map(fn(_, ring) { int.to_float(ring + 1) *. ring_apart })
  |> list.flat_map(fn(metres) {
    list.repeat(Nil, directions)
    |> list.index_map(fn(_, turn) {
      let angle =
        int.to_float(turn) *. 2.0 *. maths.pi() /. int.to_float(directions)
      let place = #(
        at.0 +. metres *. maths.cos(angle),
        at.1,
        at.2 +. metres *. maths.sin(angle),
      )
      #(place, metres)
    })
  })
  |> list.filter(fn(one) { kept(one.0) })
}

fn flat_distance(from: Point, to: Point) -> Float {
  creature_route.distance(#(from.0, 0.0, from.2), #(to.0, 0.0, to.2))
}

/// How long the bot walks that far.
fn walk_ms(metres: Float) -> Int {
  float.round(float.ceiling(metres *. 1000.0 /. run_speed))
}

/// The warnings with each strike the bot stands in judged: whether the bot, walking from the
/// reaction time after it read the warning, reaches a place outside the shape before it falls.
pub fn judged(
  telegraphs telegraphs: Telegraphs,
  at at: Point,
  now_ms now_ms: Int,
  held held: Bool,
) -> Telegraphs {
  let around = places(telegraphs, at)
  let in_time = fn(warning: Warning, strike: Strike) {
    let from = int.max(now_ms, warning.read_ms + reaction_ms)
    !held
    && list.any(around, fn(one) {
      from + walk_ms(one.1) <= strike.at_ms
      && !covered(warning:, strike:, at: one.0)
    })
  }
  Telegraphs(
    ..telegraphs,
    warnings: dict.map_values(telegraphs.warnings, fn(_, warning) {
      case warning.pose {
        None -> warning
        Some(_) ->
          Warning(
            ..warning,
            judged: True,
            strikes: list.map(warning.strikes, fn(strike) {
              case strike.threatened, covered(warning:, strike:, at:) {
                None, True ->
                  Strike(..strike, threatened: Some(in_time(warning, strike)))
                _, _ -> strike
              }
            }),
          )
      }
    }),
  )
}

/// Where the bot walks to, none to stay: the place the fewest strikes still to come would hit,
/// of those a strike holds the bot's own place in, and none that would hit no fewer than
/// staying. Of places hit alike, one the bot strikes its target from comes first, then one
/// outside every idle creature's ring, then the nearest.
pub fn step(
  telegraphs telegraphs: Telegraphs,
  at at: Point,
  now_ms now_ms: Int,
  held held: Bool,
) -> Option(Point) {
  let strikes = open(telegraphs, now_ms:)
  let threatened =
    list.any(strikes, fn(one) {
      { one.0 }.read_ms + reaction_ms <= now_ms
      && covered(warning: one.0, strike: one.1, at:)
    })
  use <- bool.guard(when: held || !threatened, return: None)
  let here =
    list.map(strikes, fn(one) {
      #(one, covered(warning: one.0, strike: one.1, at:))
    })
  let stay = list.count(here, fn(one) { one.1 })
  let hits = fn(place: Point, metres: Float) {
    let arrives = now_ms + walk_ms(metres)
    // A strike that falls before the bot is there hits it where it is.
    list.count(here, fn(entry) {
      let #(#(warning, strike), hit_here) = entry
      case strike.at_ms >= arrives {
        True -> covered(warning:, strike:, at: place)
        False -> hit_here
      }
    })
  }
  places(telegraphs, at)
  |> list.fold(None, fn(best, one) {
    let #(place, metres) = one
    let rank = #(hits(place, metres), penalty(telegraphs.fight, place), metres)
    case best {
      None -> Some(#(rank, place))
      Some(#(held_rank, _)) ->
        case compare(rank, held_rank) {
          order.Lt -> Some(#(rank, place))
          order.Eq | order.Gt -> best
        }
    }
  })
  |> option.then(fn(best) {
    case best.0.0 < stay {
      True -> Some(best.1)
      False -> None
    }
  })
}

fn compare(left: #(Int, Int, Float), right: #(Int, Int, Float)) -> order.Order {
  int.compare(left.0, right.0)
  |> order.break_tie(int.compare(left.1, right.1))
  |> order.break_tie(float.compare(left.2, right.2))
}

/// 2 for a place the bot cannot strike its target from, and 1 more for one in an idle
/// creature's ring.
fn penalty(fight: Option(Fight), place: Point) -> Int {
  case fight {
    None -> 0
    Some(Fight(target:, reach_metres:, idle:, ring_metres:, ..)) -> {
      let metres = flat_distance(place, target)
      let out = case metres >=. reach_metres.0 && metres <=. reach_metres.1 {
        True -> 0
        False -> 2
      }
      let near = case
        list.any(idle, fn(unit) { flat_distance(place, unit) <=. ring_metres })
      {
        True -> 1
        False -> 0
      }
      out + near
    }
  }
}

/// Where the bot is after its next step from `from` toward `to`: as far as a player runs in the
/// time of one step, or none while less than that time has passed since its last.
pub fn paced(
  from from: Point,
  to to: Point,
  since_ms since_ms: Int,
) -> Option(Point) {
  use <- bool.guard(when: since_ms < reaction_ms, return: None)
  let most = run_speed *. int.to_float(reaction_ms) /. 1000.0
  let metres = flat_distance(from, to)
  case metres <=. most {
    True -> Some(to)
    False -> {
      let share = result.unwrap(float.divide(most, metres), 0.0)
      Some(#(
        from.0 +. { to.0 -. from.0 } *. share,
        from.1,
        from.2 +. { to.2 -. from.2 } *. share,
      ))
    }
  }
}

/// Whether a press that lands after `lands_ms` may start: not when a strike that holds the
/// bot can still be left now and no longer when the press has landed.
pub fn may_press(
  telegraphs telegraphs: Telegraphs,
  at at: Point,
  now_ms now_ms: Int,
  lands_ms lands_ms: Int,
  held held: Bool,
) -> Bool {
  use <- bool.guard(when: held, return: True)
  let around = places(telegraphs, at)
  !list.any(open(telegraphs, now_ms:), fn(one) {
    let #(warning, strike) = one
    covered(warning:, strike:, at:)
    && case
      list.find(around, fn(place) { !covered(warning:, strike:, at: place.0) })
    {
      Ok(#(_, metres)) -> {
        let last = strike.at_ms - walk_ms(metres)
        last >= now_ms && now_ms + lands_ms > last
      }
      Error(Nil) -> False
    }
  })
}
