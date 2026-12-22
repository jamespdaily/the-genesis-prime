//// A costed AMP reset on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract in the doc comment of `ResetAmps` (`genesis_prime/platform/store/store`): the
////   place save, which holds the lists that remain, and the credits are written together or
////   neither, only while the character's epoch is the save's, the save number is above the
////   stored one and the stored credits are the ones the request says are held.
//// - `priv/migrations/0024_character_currency.sql`: the check
////   `character_currency_amount_is_not_negative`, which refuses the credits after the place is
////   written.
//// The rows are read straight from the tables, since a load raises the epoch.

import character/ability/limited_action_set_support
import genesis_prime/platform/store/store.{
  CurrencySet, ForItems, ForMove, ItemsNotSaved, SaveRefused,
}
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import tools/owned_test

const held_credits = 50_000

/// The stored AMPs before the reset, as (set, EldanAugmentation id).
const amps_before = [#(0, 204), #(0, 220), #(0, 221), #(1, 251)]

/// What the reset leaves: set 0's category 1 AMPs gone.
const amps_after = [#(0, 204), #(1, 251)]

pub fn a_reset_writes_the_lists_and_the_credits_or_neither_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 7)
  let older =
    account_store_support.login(
      store:,
      account:,
      character_id: store.character_id(mine),
    ).0
  let epoch =
    account_store_support.login(
      store:,
      account:,
      character_id: store.character_id(mine),
    ).0
  plant_credits(store:, character_id: mine, amount: held_credits)
  // A save of the login holding `amps`, under the epoch and the save number.
  let save = fn(epoch, sequence, amps) {
    let assert store.Move(store.SavePlace(..) as place) =
      account_store_support.save_at_a_spot(
        account:,
        character_id: mine,
        epoch: character_support.epoch(epoch),
        sequence:,
        saved_at_unix_ms: 0,
        rest_experience: 0,
        path_experience: character_support.no_path_experience,
      )
      as "a save is a move"
    store.SavePlace(
      ..place,
      action_sets: limited_action_set_support.with_rows(
        slots: [],
        tiers: [],
        amps:,
      ),
    )
  }
  assert account_store_support.ask(
      store:,
      request: store.Move(save(epoch, 5, amps_before)),
    )
    == ForMove(store.PlaceSaved)
  let reset = fn(place_save, held, after) {
    account_store_support.ask(
      store:,
      request: store.Items(store.ResetAmps(
        place_save:,
        credits_held: held,
        credits_after: after,
      )),
    )
  }
  let untouched = tables_of(store:, character_id: mine)
  [
    #(
      "the credits differ",
      save(epoch, 6, amps_after),
      held_credits - 1,
      27_778,
      ItemsNotSaved,
    ),
    #(
      "an older login",
      save(older, 6, amps_after),
      held_credits,
      27_778,
      ItemsNotSaved,
    ),
    #(
      "an equal save number",
      save(epoch, 5, amps_after),
      held_credits,
      27_778,
      ItemsNotSaved,
    ),
    #(
      "a lower save number",
      save(epoch, 4, amps_after),
      held_credits,
      27_778,
      ItemsNotSaved,
    ),
    #(
      "a constraint refuses after the place write",
      save(epoch, 6, amps_after),
      held_credits,
      -1,
      SaveRefused(constraint: "character_currency_amount_is_not_negative"),
    ),
  ]
  |> list.each(fn(row) {
    let #(name, place_save, held, after, answer) = row
    assert reset(place_save, held, after) == ForItems(answer) as name
    assert tables_of(store:, character_id: mine) == untouched
      as { name <> ": every table and the save number are as they were" }
  })
  assert reset(save(epoch, 6, amps_after), held_credits, 27_778)
    == ForItems(CurrencySet(amount: 27_778))
    as "the reset is saved and answers the credits held after"
  assert stored_amps(store:, character_id: mine) == amps_after
    as "the lists that remain are stored"
  assert stored_credits(store:, character_id: mine) == 27_778
    as "and the credits are charged"
  assert account_store_support.character_int(
      store:,
      column: "save_sequence",
      character_id: mine,
    )
    == 6
    as "under the reset's save number"
  let saved = tables_of(store:, character_id: mine)
  assert account_store_support.ask(
      store:,
      request: store.Move(save(epoch, 5, amps_before)),
    )
    == ForMove(store.NothingSaved)
    as "an older place save that is asked again writes nothing"
  assert tables_of(store:, character_id: mine) == saved
    as "so no AMP comes back"
  account_store_support.stop(store)
}

fn plant_credits(
  store store: Store,
  character_id character_id: Int,
  amount amount: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(amount))
    |> pog.execute(store.pool)
    as "the credits were set"
  Nil
}

/// Every row of the character in the tables a place save or the credits write, as JSON text.
fn tables_of(
  store store: Store,
  character_id character_id: Int,
) -> List(String) {
  [
    "character", "character_quest", "character_action_slot",
    "character_ability_tier", "character_action_amp", "character_currency",
  ]
  |> list.flat_map(fn(table) {
    let assert Ok(returned) =
      pog.query(
        "select row_to_json(t)::text from "
        <> table
        <> " as t where character_id = $1 order by 1",
      )
      |> pog.parameter(pog.int(character_id))
      |> pog.returning(decode.at([0], decode.string))
      |> pog.execute(store.pool)
      as { "the rows of " <> table <> " were read" }
    returned.rows
  })
}

fn stored_amps(
  store store: Store,
  character_id character_id: Int,
) -> List(#(Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select action_set::int, eldan_augmentation_id from character_action_amp where character_id = $1 order by 1, 2",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use set <- decode.field(0, decode.int)
      use amp <- decode.field(1, decode.int)
      decode.success(#(set, amp))
    })
    |> pog.execute(store.pool)
    as "the AMP rows were read"
  returned.rows
}

fn stored_credits(store store: Store, character_id character_id: Int) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the credits row was read"
  let assert [amount] = returned.rows as "the character holds credits"
  amount
}
