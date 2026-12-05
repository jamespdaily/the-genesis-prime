//// The tally of a watched supervisor's restarts: the sampler sees a pid for the supervisor's name
//// (or none) at each tick, and a restart is seen each time the pid differs from the last pid seen.
//// The dashboard is a development tool, so the client has no say: the evidence is OTP's
//// `supervisor.erl` (:2262-2300: a supervisor keeps no public lifetime counter, only the restarts
//// inside its period, privately), so a change of the named process is the only public sign.

import genesis_prime/platform/health/tree.{Seen}
import gleam/list
import gleam/option.{type Option, None, Some}
import qcheck
import tools/owned_test

/// The tally after the sampler has looked once for each of `finds`, from the first look.
fn after(finds: List(Option(Int))) -> tree.Seen(Int) {
  list.fold(finds, tree.unseen(), tree.seen_after)
}

/// Source: `supervisor.erl:2262-2300` (the restart history is private and covers only the
/// period), so the tally is the sampler's own: a restart is a pid that differs from the last pid
/// seen. The rows are the issue's stated lower bound (two replacements between two looks count
/// once) and its stated reset (a restarted sampler starts from `unseen`).
pub fn a_supervisor_counts_a_restart_each_time_the_pid_found_for_its_name_differs_from_the_last_pid_seen_test() -> Nil {
  use <- owned_test.run(5000)
  assert tree.unseen() == Seen(last: None, restarts: 0)
    as "before its first look nothing is seen and nothing is counted"

  assert after([Some(1)]) == Seen(last: Some(1), restarts: 0)
    as "first sight stores the pid and counts no restart"
  assert after([Some(1), Some(1)]) == Seen(last: Some(1), restarts: 0)
    as "the same pid again is no restart"
  assert after([Some(1), Some(1), Some(1), Some(1)])
    == Seen(last: Some(1), restarts: 0)
    as "the same pid at every look is no restart"
  assert after([Some(1), Some(2)]) == Seen(last: Some(2), restarts: 1)
    as "a new pid is one restart"
  assert after([Some(1), Some(2), Some(3)]) == Seen(last: Some(3), restarts: 2)
    as "each new pid is one more"

  assert after([None]) == Seen(last: None, restarts: 0)
    as "no pid at the first look keeps nothing and counts nothing"
  assert after([Some(1), None]) == Seen(last: Some(1), restarts: 0)
    as "no pid found keeps the last pid and the tally"
  assert after([Some(1), Some(2), None]) == Seen(last: Some(2), restarts: 1)
    as "no pid found keeps the tally of a restart already seen"
  assert after([Some(1), None, None, None]) == Seen(last: Some(1), restarts: 0)
    as "several looks that find no pid change nothing"

  assert after([Some(1), None, Some(1)]) == Seen(last: Some(1), restarts: 0)
    as "the same pid after a gap is no restart"
  assert after([Some(1), None, Some(2)]) == Seen(last: Some(2), restarts: 1)
    as "a new pid after a gap is one restart"
  assert after([None, Some(1)]) == Seen(last: Some(1), restarts: 0)
    as "a supervisor first found after a gap is a first sight, not a restart"

  // Two replacements between two looks leave one pid change to see: the pids 2 and 3 were never
  // looked at, so the tally is a lower bound.
  assert after([Some(1), Some(4)]) == Seen(last: Some(4), restarts: 1)
    as "two replacements between two looks count once"

  // A restart of the sampler loses its state: the tally starts again from `unseen`, and the pid
  // it finds first is a first sight.
  let before = after([Some(1), Some(2), Some(3)])
  assert before.restarts == 2 as "control: the tally had risen to 2"
  assert tree.seen_after(tree.unseen(), Some(3))
    == Seen(last: Some(3), restarts: 0)
    as "a restarted sampler starts the tally again at the pid it finds"

  // The same rule for any run of looks: the tally is the number of times a pid found differs from
  // the pid found before it, the looks that found none skipped, and the pid kept is the last one
  // found.
  qcheck.given(
    qcheck.generic_list(
      qcheck.option_from(qcheck.bounded_int(from: 1, to: 4)),
      qcheck.bounded_int(from: 0, to: 30),
    ),
    fn(finds) {
      let found = list.filter_map(finds, option.to_result(_, Nil))
      let changes =
        list.zip(found, list.drop(found, 1))
        |> list.count(fn(pair) { pair.0 != pair.1 })
      let seen = after(finds)
      assert seen.restarts == changes
        as "the tally is the number of changes between the pids found"
      assert seen.last == option.from_result(list.last(found))
        as "the pid kept is the last one found"
    },
  )
}
