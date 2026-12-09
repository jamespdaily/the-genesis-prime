//// A path unlock on the real store: what it saves is found by the next login, sent in the
//// 0x06BC and the 0x0966, and a request that is not the stored character's current one saves
//// nothing. Expected values come from these places.
//// - `opcode.0x6bc`: the body is the path, the experience on the four paths, the unlocked paths
////   in 4 bits and the days since the last change; the mask is the saved one, the experience the
////   saved one (`character_path_experience_store_test`).
//// - `opcode.0x966`: the account's totals the character list carries; the total after the unlock
////   is 100 less the cost 60 (`path_window_test`).
//// - `opcode.0x967` and `opcode.0x6be`: the frames a saved unlock settles, in the order the rule
////   writes them (`character_path_unlock_rule_test`).
//// - The store's request is fenced by the login's epoch, the held mask and the held total
////   (`path_unlock_store_test`), so a login that has taken the character since makes the first
////   connection's request save nothing, and a commit the connection never heard of is the
////   state the next login loads.
//// - The test connection's account, character and epoch are not the stored character's, so
////   `through_the_store` makes the ask the stored character's own.
//// - Gap: the unlock is made through the character rule, not by a 0x06BD frame on a connection.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/account_currency
import genesis_prime/character/character_ask
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/data/message/player_path.{PlayerPath}
import genesis_prime/platform/store/store.{
  CharacterLoaded, CurrencySet, ForItems, Items, ItemsNotSaved,
}
import platform/store/account_store_support.{type Stored}
import support/character_rule_driver_support as driver
import support/path_unlock_support as support
import support/tradeskill_learn_support as learning
import tools/owned_test

/// What the stored character's next login finds: its unlocked paths and its Service Token
/// total.
fn saved(stored stored: Stored) -> #(Int, Int) {
  let assert CharacterLoaded(unlocked_paths:, account_currencies:, ..) =
    store_support.found(stored:)
    as "the account's character loads"
  #(
    unlocked_paths,
    account_currency.held(
      account_currencies: account_currency.from_held(account_currencies),
      account_currency_type_id: support.service_token,
    ),
  )
}

pub fn an_unlocked_path_and_the_paid_total_are_loaded_by_the_next_login_and_sent_in_0x06bc_and_0x0966_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = support.stored_with_tokens()
  let #(_, state, rules) = support.logged_in(stored:)
  assert state.unlocked_paths == 0b0001
    as "the first login holds the character's own path only"
  assert support.tokens_of(state:) == 100
    as "the first login holds the 100 tokens"
  let #(asking, outs) =
    support.requested(state:, rules:, seq: 1, path: 2, in_combat: False)
  let answer =
    store_support.through_the_store(stored:, request: support.the_ask(outs:))
  assert answer == ForItems(CurrencySet(amount: 40))
    as "the store saves the unlock and the total after the cost 60"
  let #(_, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(answer:),
    )
  assert support.settled(outs:)
    == [
      #(1, [
        support.total_frame(total: 40),
        support.result_frame(result: 0, mask: 0b0101),
      ]),
    ]
    as "opcode.0x967 and opcode.0x6be: the new total, then result 0 with the paths 0 and 2"
  // The relog: the next login's entry holds the mask and the total and sends them.
  let #(effects, next, _) = support.logged_in(stored:)
  assert next.unlocked_paths == 0b0101
    as "the next login holds the path 0 it began with and the path 2 it unlocked"
  assert support.tokens_of(state: next) == 40
    as "the next login holds the 40 tokens left"
  let frame =
    world_entry_support.only_frame(
      frames: world_entry_support.frames_of(effects:),
      message_id: player_path.message_id,
    )
  let assert Ok(message) = player_path.decode(frame.body)
    as "the 0x6BC the entry sends is one the codec reads"
  assert message
    == PlayerPath(
      path: 0,
      soldier_experience: 1111,
      settler_experience: 22_222,
      scientist_experience: 333_333,
      explorer_experience: 4_444_444,
      unlocked_paths: 0b0101,
      last_path_change_days: 0xBF800000,
    )
    as "opcode.0x6bc: the saved mask with the same four experiences the character had"
  assert store_support.listed_account_totals(stored:)
    == [
      AccountCurrencyTotal(
        account_currency_type_id: support.service_token,
        total: 40,
      ),
    ]
    as "opcode.0x966: the character list carries the 40 tokens left"
  account_store_support.stop(stored.store)
}

pub fn a_path_unlock_that_committed_and_was_not_acknowledged_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = support.stored_with_tokens()
  let #(_, state, rules) = support.logged_in(stored:)
  let #(asking, outs) =
    support.requested(state:, rules:, seq: 1, path: 2, in_combat: False)
  assert store_support.through_the_store(
      stored:,
      request: support.the_ask(outs:),
    )
    == ForItems(CurrencySet(amount: 40))
    as "the store ran the request and committed it"
  let #(kept, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: character_ask.NoAnswerInTime,
    )
  assert driver.ends(outs:) as "the connection ends: it never heard the answer"
  assert support.settled(outs:) == []
    as "no 0x0967 and no 0x06BE for an unlock it was not told of"
  assert driver.link_frames(outs:) == [] as "nothing else is written"
  assert kept.unlocked_paths == 0b0001
    as "the connection's own mask is as it was"
  assert support.tokens_of(state: kept) == 100
    as "the connection's own total is as it was"
  assert saved(stored:) == #(0b0101, 40)
    as "the database holds the committed mask and total, which the next login loads"
  account_store_support.stop(stored.store)
}

pub fn a_path_unlock_after_another_login_of_the_character_is_refused_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = support.stored_with_tokens()
  // The first connection's login holds its epoch; the character then logs in a second time.
  let #(_, state, rules) = support.logged_in(stored:)
  let #(_, _) = account_store_support.loaded(stored:)
  let #(asking, outs) =
    support.requested(state:, rules:, seq: 1, path: 2, in_combat: False)
  let assert Items(store.UnlockPath(..) as unlock) = support.the_ask(outs:)
    as "the ask is a path unlock"
  // The ask names the test connection's account and character, so it is made the stored
  // character's own, under the epoch the first connection's login was told.
  let answer =
    account_store_support.ask(
      store: stored.store,
      request: Items(
        store.UnlockPath(
          ..unlock,
          account_id: stored.account,
          character_id: stored.character_id,
        ),
      ),
    )
  assert answer == ForItems(ItemsNotSaved)
    as "the store refuses a request made under an older login's epoch"
  let #(kept, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(answer:),
    )
  assert driver.ends(outs:) as "the connection ends"
  assert support.settled(outs:) == []
    as "no frame tells the client of an unlock"
  assert kept.unlocked_paths == 0b0001 as "the connection's mask is as it was"
  assert saved(stored:) == #(0b0001, 100)
    as "the saved mask and total are as they were"
  account_store_support.stop(stored.store)
}
