//// When a player's unit gives its values to its group: after an input that changed them, and
//// once a second at most.
////
//// ```
//// an input ──▶ in a group and the values differ from the last report?
////                ├─ a second or more since it ──▶ report now
////                └─ sooner ──▶ one timer to the end of that second, then the values then
//// an input while that timer runs ──▶ nothing is read
//// ```
////
//// A unit with no group reports nothing and keeps nothing, so a new group is reported at once.
//// The second is a guess the server makes: the client states no rate for 0x466 and 0x469.

import genesis_prime/platform/groups/groups_rule.{type MemberValues}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import gleam/bool

/// The unit's timer of this rule.
pub const timer = TimerId(25)

/// The least time between two reports.
const report_ms = 1000

/// The last report, the values given for the group `group_id` at the monotonic time `at_ms`,
/// and whether the timer runs; with no group there is none.
pub type State {
  NothingReported
  LastReport(group_id: Int, values: MemberValues, at_ms: Int, waiting: Bool)
}

/// What the unit carries out for this rule.
pub type Effect {
  Reports(values: MemberValues)
  StartsTimer(after_ms: Int)
  CancelsTimer
}

pub fn new() -> State {
  NothingReported
}

/// Whether the timer is this rule's.
pub fn owns(timer fired: TimerId) -> Bool {
  fired == timer
}

/// After an input: `values` is read only in a group, `group_id` 0 being none, and only when
/// no timer is waiting out the second.
pub fn settled(
  state state: State,
  group_id group_id: Int,
  values values: fn() -> MemberValues,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.lazy_guard(when: group_id == 0, return: fn() {
    #(new(), cancelled(state:))
  })
  case state {
    // The timer's input reads the values when the wait ends.
    LastReport(group_id: last_group, at_ms:, waiting: True, ..)
      if last_group == group_id && now_ms < at_ms + report_ms
    -> #(state, [])
    LastReport(..) | NothingReported ->
      compared(state:, group_id:, values: values(), now_ms:)
  }
}

/// The values against the last report: the same ones are not news, and new ones wait for the
/// end of its second.
fn compared(
  state state: State,
  group_id group_id: Int,
  values values: MemberValues,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case state {
    LastReport(group_id: last_group, values: last_values, ..)
      if last_group == group_id && last_values == values
    -> #(state, [])
    LastReport(group_id: last_group, at_ms:, ..)
      if last_group == group_id && now_ms < at_ms + report_ms
    -> #(LastReport(..state, waiting: True), [
      StartsTimer(at_ms + report_ms - now_ms),
    ])
    LastReport(..) | NothingReported -> {
      let last = LastReport(group_id:, values:, at_ms: now_ms, waiting: False)
      #(last, [Reports(values), ..cancelled(state:)])
    }
  }
}

/// The timer fired: the `settled` that follows reports what differs.
pub fn timer_fired(state state: State) -> State {
  case state {
    LastReport(..) -> LastReport(..state, waiting: False)
    NothingReported -> state
  }
}

fn cancelled(state state: State) -> List(Effect) {
  case state {
    LastReport(waiting: True, ..) -> [CancelsTimer]
    LastReport(..) | NothingReported -> []
  }
}
