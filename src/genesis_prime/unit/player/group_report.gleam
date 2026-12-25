//// When a player's unit gives its values to its group: after an input that changed them, and
//// once a second at most.
////
//// ```
//// an input ──▶ in a group and the values differ from the last report?
////                ├─ a second or more since it ──▶ report now
////                └─ sooner ──▶ one timer to the end of that second, then the values then
//// ```
////
//// A unit with no group reports nothing and keeps nothing, so a new group is reported at once.
//// The second is a guess the server makes: the client states no rate for 0x466 and 0x469.

import genesis_prime/platform/groups/groups_rule.{type MemberValues}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import gleam/bool
import gleam/option.{type Option, None, Some}

/// The unit's timer of this rule.
pub const timer = TimerId(25)

/// The least time between two reports.
const report_ms = 1000

/// The last report, none with no group, and whether the timer runs.
pub type State {
  State(last: Option(Report), waiting: Bool)
}

/// The values reported for the group `group_id` at the monotonic time `at_ms`.
pub type Report {
  Report(group_id: Int, values: MemberValues, at_ms: Int)
}

/// What the unit carries out for this rule.
pub type Effect {
  Reports(values: MemberValues)
  StartsTimer(after_ms: Int)
  CancelsTimer
}

pub fn new() -> State {
  State(last: None, waiting: False)
}

/// Whether the timer is this rule's.
pub fn owns(timer fired: TimerId) -> Bool {
  fired == timer
}

/// After an input: `values` is read only in a group, `group_id` 0 being none.
pub fn settled(
  state state: State,
  group_id group_id: Int,
  values values: fn() -> MemberValues,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.lazy_guard(when: group_id == 0, return: fn() {
    #(new(), cancelled(state:))
  })
  let values = values()
  case state.last {
    Some(last) if last.group_id == group_id && last.values == values -> #(
      state,
      [],
    )
    Some(last) if last.group_id == group_id && now_ms < last.at_ms + report_ms ->
      waiting_for(state:, left_ms: last.at_ms + report_ms - now_ms)
    Some(_) | None -> reported(state:, group_id:, values:, now_ms:)
  }
}

/// The values wait `left_ms` for the second's end, with one timer.
fn waiting_for(
  state state: State,
  left_ms left_ms: Int,
) -> #(State, List(Effect)) {
  case state.waiting {
    True -> #(state, [])
    False -> #(State(..state, waiting: True), [StartsTimer(left_ms)])
  }
}

/// The timer fired: the `settled` that follows reports what differs.
pub fn timer_fired(state state: State) -> State {
  State(..state, waiting: False)
}

fn reported(
  state state: State,
  group_id group_id: Int,
  values values: MemberValues,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let last = Some(Report(group_id:, values:, at_ms: now_ms))
  #(State(last:, waiting: False), [Reports(values), ..cancelled(state:)])
}

fn cancelled(state state: State) -> List(Effect) {
  case state.waiting {
    True -> [CancelsTimer]
    False -> []
  }
}
