//// What the store keeps of a look bought at a stylist. Expected values come from
//// `StylistRequest` and `StylistAnswer` (`platform/store/store`): the look, the bones and the
//// payment are written together, only for the login of the request's `session_epoch` and only
//// while exactly the amount it names is held.

import genesis_prime/data/table/id.{RaceId}
import genesis_prime/platform/store/store.{
  CurrencyChange, ForStylist, NewLookNotSaved, NewLookRefused, NewLookSaved,
  PaidInCredits, PaidInTokens,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Stored}
import support/character_tables
import tools/owned_test

/// What a login of the character holds.
type Held {
  Held(
    epoch: store.SessionEpoch,
    body: #(Int, Int),
    look: List(store.LookEntry),
    bones: List(Int),
    credits: Int,
    tokens: List(store.HeldAccountCurrency),
  )
}

fn login(stored: Stored) -> Held {
  let assert store.CharacterLoaded(
    character:,
    session_epoch:,
    currencies:,
    account_currencies:,
    ..,
  ) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
    as "the account's character loads"
  let assert Ok(credits) =
    list.find(currencies, fn(held) { held.currency_type_id == 1 })
    as "the character holds credits"
  Held(
    epoch: session_epoch,
    body: #(character.race_id.value, character.gender),
    look: character.look,
    bones: character.bones,
    credits: credits.amount,
    tokens: account_currencies,
  )
}

fn save(
  stored: Stored,
  epoch: store.SessionEpoch,
  look new_look: List(store.LookEntry),
  bones bones: List(Int),
  paid paid: Option(store.Payment),
) -> store.StylistAnswer {
  save_body(stored, epoch, new_body: None, look: new_look, bones:, paid:)
}

fn save_body(
  stored: Stored,
  epoch: store.SessionEpoch,
  new_body new_body: Option(store.NewBody),
  look new_look: List(store.LookEntry),
  bones bones: List(Int),
  paid paid: Option(store.Payment),
) -> store.StylistAnswer {
  let assert ForStylist(answer) =
    account_store_support.ask(
      store: stored.store,
      request: store.Stylist(store.SaveNewLook(
        account_id: stored.account,
        character_id: stored.character_id,
        session_epoch: epoch,
        new_body:,
        look: new_look,
        bones:,
        paid:,
      )),
    )
    as "a new look is answered for the stylist"
  answer
}

pub fn a_new_look_and_its_price_are_saved_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  account_store_support.earn_account_currency(
    stored:,
    account_currency_type_id: 9,
    amount: 25,
  )
  let first = character_tables.look([#(2, 2), #(22, 1)])
  let second = character_tables.look([#(2, 1), #(22, 2), #(25, 100)])
  // 0xBF800000 is -1.0 and has its top bit set.
  let first_bones = [0x3F800000, 0, 0xBF800000]
  let second_bones = [0xBF800000, 0x3F800000, 0x80000030]
  let credits = fn(held, after) {
    Some(PaidInCredits(CurrencyChange(currency_type_id: 1, held:, after:)))
  }
  let tokens = fn(held, after) {
    Some(PaidInTokens(CurrencyChange(currency_type_id: 9, held:, after:)))
  }

  let earlier = login(stored)
  let before = login(stored)
  list.each(
    [
      #("a later login", earlier.epoch, credits(1000, 600)),
      #("other credits than held", before.epoch, credits(999, 599)),
      #("other tokens than held", before.epoch, tokens(24, 14)),
    ],
    fn(row) {
      let #(name, epoch, paid) = row
      assert save(stored, epoch, look: first, bones: first_bones, paid:)
        == NewLookNotSaved
        as name
    },
  )
  let unchanged = login(stored)
  assert Held(..unchanged, epoch: before.epoch) == before
    as "nothing is stored or paid"

  let paid = credits(1000, 600)
  assert save(stored, unchanged.epoch, look: first, bones: first_bones, paid:)
    == NewLookSaved
  let now = login(stored)
  assert now.look == first && now.bones == first_bones && now.credits == 600
    as "paid in credits"

  let paid = tokens(25, 15)
  assert save(stored, now.epoch, look: second, bones: second_bones, paid:)
    == NewLookSaved
  let now = login(stored)
  assert now.look == second && now.bones == second_bones && now.credits == 600
  assert now.tokens == [store.HeldAccountCurrency(9, 15)] as "paid in tokens"

  assert save(stored, now.epoch, look: first, bones: first_bones, paid: None)
    == NewLookSaved
  let now = login(stored)
  assert now.look == first && now.bones == first_bones as "no price"
  assert now.credits == 600
  assert now.tokens == [store.HeldAccountCurrency(9, 15)]

  // The table holds at most 48 bones: the look and the payment are refused together.
  assert save(
      stored,
      now.epoch,
      look: second,
      bones: list.repeat(0, 49),
      paid: credits(600, 500),
    )
    == NewLookRefused(constraint: "character_bones_at_most_48")
  let after = login(stored)
  assert Held(..after, epoch: now.epoch) == now as "nothing is stored or paid"
  account_store_support.stop(stored.store)
}

pub fn a_new_body_and_its_tokens_are_saved_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  account_store_support.earn_account_currency(
    stored:,
    account_currency_type_id: 9,
    amount: 400,
  )
  let look = character_tables.look([#(1, 1), #(2, 1)])
  let bones = [0x3F800000, 0]
  let new_body = Some(store.NewBody(race_id: RaceId(16), sex: 1))
  let tokens = fn(held, after) {
    Some(PaidInTokens(CurrencyChange(currency_type_id: 9, held:, after:)))
  }
  let before = login(stored)
  assert before.body != #(16, 1) as "the character starts as another body"

  assert save_body(
      stored,
      before.epoch,
      new_body:,
      look:,
      bones:,
      paid: tokens(399, 99),
    )
    == NewLookNotSaved
  let unchanged = login(stored)
  assert Held(..unchanged, epoch: before.epoch) == before
    as "with other tokens than held, neither the body nor the look is stored"

  assert save_body(
      stored,
      unchanged.epoch,
      new_body:,
      look:,
      bones:,
      paid: tokens(400, 100),
    )
    == NewLookSaved
  let now = login(stored)
  assert now.body == #(16, 1) && now.look == look && now.bones == bones
  assert now.tokens == [store.HeldAccountCurrency(9, 100)]

  // A look of the same body leaves the race and sex.
  assert save(stored, now.epoch, look: before.look, bones:, paid: None)
    == NewLookSaved
  assert login(stored).body == #(16, 1)
  account_store_support.stop(stored.store)
}
