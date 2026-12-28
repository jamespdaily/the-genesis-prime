//// The ask table's kind for a change of the player's costumes (`character_ask` `Costuming`): how it
//// ends when the store gives no answer. Expected values come from these places.
//// - The ask table's own doc: a write that ends with no answer is `Lost` (reason 8), since it may
////   have committed and is not asked again; an unlock takes credits and binds the item, so the
////   next login reads what the store holds.

import character/character_take_support
import genesis_prime/character/character_ask.{
  Answered, Costuming, Ended, EndedBeforeAnswer, Lost, NoAnswerInTime,
  NotRunning,
}
import genesis_prime/character/costume/costume
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/item_builder
import tools/owned_test

pub fn a_costume_ask_with_no_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let changes = [
    #(
      "an unlock",
      costume.Unlocked(
        item: item_builder.held_item(),
        flags_set: 1,
        paid: Some(store.CurrencyChange(
          currency_type_id: 1,
          held: 150,
          after: 0,
        )),
      ),
    ),
    #("a forget", costume.Forgot(item2_id: 81_359)),
    #(
      "a save",
      costume.Saved(
        costume: store.HeldCostume(
          index: 0,
          shown_slots: 0,
          pieces: [],
          dyes: [],
        ),
        paid: None,
      ),
    ),
    #("a wear", costume.Wore(index: None)),
  ]
  let lost = [
    Answered(answer: store.Unavailable),
    NotRunning,
    EndedBeforeAnswer,
    NoAnswerInTime,
  ]
  list.each(changes, fn(row) {
    let #(name, change) = row
    let kind =
      Costuming(change:, facts: character_take_support.dead_facts(), seq: 1)
    list.each(lost, fn(outcome) {
      let assert Ended(Lost(text:)) = character_ask.next(kind:, outcome:)
        as { name <> " with " <> string.inspect(outcome) <> ": is lost" }
      assert string.contains(text, "costume")
        as { name <> ": the line names the ask" }
    })
    assert character_ask.end_saves(kind:)
      as { name <> ": the end of the connection saves the place" }
  })
}
