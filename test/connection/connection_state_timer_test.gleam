//// The connection's timers for the character's deadlines (`genesis_prime/connection/state`):
//// each kind of deadline the character moves has its own timer, and a fired timer gives its
//// deadline back. The numbers are the connection's own (`state.quest_deadline_timer`, `state.item_expiry_timer`
//// `state.loot_holder_timer`, `state.challenge_timer`, `state.pvp_flag_timer` and
//// `state.rental_timer`).

import genesis_prime/character/character_out.{
  OfChallenge, OfItems, OfLoot, OfPvpFlag, OfQuests, OfRentals,
}
import genesis_prime/character/friendship/friend_invite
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
    #(OfPvpFlag, 33),
    #(OfRentals, 34),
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
  assert list.unique(timers) == timers as "the timers are distinct"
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

/// The friend invites' numbers: each held invite has a timer of its own above the cast timers'
/// numbers and below the report deadlines' base, and the invites' watches start above the
/// whispers' watch numbers (`character/chat/chat`, which counts from 100).
pub fn connection_state_invite_timer_range_test() -> Nil {
  use <- owned_test.run(5000)
  let base = 1_000_000_000
  let TimerId(report_base) = connection_state.report_deadline_timer(request: 0)
  assert friend_invite.id_bound == base
    as "an invite id stays below the base, so its timer is below the report deadlines'"
  list.each([1, 2, 99, 1000, friend_invite.id_bound - 1], fn(invite) {
    let timer = connection_state.invite_timer(invite:)
    assert timer == TimerId(base + invite)
      as "the timer is the base plus the invite id"
    assert connection_state.invite_timer_of(timer:) == Ok(invite)
      as "a fired invite timer gives its invite back"
    let TimerId(number) = timer
    assert number < report_base
      as "every invite timer is below the report deadlines' base"
    assert connection_state.deadline_of(timer:) == Error(Nil)
      as "an invite timer is no deadline of the character"
  })
  list.each(
    [
      TimerId(base - 1),
      TimerId(11),
      connection_state.save_timer,
      connection_state.report_deadline_timer(request: 0),
      connection_state.report_deadline_timer(request: 3),
    ],
    fn(timer) {
      assert connection_state.invite_timer_of(timer:) == Error(Nil)
        as "a timer below the base, a character deadline or a report deadline is no invite timer"
    },
  )
  assert friend_invite.first_watch > 100
    as "the first invite watch is above a whisper's, which starts at 100"
}
