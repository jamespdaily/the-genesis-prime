//// The rented mounts' time (genesis_prime/shared/spell/mount_rental): one deadline timer for
//// the earliest running rental, moved as rentals are gained and end. The time runs while the
//// player is away, the server's choice; the load deletes what ended then.
////
//// ```
////   RentalTimer ─▶ a rental over  ─▶ Ask(EndRentals) ─ ItemsSaved ─▶ 0x17b takes it from the
////                                    book, Copy(collected) tells the unit, the timer moves on
////               ─▶ none over yet  ─▶ the timer again
////               ─▶ a held stay    ─▶ nothing: the resume or the next load sees to it
//// ```

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Log, MovesDeadline, OfRentals,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/item/holding_step
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/spell/ability_book.{type Collected}
import gleam/bool
import gleam/list

/// The moves of the rental timer for the collected spells going from `before` to `after`.
pub fn timer(
  before before: List(Collected),
  after after: List(Collected),
  now now: Now,
) -> List(Out) {
  deadline_timer.moved(
    before: ability_book.next_rental_end(collected: before),
    after: ability_book.next_rental_end(collected: after),
    now_ms: step.unix_milliseconds(now:),
  )
  |> list.map(MovesDeadline(timer: OfRentals, move: _))
}

/// The timer started again for the rentals of `collected` after it fired, cancelled first: a
/// rental gained while the firing was held may have started it.
fn restarted(collected collected: List(Collected), now now: Now) -> List(Out) {
  [
    MovesDeadline(timer: OfRentals, move: deadline_timer.CancelDeadlineTimer),
    ..timer(before: [], after: collected, now:)
  ]
}

/// The timer fired: the store is asked to delete the rentals that are over.
pub fn timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: character_step.stay_held(state:),
    return: #(state, []),
  )
  let now_unix_ms = step.unix_milliseconds(now:)
  case ability_book.ended_rentals(collected: state.collected, now_unix_ms:) {
    [] -> #(state, restarted(collected: state.collected, now:))
    [_, ..] as spell4_ids ->
      character_step.asks_store(
        state:,
        request: store.Items(store.EndRentals(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          ended_by_unix_ms: now_unix_ms,
        )),
        kind: character_ask.EndingRentals(spell4_ids:),
      )
  }
}

/// The store's answer to the delete of the rentals `spell4_ids`. Deleted, the client's book
/// takes each out of every set and the unit's copy loses it. A delete the store did not make is
/// logged and asked again later.
pub fn ended(
  state state: State,
  now now: Now,
  spell4_ids spell4_ids: List(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.ItemsSaved -> {
      let #(over, kept) =
        list.partition(state.collected, fn(held) {
          list.contains(spell4_ids, held.spell4_id)
        })
      let #(state, copied, _) =
        holding_step.items_copied(
          state: State(..state, collected: kept),
          items: state.items,
          before: list.map(over, fn(held) {
            ability_book_frame.rental_over(base: held.base)
          }),
        )
      #(state, list.append(copied, restarted(collected: kept, now:)))
    }
    store.ItemsNotSaved ->
      unended(state:, why: "a later login holds the character")
    store.SaveRefused(constraint:) ->
      unended(state:, why: "the database refused it: " <> constraint)
    store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      unended(state:, why: "the store answered as to another request")
  }
}

/// A delete of rentals that are over which the store did not make, or gave no answer to: the
/// player plays on and the timer asks again.
pub fn unended(state state: State, why why: String) -> #(State, List(Out)) {
  #(state, [
    Log(level: LogWarning, text: "a rented mount's end is not stored: " <> why),
    ..holding_step.asked_later(timer: OfRentals)
  ])
}
