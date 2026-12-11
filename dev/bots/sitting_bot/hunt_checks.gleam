//// What a sitting bot says of its hunt (`--hunt`, `--weapons-of`): five checks, each PASS,
//// FAIL or NOT SEEN, judged from what the bot sent and what the server told it.
////
//// ```
//// sent (target, press) ─▶ sent ┐
//// heard (casts, deaths, ───────┼▶ outcome ─▶ line
////        weapons, shown) heard ┘
//// the hunt's end, the connection's end ─▶ ended, closed
//// ```

import bots/sitting_bot/cast_checks.{type Verdict, NotSeen}
import bots/sitting_bot/hunt
import gleam/option.{type Option}

/// A check of the hunt.
pub type Check {
  Target
  Weapons
  AutoAttack
  Stop
  Kill
}

/// What a check says: a verdict and the reason a person reads.
pub type Outcome {
  Outcome(verdict: Verdict, reason: String)
}

/// What the bot sent that a check judges.
pub type Sent {
  /// 0x0185 naming the unit.
  Targeted(unit_id: Int)
  /// 0x00E3.
  Pressed
}

/// What the server told that a check judges.
pub type Heard {
  /// 0x07FF: a unit starts a cast at a target.
  CastStart(caster_unit_id: Int, target_unit_id: Int)
  /// 0x07FC: a press was refused with this result.
  CastRefused(result: Int)
  /// 0x088C dead, or 0x0937 with health 0.
  Died(unit_id: Int)
  /// 0x0938 of stat 15 for a unit other than the bot's own.
  WeaponsOf(unit_id: Int, sheathed: Int)
  /// 0x0262: a player is shown.
  Shown(unit_id: Int, name: String)
}

/// What the checks have read.
pub opaque type State {
  State(own_unit_id: Int, creature_id: Option(Int), watching: Option(String))
}

/// The checks of a bot with this own unit id that hunts the creature (when it does) and
/// watches the player named (when it does).
pub fn new(
  own_unit_id own_unit_id: Int,
  creature_id creature_id: Option(Int),
  watching watching: Option(String),
) -> State {
  State(own_unit_id:, creature_id:, watching:)
}

/// The checks after the bot sent something at `at_ms` since the sitting began.
pub fn sent(state state: State, sent _sent: Sent, at_ms _at_ms: Int) -> State {
  state
}

/// The checks after the server told something at `at_ms` since the sitting began.
pub fn heard(
  state state: State,
  heard _heard: Heard,
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The checks after the hunt ended.
pub fn ended(
  state state: State,
  ending _ending: hunt.Ending,
  at_ms _at_ms: Int,
) -> State {
  state
}

/// The checks after the server closed the connection, for this reason.
pub fn closed(state state: State, reason _reason: String) -> State {
  state
}

/// What the check says at `now_ms` since the sitting began.
pub fn outcome(
  state _state: State,
  check _check: Check,
  now_ms _now_ms: Int,
) -> Outcome {
  Outcome(verdict: NotSeen, reason: "not judged")
}

/// The lines the sitting ends with: the five checks for a bot that hunts, the weapons check
/// alone for one that only watches.
pub fn lines(state _state: State, now_ms _now_ms: Int) -> List(String) {
  []
}
