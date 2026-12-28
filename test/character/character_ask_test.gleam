//// The ask table's kind for a costed AMP reset (`character_ask` `ResettingAmps`): how it ends
//// when the store gives no answer, and when the answer is none the kind asked for. Expected
//// values come from these places.
//// - The ask table's own doc (its header table, the `TurningIn` rows): the reset writes the
////   player's place in its own transaction, as a turn-in does, so an ask that ends with no
////   answer is `Lost` (reason 8) and the connection's end saves nothing, as the store may still
////   be committing.
//// - An answer of another group, from the map or from another process is `NotAsked`, a bug of
////   the server.
//// - A store that ended before it answered is `EndedBeforeAnswer` (`platform/step/asking.gleam`),
////   the same no-answer as one that was not running.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character_ask.{
  Answered, Ended, EndedBeforeAnswer, Lost, Mapped, Misdirected, NoAnswerInTime,
  NotAsked, NotRunning, ResettingAmps, StoppedWaiting,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None}
import gleam/string
import tools/owned_test

pub fn a_lost_amp_reset_ask_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let kind = ResettingAmps(saved: limited_action_set.none(), frames: [], seq: 1)
  let lost = [
    #("the database away", Answered(answer: store.Unavailable), "unavailable"),
    #("the store not running", NotRunning, "not running"),
    #("the worker died", EndedBeforeAnswer, "ended before it answered"),
    #("the deadline", NoAnswerInTime, "no answer in time"),
  ]
  list.each(lost, fn(row) {
    let #(name, outcome, cause) = row
    let assert Ended(Lost(text:)) = character_ask.next(kind:, outcome:)
      as { name <> ": is lost" }
    assert string.contains(text, cause)
      as { name <> ": the line says what went wrong" }
    assert string.contains(text, "the AMP reset")
      as { name <> ": and which ask it was" }
  })
  let not_asked = [
    #(
      "an answer of the achievements",
      Answered(answer: store.ForAchievements(store.AchievementsNotHeld)),
    ),
    #(
      "an answer of the residence",
      Answered(answer: store.ForResidence(store.ResidenceNotHeld)),
    ),
    #("an answer of the map", Mapped(answer: map_message.Left)),
    #("an answer of another process", Misdirected),
  ]
  list.each(not_asked, fn(row) {
    let #(name, outcome) = row
    let assert Ended(NotAsked(text:)) = character_ask.next(kind:, outcome:)
      as { name <> ": is none the ask asked for" }
    assert string.contains(text, "an AMP reset")
      as { name <> ": and the line names the ask" }
  })
  assert character_ask.next(kind:, outcome: StoppedWaiting)
    == character_ask.Ended(character_ask.Stopped)
    as "a stop ends the wait"
  assert !character_ask.end_saves(kind:)
    as "the reset's transaction saves the place, so an end saves nothing"
  assert character_ask.saved_then(kind:) == None
    as "the answer is read by the reset's own rule, not as a save of the place"
}
