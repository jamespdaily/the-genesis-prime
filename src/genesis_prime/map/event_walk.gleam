//// The walk a dungeon's event has one creature make: the ways the content load made of the
//// client's splines (`genesis_prime/root/content/event_walks`), with the pauses and the
//// ambushes between them. A pure rule: a time and who stands where in, the path the creature
//// is on out.
////
//// ```
//// a way ─▶ arrived ─▶ the next leg
//// a pause ─▶ its time passed ─▶ the next leg
//// an ambush ─▶ its creatures dead, or its time passed ─▶ the next leg
////
//// a walker that keeps with the group, on a way:
////   nobody living within 45 units ─▶ it stands ─▶ one is close again ─▶ the rest of the way
//// ```
////
//// A walker goes at its creature's own run speed (`spawn.Way`). "Close" as 45 units and an
//// ambush's time are bezgelor's.
//// That a walker with nobody close stops and goes on from there is this project's guess.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/dungeon_event.{
  type Company, type Mark, Alone, AtEnd, AtPause, WithTheGroup,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path.{
  type Path, Routed, Running, Standing, Timed,
}
import genesis_prime/shared/creature/spawn.{type WalkLeg, Along, Ambush, Pause}
import gleam/list
import gleam/option.{type Option, None, Some}

/// How near one of the living keeps a walker going, in units (bezgelor).
const company_units = 45.0

/// A walk under way.
pub opaque type State {
  State(
    company: Company,
    /// Units a second.
    speed: Float,
    /// The legs done.
    done: List(WalkLeg),
    /// The leg under way and those after it.
    ahead: List(WalkLeg),
    /// What it does on the leg under way.
    doing: Doing,
    /// Where it stands when it is not on the move.
    at: Place,
  )
}

type Doing {
  Walking(path: Path)
  /// Nobody is close: the rest of the way, to be run from the time one is.
  Waiting(from: Place, via: List(Place), to: Place)
  /// A pause or an ambush, until its time.
  Held(until_ms: Int)
  Over
}

/// The walk of `way`, started at `now_ms`; `Error` for one whose legs do not begin with a way.
pub fn start(
  company company: Company,
  way way: spawn.Way,
  now_ms now_ms: Int,
) -> Result(State, Nil) {
  let spawn.Way(run_speed: speed, legs:) = way
  case legs {
    [Along(points: [from, ..]), ..] ->
      Ok(enter(
        State(company:, speed:, done: [], ahead: legs, doing: Over, at: from),
        now_ms,
      ))
    _ -> Error(Nil)
  }
}

/// The state once the first leg ahead has begun at `now_ms`.
fn enter(state: State, now_ms: Int) -> State {
  case state.ahead {
    [] -> State(..state, doing: Over)
    [Along(points: [from, ..more]), ..] -> {
      let #(via, to) = case list.reverse(more) {
        [] -> #([], from)
        [to, ..before] -> #(list.reverse(before), to)
      }
      case
        creature_path.through(from:, via:, to:, speed: state.speed, now_ms:)
      {
        Ok(Running(..) as path) -> State(..state, doing: Walking(path))
        // A way of no length is over as it begins.
        Ok(Standing(..)) | Ok(Timed(..)) | Ok(Routed(..)) ->
          finish(State(..state, at: to), now_ms)
        Error(creature_path.TooManyPoints(..)) ->
          panic as "the content load refuses a way of more points than one message holds"
      }
    }
    [Along(points: []), ..] -> finish(state, now_ms)
    [Pause(ms:), ..] -> State(..state, doing: Held(now_ms + ms))
    [Ambush(at_most_ms:, ..), ..] ->
      State(..state, doing: Held(now_ms + at_most_ms))
  }
}

/// The state once the leg under way is done at `now_ms`.
fn finish(state: State, now_ms: Int) -> State {
  case state.ahead {
    [] -> State(..state, doing: Over)
    [leg, ..ahead] ->
      enter(State(..state, done: [leg, ..state.done], ahead:), now_ms)
  }
}

/// The path the creature is on: a way while it moves, else where it stands.
pub fn path(state state: State) -> Path {
  case state.doing {
    Walking(path:) -> path
    Waiting(from:, ..) -> Standing(at: from)
    Held(..) | Over -> Standing(at: state.at)
  }
}

/// When the walk next changes by itself, `None` while it waits for company or is over.
pub fn next_change(state state: State) -> Option(Int) {
  case state.doing {
    Walking(path:) -> Some(creature_path.arrives_ms(path:, now_ms: 0))
    Held(until_ms:) -> Some(until_ms)
    Waiting(..) | Over -> None
  }
}

/// The state once the change due by `at_ms` is made: a way arrived, or a pause or an ambush
/// over. A walk with none due is unchanged.
pub fn changed(state state: State, at_ms at_ms: Int) -> State {
  case next_change(state) {
    Some(due_ms) if due_ms <= at_ms ->
      case state.doing {
        Walking(path:) ->
          finish(State(..state, at: creature_path.end(path:)), at_ms)
        Waiting(..) | Held(..) | Over -> finish(state, at_ms)
      }
    Some(_) | None -> state
  }
}

/// The state once an ambush whose creatures `dead` holds as all dead is over.
pub fn cleared(
  state state: State,
  dead dead: fn(List(Creature2Id)) -> Bool,
  now_ms now_ms: Int,
) -> State {
  case state.ahead {
    [Ambush(creatures:, ..), ..] ->
      case dead(creatures) {
        True -> finish(state, now_ms)
        False -> state
      }
    [Pause(..), ..] | [Along(..), ..] | [] -> state
  }
}

/// The state at `now_ms` with the living players at `living`: a walker that keeps with the
/// group stands while none is close and goes on from there once one is.
pub fn accompanied(
  state state: State,
  living living: List(Place),
  now_ms now_ms: Int,
) -> State {
  let close = fn(here) {
    list.any(living, fn(one) {
      creature_path.distance(from: here, to: one) <=. company_units
    })
  }
  case state.company, state.doing {
    Alone, _ -> state
    WithTheGroup, Walking(path:) ->
      case creature_path.rest_of(path:, now_ms:) {
        Running(from:, via:, to:, ..) ->
          case close(from) {
            True -> state
            False -> State(..state, doing: Waiting(from:, via:, to:))
          }
        Standing(..) | Timed(..) | Routed(..) -> state
      }
    WithTheGroup, Waiting(from:, via:, to:) ->
      case close(from) {
        True ->
          State(
            ..state,
            doing: Walking(Running(
              from:,
              via:,
              to:,
              started_ms: now_ms,
              speed: state.speed,
            )),
          )
        False -> state
      }
    WithTheGroup, Held(..) | WithTheGroup, Over -> state
  }
}

/// Whether where the living stand can change the walk now.
pub fn wants_company(state state: State) -> Bool {
  case state.company, state.doing {
    WithTheGroup, Walking(..) | WithTheGroup, Waiting(..) -> True
    WithTheGroup, Held(..) | WithTheGroup, Over | Alone, _ -> False
  }
}

/// Whether the walk has come to the mark: past its pause, or at its end.
pub fn reached(state state: State, mark mark: Mark) -> Bool {
  case mark {
    AtPause ->
      list.any(state.done, fn(leg) {
        case leg {
          Pause(..) -> True
          Along(..) | Ambush(..) -> False
        }
      })
    AtEnd -> state.doing == Over
  }
}

/// Whether the walker has come to the ambush of these creatures.
pub fn ambushed(
  state state: State,
  creatures creatures: List(Creature2Id),
) -> Bool {
  // An ambush at the head of the legs ahead is under way: it holds the walker there.
  list.any(list.append(list.take(state.ahead, 1), state.done), fn(leg) {
    case leg {
      Ambush(creatures: held, ..) -> held == creatures
      Along(..) | Pause(..) -> False
    }
  })
}
