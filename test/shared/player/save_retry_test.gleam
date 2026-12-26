//// Whether a place save that got no answer is asked again
//// (`genesis_prime/shared/player/save_retry`). Expected values come from these places.
//// - The step's design table: a saved or an unsaved-because-stored answer ends the save; the
////   store's five refusals are never asked again; no answer is asked again after the wait while
////   an end has more than the wait left, and a periodic save has asks left; a stop noted by the
////   shell is asked again for an end and not for a periodic save, whose stop saves it fresh.
//// - The wait (1000 ms) and the five asks of a periodic save are this project's marked guesses;
////   the end's budget is the time the connection has before it must stop.

import genesis_prime/shared/player/save_retry.{
  type Decision, type Outcome, type Why, Camp, End, GiveUp, Periodic, Retry,
}
import gleam/int
import gleam/list
import gleam/string
import qcheck
import tools/owned_test

type Expect {
  Again
  Over
  Gives
}

fn outcomes() -> List(Outcome) {
  [
    save_retry.Unavailable,
    save_retry.NotRunning,
    save_retry.EndedBeforeAnswer,
    save_retry.NoAnswerInTime,
    save_retry.StoppedWaiting,
    save_retry.Saved,
    save_retry.NothingSaved,
    save_retry.PlaceRefused,
    save_retry.QuestLogRefused,
    save_retry.ActionSetRefused,
    save_retry.HealthRefused,
    save_retry.ExperienceRefused,
  ]
}

fn refusals() -> List(Outcome) {
  [
    save_retry.PlaceRefused,
    save_retry.QuestLogRefused,
    save_retry.ActionSetRefused,
    save_retry.HealthRefused,
    save_retry.ExperienceRefused,
  ]
}

fn no_answers() -> List(Outcome) {
  [
    save_retry.Unavailable,
    save_retry.NotRunning,
    save_retry.EndedBeforeAnswer,
    save_retry.NoAnswerInTime,
  ]
}

fn matches(decision decision: Decision, expect expect: Expect) -> Bool {
  case decision, expect {
    Retry(after_ms: 1000), Again -> True
    save_retry.Done, Over -> True
    GiveUp(reason:), Gives -> reason != ""
    Retry(..), _ | save_retry.Done, _ | GiveUp(..), _ -> False
  }
}

fn row(
  why why: Why,
  outcome outcome: Outcome,
  time_left_ms time_left_ms: Int,
  tries tries: Int,
  expect expect: Expect,
) -> Nil {
  let decision = save_retry.decide(why:, outcome:, time_left_ms:, tries:)
  assert matches(decision:, expect:)
    as {
      string.inspect(why)
      <> " "
      <> string.inspect(outcome)
      <> " with "
      <> int.to_string(time_left_ms)
      <> " ms left after "
      <> int.to_string(tries)
      <> " asks decided "
      <> string.inspect(decision)
      <> ", not "
      <> string.inspect(expect)
    }
}

pub fn save_retry_decide_table_test() -> Nil {
  use <- owned_test.run(10_000)
  // The time left an end has: plenty, just over the wait, exactly the wait, below it, none.
  let end_times = [
    #(5000, Again),
    #(1001, Again),
    #(1000, Gives),
    #(999, Gives),
    #(0, Gives),
  ]
  // The asks of a periodic request so far: the first, the fourth, the fifth, past it.
  let periodic_tries = [#(1, Again), #(4, Again), #(5, Gives), #(6, Gives)]
  let times = [5000, 1000, 0]
  let tries_of_end = [1, 5]

  // A save that landed, or that found a number as high stored, is over for every kind, whatever
  // is left.
  list.each([End, Periodic, Camp], fn(why) {
    list.each([save_retry.Saved, save_retry.NothingSaved], fn(outcome) {
      list.each(times, fn(time_left_ms) {
        list.each([1, 5], fn(tries) {
          row(why:, outcome:, time_left_ms:, tries:, expect: Over)
        })
      })
    })
  })

  // The store's refusals are given up at once for every kind, with time and asks left.
  list.each([End, Periodic, Camp], fn(why) {
    list.each(refusals(), fn(outcome) {
      list.each(times, fn(time_left_ms) {
        list.each([1, 5], fn(tries) {
          row(why:, outcome:, time_left_ms:, tries:, expect: Gives)
        })
      })
    })
  })

  // An end with no answer: asked again while more than the wait is left, whatever the asks.
  list.each(no_answers(), fn(outcome) {
    list.each(end_times, fn(time) {
      let #(time_left_ms, expect) = time
      list.each(tries_of_end, fn(tries) {
        row(why: End, outcome:, time_left_ms:, tries:, expect:)
      })
    })
  })

  // A periodic save and a camp's with no answer: asked again until the fifth ask, whatever
  // the time left.
  list.each([Periodic, Camp], fn(why) {
    list.each(no_answers(), fn(outcome) {
      list.each(periodic_tries, fn(attempt) {
        let #(tries, expect) = attempt
        list.each(times, fn(time_left_ms) {
          row(why:, outcome:, time_left_ms:, tries:, expect:)
        })
      })
    })
  })

  // A stop the shell had noted: an end asks again while time is left; a periodic save is over,
  // because the stop that follows saves fresh, and a camp's is over too: its character stops
  // waiting before the rule is asked.
  list.each(end_times, fn(time) {
    let #(time_left_ms, expect) = time
    list.each(tries_of_end, fn(tries) {
      row(
        why: End,
        outcome: save_retry.StoppedWaiting,
        time_left_ms:,
        tries:,
        expect:,
      )
    })
  })
  list.each([Periodic, Camp], fn(why) {
    list.each(times, fn(time_left_ms) {
      list.each([1, 5], fn(tries) {
        row(
          why:,
          outcome: save_retry.StoppedWaiting,
          time_left_ms:,
          tries:,
          expect: Over,
        )
      })
    })
  })

  // A give-up names the outcome, so two outcomes never give the same reason.
  let reasons =
    list.map(outcomes(), fn(outcome) {
      case save_retry.decide(why: End, outcome:, time_left_ms: 0, tries: 1) {
        GiveUp(reason:) -> reason
        Retry(..) | save_retry.Done -> ""
      }
    })
  let named = list.filter(reasons, fn(reason) { reason != "" })
  assert list.length(list.unique(named)) == list.length(named)
    as "each outcome that is given up names itself in the reason"
}

fn is_given_up(decision decision: Decision) -> Bool {
  case decision {
    GiveUp(..) -> True
    Retry(..) | save_retry.Done -> False
  }
}

fn outcome_at(index index: Int) -> Outcome {
  let all = outcomes()
  case list.drop(all, index) {
    [outcome, ..] -> outcome
    [] -> save_retry.Saved
  }
}

pub fn a_save_retry_wait_never_passes_the_time_left_and_a_saved_or_refused_answer_is_never_retried_test() -> Nil {
  use <- owned_test.run(10_000)
  qcheck.given(
    qcheck.tuple4(
      qcheck.bounded_int(from: 0, to: 2),
      qcheck.bounded_int(from: 0, to: 11),
      qcheck.bounded_int(from: -1000, to: 100_000),
      qcheck.bounded_int(from: 0, to: 12),
    ),
    fn(draw) {
      let #(which, index, time_left_ms, tries) = draw
      let why = case which {
        0 -> End
        1 -> Periodic
        _ -> Camp
      }
      let outcome = outcome_at(index:)
      let decision = save_retry.decide(why:, outcome:, time_left_ms:, tries:)
      assert list.contains(refusals(), outcome) == is_given_up(decision)
        || !list.contains(refusals(), outcome)
        as "a refused answer is given up"
      assert !list.contains(
          [save_retry.Saved, save_retry.NothingSaved],
          outcome,
        )
        || decision == save_retry.Done
        as "a saved answer ends the save"
      assert why != End
        || !list.contains(no_answers(), outcome)
        || time_left_ms <= save_retry.retry_wait_ms
        || decision == Retry(after_ms: save_retry.retry_wait_ms)
        as "an end with more than the wait left asks again"
      assert why != Camp
        || !list.contains(no_answers(), outcome)
        || tries >= save_retry.periodic_tries
        || decision == Retry(after_ms: save_retry.retry_wait_ms)
        as "a camp's save with asks left is asked again"
      case decision {
        Retry(after_ms:) -> {
          assert after_ms > 0 as "a wait is a wait"
          assert !list.contains(
            [save_retry.Saved, save_retry.NothingSaved],
            outcome,
          )
            as "a saved answer is never retried"
          assert !list.contains(refusals(), outcome)
            as "a refused answer is never retried"
          case why {
            End -> {
              assert after_ms < time_left_ms
                as "an end's wait never reaches the end of its time"
            }
            Periodic | Camp -> {
              assert tries < save_retry.periodic_tries
                as "a periodic save or a camp's is asked at most its tries"
            }
          }
        }
        GiveUp(reason:) -> {
          assert reason != "" as "a give-up has its reason"
        }
        save_retry.Done -> Nil
      }
    },
  )
}
