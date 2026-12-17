//// The connection's timers for the character's deadlines (`genesis_prime/connection/state`):
//// each kind of deadline the character moves has its own timer, and a fired timer gives its
//// deadline back. The numbers are the connection's own (`state.quest_deadline_timer`, `state.item_expiry_timer`
//// `state.loot_holder_timer` and `state.challenge_timer`).

import genesis_prime/character/character_rule.{
  OfChallenge, OfItems, OfLoot, OfQuests,
}
import genesis_prime/connection/state as connection_state
import genesis_prime/platform/step/step.{CancelTimer, OwnEffect, TimerId}
import gleam/list
import tools/owned_test

pub fn each_deadline_has_its_own_timer_and_a_fired_timer_gives_its_deadline_back_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(OfQuests, 11),
    #(OfItems, 13),
    #(OfLoot, 17),
    #(OfChallenge, 21),
  ]
  list.each(rows, fn(row) {
    let #(deadline, number) = row
    assert connection_state.timer_of(deadline:) == TimerId(number)
      as "the deadline's timer is its own number"
    assert connection_state.deadline_of(timer: TimerId(number)) == Ok(deadline)
      as "the fired timer gives its deadline back"
    assert list.contains(
      connection_state.stay_timers_cancelled(),
      OwnEffect(CancelTimer(timer: TimerId(number))),
    )
      as "the stay's timers hold the deadline's timer"
  })
  let timers =
    list.map(rows, fn(row) { connection_state.timer_of(deadline: row.0) })
  assert list.unique(timers) == timers as "the four timers are distinct"
  // Not a deadline: the save timer, the quest reset timer and a report deadline.
  list.each(
    [
      connection_state.save_timer,
      connection_state.quest_reset_timer,
      connection_state.report_deadline_timer(request: 3),
    ],
    fn(timer) {
      assert connection_state.deadline_of(timer:) == Error(Nil)
        as "a timer that is no deadline of the character gives none"
    },
  )
}
