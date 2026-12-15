//// The development commands on the real store: what a command changes is saved
//// with the place and found by the next login. Expected values come from these
//// places.
//// - XpPerLevel.minXpForLevel: level 3 from 1710, level 4 from 2860.
//// - `save_place.sql` writes the experience and the level the save carries, and
////   `load_character.sql` gives them back (`store.CharacterLoaded`).
//// - The character is `account_store_support.a_new_character`: level 3, experience 1710.
//// - `save_place.sql` writes the quest log the save carries, a Completed row with its
////   completion time, and `load_character.sql` gives it back (`store.CharacterLoaded.quests`).

import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/item_added
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForItems, ForMove, ForWorld, LoadCharacter, Move, PlaceSaved,
  SavePlace, World,
}
import genesis_prime/shared/player/save_retry
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support
import root/game_connection_dev_command_support as dev_support
import shared/item/item_expiry_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/quest_support
import tools/owned_test

pub fn the_level_and_experience_commanded_are_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let assert ForWorld(CharacterLoaded(character:, saved_experience:, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  assert character.level == 3 && saved_experience == Some(1710)
    as "the stored character starts at level 3, experience 1710"
  let state = dev_support.in_world_as(character:, experience: saved_experience)
  let #(state, _) = dev_support.said(state:, text: "!level 4")
  let #(state, save) =
    support.feed(
      state:,
      event: step.OwnEvent(step.TimerFired(connection_state.save_timer)),
    )
  let assert AskStore(Move(SavePlace(..)) as asked) = support.ask_request(save)
    as "the save timer asks the store to save the place"
  let answer = store_support.through_the_store(stored:, request: asked)
  assert answer == ForMove(PlaceSaved) as "the store saved the place"
  let #(_, _) =
    support.answer(state:, taken: save, outcome: step.Answer(FromStore(answer)))
  let assert ForWorld(CharacterLoaded(
    character: reloaded,
    saved_experience: reloaded_experience,
    ..,
  )) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the next login loads the character"
  assert reloaded.level == 4 && reloaded_experience == Some(2860)
    as "XpPerLevel: level 4 starts at 2860, which the save kept"
  account_store_support.stop(stored.store)
}

// ---- !item ----
//
// The character is created with no starting credits, so it has no credits row, as the
// connection's `in_world_as` holds none (`create_character.sql` makes the row only above 0).
// Item2 90021 has maxCharges 5 and 37649 expirationTimeMinutes 30 (the client's rows).

/// The guid the answer's 0x111 gave the one stack made.
fn guid_told(taken taken: ConnectionStep(Request)) -> Int {
  let assert [added] =
    list.filter(support.written(taken), fn(frame) {
      frame.message_id == item_added.message_id
    })
    as "one 0x111"
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
    as "0x111 decodes"
  held_item.item.item_guid
}

pub fn an_item_the_command_gave_is_loaded_by_the_next_login_with_its_guid_charges_and_expiry_test() -> Nil {
  use <- owned_test.run(120_000)
  list.each(
    [
      #(
        "!item 90021",
        90_021,
        5,
        None,
        "maxCharges 5, an item that never runs out",
      ),
      #(
        "!item 37649",
        37_649,
        1,
        Some(item_expiry_support.unix_at(30 * 60_000)),
        "expirationTimeMinutes 30 after the command, maxCharges 1",
      ),
    ],
    fn(row) {
      let stored =
        account_store_support.stored_holding_credits(
          worn: [],
          items: [],
          starting_credits: 0,
        )
      let #(state, taken) =
        dev_support.said(state: store_support.entered(stored:), text: row.0)
      let assert AskStore(request) = support.ask_request(taken)
        as "the command asks the store"
      let answer = store_support.through_the_store(stored:, request:)
      let #(_, answered) =
        support.answer(state:, taken:, outcome: step.Answer(FromStore(answer)))
      let guid = guid_told(taken: answered)
      let #(_, items) = account_store_support.loaded(stored:)
      let assert [loaded] = items as "the next login holds the one stack"
      assert loaded.item_guid == guid as "the guid the client was told"
      assert loaded.item2_id == Item2Id(row.1) as row.4
      assert loaded.stack_count == 1
      assert loaded.words.charges == row.2 as row.4
      assert loaded.words.expires_at_unix_ms == row.3 as row.4
      account_store_support.stop(stored.store)
    },
  )
}

pub fn an_item_that_committed_and_was_not_acknowledged_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 0,
    )
  let #(state, taken) =
    dev_support.said(state: store_support.entered(stored:), text: "!item 90021")
  let assert AskStore(request) = support.ask_request(taken)
    as "the command asks the store"
  let assert ForItems(store.Bought(..)) =
    store_support.through_the_store(stored:, request:)
    as "the store ran the request and committed it"
  let #(state, answered) =
    support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert support.written_ids(answered) == []
    as "the connection never showed the stack"
  let assert AskStore(Move(SavePlace(..)) as save) =
    support.ask_request(answered)
    as "the place is saved once before the end"
  let saved = store_support.through_the_store(stored:, request: save)
  let #(_, ended) =
    support.answer(
      state:,
      taken: answered,
      outcome: step.Answer(FromStore(saved)),
    )
  assert support.disconnect(ended, support.keyed()) == LostUserServer
    as "0x036A reason 8"
  let #(_, items) = account_store_support.loaded(stored:)
  let assert [loaded] = items
    as "the next login holds the stack the store committed"
  assert loaded.item2_id == Item2Id(90_021)
  account_store_support.stop(stored.store)
}

/// A connection of the player the stored character is, holding the currencies and account
/// totals its next login finds.
fn connected_to(
  stored stored: account_store_support.Stored,
) -> game_connection.State {
  dev_support.in_world_holding_account_totals(
    currencies: store_support.currencies_found(stored:),
    account_currencies: store_support.account_currencies_found(stored:),
  )
}

pub fn a_currency_the_command_set_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  list.each(
    [
      #(
        1000,
        [store.HeldCurrency(currency_type_id: 1, amount: 1000)],
        "a character with a credits row",
      ),
      #(0, [], "a character created with 0 starting credits has no row"),
    ],
    fn(row) {
      let #(starting_credits, rows, why) = row
      let stored =
        account_store_support.stored_holding_credits(
          worn: [],
          items: [],
          starting_credits:,
        )
      assert store_support.currencies_found(stored:) == rows as why
      let state = connected_to(stored:)
      let #(state, taken) = dev_support.said(state:, text: "!currency 1 5000")
      let outcome = store_support.stored_answer(stored:, taken:)
      assert outcome
        == step.Answer(FromStore(ForItems(store.CurrencySet(amount: 5000))))
        as why
      let #(_, answered) = support.answer(state:, taken:, outcome:)
      assert support.written_ids(answered) == [0x0919, 0x00DD, 0x01C8] as why
      assert store_support.currencies_found(stored:)
        == [store.HeldCurrency(currency_type_id: 1, amount: 5000)]
        as { why <> ": the next login's load holds 5000" }
      account_store_support.stop(stored.store)
    },
  )
}

pub fn a_currency_set_that_committed_and_was_not_acknowledged_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 1000,
    )
  let state = connected_to(stored:)
  let #(state, taken) = dev_support.said(state:, text: "!currency 1 5000")
  assert store_support.stored_answer(stored:, taken:)
    == step.Answer(FromStore(ForItems(store.CurrencySet(amount: 5000))))
    as "the store ran the request and committed it"
  let #(state, answered) =
    support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert support.written_ids(answered) == []
    as "the connection never wrote the amount: no 0x919 for a set it was not told of"
  let #(_, saved) =
    support.answer(
      state:,
      taken: answered,
      outcome: store_support.stored_answer(stored:, taken: answered),
    )
  assert support.disconnect(saved, support.keyed()) == LostUserServer
    as "the connection ends with reason 8 after the place is saved"
  assert rule_support.stops(saved)
  assert store_support.currencies_found(stored:)
    == [store.HeldCurrency(currency_type_id: 1, amount: 5000)]
    as "the database holds the committed amount, which the next login's load gives"
  account_store_support.stop(stored.store)
}

pub fn two_currency_commands_in_a_row_leave_the_second_total_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 1000,
    )
  let state = connected_to(stored:)
  let #(state, first) = dev_support.said(state:, text: "!currency 1 5000")
  let #(state, _) = dev_support.said(state:, text: "!currency 1 100")
  let #(state, second) =
    support.answer(
      state:,
      taken: first,
      outcome: store_support.stored_answer(stored:, taken: first),
    )
  let #(_, _) =
    support.answer(
      state:,
      taken: second,
      outcome: store_support.stored_answer(stored:, taken: second),
    )
  assert store_support.currencies_found(stored:)
    == [store.HeldCurrency(currency_type_id: 1, amount: 100)]
    as "the second line waited for the first answer, was read with 5000 held, and set 100"
  account_store_support.stop(stored.store)
}

/// The stored character, whose account earned `earned` of account currency 9 first (`None` for
/// an account with no row).
fn stored_earning(earned earned: Option(Int)) -> account_store_support.Stored {
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 1000,
    )
  case earned {
    Some(amount) ->
      account_store_support.earn_account_currency(
        stored:,
        account_currency_type_id: 9,
        amount:,
      )
    None -> Nil
  }
  stored
}

pub fn an_account_total_the_command_set_is_loaded_by_the_next_login_and_listed_in_its_0x966_test() -> Nil {
  use <- owned_test.run(120_000)
  list.each(
    [
      #(None, [], 0, "an account with no row for the type"),
      #(
        Some(15),
        [store.HeldAccountCurrency(account_currency_type_id: 9, amount: 15)],
        15,
        "an account with a row for the type from a turn-in",
      ),
    ],
    fn(row) {
      let #(earned, rows, held, why) = row
      let stored = stored_earning(earned:)
      assert store_support.account_currencies_found(stored:) == rows as why
      let state = connected_to(stored:)
      let #(state, taken) =
        dev_support.said(state:, text: "!currency account 9 60")
      assert support.ask_request(taken)
        == dev_support.account_currency_asked(
          account_currency_type_id: 9,
          held:,
          after: 60,
        )
        as { why <> ": the ask holds the total the connection holds" }
      let outcome = store_support.stored_answer(stored:, taken:)
      assert outcome
        == step.Answer(FromStore(ForItems(store.CurrencySet(amount: 60))))
        as why
      let #(_, answered) = support.answer(state:, taken:, outcome:)
      assert support.written_ids(answered) == [0x0967, 0x01C8] as why
      assert store_support.account_currencies_found(stored:)
        == [store.HeldAccountCurrency(account_currency_type_id: 9, amount: 60)]
        as { why <> ": the next login's load holds 60" }
      assert store_support.listed_account_totals(stored:)
        == [AccountCurrencyTotal(account_currency_type_id: 9, total: 60)]
        as { why <> ": the 0x0966 of its character list holds id 9, total 60" }
      account_store_support.stop(stored.store)
    },
  )
}

pub fn an_account_total_set_that_committed_and_was_not_acknowledged_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = stored_earning(earned: Some(15))
  let state = connected_to(stored:)
  let #(state, taken) = dev_support.said(state:, text: "!currency account 9 60")
  assert store_support.stored_answer(stored:, taken:)
    == step.Answer(FromStore(ForItems(store.CurrencySet(amount: 60))))
    as "the store ran the request and committed it"
  let #(state, answered) =
    support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert support.written_ids(answered) == []
    as "the connection never wrote the total: no 0x967 for a set it was not told of"
  let #(_, saved) =
    support.answer(
      state:,
      taken: answered,
      outcome: store_support.stored_answer(stored:, taken: answered),
    )
  assert support.disconnect(saved, support.keyed()) == LostUserServer
    as "the connection ends with reason 8 after the place is saved"
  assert rule_support.stops(saved)
  assert store_support.account_currencies_found(stored:)
    == [store.HeldAccountCurrency(account_currency_type_id: 9, amount: 60)]
    as "the database holds the committed total, which the next login's load gives"
  account_store_support.stop(stored.store)
}

pub fn an_account_currency_line_after_another_login_of_the_character_is_refused_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = stored_earning(earned: Some(15))
  let state = connected_to(stored:)
  // The connection's login was told this epoch; the character then logs in a second time.
  let told =
    account_store_support.login_epoch(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
  let #(state, taken) = dev_support.said(state:, text: "!currency account 9 60")
  let #(_, _) = account_store_support.loaded(stored:)
  let outcome =
    store_support.stale_account_currency_answer(stored:, taken:, told:)
  assert outcome == step.Answer(FromStore(ForItems(store.ItemsNotSaved)))
    as "the store refuses a request made under an older login's epoch"
  let #(_, answered) = support.answer(state:, taken:, outcome:)
  assert support.written_ids(answered) == [0x01C8]
    as "one line and no 0x967: the total was not set"
  assert support.system_lines(answered) == ["!currency account 9 was not set"]
  assert store_support.account_currencies_found(stored:)
    == [store.HeldAccountCurrency(account_currency_type_id: 9, amount: 15)]
    as "the saved total is as it was"
  account_store_support.stop(stored.store)
}

pub fn the_quest_commanded_is_loaded_by_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let assert ForWorld(CharacterLoaded(
    character:,
    saved_experience:,
    quests:,
    ..,
  )) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  assert quests == [] as "the stored character holds no quest"
  let state = dev_support.in_world_as(character:, experience: saved_experience)
  let #(state, _) = dev_support.said(state:, text: "!quest 5972 done")
  let #(state, save) =
    support.feed(
      state:,
      event: step.OwnEvent(step.TimerFired(connection_state.save_timer)),
    )
  let assert AskStore(Move(SavePlace(..)) as asked) = support.ask_request(save)
    as "the save timer asks the store to save the place and the quests"
  let answer = store_support.through_the_store(stored:, request: asked)
  assert answer == ForMove(PlaceSaved) as "the store saved the place"
  let #(_, _) =
    support.answer(state:, taken: save, outcome: step.Answer(FromStore(answer)))
  let assert ForWorld(CharacterLoaded(quests: reloaded, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the next login loads the character"
  let assert [row] = reloaded as "the next login holds the one quest"
  assert row.quest_id == 5972
    && quest_support.state_of(row) == 3
    && quest_support.active_of(row) == None
    as "quest 5972 is Completed, in no active entry"
  assert option.is_some(quest_support.completed_at_of(row))
    as "save_place.sql: a Completed row keeps its completion time"
  account_store_support.stop(stored.store)
}

// ---- !go into another world ----
//
// The move saves nothing: the next stay's 60 s timer saves the new place, and a connection that
// ends while it leaves or joins leaves the last save (`holds_a_player`). World 870 is
// WorldLocation2 8300's world.

/// What a login of the stored character finds.
type Found {
  Found(
    place: Option(Place),
    level: Int,
    experience: Option(Int),
    quests: List(store.QuestRow),
  )
}

/// The place, level, experience and quest log the stored character's next login loads.
fn found(stored stored: account_store_support.Stored) -> Found {
  let assert ForWorld(CharacterLoaded(
    character:,
    saved_experience:,
    quests:,
    ..,
  )) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  Found(
    place: character.place,
    level: character.level,
    experience: saved_experience,
    quests:,
  )
}

/// The stored character in the world after the commands of a sitting that came before a
/// move, `!level 4` and `!quest 5972 done`, and the `!go` into World 870: the connection
/// and the step of the line, which asks the leave.
fn going(
  stored stored: account_store_support.Stored,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let state = store_support.entered(stored:)
  let #(state, _) = dev_support.said(state:, text: "!level 4")
  let #(state, _) = dev_support.said(state:, text: "!quest 5972 done")
  dev_support.said(state:, text: "!go 870 1227 -7700 -941 -659")
}

/// The same after the leave is answered: the step asks the join.
fn joining(
  stored stored: account_store_support.Stored,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, leaving) = going(stored:)
  dev_support.left_the_map(state:, leaving:)
}

/// The same after the join is answered: the player is in World 870.
fn in_world_870(
  stored stored: account_store_support.Stored,
) -> game_connection.State {
  let #(state, joining) = joining(stored:)
  dev_support.joined_world_870(state:, joining:).0
}

/// Whether the place is World 870, zone 1227, at the commanded x and z.
fn is_the_place_commanded(place place: Option(Place)) -> Bool {
  case place {
    Some(place) ->
      start_place.world_id(place) == 870
      && start_place.world_zone_id(place) == 1227
      && start_place.x(place) == -7700.0
      && start_place.y(place) == -941.0
      && start_place.z(place) == -659.0
    None -> False
  }
}

pub fn a_completed_cross_world_go_is_saved_by_the_next_stays_timer_and_the_next_login_enters_there_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let before = found(stored:)
  assert !is_the_place_commanded(place: before.place)
    && before.level == 3
    && before.experience == Some(1710)
    && before.quests == []
    as "the stored character starts in the camp, at level 3, experience 1710, with no quest"
  let state = in_world_870(stored:)
  assert found(stored:) == before
    as "the move itself saves nothing: the leave and the join run no request on the store"
  let #(state, save) = dev_support.save_timer_fires(state:)
  let assert AskStore(Move(SavePlace(..)) as asked) = support.ask_request(save)
    as "the new stay's timer saves the place"
  let answer = store_support.through_the_store(stored:, request: asked)
  assert answer == ForMove(PlaceSaved) as "the store saved the place"
  let #(_, _) =
    support.answer(state:, taken: save, outcome: step.Answer(FromStore(answer)))
  let after = found(stored:)
  assert is_the_place_commanded(place: after.place)
    as "the next login enters World 870 at the place"
  assert after.level == 4 && after.experience == Some(2860)
    as "XpPerLevel: level 4 starts at 2860"
  let assert [row] = after.quests as "one quest"
  assert row.quest_id == 5972 && quest_support.state_of(row) == 3
    as "quest 5972 is Completed"
  account_store_support.stop(stored.store)
}

/// The periodic save asked again at each retry timer until an answer of the store's being
/// unavailable ends it: the step of that last answer, `save_retry.periodic_tries` asks in all.
fn asked_again_until_given_up(
  state state: game_connection.State,
  failed failed: ConnectionStep(Request),
  asks asks: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  assert asks <= save_retry.periodic_tries
    as "the save is given up by its fifth ask"
  case rule_support.logs_of(step: failed, level: step.LogWarning) {
    [] -> {
      let #(state, asking) =
        support.feed(
          state:,
          event: step.OwnEvent(step.TimerFired(
            connection_state.save_retry_timer,
          )),
        )
      let #(state, answered) =
        support.answer(
          state:,
          taken: asking,
          outcome: step.Answer(FromStore(store.Unavailable)),
        )
      asked_again_until_given_up(state:, failed: answered, asks: asks + 1)
    }
    [_, ..] -> #(state, failed)
  }
}

pub fn a_failed_save_leaves_the_previous_save_and_the_next_save_stores_the_commanded_state_test() -> Nil {
  use <- owned_test.run(120_000)
  // A periodic save that is not committed, and a save at an end that is not answered.
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let before = found(stored:)
  let state = in_world_870(stored:)
  let #(state, save) = dev_support.save_timer_fires(state:)
  let #(state, failed) =
    support.answer(
      state:,
      taken: save,
      outcome: step.Answer(FromStore(store.Unavailable)),
    )
  assert !rule_support.stops(failed)
    as "a save that fails in the world: the player goes on"
  assert list.contains(
    rule_support.timers_started(failed),
    connection_state.save_retry_timer,
  )
    as "the periodic save is asked again after a wait"
  assert rule_support.logs_of(step: failed, level: step.LogWarning) == []
    as "no warning while the save is still asked again"
  let #(state, given_up) = asked_again_until_given_up(state:, failed:, asks: 1)
  assert !rule_support.stops(given_up)
    as "a periodic save that is given up: the player goes on"
  assert list.length(rule_support.logs_of(
      step: given_up,
      level: step.LogWarning,
    ))
    == 1
    as "a warning is logged when the fifth ask fails"
  assert found(stored:) == before as "a load finds the earlier place"
  let #(state, save) = dev_support.save_timer_fires(state:)
  let #(_, _) =
    support.answer(
      state:,
      taken: save,
      outcome: store_support.stored_answer(stored:, taken: save),
    )
  assert is_the_place_commanded(place: found(stored:).place)
    as "the next save stores the commanded place"
  account_store_support.stop(stored.store)

  let stored = account_store_support.stored_holding(worn: [], items: [])
  let before = found(stored:)
  let state = in_world_870(stored:)
  let #(state, ending) =
    support.feed(state:, event: step.OwnEvent(step.PeerClosed))
  let assert AskStore(Move(SavePlace(..))) = support.ask_request(ending)
    as "a connection that ends in the world saves the place"
  let #(state, waiting) =
    support.answer(state:, taken: ending, outcome: step.NoAnswerInTime)
  assert !rule_support.stops(waiting) && rule_support.asked(waiting) == None
    as "a save that is not answered at an end is asked again after a wait, within the end's time"
  let #(_, ended) =
    support.feed(
      state:,
      event: step.OwnEvent(step.TimerFired(connection_state.end_deadline_timer)),
    )
  assert rule_support.stops(ended)
    as "a save that is not answered by the end's deadline ends the connection"
  assert found(stored:) == before as "a load finds the earlier place"
  account_store_support.stop(stored.store)
}

pub fn a_termination_during_the_leave_or_the_join_leaves_the_previous_save_to_the_next_login_test() -> Nil {
  use <- owned_test.run(120_000)
  list.each(
    [
      #("the leave is out", fn(stored) { going(stored:) }),
      #("the join is out", fn(stored) { joining(stored:) }),
    ],
    fn(row) {
      let stored = account_store_support.stored_holding(worn: [], items: [])
      let before = found(stored:)
      let #(state, _) = row.1(stored)
      let #(_, ended) =
        support.feed(state:, event: step.OwnEvent(step.PeerClosed))
      assert rule_support.asked(ended) == None
        as { row.0 <> ": no request is run on the store" }
      assert rule_support.stops(ended) as row.0
      assert found(stored:) == before
        as {
          row.0
          <> ": a load finds the last save's place, level, experience and quests, not the commanded ones"
        }
      account_store_support.stop(stored.store)
    },
  )
}
