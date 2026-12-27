//// Whether a save of the player's place that got no answer is asked again, and when. A pure
//// rule: the connection's character gives the outcome of an ask and the time left, and carries
//// out what comes back (genesis_prime/character/character_rule `retried`, `retry_due`).
////
//// The same request is asked again, with the same `session_epoch` and `save_sequence`: the
//// save's SQL writes only when the stored sequence is below the request's, so a request that
//// committed answers `NothingSaved` the second time and one that did not commits now. A save of
//// any other kind takes a higher number and supersedes the request waiting to be asked again.
//// One value is not the first request's: the wear of the items is the character's of the moment
//// it asks again, so a repair paid in the wait is not undone.
////
//// ```
//// answer of the ask ─▶ outcome ─▶ decide(why, outcome, time_left_ms, tries)
////   Retry(after_ms) ─▶ the character keeps `retry`, the connection starts `save_retry_timer`
////                      the timer fires ─▶ `SaveRetry` ─▶ the same request is asked again
////   Done            ─▶ the save is over (a note when nothing was saved)
////   GiveUp(reason)  ─▶ a warning naming the outcome; an end writes its notice and stops, a
////                      camp goes on to leave, a periodic save goes on and the next save
////                      timer's tick stands
//// ```
////
//// | Outcome | End | Periodic and Camp |
//// |---|---|---|
//// | `Saved`, `NothingSaved` | `Done` | `Done` |
//// | the five refusals | `GiveUp`, never asked again | `GiveUp` |
//// | `Unavailable`, `NotRunning`, `EndedBeforeAnswer`, `NoAnswerInTime` | `Retry` while more than `retry_wait_ms` is left | `Retry` while `tries` is below `periodic_tries` |
//// | `StoppedWaiting` | `Retry` while more than `retry_wait_ms` is left | `Done`: the stop follows and saves fresh; a camp's ends the connection with no other save |
////
//// While a camp's save waits the player is held in the stay: the client's frames wait, and only
//// an end drops the save. A quest the server owes can still be turned in then, which saves the
//// place and the wear with a higher number: the camp's repeat answers `NothingSaved` and the
//// camp goes on.
////
//// A passed deadline: an end's budget spent (in an ask or in the wait) is a `GiveUp`, and an
//// end's retry timer that fires with no time left asks nothing. A dead process: the connection's
//// crash saves nothing and nothing restarts it; what changed since the last landed save is lost,
//// at most one save period plus the retry window.

/// What the save is for: an end of the connection (`after_save.Leaving`), the periodic save
/// (`after_save.Playing`) or a camp's (`after_save.Camped`). An end the unit's own last message
/// brings gets its budget when its save is asked (`connection/character` `begun_by_its_save`). A
/// rejoin's save is not retried: the place goes into the new stay, whose periodic save writes
/// it.
pub type Why {
  End
  Periodic
  Camp
}

/// What an ask of the place save came back with.
pub type Outcome {
  /// The store connection or its pool was unavailable.
  Unavailable
  /// The store's process was not running.
  NotRunning
  /// The process that was asked ended before it answered.
  EndedBeforeAnswer
  /// The ask's deadline passed with no answer.
  NoAnswerInTime
  /// The shell had noted the server's stop and made no store call.
  StoppedWaiting
  /// The place was written.
  Saved
  /// Nothing was written: a save of this number or a newer one is stored, the epoch moved or
  /// the row is gone.
  NothingSaved
  /// The store refused the place.
  PlaceRefused
  /// The store refused the quest log.
  QuestLogRefused
  /// The store refused the action set.
  ActionSetRefused
  /// The store refused the health.
  HealthRefused
  /// The store refused the experience.
  ExperienceRefused
}

/// What the rule decides.
pub type Decision {
  /// Ask the same request again after `after_ms` milliseconds.
  Retry(after_ms: Int)
  /// The save is over, saved or not.
  Done
  /// The save is given up, for `reason`, which names the outcome.
  GiveUp(reason: String)
}

/// A guess: the wait before a save is asked again, in milliseconds.
pub const retry_wait_ms = 1000

/// A guess: the asks of a periodic or a camp's request in all, the first included.
pub const periodic_tries = 5

/// Whether a save of `why` that got `outcome` is asked again: `time_left_ms` is what an end has
/// before its budget is spent, `tries` the asks of this request so far, the one just answered
/// included.
pub fn decide(
  why why: Why,
  outcome outcome: Outcome,
  time_left_ms time_left_ms: Int,
  tries tries: Int,
) -> Decision {
  case outcome {
    Saved | NothingSaved -> Done
    PlaceRefused
    | QuestLogRefused
    | ActionSetRefused
    | HealthRefused
    | ExperienceRefused -> GiveUp(reason: reason(outcome:))
    Unavailable | NotRunning | EndedBeforeAnswer | NoAnswerInTime ->
      asked_again(why:, time_left_ms:, tries:, outcome:)
    StoppedWaiting ->
      case why {
        Periodic | Camp -> Done
        End -> asked_again(why:, time_left_ms:, tries:, outcome:)
      }
  }
}

fn asked_again(
  why why: Why,
  time_left_ms time_left_ms: Int,
  tries tries: Int,
  outcome outcome: Outcome,
) -> Decision {
  let more = case why {
    End -> time_left_ms > retry_wait_ms
    Periodic | Camp -> tries < periodic_tries
  }
  case more {
    True -> Retry(after_ms: retry_wait_ms)
    False -> GiveUp(reason: reason(outcome:))
  }
}

/// What a warning says of an outcome that left the place unsaved.
pub fn reason(outcome outcome: Outcome) -> String {
  case outcome {
    Saved -> "the place was written"
    NothingSaved -> "the store held a save of this number or a newer one"
    PlaceRefused -> "the store refused the place"
    QuestLogRefused -> "the store refused the quest log"
    ActionSetRefused -> "the store refused the action set"
    HealthRefused -> "the store refused the health"
    ExperienceRefused -> "the store refused the experience"
    Unavailable -> "the store is unavailable"
    NotRunning -> "the store was not running"
    EndedBeforeAnswer -> "the store ended before it answered"
    NoAnswerInTime -> "the store gave no answer in time"
    StoppedWaiting -> "the server's stop was noted before the ask"
  }
}
