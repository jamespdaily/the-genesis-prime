//// What a sitting bot says of the loot it takes (`--hunt` with `--loot`): five checks, each
//// PASS, FAIL or NOT SEEN, judged from what the bot sent and what the server told it.
////
//// ```
//// sent (take, vacuum) ─▶ sent ┐
//// heard (kill, notice, ───────┼▶ outcome ─▶ line
////        pickups, 0x08A5, bag) heard ┘
//// the connection's end ─▶ closed
//// ```

import bots/sitting_bot/hunt_checks.{type Outcome}
import bots/sitting_bot/loot

/// A check of the loot.
pub type Check {
  Notify
  Pickups
  Take
  Vacuum
  BagMessage
}

/// What the bot sent that a check judges.
pub type Sent {
  /// 0x014F naming the corpse and the loot id.
  Took(owner_unit_id: Int, loot_id: Int)
  /// 0x01AD, expected to take the drops of these loot ids in this order.
  Vacuumed(loot_ids: List(Int))
}

/// What the checks have read.
pub opaque type State {
  State(own_unit_id: Int)
}

/// The checks of the bot with this own unit id.
pub fn new(own_unit_id own_unit_id: Int) -> State {
  State(own_unit_id:)
}

/// The checks after the bot sent something at `at_ms` since the sitting began.
pub fn sent(state _state: State, sent _sent: Sent, at_ms _at_ms: Int) -> State {
  panic as "the loot checks read what the bot sent"
}

/// The checks after the server told something at `at_ms` since the sitting began.
pub fn heard(
  state _state: State,
  heard _heard: loot.Heard,
  at_ms _at_ms: Int,
) -> State {
  panic as "the loot checks read what the server told"
}

/// The checks after the server closed the connection, for this reason.
pub fn closed(state _state: State, reason _reason: String) -> State {
  panic as "the loot checks read the connection's end"
}

/// What the check says at `now_ms` since the sitting began.
pub fn outcome(
  state _state: State,
  check _check: Check,
  now_ms _now_ms: Int,
) -> Outcome {
  panic as "the loot checks judge"
}

/// The lines the sitting ends with: the five checks.
pub fn lines(state _state: State, now_ms _now_ms: Int) -> List(String) {
  panic as "the loot checks print their lines"
}
