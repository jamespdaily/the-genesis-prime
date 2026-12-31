//// The ask table's kind for a look bought at a stylist (`character_ask` `Styling`): how it ends
//// when the store gives no answer. Expected values come from these places.
//// - The ask table's own doc: a write that ends with no answer is `Lost` (reason 8), since it may
////   have committed and is not asked again; it takes credits or tokens, so the next login reads
////   what the store holds.

import genesis_prime/character/character_ask.{
  Answered, Ended, EndedBeforeAnswer, Lost, NoAnswerInTime, NotRunning, Styling,
}
import genesis_prime/character/stylist/stylist
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import tools/owned_test

pub fn a_stylist_ask_without_an_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let change =
    stylist.Change(
      new_body: None,
      look: [],
      bones: [],
      paid: Some(
        store.PaidInCredits(store.CurrencyChange(
          currency_type_id: 1,
          held: 250_000,
          after: 0,
        )),
      ),
    )
  let kind = Styling(change:, seq: 1)
  let lost = [
    Answered(answer: store.Unavailable),
    NotRunning,
    EndedBeforeAnswer,
    NoAnswerInTime,
  ]
  list.each(lost, fn(outcome) {
    let assert Ended(Lost(text:)) = character_ask.next(kind:, outcome:)
      as { string.inspect(outcome) <> ": is lost" }
    assert string.contains(text, "look") as "the line names the ask"
  })
  assert character_ask.end_saves(kind:)
    as "the end of the connection saves the place"
}
