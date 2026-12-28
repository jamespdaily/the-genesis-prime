//// A path change on the real store: what it saves is found by the next login, listed, sent in
//// the 0x06BC and the 0x0966, and a request that is not the stored character's current one
//// saves nothing. Expected values come from these places.
//// - `opcode.0x6bc`: the body is the path, the experience on the four paths, the unlocked paths
////   in 4 bits and the days since the last change, which is the last change less the clock
////   over 86,400 s (`the_days_in_0x06bc_are_minus_the_seconds_since_the_last_change_over_86400_and_never_positive_test`);
////   the experience and the mask are the saved ones and no change of the path moves them.
//// - `opcode.0x966`: the account's totals the character list carries; the total after the
////   change is 100 less the fee 10 (GameFormula 2366, `path_change_store_test` uses the fee as
////   the request's own).
//// - `opcode.0x6b3`, `opcode.0x967` and the path log: the frames a saved change settles, in the
////   order the rule writes them (`character_path_change_rule_test`).
//// - The store's request is fenced by the login's epoch, the held path, mask, time and total
////   (`path_change_store_test`), so a login that has taken the character since makes the first
////   connection's request save nothing, and a commit the connection never heard of is the
////   state the next login loads.
//// - The test connection's account, character and epoch are not the stored character's, so
////   `through_the_store` makes the ask the stored character's own.
//// - Gap: the change is made through the character rule, not by a 0x06B2 frame on a connection
////   (`a_path_change_on_the_real_socket_sends_the_frames_in_order_and_a_refusal_sends_one_0x06b3_test`
////   sends one).

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/platform/store/store.{
  CharacterLoaded, CurrencySet, ForItems, ForSelect, Items, ItemsNotSaved,
  ListCharacters, Listed, Select,
}
import gleam/option.{type Option, Some}
import platform/store/account_store_support.{type Stored}
import support/character_rule_driver_support as driver
import support/path_change_support as change
import support/path_unlock_support as support
import support/tradeskill_learn_support as learning
import tools/owned_test

/// The time of the character's earlier change: twenty minutes before the tests' entries, so
/// a change ten minutes before an entry is inside the 30 minutes' cooldown.
fn earlier() -> Int {
  change.entry_time() - 1_200_000
}

/// The time of the change the tests make: ten minutes before the next login's clock.
fn changed_at() -> Int {
  change.entry_time() - 600_000
}

/// A stored character of path 0 that holds paths 0 and 2, changed its path twenty minutes
/// before the entries, and whose account holds 100 Service Tokens.
fn stored_with_a_cooldown() -> Stored {
  let stored = support.stored_with_tokens()
  let character_id = store.character_id_number(stored.character_id)
  account_store_support.set_character_int(
    pool: stored.store.pool,
    column: "unlocked_paths",
    character_id:,
    value: 0b0101,
  )
  account_store_support.set_character_int(
    pool: stored.store.pool,
    column: "path_changed_at",
    character_id:,
    value: earlier(),
  )
  stored
}

/// What the stored character's next login finds: its path, the time of its last change and
/// its Service Token total.
fn saved(stored stored: Stored) -> #(Int, Option(Int), Int) {
  let assert CharacterLoaded(
    character:,
    path_changed_at:,
    account_currencies:,
    ..,
  ) = store_support.found(stored:)
    as "the account's character loads"
  #(
    character.path,
    path_changed_at,
    account_currency.held(
      account_currencies: account_currency.from_held(account_currencies),
      account_currency_type_id: support.service_token,
    ),
  )
}

/// The request to change to path 2 with the pay flag, made ten minutes before the entries'
/// clock by a player that was not in a fight, in a zone with a path episode for each path.
fn asking_to_change(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  change.requested(
    state:,
    rules:,
    now: change.after(later_ms: -600_000),
    seq: 1,
    path: 2,
    pays: True,
    in_combat: False,
    place: change.zone_of_episodes(),
  )
}

pub fn a_changed_path_is_listed_loaded_and_sent_with_its_cooldown_by_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = stored_with_a_cooldown()
  let #(_, state, rules) = support.logged_in(stored:)
  assert state.loaded.path == 0 as "the first login holds path 0"
  assert state.unlocked_paths == 0b0101
    as "the first login holds the paths 0 and 2"
  assert state.path_changed_at == Some(earlier())
    as "the first login holds the earlier change"
  assert support.tokens_of(state:) == 100
    as "the first login holds the 100 tokens"
  let #(asking, outs) = asking_to_change(state:, rules:)
  let assert Items(store.ChangePath(..) as ask) = support.the_ask(outs:)
    as "the cooldown runs and the flag is set: the store is asked to make a paid change"
  assert #(
      ask.held_path,
      ask.path_after,
      ask.unlocked_paths,
      ask.held_changed_at,
      ask.changed_at_after,
      ask.fee,
      ask.held,
      ask.after,
    )
    == #(0, 2, 0b0101, Some(earlier()), changed_at(), 10, 100, 90)
    as "the ask holds the path, the mask, the time and the total, and the new path, time and total"
  let answer = store_support.through_the_store(stored:, request: Items(ask))
  assert answer == ForItems(CurrencySet(amount: 90))
    as "the store saves the change and the total after the fee 10"
  let #(answered, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: character_ask.Answered(answer:),
    )
  let #(after, outs) = support.applied(state: answered, rules:, outs:)
  assert support.settled(outs:)
    == [
      #(1, [
        change.result_frame(result: 0),
        support.total_frame(total: 90),
        change.path_frame(
          path: 2,
          experience: support.distinct,
          mask: 0b0101,
          days: 0.0,
        ),
        ..change.log_frames(
          state: after,
          rules:,
          path: 2,
          place: change.zone_of_episodes(),
        )
      ]),
    ]
    as "opcode.0x6b3, opcode.0x967 and opcode.0x6bc: result 0, the new total, then the new path with days 0.0, then the path log"
  // The relog: the next login's list, entry and total hold the path, the time and the total.
  let assert ForSelect(Listed(characters: [listed], ..)) =
    account_store_support.ask(
      store: stored.store,
      request: Select(ListCharacters(stored.account)),
    )
    as "the account's one character is listed"
  assert listed.character.path == 2 as "the list shows the new path"
  let #(effects, next, _) = support.logged_in(stored:)
  assert next.loaded.path == 2 as "the next login holds the new path"
  assert next.path_changed_at == Some(changed_at())
    as "the next login holds the time of the change"
  assert next.unlocked_paths == 0b0101 as "and the same paths"
  assert support.tokens_of(state: next) == 90
    as "the next login holds the 90 tokens left"
  let frame =
    world_entry_support.only_frame(
      frames: world_entry_support.frames_of(effects:),
      message_id: 0x06BC,
    )
  assert frame
    == change.path_frame(
      path: 2,
      experience: support.distinct,
      mask: 0b0101,
      days: -600.0 /. 86_400.0,
    )
    as "opcode.0x6bc: the new path, the same mask and experience, and minus the ten minutes since the change in days"
  assert store_support.listed_account_totals(stored:)
    == [
      AccountCurrencyTotal(
        account_currency_type_id: support.service_token,
        total: 90,
      ),
    ]
    as "opcode.0x966: the character list carries the 90 tokens left"
  account_store_support.stop(stored.store)
}

pub fn a_path_change_that_committed_and_was_not_acknowledged_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = stored_with_a_cooldown()
  let #(_, state, rules) = support.logged_in(stored:)
  let #(asking, outs) = asking_to_change(state:, rules:)
  assert store_support.through_the_store(
      stored:,
      request: support.the_ask(outs:),
    )
    == ForItems(CurrencySet(amount: 90))
    as "the store ran the request and committed it"
  let #(kept, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: character_ask.NoAnswerInTime,
    )
  assert driver.ends(outs:) as "the connection ends: it never heard the answer"
  assert support.settled(outs:) == []
    as "no 0x06B3, no 0x0967 and no 0x06BC for a change it was not told of"
  assert driver.link_frames(outs:) == [] as "nothing else is written"
  assert kept.loaded.path == 0 as "the connection's own path is as it was"
  assert kept.path_changed_at == Some(earlier())
    as "the connection's own time is as it was"
  assert support.tokens_of(state: kept) == 100
    as "the connection's own total is as it was"
  assert saved(stored:) == #(2, Some(changed_at()), 90)
    as "the database holds the committed path, time and total, which the next login loads"
  let #(_, next, _) = support.logged_in(stored:)
  assert #(
      next.loaded.path,
      next.path_changed_at,
      support.tokens_of(state: next),
    )
    == #(2, Some(changed_at()), 90)
    as "the next login holds the path, the time and the total"
  account_store_support.stop(stored.store)
}

pub fn a_path_change_after_another_login_of_the_character_is_refused_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = stored_with_a_cooldown()
  // The first connection's login holds its epoch; the character then logs in a second time.
  let #(_, state, rules) = support.logged_in(stored:)
  let #(_, _) = account_store_support.loaded(stored:)
  let #(asking, outs) = asking_to_change(state:, rules:)
  let assert Items(store.ChangePath(..) as ask) = support.the_ask(outs:)
    as "the ask is a path change"
  // The ask names the test connection's account and character, so it is made the stored
  // character's own, under the epoch the first connection's login was told.
  let answer =
    account_store_support.ask(
      store: stored.store,
      request: Items(
        store.ChangePath(
          ..ask,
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
  assert support.settled(outs:) == [] as "no frame tells the client of a change"
  assert kept.loaded.path == 0 as "the connection's path is as it was"
  assert saved(stored:) == #(0, Some(earlier()), 100)
    as "the saved path, time and total are as they were"
  account_store_support.stop(stored.store)
}
