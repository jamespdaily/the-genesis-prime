//// The account currencies a quest turn-in gives (`genesis_prime/character/quest/quest_account_currency_reward`,
//// taken through `genesis_prime/character/quest/quest_turn_in`). Expected values come from these places.
//// - `Quest2Reward.quest2RewardTypeId` 7: the object is an AccountCurrencyType id and the amount
////   is `objectAmount`; the native reward builder `0x140665c80` passes type 7 to Lua unchanged
////   and Dialog.lua 376 to 406 shows it as `eAccountCurrencyType`.
//// - `AccountCurrencyType`: the client's rows are 1 to 9 and 11 to 18, none for 0, 10 or 19. The
////   client keeps a type 7 row only when its currency's row names an AccountItem row in
////   `accountItemId` (`0x1405a7c90.rewards`); 1, 2 and 4 name none (0, and AccountItem has no
////   row 0), and the other 14 name rows that exist.
//// - The client's table has 10 type 7 rows over 6 quests, all fixed amounts: quests 10525 and
////   10526 give 1 of currency 6, quests 10600 and 10601 give 100 each of 15, 16 and 17, and
////   quests 10604 and 10605 give 5000 of 18.
//// - Server choices, marked: the rows of one currency add into one change (no real quest has two),
////   the request lists its changes in ascending currency id (the statement takes its row locks in
////   that order), and the store's answer is the arbiter of a total two sessions of one account may
////   write.
//// - `opcode.0x967`: the message sets the client's total of the account currency to the new total
////   and raises its own Currency loot event for the gain, so a turn-in sends one 0x967 for each
////   account change and no 0xDD (`opcode.0xdd.account_currency`); the two bonus words are 0, which
////   the client reads as no Signature or essence part. Server choices, marked: the frames come
////   after the credits' 0x919 and 0xDD and before the reputation's, and each carries the total
////   the store's answer holds.
//// - Fixture rows: Quest2Reward 9494 is quest 10525's row (currency 6 for 1); 9857 is quest
////   10604's (currency 18 for 5000); 9849, 9850 and 9851 are quest 10600's (currencies 15, 16 and
////   17 for 100 each).

import character/quest/quest_turn_in_support as support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/quest/quest_account_currency_reward.{Rewarded}
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_trade.{Log}
import genesis_prime/data/message/account_currency_set.{AccountCurrencySet}
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained.{CurrencyGained}
import genesis_prime/data/message/reputation_changed.{ReputationChanged}
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/account_item
import genesis_prime/data/table/id.{AccountCurrencyTypeId, AccountItemId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store.{
  AccountCurrencyChange, HeldAccountCurrency,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import gleam/string
import support/character_support
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Float, Integer}
import support/vendor_support
import tools/coverage/gaps
import tools/coverage_support
import tools/owned_test
import unitest

pub fn a_type_7_reward_adds_its_amount_to_the_account_total_of_that_currency_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // The quest, the changes its rows give in row order, and why.
  let cases = [
    #(
      10_525,
      [AccountCurrencyChange(account_currency_type_id: 6, amount: 1)],
      "quest 10525 gives 1 of currency 6 (Quest2Reward 9494)",
    ),
    #(
      10_604,
      [AccountCurrencyChange(account_currency_type_id: 18, amount: 5000)],
      "quest 10604 gives 5000 of currency 18 (Quest2Reward 9857)",
    ),
    #(
      10_600,
      [
        AccountCurrencyChange(account_currency_type_id: 15, amount: 100),
        AccountCurrencyChange(account_currency_type_id: 16, amount: 100),
        AccountCurrencyChange(account_currency_type_id: 17, amount: 100),
      ],
      "quest 10600 gives 100 each of 15, 16 and 17 (Quest2Reward 9849 to 9851), in row order",
    ),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, changes, why) = entry
    assert quest_account_currency_reward.rewarded(
        tables:,
        given: support.reward_rows_of(tables:, quest_id:),
      )
      == Rewarded(changes:, left_out: [])
      as why
  })
}

pub fn rows_of_one_account_currency_add_into_one_change_test() -> Nil {
  use <- owned_test.run(10_000)
  // Server choice, marked: no real quest has two rows of one account currency.
  let tables = fixture_tables.shared()
  let changes = fn(given) {
    quest_account_currency_reward.rewarded(tables:, given:).changes
  }
  assert changes([support.reward_row(7, 15, 5), support.reward_row(7, 15, 7)])
    == [AccountCurrencyChange(account_currency_type_id: 15, amount: 12)]
    as "two rows of currency 15 give one change, the sum of both"
  assert changes([support.reward_row(7, 16, 10), support.reward_row(7, 15, 20)])
    == [
      AccountCurrencyChange(account_currency_type_id: 16, amount: 10),
      AccountCurrencyChange(account_currency_type_id: 15, amount: 20),
    ]
    as "rows of 16 then 15 give two changes in that order"
  assert changes([
      support.reward_row(7, 16, 10),
      support.reward_row(7, 15, 20),
      support.reward_row(7, 16, 1),
    ])
    == [
      AccountCurrencyChange(account_currency_type_id: 16, amount: 11),
      AccountCurrencyChange(account_currency_type_id: 15, amount: 20),
    ]
    as "a currency keeps the place of its first row, and its later row adds into that change"
  assert changes([support.reward_row(7, 15, 0)]) == []
    as "a row of 0 adds nothing, so it gives no change"
  assert changes([
      support.reward_row(3, 4, 9),
      support.reward_row(1, 4, 9),
      support.reward_row(2, 4, 9),
      support.reward_row(7, 6, 4),
      support.reward_row(10, 4, 9),
    ])
    == [AccountCurrencyChange(account_currency_type_id: 6, amount: 4)]
    as "credits, an item, reputation and rotation essence are not these changes"
}

pub fn the_turn_in_request_carries_each_account_currencys_amount_to_add_test() -> Nil {
  use <- owned_test.run(10_000)
  // Server rule, marked: the request holds the type and the amount to add and no held amount,
  // and lists its changes in ascending currency id, whatever the order of the rows.
  let in_request = fn(tables) {
    let #(turn_in, _) =
      support.asked(scene: support.scene(quest_id: 10_600), tables:)
    let assert store.Items(store.TurnInQuest(account_currencies:, ..)) =
      quest_turn_in.request(
        turn_in:,
        account_id: store.AccountId(1),
        character_id: store.character_id(number: 1),
        session_epoch: character_support.epoch(number: 1),
        save_sequence: 1,
        saved_at_unix_ms: 0,
        place: connection_support.entry_place(),
        return_place: None,
        health: None,
        path_experience: character_support.no_path_experience,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        copy: None,
        wear: [],
      )
      as "the request is a turn-in"
    account_currencies
  }
  let ascending = [
    AccountCurrencyChange(account_currency_type_id: 15, amount: 100),
    AccountCurrencyChange(account_currency_type_id: 16, amount: 100),
    AccountCurrencyChange(account_currency_type_id: 17, amount: 100),
  ]
  use tables <- support.with_changes(changes: [support.receiving(10_600)])
  assert in_request(tables) == ascending
    as "quest 10600's rows are 15, 16 and 17, and the request lists them so"
  use tables <- support.with_changes(changes: [
    support.receiving(10_600),
    #("Quest2Reward", 9849, [#("objectId", Integer(17))]),
    #("Quest2Reward", 9851, [#("objectId", Integer(15))]),
  ])
  assert in_request(tables) == ascending
    as "the rows listed 17, 16 and 15 give the request in ascending order"
}

pub fn a_saved_turn_in_sets_each_account_total_from_the_store_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  // Server rule, marked: the store adds the amount to the row it holds and answers with the
  // total, and the answer is the arbiter of a row two sessions of one account may both write.
  use tables <- support.with_changes(changes: [support.receiving(10_600)])
  let #(turn_in, _) =
    support.asked(scene: support.scene(quest_id: 10_600), tables:)
  let saved = fn(held: List(#(Int, Int)), totals: List(#(Int, Int))) {
    quest_turn_in.answered(
      tables: character_tables.shared(),
      turn_in:,
      items: [],
      currencies: support.credits(total: 0),
      account_currencies: account_currency.from_held(
        held: list.map(held, fn(total) {
          HeldAccountCurrency(
            account_currency_type_id: total.0,
            amount: total.1,
          )
        }),
      ),
      tradeskills: [],
      talents: tradeskill_book.Talents(dict.new(), dict.new()),
      answer: store.TurnedIn(
        credits: 0,
        made: [],
        account_currencies: list.map(totals, fn(total) {
          HeldAccountCurrency(
            account_currency_type_id: total.0,
            amount: total.1,
          )
        }),
      ),
      now_unix_ms: 0,
    )
  }
  // What the state holds of currencies 15, 16, 17 and 6 after the save.
  let held_after = fn(answered: quest_turn_in.Answered) {
    let assert quest_turn_in.Saved(account_currencies:, ..) = answered
      as "the store's answer is saved"
    list.map([15, 16, 17, 6], fn(id) {
      account_currency.held(account_currencies:, account_currency_type_id: id)
    })
  }
  assert held_after(saved([], [#(15, 100), #(16, 100), #(17, 100)]))
    == [100, 100, 100, 0]
    as "an account that held none holds the three totals the store answered"
  assert held_after(saved([#(15, 40)], [#(15, 250), #(16, 100), #(17, 100)]))
    == [250, 100, 100, 0]
    as "a changed currency takes the store's total (another session saved 150), not 40 plus 100"
  assert held_after(saved([#(16, 10), #(6, 7)], [#(15, 100), #(17, 100)]))
    == [100, 10, 100, 7]
    as "a currency the answer does not name keeps its held total, one the quest does not give too"
  let no_change = support.asked(scene: support.scene(quest_id: 10_520), tables:)
  let assert quest_turn_in.Saved(account_currencies: left, ..) =
    quest_turn_in.answered(
      tables: character_tables.shared(),
      turn_in: no_change.0,
      items: [],
      currencies: support.credits(total: 0),
      account_currencies: account_currency.from_held(held: [
        HeldAccountCurrency(account_currency_type_id: 6, amount: 3),
      ]),
      tradeskills: [],
      talents: tradeskill_book.Talents(dict.new(), dict.new()),
      answer: store.TurnedIn(credits: 0, made: [], account_currencies: []),
      now_unix_ms: 0,
    )
    as "the store's answer is saved"
  assert account_currency.held(
      account_currencies: left,
      account_currency_type_id: 6,
    )
    == 3
    as "a turn-in with no account change leaves the totals as they were"
}

/// The frames the store's answer `TurnedIn` to the scene's turn-in sends after the items, when
/// the account holds `held` and the store answers with the totals `totals`.
fn frames_after_saving(
  scene scene: support.Scene,
  tables tables: table_store.Tables,
  held held: List(#(Int, Int)),
  totals totals: List(#(Int, Int)),
) -> List(Frame) {
  let #(turn_in, _) = support.asked(scene:, tables:)
  let held_totals = fn(pairs: List(#(Int, Int))) {
    list.map(pairs, fn(total) {
      HeldAccountCurrency(account_currency_type_id: total.0, amount: total.1)
    })
  }
  let assert quest_turn_in.Saved(then:, ..) =
    quest_turn_in.answered(
      tables: character_tables.shared(),
      turn_in:,
      items: [],
      currencies: support.held_currencies(scene:),
      account_currencies: account_currency.from_held(held: held_totals(held)),
      tradeskills: [],
      talents: tradeskill_book.Talents(dict.new(), dict.new()),
      answer: store.TurnedIn(
        credits: turn_in.credits_after,
        made: [],
        account_currencies: held_totals(totals),
      ),
      now_unix_ms: 0,
    )
    as "the store's answer is saved"
  vendor_support.frames(effects: then)
}

pub fn a_saved_turn_in_sends_0x967_with_the_new_total_and_no_0xdd_for_each_account_change_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each quest has 500 credits and a reputation of 40 with faction 260 added through its own
  // columns (its Quest2Reward rows are only type 7). The account holds `held`, the store
  // answers with `totals`, and the frames carry `sent`, in the order of the rows. A total the
  // store answers is not the held amount plus the quest's amount: another session saved too.
  let cases = [
    #(
      10_525,
      [#(6, 40)],
      [#(6, 50)],
      [#(6, 50)],
      "quest 10525 gives 1 of currency 6: the account held 40 and the store answers 50, not 41",
    ),
    #(
      10_600,
      [#(15, 40)],
      [#(15, 250), #(16, 100), #(17, 100)],
      [#(15, 250), #(16, 100), #(17, 100)],
      "quest 10600 gives 100 each of 15, 16 and 17: three frames in row order, each with the store's total",
    ),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, held, totals, sent, why) = entry
    use tables <- support.with_changes(changes: [
      support.receiving(quest_id),
      #("Quest2", quest_id, [
        #("reward_cashOverride", Integer(500)),
        #("faction2IdRewardReputation00", Integer(260)),
        #("rewardReputationOverride00", Float(40.0)),
      ]),
    ])
    let scene = support.Scene(..support.scene(quest_id:), credits: 1000)
    let frames = frames_after_saving(scene:, tables:, held:, totals:)
    assert list.map(frames, fn(frame) { frame.message_id })
      == list.flatten([
        [currency_changed.message_id, currency_gained.message_id],
        list.map(sent, fn(_) { account_currency_set.message_id }),
        [reputation_changed.message_id, 0x035C],
      ])
      as {
        why
        <> ": the credits' 0x919 and 0xDD, one 0x967 for each account change and no other 0xDD, the 0x1A5, then the 0x35C"
      }
    let assert [credits_total, credits_gain, ..rest] = frames
    assert currency_changed.decode(credits_total.body)
      == Ok(CurrencyChanged(kind: 0, total: 1500, field_3: 0, field_4: 0))
      as { why <> ": the credits' total, 1000 plus 500" }
    assert currency_gained.decode(credits_gain.body)
      == Ok(CurrencyGained(
        currency_type_id: 1,
        amount: 500,
        signature_amount: 0,
      ))
      as { why <> ": the credits' gain, the only 0xDD" }
    assert list.map(list.take(rest, list.length(sent)), fn(frame) {
        account_currency_set.decode(frame.body)
      })
      == list.map(sent, fn(total) {
        Ok(AccountCurrencySet(
          account_currency_type_id: total.0,
          total: total.1,
          signature_bonus: 0,
          field_4: 0,
        ))
      })
      as {
        why
        <> ": opcode.0x967 carries the currency and the total the store answered, and 0 in both bonus words"
      }
    let assert [reputation, ..] = list.drop(rest, list.length(sent))
    assert reputation_changed.decode(reputation.body)
      == Ok(ReputationChanged(faction_id: 260, delta: 0x42200000))
      as { why <> ": the reputation's frame follows the account's" }
  })
}

pub fn an_account_currency_reward_with_no_account_currency_type_row_is_left_out_with_its_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // AccountCurrencyType has rows 1 to 9 and 11 to 18, so 0, 10 and 19 name none.
  let none = [0, 10, 19]
  assert quest_account_currency_reward.rewarded(
      tables:,
      given: list.map(none, fn(id) { support.reward_row(7, id, 100) }),
    )
    == Rewarded(changes: [], left_out: none)
    as "currencies 0, 10 and 19 give no change and are left out, in row order"
  assert quest_account_currency_reward.rewarded(tables:, given: [
      support.reward_row(7, 10, 100),
      support.reward_row(7, 6, 1),
      support.reward_row(7, 19, 100),
    ])
    == Rewarded(
      changes: [AccountCurrencyChange(account_currency_type_id: 6, amount: 1)],
      left_out: [10, 19],
    )
    as "a row with a type row is given beside one that is left out"
  // The turn-in keeps the "currency reward" line for them: quest 10600's three rows name 0, 10
  // and 19.
  assert_logged_once_and_not_given(currencies: none)
}

/// Quest 10600's three type 7 rows (Quest2Reward 9849 to 9851) planted to name `currencies`:
/// its turn-in passes every check, logs the "currency reward" line once for the three and
/// asks the store for no change of the account's totals.
fn assert_logged_once_and_not_given(currencies currencies: List(Int)) -> Nil {
  let assert [first, second, third] = currencies
  use tables <- support.with_changes(changes: [
    support.receiving(10_600),
    #("Quest2Reward", 9849, [#("objectId", Integer(first))]),
    #("Quest2Reward", 9850, [#("objectId", Integer(second))]),
    #("Quest2Reward", 9851, [#("objectId", Integer(third))]),
  ])
  let assert quest_turn_in.Asks(turn_in:, effects:, logged:) =
    support.taken(scene: support.scene(quest_id: 10_600), tables:)
    as "the turn-in passes every check, so the store is asked"
  assert effects
    == [
      Log(
        level: LogWarning,
        text: "quest 10600 has a reward of a currency but credits the server does not give; the turn-in goes on without it",
      ),
    ]
    as "one line for the three rows"
  assert set.to_list(logged) == ["currency reward"]
  assert turn_in.account_currencies == []
    as "nothing is asked of the account's totals"
}

pub fn a_type_7_reward_of_a_currency_whose_account_item_id_is_0_is_left_out_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client keeps a type 7 row only when its currency's AccountCurrencyType row names an
  // AccountItem row (`0x1405a7c90.rewards`). The rows of currencies 1, 2 and 4 hold
  // accountItemId 0, and AccountItem has no row 0.
  let tables = fixture_tables.shared()
  list.each([1, 2, 4], fn(currency) {
    let named = "currency " <> int.to_string(currency)
    let assert Ok(row) =
      account_currency_type.get(tables:, id: AccountCurrencyTypeId(currency))
      as { named <> " has an AccountCurrencyType row" }
    assert account_currency_type.account_item_id(row) == AccountItemId(0)
      as { named <> " names no AccountItem row" }
  })
  assert quest_account_currency_reward.rewarded(
      tables:,
      given: list.map([1, 2, 4], fn(id) { support.reward_row(7, id, 100) }),
    )
    == Rewarded(changes: [], left_out: [1, 2, 4])
    as "currencies 1, 2 and 4 have an AccountCurrencyType row and no AccountItem row, so they give no change and are left out"
}

pub fn a_type_7_reward_whose_account_item_row_is_missing_is_left_out_test() -> Nil {
  use <- owned_test.run(10_000)
  // Planted, marked: none of the 14 non-zero accountItemId values in the client's table lacks
  // its AccountItem row, so currency 6 is planted to name row 99999, which no table holds.
  use tables <- support.with_changes(changes: [
    #("AccountCurrencyType", 6, [#("accountItemId", Integer(99_999))]),
  ])
  assert account_item.get(tables:, id: AccountItemId(99_999)) == Error(Nil)
    as "AccountItem has no row 99999"
  assert quest_account_currency_reward.rewarded(tables:, given: [
      support.reward_row(7, 6, 1),
    ])
    == Rewarded(changes: [], left_out: [6])
    as "currency 6 names an AccountItem row the table lacks, so its reward is left out"
}

pub fn a_kept_currency_is_given_beside_one_left_out_for_its_account_item_in_row_order_test() -> Nil {
  use <- owned_test.run(10_000)
  // Currencies 6 and 15 name AccountItem rows (85 and 2764); 1 and 4 name none.
  let tables = fixture_tables.shared()
  assert quest_account_currency_reward.rewarded(tables:, given: [
      support.reward_row(7, 6, 3),
      support.reward_row(7, 1, 5),
      support.reward_row(7, 15, 7),
      support.reward_row(7, 4, 9),
    ])
    == Rewarded(
      changes: [
        AccountCurrencyChange(account_currency_type_id: 6, amount: 3),
        AccountCurrencyChange(account_currency_type_id: 15, amount: 7),
      ],
      left_out: [1, 4],
    )
    as "6 and 15 are given in row order, 1 and 4 are left out in row order"
}

pub fn a_turn_in_with_type_7_rows_of_currencies_1_2_and_4_logs_the_currency_line_once_and_asks_no_total_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 10600's rows planted to currencies 1, 2 and 4: each has an AccountCurrencyType row
  // and no AccountItem row, the same path as the currencies 0, 10 and 19 with no row at all.
  assert_logged_once_and_not_given(currencies: [1, 2, 4])
}

pub fn every_type_7_row_names_a_currency_with_an_account_item_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client keeps a type 7 row at load only when its currency's AccountCurrencyType row
  // names an AccountItem row (`0x1405a7c90.rewards`); each such row grants 1 of that
  // currency and nothing else (`AccountItem.currency_grant_rows`), so all ten type 7 rows
  // and their six quests are kept.
  let tables = client_tables.shared()
  let type_7 =
    list.filter(quest2_reward.all(tables), fn(reward) {
      reward.quest2_reward_type_id == 7
    })
  assert list.length(type_7) == 10 as "the client's table holds 10 type 7 rows"
  let quests = list.map(type_7, fn(reward) { reward.quest2_id }) |> list.unique
  assert list.length(quests) == 6 as "the 10 type 7 rows are on 6 quests"
  let currencies =
    list.map(type_7, fn(reward) { reward.object_id })
    |> list.unique
    |> list.sort(int.compare)
  assert currencies == [6, 15, 16, 17, 18]
    as "the type 7 rows name the currencies 6 and 15 to 18"
  // The AccountItem row each currency names (`AccountCurrencyType.accountItemId`).
  let item_of = [#(6, 85), #(15, 2764), #(16, 2765), #(17, 2766), #(18, 2767)]
  list.each(currencies, fn(currency) {
    let named = "currency " <> int.to_string(currency)
    let assert Ok(currency_row) =
      account_currency_type.get(tables:, id: AccountCurrencyTypeId(currency))
      as { named <> " has an AccountCurrencyType row" }
    let assert Ok(expected_item) = list.key_find(item_of, currency)
    assert account_currency_type.account_item_id(currency_row)
      == AccountItemId(expected_item)
      as { named <> " names AccountItem row " <> int.to_string(expected_item) }
    let assert Ok(item) =
      account_item.get(tables:, id: AccountItemId(expected_item))
      as {
        named <> "'s AccountItem row exists, so the client keeps the reward"
      }
    assert item.account_currency_enum == currency
      as { named <> "'s AccountItem row grants that currency" }
    assert item.account_currency_amount == 1
      as { named <> "'s AccountItem row grants 1" }
    assert item.item2_id == 0 && item.entitlement_id == 0
      as { named <> "'s AccountItem row grants nothing besides the currency" }
  })
}

pub fn every_type_7_row_of_the_client_is_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client's tables: every quest's type 7 rows go through the rule. The client keeps each
  // (every currency has its AccountCurrencyType row and the AccountItem row that row names), so
  // each gives its amount, summed by currency in row order, and none is left out.
  let tables = client_tables.shared()
  let type_7 =
    list.filter(quest2_reward.all(tables), fn(reward) {
      reward.quest2_reward_type_id == 7
    })
  let by_quest =
    list.fold(list.reverse(type_7), dict.new(), fn(by_quest, reward) {
      dict.upsert(by_quest, reward.quest2_id, fn(found) {
        case found {
          option.Some(rows) -> [reward, ..rows]
          option.None -> [reward]
        }
      })
    })
  assert list.length(type_7) == 10 && dict.size(by_quest) == 6
    as "the client's table holds 10 type 7 rows over 6 quests"
  let problems =
    list.flat_map(dict.to_list(by_quest), fn(entry) {
      let #(quest_id, given) = entry
      let rewarded = quest_account_currency_reward.rewarded(tables:, given:)
      let summed =
        list.fold(given, [], fn(sums: List(#(Int, Int)), reward) {
          case list.key_find(sums, reward.object_id) {
            Ok(total) ->
              list.key_set(sums, reward.object_id, total + reward.object_amount)
            Error(Nil) ->
              list.append(sums, [#(reward.object_id, reward.object_amount)])
          }
        })
      list.flatten([
        case
          rewarded.changes
          == list.map(summed, fn(sum) {
            AccountCurrencyChange(
              account_currency_type_id: sum.0,
              amount: sum.1,
            )
          })
        {
          True -> []
          False -> [
            "quest "
            <> int.to_string(quest_id)
            <> " gives "
            <> string_of_changes(rewarded.changes)
            <> " and not the sum of its rows",
          ]
        },
        list.map(rewarded.left_out, fn(currency) {
          "quest "
          <> int.to_string(quest_id)
          <> " rewards account currency "
          <> int.to_string(currency)
          <> ", which the rule leaves out though the client keeps it"
        }),
        list.filter_map(given, fn(reward) {
          case
            account_currency_type.get(
              tables:,
              id: AccountCurrencyTypeId(reward.object_id),
            )
          {
            Ok(_) -> Error(Nil)
            Error(Nil) ->
              Ok(
                "Quest2Reward "
                <> int.to_string(reward.id)
                <> " names account currency "
                <> int.to_string(reward.object_id)
                <> ", which the table lacks",
              )
          }
        }),
      ])
    })
  assert problems == [] as "every type 7 row of the client is kept"
}

/// The changes as one phrase: each currency and the amount it is raised by.
fn string_of_changes(changes: List(store.AccountCurrencyChange)) -> String {
  string.join(
    list.map(changes, fn(change) {
      int.to_string(change.account_currency_type_id)
      <> " by "
      <> int.to_string(change.amount)
    }),
    ", ",
  )
}

pub fn the_signature_gap_says_zero_is_right_while_property_39_is_not_sent_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  assert gaps.breaches(currency.gaps()) == []
    as "the currency gaps hold no change-log word and are not blank"
  assert gaps.breaches(quest_turn_in.gaps()) == []
    as "the turn-in gaps hold no change-log word and are not blank"
  let assert Ok(engine_reason) =
    coverage_support.engine_named("Quest rewards").partial
    |> list.find(fn(partial) { partial.type_number == 7 })
    as "the quest reward engine states a gap for type 7"
  let sentence_with = fn(entries, word) {
    coverage_support.the_one_entry_holding(entries:, words: [word])
  }
  // One row per place that states it: the sentence, and where it is.
  let places = [
    #(sentence_with(currency.gaps(), "Signature"), "the currency gaps"),
    #(sentence_with(quest_turn_in.gaps(), "Signature"), "the turn-in gaps"),
    #(engine_reason.reason, "the quest reward engine's type 7 reason"),
  ]
  // One row per word: what each says, from `opcode.0x967`.
  let says = [
    #("0", "the bonus words are 0"),
    #(
      "property 39",
      "the essence bonus comes from the player's reward property 39",
    ),
    #("chat", "the Signature word only changes the client's chat line"),
  ]
  list.each(places, fn(place) {
    coverage_support.assert_sentence_says(
      sentence: place.0,
      says:,
      place: place.1,
    )
    assert !string.contains(place.0, "never names")
      as {
        place.1
        <> " does not claim the client never names a part: it names none while 0 is sent"
      }
  })
}

pub fn the_turn_in_gaps_hold_no_entry_that_says_the_client_drops_a_type_7_reward_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries = quest_turn_in.gaps()
  assert gaps.breaches(entries) == []
    as "the turn-in gaps hold no change-log word and are not blank"
  // The rule keeps a type 7 reward exactly when the client does (`0x1405a7c90.rewards`), so no
  // entry says the client drops one the server gives.
  assert list.filter(entries, fn(entry) {
      string.contains(entry.missing, "0x1405a7c90")
      && string.contains(entry.missing, "type 7")
    })
    == []
    as "no entry cites the client's loader for a type 7 reward"
}
