//// The account currencies a quest turn-in gives (`genesis_prime/character/quest/quest_account_currency_reward`,
//// taken through `genesis_prime/character/quest/quest_turn_in`). Expected values come from these places.
//// - `Quest2Reward.quest2RewardTypeId` 7: the object is an AccountCurrencyType id and the amount
////   is `objectAmount`; the native reward builder `0x140665c80` passes type 7 to Lua unchanged
////   and Dialog.lua 376 to 406 shows it as `eAccountCurrencyType`.
//// - `AccountCurrencyType`: the client's rows are 1 to 9 and 11 to 18, none for 0, 10 or 19.
//// - The client's table has 10 type 7 rows over 6 quests, all fixed amounts: quests 10525 and
////   10526 give 1 of currency 6, quests 10600 and 10601 give 100 each of 15, 16 and 17, and
////   quests 10604 and 10605 give 5000 of 18.
//// - Server choices, marked: the rows of one currency add into one change (no real quest has two),
////   the request lists its changes in ascending currency id (the statement takes its row locks in
////   that order), and the store's answer is the arbiter of a total two sessions of one account may
////   write.
//// - Fixture rows: Quest2Reward 9494 is quest 10525's row (currency 6 for 1); 9857 is quest
////   10604's (currency 18 for 5000); 9849, 9850 and 9851 are quest 10600's (currencies 15, 16 and
////   17 for 100 each).

import character/quest/quest_turn_in_support as support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/account_currency
import genesis_prime/character/quest/quest_account_currency_reward.{Rewarded}
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/vendor/vendor_trade.{Log}
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/id.{AccountCurrencyTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward, Quest2Reward}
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
import support/client_tables
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// The Quest2Reward rows of a quest, in record order.
fn rows_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> List(Quest2Reward) {
  list.filter(quest2_reward.all(tables), fn(row) { row.quest2_id == quest_id })
}

/// A row of a quest no table holds, fixed (flags 0).
fn row(
  type_number type_number: Int,
  object_id object_id: Int,
  amount amount: Int,
) -> Quest2Reward {
  Quest2Reward(
    id: 1,
    quest2_id: 1,
    quest2_reward_type_id: type_number,
    object_id:,
    object_amount: amount,
    flags: 0,
  )
}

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
        given: rows_of(tables:, quest_id:),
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
  assert changes([row(7, 15, 5), row(7, 15, 7)])
    == [AccountCurrencyChange(account_currency_type_id: 15, amount: 12)]
    as "two rows of currency 15 give one change, the sum of both"
  assert changes([row(7, 16, 10), row(7, 15, 20)])
    == [
      AccountCurrencyChange(account_currency_type_id: 16, amount: 10),
      AccountCurrencyChange(account_currency_type_id: 15, amount: 20),
    ]
    as "rows of 16 then 15 give two changes in that order"
  assert changes([row(7, 16, 10), row(7, 15, 20), row(7, 16, 1)])
    == [
      AccountCurrencyChange(account_currency_type_id: 16, amount: 11),
      AccountCurrencyChange(account_currency_type_id: 15, amount: 20),
    ]
    as "a currency keeps the place of its first row, and its later row adds into that change"
  assert changes([row(7, 15, 0)]) == []
    as "a row of 0 adds nothing, so it gives no change"
  assert changes([
      row(3, 4, 9),
      row(1, 4, 9),
      row(2, 4, 9),
      row(7, 6, 4),
      row(10, 4, 9),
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
        place: connection_support.entry_place(),
        health: None,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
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
      turn_in: no_change.0,
      items: [],
      currencies: support.credits(total: 0),
      account_currencies: account_currency.from_held(held: [
        HeldAccountCurrency(account_currency_type_id: 6, amount: 3),
      ]),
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
  let effects = fn(answered: quest_turn_in.Answered) {
    let assert quest_turn_in.Saved(rewards:, then:, ..) = answered
      as "the store's answer is saved"
    #(rewards, then)
  }
  assert effects(saved([], [#(15, 100), #(16, 100), #(17, 100)]))
    == effects(saved([], [#(15, 999), #(16, 1), #(17, 5)]))
    as "no frame carries an account total: the client is not told"
}

pub fn an_account_currency_reward_with_no_account_currency_type_row_is_left_out_with_its_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // AccountCurrencyType has rows 1 to 9 and 11 to 18, so 0, 10 and 19 name none.
  let none = [0, 10, 19]
  assert quest_account_currency_reward.rewarded(
      tables:,
      given: list.map(none, fn(id) { row(7, id, 100) }),
    )
    == Rewarded(changes: [], left_out: none)
    as "currencies 0, 10 and 19 give no change and are left out, in row order"
  assert quest_account_currency_reward.rewarded(tables:, given: [
      row(7, 10, 100),
      row(7, 6, 1),
      row(7, 19, 100),
    ])
    == Rewarded(
      changes: [AccountCurrencyChange(account_currency_type_id: 6, amount: 1)],
      left_out: [10, 19],
    )
    as "a row with a type row is given beside one that is left out"
  // The turn-in keeps the "currency reward" line for them: quest 10600's three rows name 0, 10
  // and 19.
  use tables <- support.with_changes(changes: [
    support.receiving(10_600),
    #("Quest2Reward", 9849, [#("objectId", Integer(0))]),
    #("Quest2Reward", 9850, [#("objectId", Integer(10))]),
    #("Quest2Reward", 9851, [#("objectId", Integer(19))]),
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

pub fn every_type_7_row_names_an_account_currency_type_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client's tables: every quest's type 7 rows go through the rule. Each gives its
  // amount, summed by currency in row order, and none is left out for want of an
  // AccountCurrencyType row.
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
          <> ", which has no AccountCurrencyType row"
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
  assert problems == [] as "every type 7 row names a currency the table has"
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
