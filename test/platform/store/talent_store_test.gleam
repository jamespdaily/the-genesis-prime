//// The store of a character's talent picks on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from the doc comments
//// of `TalentsRequest` and `TalentsAnswer` (`genesis_prime/platform/store/store`).
//// - A tier holds one pick: the same pick again is `TalentAlreadyPicked`, so a save whose answer
////   was lost can be told, and another pick in the tier is `TalentTierTaken` and changes nothing.
//// - A reset removes the tradeskill's picks and takes the price in one transaction: it changes
////   nothing when the stored picks are not the ones priced or the amount held is not the one the
////   price was taken from.
//// - Neither changes anything for a login whose epoch a later login raised.
//// A save does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/platform/store/store.{
  type AccountId, type HeldTalent, CurrencyChange, ForTalents, ForWorld,
  HeldTalent, PickTalent, ResetTalents, Talents,
}
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

/// The epoch a load of the character raised.
fn epoch_of(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> store.SessionEpoch {
  let #(number, _) =
    account_store_support.login(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  let assert Ok(epoch) = store.session_epoch(number)
    as "a load's epoch is one the store accepts"
  epoch
}

/// The picks a login loads for the character.
fn loaded_picks(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(HeldTalent) {
  let assert store.CharacterLoaded(talent_picks:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
    as "the character loads"
  talent_picks
}

fn answer(
  store store: Store,
  request request: store.TalentsRequest,
) -> store.TalentsAnswer {
  let assert ForTalents(answer) =
    account_store_support.ask(store:, request: Talents(request))
    as "a talents request is answered with the answer of the talents"
  answer
}

/// The rows the table holds for the character, read without a load.
fn rows_of(
  store store: Store,
  character_id character_id: Int,
) -> List(HeldTalent) {
  let row = {
    use tradeskill_id <- decode.field(0, decode.int)
    use tier_index <- decode.field(1, decode.int)
    use bonus_id <- decode.field(2, decode.int)
    decode.success(HeldTalent(tradeskill_id:, tier_index:, bonus_id:))
  }
  let assert Ok(found) =
    pog.query(
      "select tradeskill_id, tier_index, bonus_id from character_tradeskill_talent where character_id = $1 order by tradeskill_id, tier_index",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(row)
    |> pog.execute(store.pool)
    as "the rows are read"
  found.rows
}

fn run(store store: Store, sql sql: String, values values: List(Int)) -> Nil {
  let assert Ok(_) =
    list.fold(values, pog.query(sql), fn(query, value) {
      pog.parameter(query, pog.int(value))
    })
    |> pog.execute(store.pool)
    as "the statement ran"
  Nil
}

fn vouchers_of(
  store store: Store,
  character_id character_id: Int,
) -> List(Int) {
  let row = {
    use amount <- decode.field(0, decode.int)
    decode.success(amount)
  }
  let assert Ok(found) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 4",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(row)
    |> pog.execute(store.pool)
    as "the currency is read"
  found.rows
}

pub fn a_pick_is_saved_once_and_loaded_at_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch = epoch_of(store:, account:, character_id: mine)
  let pick = fn(character_id, session_epoch, pick) {
    answer(
      store:,
      request: PickTalent(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch:,
        pick:,
      ),
    )
  }
  assert pick(mine, epoch, HeldTalent(1, 1, 306)) == store.TalentPicked
    as "a pick is stored"
  assert pick(mine, epoch, HeldTalent(1, 1, 306)) == store.TalentAlreadyPicked
    as "the same pick again is already stored"
  assert pick(mine, epoch, HeldTalent(1, 1, 308)) == store.TalentTierTaken
    as "another pick in the tier is not"
  assert rows_of(store:, character_id: mine) == [HeldTalent(1, 1, 306)]
    as "and changes nothing"
  assert pick(mine, epoch, HeldTalent(1, 0, 359)) == store.TalentPicked
    as "another tier"
  assert pick(mine, epoch, HeldTalent(2, 0, 146)) == store.TalentPicked
    as "another tradeskill's tier"
  let later = epoch_of(store:, account:, character_id: mine)
  assert pick(mine, epoch, HeldTalent(1, 2, 310)) == store.TalentsNotHeld
    as "a pick under the older epoch is not held"
  assert pick(mine, epoch, HeldTalent(1, 1, 306)) == store.TalentsNotHeld
    as "not even one already stored"
  let stored = [
    HeldTalent(1, 0, 359),
    HeldTalent(1, 1, 306),
    HeldTalent(2, 0, 146),
  ]
  assert rows_of(store:, character_id: mine) == stored
  assert loaded_picks(store:, account:, character_id: mine) == stored
    as "a login loads them by tradeskill and tier, so one saved with no answer is told"
  assert loaded_picks(store:, account:, character_id: theirs) == []
    as "another character holds none"
  assert later != epoch
  run(store:, sql: "delete from character where character_id = $1", values: [
    mine,
  ])
  assert rows_of(store:, character_id: mine) == []
    as "a deleted character's picks go with it"
  account_store_support.stop(store)
}

pub fn a_reset_removes_the_picks_and_takes_the_price_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let stale = epoch_of(store:, account:, character_id: mine)
  let epoch = epoch_of(store:, account:, character_id: mine)
  list.each(
    [HeldTalent(1, 0, 359), HeldTalent(1, 1, 306), HeldTalent(2, 0, 146)],
    fn(pick) {
      run(
        store:,
        sql: "insert into character_tradeskill_talent (character_id, tradeskill_id, tier_index, bonus_id) values ($1, $2, $3, $4)",
        values: [mine, pick.tradeskill_id, pick.tier_index, pick.bonus_id],
      )
    },
  )
  run(
    store:,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 4, 500)",
    values: [mine],
  )
  let priced = [HeldTalent(1, 0, 359), HeldTalent(1, 1, 306)]
  let reset = fn(session_epoch, picks, held) {
    answer(
      store:,
      request: ResetTalents(
        account_id: account,
        character_id: store.character_id(mine),
        session_epoch:,
        tradeskill_id: 1,
        picks:,
        price: CurrencyChange(currency_type_id: 4, held:, after: held - 200),
      ),
    )
  }
  let untouched = fn(why) {
    assert rows_of(store:, character_id: mine)
      == [
        HeldTalent(1, 0, 359),
        HeldTalent(1, 1, 306),
        HeldTalent(2, 0, 146),
      ]
      as { why <> ": the picks stay" }
    assert vouchers_of(store:, character_id: mine) == [500]
      as { why <> ": and so does the currency" }
  }
  list.each(
    [
      #("the price no longer held", epoch, priced, 600, store.TalentsNotReset),
      #(
        "a stored pick that was not priced",
        epoch,
        [HeldTalent(1, 0, 359)],
        500,
        store.TalentsNotReset,
      ),
      #(
        "a priced pick that is not stored",
        epoch,
        [HeldTalent(1, 0, 359), HeldTalent(1, 1, 308)],
        500,
        store.TalentsNotReset,
      ),
      #("a later login", stale, priced, 500, store.TalentsNotHeld),
    ],
    fn(row) {
      let #(why, session_epoch, picks, held, expected) = row
      assert reset(session_epoch, picks, held) == expected as why
      untouched(why)
    },
  )
  assert reset(epoch, priced, 500) == store.TalentsReset(amount: 300)
    as "the price is taken"
  assert rows_of(store:, character_id: mine) == [HeldTalent(2, 0, 146)]
    as "the tradeskill's picks are gone, the other's stay"
  assert vouchers_of(store:, character_id: mine) == [300]
  assert reset(epoch, priced, 300) == store.TalentsNotReset
    as "a second reset finds no pick and takes nothing"
  assert vouchers_of(store:, character_id: mine) == [300]
  let assert ForWorld(_) =
    account_store_support.ask(
      store:,
      request: store.World(store.LoadCharacter(
        account,
        store.character_id(mine),
        0,
      )),
    )
    as "the worker went on after the refusals"
  account_store_support.stop(store)
}
