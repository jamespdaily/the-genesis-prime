//// A won event's pay on the real store, against a migrated database of the test's own: the
//// request the character's rule makes saves the experience (`save_place.sql`) and the money
//// (`turn_in_rewards.sql`) in one transaction, only while the character is held by the login
//// that asked.

import character/event_pay_support as pay
import genesis_prime/character/character.{State}
import genesis_prime/character/item/currency
import genesis_prime/data/world/event_medal.{Gold, Speed}
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForItems, ItemsNotSaved, TurnedIn,
}
import gleam/list
import gleam/option.{Some}
import platform/store/account_store_support
import tools/owned_test

pub fn a_pay_saves_experience_and_money_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 500,
    )
  let #(player, rules) = pay.a_player(level: 10)
  let character =
    State(
      ..player.character,
      currencies: currency.with_amount(
        currencies: player.character.currencies,
        currency_type_id: currency.credits_type,
        total: 500,
      ),
    )
  let #(_, request) =
    pay.paid(
      state: character,
      rules:,
      unit: player.unit,
      kind: Speed,
      tier: Gold,
    )
  let loaded = fn() {
    let assert CharacterLoaded(saved_experience:, currencies:, ..) =
      account_store_support.load_character(
        store: stored.store,
        account: stored.account,
        character_id: stored.character_id,
      )
    let credits =
      list.filter(currencies, fn(held) {
        held.currency_type_id == currency.credits_type
      })
    #(saved_experience, list.map(credits, fn(held) { held.amount }))
  }
  // A login after the one that asked raised the epoch: neither is saved.
  let older = account_store_support.own_request(stored:, request:)
  let before = loaded()
  assert account_store_support.ask(
      store: stored.store,
      request: store.Items(older),
    )
    == ForItems(ItemsNotSaved)
  assert loaded() == before
  let own = account_store_support.own_request(stored:, request:)
  let assert ForItems(TurnedIn(credits:, ..)) =
    account_store_support.ask(store: stored.store, request: store.Items(own))
    as "the pay is saved"
  // The pay of level 10's gold: 1074 experience and 2128 copper.
  assert credits == 2628
  assert loaded().0 == Some(character.experience + 1074)
  assert loaded().1 == [2628]
  account_store_support.stop(stored.store)
}
