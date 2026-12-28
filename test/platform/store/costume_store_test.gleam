//// What the store keeps of costumes: the looks an account unlocked, a character's costumes and
//// the one it wears. Expected values come from these places.
//// - `CostumeRequest` and `CostumesAnswer` (`platform/store/store`): each write holds only for
////   the login of the request's `session_epoch`, and an unlock only while the item and the
////   credits are as the request says.
//// - Client text 682744: unlocking a look binds the item. That it also ends the item's refund
////   is the server's rule.
//// - The store reads no item table, so the Item2 ids are any ids.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, AccountId, CostumeNotSaved, CostumeRefused, CostumeSaved,
  CurrencyChange, ForCostumes, HeldCostume, HeldItem, HeldWardrobe,
  PaidInCredits, PaidInTokens,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored}
import platform/store/craft_store_support
import support/character_support
import support/costume_support
import tools/owned_test

const chest = 81_359

const legs = 81_344

/// The soulbound bit and the no-refund bit of an item's flags.
fn bound() -> Int {
  int.bitwise_or(1, store.no_refund_bit)
}

/// A character with one chest piece in its first bag slot and 1000 credits.
fn holding_a_chest() -> Stored {
  account_store_support.stored_holding(worn: [], items: [
    store.NewItem(
      item2_id: Item2Id(chest),
      location: 1,
      bag_index: 0,
      stack_count: 1,
      charges: 0,
    ),
  ])
}

fn asked(stored stored: Stored, request request: store.CostumeRequest) {
  let assert ForCostumes(answer) =
    account_store_support.ask(
      store: stored.store,
      request: store.Costumes(request),
    )
    as "a costume request is answered for the costumes"
  answer
}

/// A login of the character: its epoch, its wardrobe, its credits and its items.
fn login(stored stored: Stored, character_id character_id: store.CharacterId) {
  let assert store.CharacterLoaded(
    session_epoch:,
    wardrobe:,
    currencies:,
    items:,
    ..,
  ) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id:,
    )
    as "the account's character loads"
  let credits =
    list.fold(currencies, 0, fn(total, held) {
      case held.currency_type_id {
        1 -> total + held.amount
        _ -> total
      }
    })
  #(session_epoch, wardrobe, credits, items)
}

fn unlock(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  item item: HeldItem,
  held held: Int,
) -> store.CostumesAnswer {
  asked(
    stored:,
    request: store.UnlockLook(
      account_id: stored.account,
      character_id: stored.character_id,
      session_epoch: epoch,
      item:,
      flags_set: bound(),
      paid: Some(CurrencyChange(currency_type_id: 1, held:, after: held - 150)),
    ),
  )
}

pub fn an_unlock_pays_binds_and_stores_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = holding_a_chest()
  let #(earlier, _, _, _) = login(stored, stored.character_id)
  let #(epoch, _, _, items) = login(stored, stored.character_id)
  let assert [item] = items as "the character holds the chest piece"
  let unchanged = fn(name, got) {
    assert got == CostumeNotSaved as name
    let #(_, wardrobe, credits, now) = login(stored, stored.character_id)
    assert wardrobe == store.no_wardrobe && credits == 1000 && now == items
      as { name <> ": nothing is stored, paid or bound" }
  }
  unchanged("a later login", unlock(stored, earlier, item, 1000))
  let #(epoch_after, _, _, _) = login(stored, stored.character_id)
  assert epoch_after != epoch as "each login has its own epoch"
  let #(epoch, _, _, _) = login(stored, stored.character_id)
  unchanged("other credits than held", unlock(stored, epoch, item, 999))
  let #(epoch, _, _, _) = login(stored, stored.character_id)
  unchanged(
    "an item that moved",
    unlock(stored, epoch, HeldItem(..item, bag_index: 1), 1000),
  )
  let #(epoch, _, _, _) = login(stored, stored.character_id)
  assert unlock(stored, epoch, item, 1000) == CostumeSaved as "the unlock"
  let #(epoch, wardrobe, credits, now) = login(stored, stored.character_id)
  assert wardrobe.looks == [chest] as "the account holds the look"
  assert credits == 850 as "150 credits are paid"
  let assert [now] = now as "the item stays"
  assert now.words.item_flags == bound() as "soulbound and no longer refunded"
  assert unlock(stored, epoch, now, 850)
    == CostumeRefused(constraint: "account_costume_item_pkey")
    as "a look that is stored already"
  let #(_, _, credits, _) = login(stored, stored.character_id)
  assert credits == 850 as "and its payment is undone"
  account_store_support.stop(stored.store)
}

fn costume(index: Int, item2_id: Int) -> store.HeldCostume {
  costume_support.chest_only(index:, shown_slots: 0xFFFFFFFF, item2_id:)
}

fn save(
  stored stored: Stored,
  character_id character_id: store.CharacterId,
  epoch epoch: store.SessionEpoch,
  costume costume: store.HeldCostume,
) -> store.CostumesAnswer {
  save_paying(stored:, character_id:, epoch:, costume:, paid: None)
}

fn save_paying(
  stored stored: Stored,
  character_id character_id: store.CharacterId,
  epoch epoch: store.SessionEpoch,
  costume costume: store.HeldCostume,
  paid paid: option.Option(store.CostumePayment),
) -> store.CostumesAnswer {
  asked(
    stored:,
    request: store.SaveCostume(
      account_id: stored.account,
      character_id:,
      session_epoch: epoch,
      costume:,
      paid:,
    ),
  )
}

fn wear(
  stored stored: Stored,
  character_id character_id: store.CharacterId,
  epoch epoch: store.SessionEpoch,
  index index: option.Option(Int),
) -> store.CostumesAnswer {
  asked(
    stored:,
    request: store.WearCostume(
      account_id: stored.account,
      character_id:,
      session_epoch: epoch,
      index:,
    ),
  )
}

pub fn costumes_and_looks_are_read_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = holding_a_chest()
  let first = stored.character_id
  let second =
    store.character_id(character_support.insert(
      pool: stored.store.pool,
      account: stored.account,
      name: "Cd Ef",
      class_id: 1,
      path: 2,
    ))
  let #(epoch, _, _, items) = login(stored, first)
  let assert [item] = items as "the character holds the chest piece"
  assert unlock(stored, epoch, item, 1000) == CostumeSaved as "the unlock"
  let #(epoch, _, _, _) = login(stored, first)
  assert save(stored, first, epoch, costume(0, legs)) == CostumeSaved
    as "a save"
  assert save(stored, first, epoch, costume(0, chest)) == CostumeSaved
    as "a second save of the index"
  assert save(stored, first, epoch, costume(3, legs)) == CostumeSaved
    as "another index"
  assert wear(stored, first, epoch, Some(0)) == CostumeSaved as "a wear"
  let #(other_epoch, _, _, _) = login(stored, second)
  assert save(stored, second, other_epoch, costume(1, legs)) == CostumeSaved
    as "the second character's save"
  let #(_, mine, _, _) = login(stored, first)
  assert mine
    == HeldWardrobe(
      looks: [chest],
      costumes: [costume(0, chest), costume(3, legs)],
      worn: Some(0),
    )
    as "the first character's costumes, the one it wears and the account's looks"
  let #(_, theirs, _, _) = login(stored, second)
  assert theirs
    == HeldWardrobe(looks: [chest], costumes: [costume(1, legs)], worn: None)
    as "the second shares the looks and none of the costumes"
  let assert store.ForSelect(store.Listed(listed, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: store.Select(store.ListCharacters(stored.account)),
    )
    as "the list of the account"
  assert list.map(listed, fn(one) { one.costume })
    == [Some(costume(0, chest)), None]
    as "the list holds the costume each character wears"
  account_store_support.stop(stored.store)
}

pub fn a_save_a_wear_and_a_forget_change_nothing_for_a_later_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = holding_a_chest()
  let character_id = stored.character_id
  let #(epoch, _, _, items) = login(stored, character_id)
  let assert [item] = items as "the character holds the chest piece"
  assert unlock(stored, epoch, item, 1000) == CostumeSaved as "the unlock"
  let forget = fn(epoch) {
    asked(
      stored:,
      request: store.ForgetLook(
        account_id: stored.account,
        character_id:,
        session_epoch: epoch,
        item2_id: chest,
      ),
    )
  }
  let #(earlier, _, _, _) = login(stored, character_id)
  let #(_, before, _, _) = login(stored, character_id)
  assert save(stored, character_id, earlier, costume(0, chest))
    == CostumeNotSaved
    as "a save under an earlier login"
  assert wear(stored, character_id, earlier, Some(0)) == CostumeNotSaved
    as "a wear under an earlier login"
  assert forget(earlier) == CostumeNotSaved as "a forget under an earlier login"
  let #(epoch, after, _, _) = login(stored, character_id)
  assert after == before as "nothing changed"
  assert save(stored, character_id, epoch, costume(0, chest)) == CostumeSaved
    as "the login's save"
  assert wear(stored, character_id, epoch, Some(0)) == CostumeSaved
    as "the login's wear"
  assert forget(epoch) == CostumeSaved as "the login's forget"
  let #(epoch, after, _, _) = login(stored, character_id)
  assert after
    == HeldWardrobe(looks: [], costumes: [costume(0, chest)], worn: Some(0))
    as "each is stored"
  assert wear(stored, character_id, epoch, None) == CostumeSaved
    as "the costume is taken off"
  let #(_, after, _, _) = login(stored, character_id)
  assert after.worn == None as "and none is worn"
  account_store_support.stop(stored.store)
}

/// A dyed costume at the index 0, its chest dyed.
fn dyed(dye: Int) -> store.HeldCostume {
  HeldCostume(..costume(0, chest), dyes: [dye, 0, 0, 0, 0, 0, 0])
}

pub fn a_dyed_save_pays_and_stores_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = holding_a_chest()
  let character_id = stored.character_id
  let AccountId(account) = stored.account
  craft_store_support.seed(
    pool: stored.store.pool,
    sql: "insert into account_currency (account_id, account_currency_type_id, amount) values ($1, 9, 25)",
    params: [account],
  )
  let #(epoch, _, _, _) = login(stored, character_id)
  let save_paid = fn(epoch, dye, paid) {
    save_paying(
      stored:,
      character_id:,
      epoch:,
      costume: dyed(dye),
      paid: Some(paid),
    )
  }
  let credits = fn(held, after) {
    PaidInCredits(CurrencyChange(currency_type_id: 1, held:, after:))
  }
  let tokens = fn(held, after) {
    PaidInTokens(CurrencyChange(currency_type_id: 9, held:, after:))
  }
  list.each(
    [
      #("fewer credits are held than named", epoch, credits(2000, 1000)),
      #("fewer tokens are held than named", epoch, tokens(35, 25)),
      #("more tokens than named", epoch, tokens(15, 5)),
    ],
    fn(row) {
      let #(name, epoch, paid) = row
      assert save_paid(epoch, 0x8000_0001, paid) == CostumeNotSaved as name
    },
  )
  assert save_paid(epoch, 0x8000_0001, credits(1000, 600)) == CostumeSaved
    as "paid in credits"
  assert save_paid(epoch, 0xBFFF_FFFF, tokens(25, 15)) == CostumeSaved
    as "paid in tokens"
  let #(second, wardrobe, held, _) = login(stored, character_id)
  assert held == 600 as "the credits were taken once"
  assert wardrobe.costumes == [dyed(0xBFFF_FFFF)] as "the last dyes are kept"
  assert save_paid(epoch, 0x8000_0002, credits(600, 500)) == CostumeNotSaved
    as "an earlier login changes nothing"
  assert save_paid(second, 0x8000_0002, tokens(15, 5)) == CostumeSaved
    as "the tokens left are as held"
  let assert store.CharacterLoaded(wardrobe:, account_currencies:, ..) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id:,
    )
    as "the account's character loads"
  assert wardrobe.costumes == [dyed(0x8000_0002)]
    as "a payment and its costume are kept together"
  assert account_currencies == [store.HeldAccountCurrency(9, 5)]
    as "the tokens were taken twice"
}
