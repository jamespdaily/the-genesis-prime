//// The rotation essence a quest turn-in gives (`genesis_prime/character/quest/rotation_essence_reward`,
//// taken through `genesis_prime/character/quest/quest_turn_in`). Expected values come from these places.
//// - `Quest2Reward.quest2RewardTypeId` 10 is rotation essence: the client shows each essence of
////   its rotation as `trunc(objectAmount x multiplier)` (`0x140667790`), and the multiplier is
////   1.0 without a reward property 38, so the amount is the row's `objectAmount`.
////   `RewardRotationEssence` holds no amount.
//// - `RewardRotationEssence`: 20 rows (ids 5 to 24) over AccountCurrencyType ids 15, 16, 17 and
////   18 in turn, every row with `minPlayerLevel` 50 (`worldDifficultyFlags` 1 or 2, which the
////   pool ignores). `0x140639c80` applies the same level test to the Lua rotation list; the
////   quest path (`0x140638ad0`) reads no level, so the level gate of a quest's pick is the
////   server's marked guess.
//// - The client's table has 86 type 10 rows over 86 quests, every `objectId` 0: 24 on 68 rows,
////   40 on 16 and 240 on 2. Quest 7068's row is 9761 (24), quest 9373's is 9831 (40) and quest
////   8859's is 9829 (240).
//// - Server choices, marked: the pool is the distinct currencies of the rows the level allows in
////   ascending id; the pick is the pool's `rotation.at` of the day number `reset_time / 86_400`
////   (the way `good_contract` picks the day's contracts), the reset time being the one the
////   server told the client; a type 10 change joins a type 7 change of the same currency. The
////   client has no rule for any of the three.
//// - Quest 10600's rows are 9849 to 9851 (type 7, currencies 15, 16 and 17 for 100 each) and
////   quest 10604's is 9857 (currency 18 for 5000); no real quest has a type 7 and a type 10 row,
////   so a test of both moves row 9831 (quest 9373's type 10 row for 40) to the quest.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/rotation_essence_reward.{Rewarded}
import genesis_prime/character/reward/rotation
import genesis_prime/character/vendor/vendor_trade.{Log}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store.{AccountCurrencyChange}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/coverage/gaps
import tools/coverage_support
import tools/owned_test
import unitest

/// The seconds in a day.
const day = 86_400

pub fn the_essence_pool_is_the_distinct_currencies_of_rows_the_characters_level_allows_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let assert Ok(open) = rotation.from_ids(ids: [15, 16, 17, 18])
    as "the four currencies are a rotation"
  assert rotation_essence_reward.pool(tables:, level: 50) == Ok(open)
    as "a level 50 character's pool is 15, 16, 17 and 18, once each of the 20 rows' currencies, in id order"
  assert rotation_essence_reward.pool(tables:, level: 80) == Ok(open)
    as "a higher level has the same pool: no row has a higher minPlayerLevel"
  assert rotation_essence_reward.pool(tables:, level: 49) == Error(Nil)
    as "a level 49 character's pool is empty: every row needs level 50"
  assert rotation_essence_reward.pool(tables:, level: 1) == Error(Nil)
    as "a level 1 character's pool is empty too"
}

pub fn the_essence_pick_stays_the_same_within_a_daily_reset_and_moves_on_at_the_next_test() -> Nil {
  use <- owned_test.run(10_000)
  // Server choice, marked: the client has no schedule. Day 4 of the clock is the first of a
  // cycle of the pool's four currencies (4 % 4 = 0), so its first pick is currency 15.
  let tables = fixture_tables.shared()
  let picked = fn(reset_time) {
    rotation_essence_reward.picked(tables:, level: 50, reset_time:)
  }
  let first_day = 4 * day
  let reset = first_day + 10 * 3600
  assert picked(reset) == Ok(15)
    as "a reset in day 4 picks the pool's first currency"
  assert picked(reset + 3600) == Ok(15)
    as "an hour later, in the same day, the pick is the same"
  assert picked(first_day + day - 1) == Ok(15)
    as "the last second of the day still picks it"
  assert picked(first_day + day) == Ok(16)
    as "the first second of day 5 picks the next currency"
  assert picked(reset + 2 * day) == Ok(17)
  assert picked(reset + 3 * day) == Ok(18)
  assert picked(reset + 4 * day) == Ok(15)
    as "after four days the pick is back at the first currency"
  assert picked(0) == Ok(15)
    as "a told reset of 0, none told yet, picks the first currency"
  assert rotation_essence_reward.picked(tables:, level: 49, reset_time: reset)
    == Error(Nil)
    as "a level with an empty pool has no pick"
}

pub fn a_type_10_reward_gives_the_rows_objectamount_of_the_picked_essence_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // The quest and the amount of its type 10 row (`0x140667790`: `trunc(objectAmount x 1.0)`).
  let cases = [
    #(7068, 24, "quest 7068 gives 24 (Quest2Reward 9761)"),
    #(9373, 40, "quest 9373 gives 40 (Quest2Reward 9831)"),
    #(8859, 240, "quest 8859 gives 240 (Quest2Reward 9829)"),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, amount, why) = entry
    let given = support.reward_rows_of(tables:, quest_id:)
    assert list.length(given) == 1 as { why <> " and has no other row" }
    assert rotation_essence_reward.rewarded(
        tables:,
        given:,
        level: 50,
        reset_time: 4 * day,
      )
      == Rewarded(
        changes: [AccountCurrencyChange(account_currency_type_id: 15, amount:)],
        left_out: [],
      )
      as { why <> " of the day's pick, currency 15 on day 4" }
    assert rotation_essence_reward.rewarded(
        tables:,
        given:,
        level: 50,
        reset_time: 5 * day,
      )
      == Rewarded(
        changes: [AccountCurrencyChange(account_currency_type_id: 16, amount:)],
        left_out: [],
      )
      as { why <> " of the next day's pick, currency 16 on day 5" }
  })
}

pub fn a_type_10_reward_joins_the_account_change_of_a_type_7_reward_of_the_same_currency_test() -> Nil {
  use <- owned_test.run(60_000)
  // Server choice, marked: no real quest has both a type 7 and a type 10 row (measured over the
  // 6 type 7 quests). The turn-in's account changes are what its request carries.
  let account_changes = fn(quest_id, moved_row) {
    use tables <- support.with_changes(changes: [
      support.receiving(quest_id),
      #("Quest2Reward", 9831, [#("quest2Id", Integer(moved_row))]),
    ])
    let #(turn_in, _) =
      support.asked(
        scene: support.Scene(..support.scene(quest_id:), level: 50),
        tables:,
      )
    turn_in.account_currencies
  }
  assert account_changes(10_600, 10_600)
    == [
      AccountCurrencyChange(account_currency_type_id: 15, amount: 100),
      AccountCurrencyChange(account_currency_type_id: 16, amount: 100),
      AccountCurrencyChange(account_currency_type_id: 17, amount: 140),
    ]
    as "quest 10600's 100 of currency 17 and the 40 of the essence picked at the entry's reset 1745488800 (day 20202, the third of the pool 15, 16, 17, 18: currency 17) are one change of 140"
  assert account_changes(10_604, 10_604)
    == [
      AccountCurrencyChange(account_currency_type_id: 18, amount: 5000),
      AccountCurrencyChange(account_currency_type_id: 17, amount: 40),
    ]
    as "quest 10604's 5000 of currency 18 and the essence of currency 17 are two changes, the type 7 one first"
}

pub fn a_type_10_reward_for_a_character_below_every_rows_level_gives_nothing_and_logs_its_line_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let given = support.reward_rows_of(tables:, quest_id: 7068)
  assert rotation_essence_reward.rewarded(
      tables:,
      given:,
      level: 49,
      reset_time: 4 * day,
    )
    == Rewarded(changes: [], left_out: [9761])
    as "a level 49 character gets no change, and Quest2Reward 9761 is left out"
  // The turn-in keeps its line: quest 10600's three type 7 rows are given beside it.
  use tables <- support.with_changes(changes: [
    support.receiving(10_600),
    #("Quest2Reward", 9831, [#("quest2Id", Integer(10_600))]),
  ])
  let assert quest_turn_in.Asks(turn_in:, effects:, logged:) =
    support.taken(
      scene: support.Scene(..support.scene(quest_id: 10_600), level: 49),
      tables:,
    )
    as "the turn-in passes every check, so the store is asked"
  assert effects
    == [
      Log(
        level: LogWarning,
        text: "quest 10600 has a rotation essence reward the server does not give; the turn-in goes on without it",
      ),
    ]
    as "one line, for the essence"
  assert set.to_list(logged) == ["rotation essence reward"]
  assert turn_in.account_currencies
    == [
      AccountCurrencyChange(account_currency_type_id: 15, amount: 100),
      AccountCurrencyChange(account_currency_type_id: 16, amount: 100),
      AccountCurrencyChange(account_currency_type_id: 17, amount: 100),
    ]
    as "the type 7 rows are given, and the essence adds nothing"
}

pub fn every_type_10_row_gives_its_amount_of_an_essence_for_a_level_50_character_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client's tables: every type 10 row goes through the rule at level 50 and the reset of
  // day 4, which picks currency 15; the pick ignores `objectId`, which is 0 on every row, and
  // the test fails if a row names an object, so that the pick is then decided again.
  let tables = client_tables.shared()
  let type_10 =
    list.filter(quest2_reward.all(tables), fn(reward) {
      reward.quest2_reward_type_id == 10
    })
  assert list.length(type_10) == 86
    && dict.size(
      dict.from_list(
        list.map(type_10, fn(reward) { #(reward.quest2_id, reward.id) }),
      ),
    )
    == 86
    as "the client's table holds 86 type 10 rows over 86 quests"
  let amounts =
    list.fold(type_10, dict.new(), fn(counts, reward) {
      dict.upsert(counts, reward.object_amount, add_one)
    })
  assert dict.to_list(amounts) |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    == [#(24, 68), #(40, 16), #(240, 2)]
    as "the amounts are 24 on 68 rows, 40 on 16 rows and 240 on 2 rows"
  let problems =
    list.flat_map(type_10, fn(reward) {
      let rewarded =
        rotation_essence_reward.rewarded(
          tables:,
          given: [reward],
          level: 50,
          reset_time: 4 * day,
        )
      let named = "Quest2Reward " <> int.to_string(reward.id)
      list.flatten([
        case rewarded.changes {
          [AccountCurrencyChange(account_currency_type_id: 15, amount:)]
            if amount == reward.object_amount
          -> []
          _ -> [named <> " does not give its amount of currency 15"]
        },
        case rewarded.left_out {
          [] -> []
          _ -> [named <> " is left out for a level 50 character"]
        },
        case reward.object_id {
          0 -> []
          object -> [
            named
            <> " names object "
            <> int.to_string(object)
            <> ", which the pick ignores",
          ]
        },
      ])
    })
  assert problems == []
    as "every type 10 row gives its amount of the picked essence"
}

/// One more than the count found so far.
fn add_one(found: option.Option(Int)) -> Int {
  case found {
    option.Some(count) -> count + 1
    option.None -> 1
  }
}

pub fn an_essence_whose_currency_has_no_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(_) = fixture_tables.load(rows: fixture_tables.rows())
    as "the fixture's rows load"
  // AccountCurrencyType has rows 15 to 18 and no row 19: an essence of currency 19 would add to
  // an account's totals a currency the client has no row for, so the load fails instead.
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "RewardRotationEssence",
      id: 5,
      with: [#("accountCurrencyTypeId", Integer(19))],
    )
    as "the fixture holds RewardRotationEssence 5"
  assert fixture_tables.load(rows:)
    == Error(table_store.RowMissing(
      from_table: "RewardRotationEssence",
      column: "accountCurrencyTypeId",
      to_table: "AccountCurrencyType",
      id: 19,
    ))
}

pub fn the_multiplier_fact_is_stated_by_one_gap_entry_of_the_registry_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries = gaps.registry()
  assert gaps.breaches(entries) == []
    as "the gap sentences hold no change-log word and are not blank"
  let sentence =
    coverage_support.the_one_entry_holding(entries:, words: [
      "kind 3",
      "multiplier",
    ])
  assert list.any(rotation_essence_reward.gaps(), fn(entry) {
      entry.missing == sentence
    })
    as "the one entry is the rotation essence reward's"
  // One row per word: what the sentence says, from the client's multiplier sources
  // (`Quest2Reward.quest2RewardTypeId.10.multiplier_sources`).
  let says = [
    #(
      "kind 3",
      "the zone rotation's kind 3 entry is one source of a multiplier",
    ),
    #("0x7CA", "the message that carries it"),
    #("38", "reward property 38 is the other source"),
    #("0x92C", "the message that carries the property"),
    #("1.0", "the multiplier the client uses while neither is sent"),
  ]
  coverage_support.assert_sentence_says(
    sentence:,
    says:,
    place: "the multiplier entry",
  )
  // And what it no longer claims: an ignored multiplier.
  let avoids = [
    #(
      "ignore",
      "the server does not ignore a multiplier the client applies: there is none",
    ),
    #("no multiplier", "the client applies 1.0, not no multiplier"),
  ]
  list.each(avoids, fn(row) {
    assert !string.contains(string.lowercase(sentence), row.0)
      as { "the sentence avoids \"" <> row.0 <> "\": " <> row.1 }
  })
}
