//// The plug of a residence's house plot on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0121_residence_plug.sql`: at most one plug for a residence's plot, its
////   HousingPlugItem id above 0; no row is the Construction Yard.
//// - The store's contract in the doc comment of `DecorRequest.SaveHousePlug`: one transaction
////   that stores the plug, the crated decor and the money, or nothing, and nothing when the
////   stored plug is not the one the login knows.

import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/platform/store/store.{
  type AccountId, type HeldDecor, type HeldResidence, CharacterLoaded,
  CurrencyChange, Decor, DecorNotSaved, DecorPosition, DecorRefused,
  DecorRotation, DecorSaved, ForDecor, ForResidence, FreeDecor, HeldDecor,
  HeldResidence, HousedResidence, NewDecor, Placement, ResidenceSettled,
  SaveDecor, SaveHousePlug, SettleCharacter,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Store}
import platform/store/craft_store_support
import tools/owned_test

const the_property = 35

const credits = 1

const house_plot = 0

/// A store holding one character that owns a residence with 100,000 credits and one decor 27
/// standing on the house plot.
type Owner {
  Owner(
    store: Store,
    account: AccountId,
    character_id: store.CharacterId,
    residence_id: Int,
    decor: HeldDecor,
  )
}

/// What the next login loads. A load is a login, which takes the epoch.
type Loaded {
  Loaded(
    epoch: store.SessionEpoch,
    residence: Option(HeldResidence),
    credits: List(Int),
    decor: List(HeldDecor),
  )
}

fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> Loaded {
  let assert CharacterLoaded(
    session_epoch:,
    residence:,
    currencies:,
    decor:,
    ..,
  ) = account_store_support.load_character(store:, account:, character_id:)
    as "the character loads"
  Loaded(
    epoch: session_epoch,
    residence:,
    credits: list.filter_map(currencies, fn(currency) {
      case currency.currency_type_id == credits {
        True -> Ok(currency.amount)
        False -> Error(Nil)
      }
    }),
    decor:,
  )
}

fn now(owner: Owner) -> Loaded {
  loaded(
    store: owner.store,
    account: owner.account,
    character_id: owner.character_id,
  )
}

fn owner() -> Owner {
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let character_id = store.character_id(mine)
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  let assert ForResidence(ResidenceSettled(residence:)) =
    account_store_support.ask(
      store:,
      request: store.Residence(SettleCharacter(
        account_id: account,
        character_id:,
        session_epoch: epoch,
        housing_property_info_id: the_property,
      )),
    )
  craft_store_support.seed(
    pool: store.pool,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 100000) on conflict (character_id, currency_type_id) do update set amount = 100000",
    params: [mine],
  )
  let standing =
    Placement(
      placed_type: FreeDecor,
      mannequin_word: 0,
      plot_index: house_plot,
      scale: 1.0,
      position: DecorPosition(x: 1.0, y: 0.0, z: 0.0),
      rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
      parent_decor_id: None,
    )
  let assert ForDecor(DecorSaved(added: [decor])) =
    account_store_support.ask(
      store:,
      request: Decor(
        SaveDecor(
          account_id: account,
          character_id:,
          session_epoch: epoch,
          residence_id: residence.residence_id,
          added: [
            NewDecor(
              housing_decor_info_id: HousingDecorInfoId(27),
              color_shift_id: 0,
              placed: Some(standing),
            ),
          ],
          changed: [],
          removed: [],
          currencies: [],
          account_currencies: [],
        ),
      ),
    )
    as "the decor is placed"
  Owner(
    store:,
    account:,
    character_id:,
    residence_id: residence.residence_id,
    decor:,
  )
}

/// A change of the house plot's plug from `known` to `plug`, crating the owner's decor and taking
/// the credits from `held` to `after`.
fn change(
  owner owner: Owner,
  epoch epoch: store.SessionEpoch,
  known known: Option(Int),
  plug plug: Option(Int),
  held held: Int,
  after after: Int,
) -> store.DecorAnswer {
  let assert ForDecor(answer) =
    account_store_support.ask(
      store: owner.store,
      request: Decor(
        SaveHousePlug(
          account_id: owner.account,
          character_id: owner.character_id,
          session_epoch: epoch,
          residence_id: owner.residence_id,
          plot_index: house_plot,
          known:,
          plug:,
          changed: [HeldDecor(..owner.decor, placed: None)],
          currencies: [
            CurrencyChange(currency_type_id: credits, held:, after:),
          ],
        ),
      ),
    )
    as "a plug change is answered with a decor's answer"
  answer
}

pub fn a_house_is_kept_with_its_payment_and_crated_decor_or_not_at_all_test() {
  use <- owned_test.run(60_000)
  let owner = owner()
  let yard = Some(HeldResidence(owner.residence_id, the_property))
  let house = fn(plug) {
    Some(HousedResidence(owner.residence_id, the_property, plug))
  }
  let unchanged = fn(residence: Option(HeldResidence), why: String) {
    let held = now(owner)
    assert held.residence == residence as why
    assert held.credits == [100_000] as why
    assert held.decor == [owner.decor] as why
    held.epoch
  }

  let epoch = unchanged(yard, "before")
  // A plug no row can hold is refused by the database, and the money and decor stay.
  let assert DecorRefused(_) =
    change(owner:, epoch:, known: None, plug: Some(-1), held: 100_000, after: 1)
    as "the plug row is refused"
  let epoch = unchanged(yard, "after a refused plug row")
  // The login knows a plug the store does not hold.
  assert change(
      owner:,
      epoch:,
      known: Some(80),
      plug: Some(295),
      held: 100_000,
      after: 1,
    )
    == DecorNotSaved
  let epoch = unchanged(yard, "after a change from a plug not stored")

  assert change(
      owner:,
      epoch:,
      known: None,
      plug: Some(295),
      held: 100_000,
      after: 99_999,
    )
    == DecorSaved(added: [])
  let held = now(owner)
  assert held.residence == house(295)
  assert held.credits == [99_999]
  assert held.decor == [HeldDecor(..owner.decor, placed: None)]

  // The login still holds the yard: a second placement changes nothing.
  assert change(
      owner:,
      epoch: held.epoch,
      known: None,
      plug: Some(367),
      held: 99_999,
      after: 1,
    )
    == DecorNotSaved
  let held = now(owner)
  assert held.residence == house(295) && held.credits == [99_999]

  assert change(
      owner:,
      epoch: held.epoch,
      known: Some(295),
      plug: Some(367),
      held: 99_999,
      after: 97_499,
    )
    == DecorSaved(added: [])
  let held = now(owner)
  assert held.residence == house(367) && held.credits == [97_499]

  assert change(
      owner:,
      epoch: held.epoch,
      known: Some(367),
      plug: None,
      held: 97_499,
      after: 97_499,
    )
    == DecorSaved(added: [])
  let held = now(owner)
  assert held.residence == yard && held.credits == [97_499]
}
