//// How the bot holds a Soldier holdout: what the server last told of each event, and at each
//// look which attacker it strikes and from where. The starter and the attackers come from the
//// server's `soldier_event` rows, since no client table names them.
////
//// ```
//// at the starter ─▶ running? ─ no ─▶ start ─▶ 0x67b in 10 s? ─ no ─▶ once more ─▶ reported
////                     └ yes ─▶ strike its attackers, within 40 m of the starter ◀┘
//// 0x67c 9 ─▶ done; any other result, or a death ─▶ one loss ─▶ start it again; 3 ─▶ reported
//// ```
////
//// - A start is the use of the starter's activate spell, or a talk with a starter that has
////   none (`quest_plan.Start`).
//// - An event runs from its 0x67b or 0x679 to its 0x67c (`opcode.0x67b.fields`,
////   `opcode.0x67c`). A move to another world ends what the bot knows of it.
//// - No message names an event's units, so an attacker is a unit of a creature the event's
////   rows bring.

import bots/bot_frames
import bots/fight_plan
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/soldier_event_end
import genesis_prime/data/message/soldier_event_next_wave
import genesis_prime/data/message/soldier_event_result.{
  type SoldierEventResult, FailDeath, Success,
}
import genesis_prime/data/message/soldier_event_status
import genesis_prime/data/table/id.{type PathSoldierEventId, PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{type Event}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_route
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/result

/// How often the bot asks a starter that answers nothing.
pub const most_uses = 2

/// How often the bot loses an event before it reports it.
pub const most_losses = 3

/// How long a start has to bring its 0x67b.
pub const answer_wait_ms = 10_000

/// How far from the starter the bot stays, well inside the 80 m the server drops a player at.
pub const hold_metres = 40.0

type Point =
  #(Float, Float, Float)

/// What the server last told of an event.
pub type Told {
  Running
  Won
  Lost(result: SoldierEventResult)
}

/// What the bot does next at an event.
pub type Next {
  /// The event is won.
  Done
  /// The bot's unit is dead: it comes back, and this start is lost.
  Revive(result: SoldierEventResult)
  /// This start is lost.
  Retry(result: SoldierEventResult)
  /// Strike the unit, which is at `unit`, from `from`.
  Strike(unit_id: Int, unit: Point, from: Point)
  /// No attacker is in reach of the place the bot holds.
  Wait
}

/// What the server last told of each event after these frames.
pub fn heard(
  told told: Dict(PathSoldierEventId, Told),
  frames frames: List(Frame),
) -> Dict(PathSoldierEventId, Told) {
  use told, frame <- list.fold(frames, told)
  let running = fn(told, event_id) {
    dict.insert(told, PathSoldierEventId(event_id), Running)
  }
  case frame.message_id {
    id if id == soldier_event_status.message_id ->
      bot_frames.decoded([frame], id, soldier_event_status.decode)
      |> list.fold(told, fn(told, status) { running(told, status.event_id) })
    id if id == soldier_event_next_wave.message_id ->
      bot_frames.decoded([frame], id, soldier_event_next_wave.decode)
      |> list.fold(told, fn(told, wave) { running(told, wave.event_id) })
    id if id == soldier_event_end.message_id ->
      bot_frames.decoded([frame], id, soldier_event_end.decode)
      |> list.fold(told, fn(told, end) {
        dict.insert(told, PathSoldierEventId(end.event_id), case end.result {
          Success -> Won
          result -> Lost(result:)
        })
      })
    id if id == enter_world.message_id -> dict.new()
    _ -> told
  }
}

/// The Creature2 ids the event's waves bring.
pub fn attackers(event event: Event) -> List(Int) {
  list.flat_map(event.waves, fn(wave) {
    list.map(wave.attackers, fn(attacker) { attacker.creature_id.value })
  })
  |> list.unique
}

/// What the bot does next, standing at `from`, with its unit `dead` or not: `units` are the
/// living attackers it holds, `starter` the place of the starter and `stand_metres` the
/// distance its strike is made from. A win stands though the bot's unit died with it.
pub fn next(
  told told: Result(Told, Nil),
  dead dead: Bool,
  units units: List(#(Int, Point)),
  starter starter: Point,
  from from: Point,
  stand_metres stand_metres: Float,
) -> Next {
  use <- bool.guard(when: told == Ok(Won), return: Done)
  let lost = case told {
    Ok(Lost(result:)) -> Ok(result)
    Ok(Running) | Ok(Won) | Error(Nil) -> Error(Nil)
  }
  use <- bool.lazy_guard(when: dead, return: fn() {
    Revive(result: result.unwrap(lost, FailDeath))
  })
  case lost {
    Ok(result) -> Retry(result:)
    Error(Nil) ->
      nearest_in_reach(units:, starter:, from:, stand_metres:)
      |> result.map(fn(unit) {
        Strike(
          unit_id: unit.0,
          unit: unit.1,
          from: stand_toward(unit: unit.1, starter:, stand_metres:),
        )
      })
      |> result.unwrap(Wait)
  }
}

/// The nearest to `from` of the units the bot can strike from within `hold_metres` of the
/// starter.
fn nearest_in_reach(
  units units: List(#(Int, Point)),
  starter starter: Point,
  from from: Point,
  stand_metres stand_metres: Float,
) -> Result(#(Int, Point), Nil) {
  list.filter(units, fn(unit) {
    creature_route.distance(unit.1, starter) <=. hold_metres +. stand_metres
  })
  |> list.sort(fn(left, right) {
    float.compare(
      creature_route.distance(from, left.1),
      creature_route.distance(from, right.1),
    )
  })
  |> list.first
}

/// Where the bot stands to strike an attacker, at its first stand and at each one after the
/// unit moved: `stand_metres` from it on the line to the starter, so that it does not walk
/// past the unit away from the starter. For a unit at the starter, where the walker stands at
/// any unit.
pub fn stand_toward(
  unit unit: Point,
  starter starter: Point,
  stand_metres stand_metres: Float,
) -> Point {
  let metres = creature_route.distance(unit, starter)
  use <- bool.lazy_guard(when: metres == 0.0, return: fn() {
    fight_plan.stand_place(unit:, stand_metres:)
  })
  let share = stand_metres /. metres
  #(
    unit.0 +. { starter.0 -. unit.0 } *. share,
    unit.1 +. { starter.1 -. unit.1 } *. share,
    unit.2 +. { starter.2 -. unit.2 } *. share,
  )
}
