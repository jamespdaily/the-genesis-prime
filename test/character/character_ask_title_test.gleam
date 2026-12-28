//// The ask table's kind for a granted title (`character_ask` `SavingTitle`): how it ends when the
//// store gives no answer, when the answer is none the kind asked for, and how each of the four
//// answers of the titles is read. Expected values come from these places.
//// - The ask table's own doc (its header table, the `SavingAchievements` rows): an ask that ends
////   with no answer is `Lost` (reason 8), since the write may have committed and a grant is not
////   asked again; an answer of another group, from the map or from another process is `NotAsked`,
////   a bug of the server; the end saves the player's place while the ask is out, as it does for
////   any ask of a player in the world, and the ask is no save of the place.
//// - A store that ended before it answered is `EndedBeforeAnswer` (`platform/step/asking.gleam`),
////   the same no-answer as one that was not running.

import genesis_prime/character/character_ask.{
  Answered, ByDevCommand, Ended, EndedBeforeAnswer, ForTitle, Lost, Mapped,
  Misdirected, NoAnswerInTime, NotAsked, NotRunning, ReadSavingTitle, ReadStore,
  SavingTitle, StoppedWaiting,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None}
import gleam/string
import tools/owned_test

pub fn a_title_save_without_an_answer_is_lost_and_a_wrong_answer_is_not_asked_test() -> Nil {
  use <- owned_test.run(10_000)
  let kind =
    SavingTitle(title_id: 7, received_unix_seconds: 100, source: ByDevCommand)
  // No answer: the write may have committed, so the connection ends with reason 8 and the next
  // entry loads what the table holds.
  let lost = [
    #(
      "the store unavailable",
      Answered(answer: store.Unavailable),
      "unavailable",
    ),
    #("the store not running", NotRunning, "not running"),
    #(
      "the store ended before it answered",
      EndedBeforeAnswer,
      "ended before it answered",
    ),
    #("no answer in time", NoAnswerInTime, "no answer in time"),
  ]
  list.each(lost, fn(row) {
    let #(name, outcome, cause) = row
    let assert Ended(Lost(text:)) = character_ask.next(kind:, outcome:)
      as { name <> ": is lost" }
    assert string.contains(text, cause)
      as { name <> ": the line says what went wrong" }
    assert string.contains(text, "the save of the title 7")
      as { name <> ": and which ask it was, with the title's id" }
  })
  // An answer of another group, from the map or from another process is a bug of the server.
  let not_asked = [
    #(
      "an answer of the achievements",
      Answered(answer: store.ForAchievements(store.AchievementsNotHeld)),
    ),
    #(
      "an answer of the items",
      Answered(answer: store.ForItems(store.ItemsSaved)),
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
    assert string.contains(text, "a title save")
      as { name <> ": and the line names the ask" }
  })
  // Each of the four answers of the titles is read with the kind's own data.
  let answers = [
    store.TitleSaved,
    store.TitleAlreadyStored,
    store.TitleNotHeld,
    store.TitleRefused(constraint: "character_title_id_fits_14_bits"),
  ]
  list.each(answers, fn(answer) {
    let assert ReadStore(reading:) =
      character_ask.next(
        kind:,
        outcome: Answered(answer: store.ForTitles(answer:)),
      )
      as { "an answer of the titles is read: " <> string.inspect(answer) }
    assert reading
      == ForTitle(ReadSavingTitle(
        title_id: 7,
        received_unix_seconds: 100,
        source: ByDevCommand,
        answer:,
      ))
      as {
        "the reading holds the title and the answer: " <> string.inspect(answer)
      }
  })
  // The server stopping ends the wait, with no end of the connection by the ask.
  assert character_ask.next(kind:, outcome: StoppedWaiting)
    == character_ask.Ended(character_ask.Stopped)
    as "a stop ends the wait"
  // An end of the connection while the ask is out saves the player's place: the player is in
  // the world and the ask's own request does not hold the place.
  assert character_ask.end_saves(kind:)
    as "the end of the connection saves the place"
  assert character_ask.saved_then(kind:) == None
    as "the ask is no save of the place"
}
