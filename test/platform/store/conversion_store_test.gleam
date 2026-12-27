//// A resource conversion on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `ConvertResource` (`genesis_prime/platform/store/store`): one request
////   takes the stacks, puts what is made into the bags and changes the character's currencies,
////   the account's currencies and the reputations, all in one transaction, only while the
////   character's epoch is the request's and every holding is as the request holds it; a
////   request that does not match is answered `ItemsNotSaved` and changes nothing.
//// - ResourceConversion 44 takes 30 of Item2 42569 for 1 of Item2 50719; 46 takes account
////   currency 14 for reputation with faction 1323; 85 takes currency 11 for currency 13 with
////   account currency 9 as its surcharge. One request here holds all of them at once, so each
////   holding is one that can refuse it.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountCurrencySpend, type CurrencyChange, type ReputationChange,
  type SoldStack, AccountCurrencySpend, CharacterLoaded, CurrencyChange,
  ForItems, HeldAccountCurrency, HeldCurrency, HeldMaterial, HeldReputation,
  ItemsNotSaved, MaterialChange, Placed, ReputationChange, SoldStack,
  StackGrowth, StacksMade,
}
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored}
import platform/store/craft_store_support
import shared/item/item_charge_support
import support/character_support
import tools/owned_test

/// What the store holds of the character, as one login finds it: its epoch, the bags' stacks
/// (Item2 and count), its currencies, its account's currencies, its reputations and its
/// satchel's materials.
type Held {
  Held(
    epoch: store.SessionEpoch,
    stacks: List(#(Int, Int)),
    currencies: List(store.HeldCurrency),
    account_currencies: List(store.HeldAccountCurrency),
    reputations: List(store.HeldReputation),
    materials: List(store.HeldMaterial),
  )
}

fn held(stored stored: Stored) -> Held {
  let assert CharacterLoaded(
    session_epoch:,
    currencies:,
    account_currencies:,
    reputations:,
    materials:,
    ..,
  ) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
    as "the character loads"
  Held(
    epoch: session_epoch,
    stacks: craft_store_support.bags(
      pool: stored.store.pool,
      character: store.character_id_number(stored.character_id),
    ),
    currencies:,
    account_currencies:,
    reputations:,
    materials:,
  )
}

/// Everything but the epoch, which each load raises.
fn rows(held held: Held) {
  #(held.stacks, held.currencies, held.account_currencies, held.reputations)
}

/// A character with 100 of Item2 42569 at place 0, 500 of currency 11 and, for its account, 20
/// of account currency 9.
fn seeded() -> Stored {
  let stored =
    account_store_support.stored_holding_credits(
      worn: character_support.row_466_items(),
      items: [
        item_charge_support.bag_item(
          item2: 42_569,
          bag_index: 0,
          count: 100,
          charges: 0,
        ),
      ],
      starting_credits: 0,
    )
  craft_store_support.seed(
    pool: stored.store.pool,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 11, 500)",
    params: [store.character_id_number(stored.character_id)],
  )
  account_store_support.earn_account_currency(
    stored:,
    account_currency_type_id: 9,
    amount: 20,
  )
  stored
}

fn stack_guid(stored stored: Stored) -> Int {
  let items =
    account_store_support.held_by(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
  account_store_support.item_in_bag(items:, index: 0).item_guid
}

/// The values the request holds of each holding: a wrong one is a holding that is not as held.
type Sent {
  Sent(
    stack: SoldStack,
    essence: CurrencyChange,
    units: AccountCurrencySpend,
    reputation: ReputationChange,
  )
}

/// The first conversion of the seeded character: 30 of the stack for 1 of Item2 50719, 400 of
/// currency 11 for 400 of currency 13, 10 of account currency 9 and 50 reputation with 1323.
fn current(stored stored: Stored) -> Sent {
  Sent(
    stack: SoldStack(
      item_guid: stack_guid(stored:),
      location: 1,
      held_count: 100,
      sold_count: 30,
    ),
    essence: CurrencyChange(currency_type_id: 11, held: 500, after: 100),
    units: AccountCurrencySpend(
      account_currency_type_id: 9,
      held: 20,
      after: 10,
    ),
    reputation: ReputationChange(faction2_id: 1323, held: None, after: 50.0),
  )
}

fn ask(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  sent sent: Sent,
) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(
      store: stored.store,
      request: store.Items(
        store.ConvertResource(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: epoch,
          taken: [sent.stack],
          satchel: [],
          placed: [
            Placed(item2_id: Item2Id(50_719), grow: [], make: [
              character_support.plain_stack(index: 1, count: 1),
            ]),
          ],
          currencies: [
            sent.essence,
            CurrencyChange(currency_type_id: 13, held: 0, after: 400),
          ],
          account_currencies: [sent.units],
          reputations: [sent.reputation],
        ),
      ),
    )
    as "a conversion is answered for the items"
  answer
}

pub fn a_conversion_changes_every_holding_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let sent = current(stored:)
  let before = held(stored:)
  let stale = [
    #(Sent(..sent, stack: SoldStack(..sent.stack, held_count: 99)), "the stack"),
    #(
      Sent(..sent, essence: CurrencyChange(..sent.essence, held: 499)),
      "the currency",
    ),
    #(
      Sent(..sent, units: AccountCurrencySpend(..sent.units, held: 19)),
      "the account currency",
    ),
    #(
      Sent(
        ..sent,
        reputation: ReputationChange(..sent.reputation, held: Some(1.0)),
      ),
      "the reputation",
    ),
  ]
  list.each(stale, fn(refused) {
    let #(wrong, holding) = refused
    assert ask(stored:, epoch: held(stored:).epoch, sent: wrong)
      == ItemsNotSaved
      as holding
    assert rows(held(stored:)) == rows(before) as holding
  })
  assert ask(stored:, epoch: before.epoch, sent:) == ItemsNotSaved
    as "an older login"
  assert rows(held(stored:)) == rows(before)

  let assert StacksMade(made: [made]) =
    ask(stored:, epoch: held(stored:).epoch, sent:)
    as "every holding is as sent"
  assert #(made.item2_id, made.stack_count) == #(Item2Id(50_719), 1)
  let after = held(stored:)
  assert after.stacks == [#(42_569, 70), #(50_719, 1)]
  assert list.contains(
    after.currencies,
    HeldCurrency(currency_type_id: 11, amount: 100),
  )
  assert list.contains(
    after.currencies,
    HeldCurrency(currency_type_id: 13, amount: 400),
  )
  assert after.account_currencies
    == [HeldAccountCurrency(account_currency_type_id: 9, amount: 10)]
  assert after.reputations == [HeldReputation(faction2_id: 1323, value: 50.0)]

  // A stack taken whole frees its place for what is made, a held stack grows, and the satchel
  // takes a material.
  let assert ForItems(StacksMade(made: [_])) =
    account_store_support.ask(
      store: stored.store,
      request: store.Items(
        store.ConvertResource(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: held(stored:).epoch,
          taken: [
            SoldStack(
              item_guid: sent.stack.item_guid,
              location: 1,
              held_count: 70,
              sold_count: 70,
            ),
          ],
          satchel: [MaterialChange(material_id: 11, held: 0, after: 40)],
          placed: [
            Placed(
              item2_id: Item2Id(50_719),
              grow: [
                StackGrowth(
                  item_guid: made.item_guid,
                  held_count: 1,
                  new_count: 30,
                ),
              ],
              make: [character_support.plain_stack(index: 0, count: 2)],
            ),
          ],
          currencies: [],
          account_currencies: [],
          reputations: [],
        ),
      ),
    )
    as "the place freed is taken in the same save"
  let after = held(stored:)
  assert after.stacks == [#(50_719, 2), #(50_719, 30)]
  assert after.materials == [HeldMaterial(material_id: 11, count: 40)]

  // A held standing is raised, and a conversion that makes no item answers with none.
  let assert ForItems(StacksMade(made: [])) =
    account_store_support.ask(
      store: stored.store,
      request: store.Items(
        store.ConvertResource(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: held(stored:).epoch,
          taken: [],
          satchel: [],
          placed: [],
          currencies: [],
          account_currencies: [
            AccountCurrencySpend(
              account_currency_type_id: 9,
              held: 10,
              after: 0,
            ),
          ],
          reputations: [
            ReputationChange(faction2_id: 1323, held: Some(50.0), after: 100.0),
          ],
        ),
      ),
    )
    as "the standing held is raised"
  assert held(stored:).reputations
    == [HeldReputation(faction2_id: 1323, value: 100.0)]
}
