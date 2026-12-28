//// The currencies besides credits a quest turn-in gives (`genesis_prime/character/quest/quest_currency_reward`,
//// taken through `genesis_prime/character/quest/quest_turn_in`). Expected values come from these places.
//// - `Quest2Reward.quest2RewardTypeId` 3: the object is a currency type and the amount is
////   `objectAmount`; the native reward builder `0x140665c80` passes type 3 to Lua unchanged
////   (Dialog.lua 376 to 406 shows it).
//// - `CurrencyType`: the client's rows are 1 to 7 and 9 to 14, none for 8; 2 is Renown, 3 Elder
////   Gems, 4 Crafting Voucher, 5 Prestige, 6 Shade's Eve, 7 Glory, 9 Winterfest.
//// - `GetCurrencyCap.entitlement_14` (`0x1403b59f0`): every character holds entitlement 14, so
////   a currency's cap is its CurrencyType `capAmount` (Prestige 12,000, Shade's Eve 5,000,
////   Winterfest 5,000), and Renown, whose `capAmount` is 0, has none.
//// - `opcode.0x919`: the message sets the client's amount of the currency of kind type - 1 to a
////   total, and the client keeps types 1 to 14. `opcode.0xdd`: the message prints "You receive
////   X" for a gain (type, amount, signature amount 0 from the server) and changes no total.
//// - Fixture rows: Quest2Reward 4443 is quest 7980's one row (type 3, currency 2, amount 150);
////   quest 9741's rows are one of type 3 (currency 3, amount 10) and one of type 1; 7282 is
////   currency 4 for 10, 9855 currency 5 for 250, 9760 currency 6 for 25, 9849 currency 7 for
////   100 and 9758 currency 9 for 10.
//// - Spell4Effects rows 104215 (GuildPerk 18, reputation), 107054 (19, renown) and 107055 (20,
////   money) raise by 0.1. That the money bonus is for looted money alone is the server's
////   choice.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/item/currency
import genesis_prime/character/quest/quest_currency_reward.{Rewarded}
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained.{CurrencyGained}
import genesis_prime/data/message/float32
import genesis_prime/data/message/reputation_changed.{ReputationChanged}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{CurrencyChange, HeldCurrency}
import gleam/int
import gleam/list
import gleam/option.{None}
import support/character_support
import support/client_tables
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Float, Integer}
import support/vendor_support
import tools/owned_test
import unitest

/// The quests whose one type 3 row of another currency the fixture holds: the quest, the
/// currency's name, its CurrencyType id and the row's amount.
const currency_quests = [
  #(7980, "Renown", 2, 150),
  #(9741, "Elder Gems", 3, 10),
  #(7282, "Crafting Voucher", 4, 10),
  #(9855, "Prestige", 5, 250),
  #(9760, "Shade's Eve", 6, 25),
  #(9849, "Glory", 7, 100),
  #(9758, "Winterfest", 9, 10),
]

/// The currencies held: these amounts, and no row for any other type.
fn holding(amounts amounts: List(#(Int, Int))) -> currency.Currencies {
  currency.from_held(
    held: list.map(amounts, fn(amount) {
      HeldCurrency(currency_type_id: amount.0, amount: amount.1)
    }),
  )
}

pub fn a_type_3_reward_of_a_currency_adds_its_amount_to_that_currency_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  list.each(currency_quests, fn(entry) {
    let #(quest_id, name, currency_type_id, amount) = entry
    // A character holding none of it, and one holding 40.
    list.each([0, 40], fn(held) {
      assert quest_currency_reward.rewarded(
          tables:,
          given: support.reward_rows_of(tables:, quest_id:),
          held: holding(amounts: [#(currency_type_id, held)]),
        )
        == Rewarded(
          changes: [
            CurrencyChange(currency_type_id:, held:, after: held + amount),
          ],
          left_out: [],
        )
        as {
          "quest "
          <> int.to_string(quest_id)
          <> ": the row of "
          <> name
          <> " adds its amount to the held "
          <> int.to_string(held)
        }
    })
  })
}

pub fn a_currency_reward_stops_at_the_currency_cap_and_the_change_is_what_was_gained_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // The quest, the currency, the amount held, the total after and the amount gained.
  let cases = [
    #(
      7980,
      2,
      4900,
      5050,
      150,
      "Renown has capAmount 0: no cap, so it passes a trial account's 5000",
    ),
    #(9855, 5, 11_900, 12_000, 100, "Prestige stops at its capAmount 12000"),
    #(
      7282,
      4,
      1_000_000,
      1_000_010,
      10,
      "Crafting Voucher has capAmount 0: no cap",
    ),
    #(9741, 3, 1_000_000, 1_000_010, 10, "Elder Gems has capAmount 0: no cap"),
    #(9849, 7, 1_000_000, 1_000_100, 100, "Glory has capAmount 0: no cap"),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, currency_type_id, held, after, gained, why) = entry
    let rewarded =
      quest_currency_reward.rewarded(
        tables:,
        given: support.reward_rows_of(tables:, quest_id:),
        held: holding(amounts: [#(currency_type_id, held)]),
      )
    assert rewarded.changes
      == [CurrencyChange(currency_type_id:, held:, after:)]
      as why
    assert after - held == gained
      as { why <> ": the change is what was gained, not the row's amount" }
  })
}

pub fn rewards_of_one_currency_add_into_one_change_and_each_currency_keeps_its_row_order_test() -> Nil {
  use <- owned_test.run(10_000)
  // Server choice, marked: no real quest has two non-credit rows. The client's builder hands
  // each row to the dialog and the 0x919 it receives carries an absolute total, so one total
  // for each currency is what it reads.
  let tables = fixture_tables.shared()
  let changes = fn(given, held) {
    quest_currency_reward.rewarded(tables:, given:, held:).changes
  }
  assert changes(
      [support.reward_row(3, 4, 5), support.reward_row(3, 4, 7)],
      holding(amounts: [#(4, 3)]),
    )
    == [CurrencyChange(currency_type_id: 4, held: 3, after: 15)]
    as "two rows of currency 4 give one change, the held amount plus both"
  assert changes(
      [support.reward_row(3, 5, 10), support.reward_row(3, 2, 20)],
      holding(amounts: []),
    )
    == [
      CurrencyChange(currency_type_id: 5, held: 0, after: 10),
      CurrencyChange(currency_type_id: 2, held: 0, after: 20),
    ]
    as "rows of 5 then 2 give two changes in that order"
  assert changes(
      [
        support.reward_row(3, 5, 10),
        support.reward_row(3, 2, 20),
        support.reward_row(3, 5, 1),
      ],
      holding(amounts: []),
    )
    == [
      CurrencyChange(currency_type_id: 5, held: 0, after: 11),
      CurrencyChange(currency_type_id: 2, held: 0, after: 20),
    ]
    as "a currency keeps the place of its first row, and its later row adds into that change"
  assert changes(
      [support.reward_row(3, 5, 7000), support.reward_row(3, 5, 7000)],
      holding(amounts: []),
    )
    == [CurrencyChange(currency_type_id: 5, held: 0, after: 12_000)]
    as "the rows add first and the cap applies to the sum: 14,000 of Prestige stops at 12,000"
  assert changes(
      [
        support.reward_row(3, 1, 50),
        support.reward_row(1, 4, 9),
        support.reward_row(2, 4, 9),
        support.reward_row(7, 4, 9),
        support.reward_row(3, 6, 4),
      ],
      holding(amounts: []),
    )
    == [CurrencyChange(currency_type_id: 6, held: 0, after: 4)]
    as "credits, an item, reputation and an account currency are not these changes"
}

pub fn the_turn_in_request_carries_each_currencys_held_and_after_amounts_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 7980: Renown 150. The character holds 1000 credits and 40 Renown.
  use tables <- support.with_changes(changes: [support.receiving(7980)])
  let scene =
    support.Scene(
      ..support.scene(quest_id: 7980),
      credits: 1000,
      other_currencies: [HeldCurrency(currency_type_id: 2, amount: 40)],
    )
  let #(turn_in, _) = support.asked(scene:, tables:)
  let assert store.Items(store.TurnInQuest(
    currencies:,
    credits_held:,
    credits_after:,
    ..,
  )) =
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
  assert currencies
    == [CurrencyChange(currency_type_id: 2, held: 40, after: 190)]
    as "the currency list holds Renown with the amount held and the amount after"
  assert credits_held == 1000 && credits_after == 1000
    as "the credits stay in their own fields: quest 7980 pays none (its difficulty 6 has cash multiplier 0)"
}

/// The frames the store's answer `TurnedIn` to the scene's turn-in on these tables sends
/// after the items, and the currencies it leaves.
fn after_saving(
  scene scene: support.Scene,
  tables tables: table_store.Tables,
  perks perks: List(Int),
) -> #(List(Frame), currency.Currencies) {
  let #(asked, _) = support.asked(scene:, tables:)
  let asker = support.asker(scene:)
  let turn_in =
    quest_turn_in.with_bonus(
      turn_in: asked,
      bonus: guild_perk_bonus.of(tables:, perks:),
      standings: asker.standings,
      base_faction: asker.factions.base,
      tables:,
    )
  let assert quest_turn_in.Saved(then:, currencies:, ..) =
    support.answered(
      support.Answering(
        ..support.answering(
          turn_in:,
          answer: store.TurnedIn(
            credits: turn_in.credits_after,
            made: [],
            account_currencies: [],
          ),
        ),
        currencies: support.held_currencies(scene:),
      ),
    )
    as "the store's answer is saved"
  #(vendor_support.frames(effects: then), currencies)
}

pub fn a_saved_turn_in_sets_each_currency_total_and_sends_its_frames_after_credits_and_before_reputation_test() -> Nil {
  use <- owned_test.run(10_000)
  // Renown (kind 1) on quest 7980 and Prestige (kind 4) on quest 9855, each with 500 credits
  // and a reputation of 40 with faction 260 added through the quest's own columns. The last
  // row is a member whose guild has the reputation, renown and money perks active.
  let cases = [
    #(7980, 2, 40, [], 150, 40.0),
    #(9855, 5, 100, [], 250, 40.0),
    #(7980, 2, 40, [18, 19, 20], 165, 44.0),
  ]
  list.each(cases, fn(entry) {
    let #(quest_id, currency_type_id, held, perks, amount, reputation_gain) =
      entry
    use tables <- support.with_changes(changes: [
      support.receiving(quest_id),
      #("Quest2", quest_id, [
        #("reward_cashOverride", Integer(500)),
        #("faction2IdRewardReputation00", Integer(260)),
        #("rewardReputationOverride00", Float(40.0)),
      ]),
    ])
    let scene =
      support.Scene(
        ..support.scene(quest_id:),
        credits: 1000,
        other_currencies: [HeldCurrency(currency_type_id:, amount: held)],
      )
    let #(frames, saved) = after_saving(scene:, tables:, perks:)
    assert list.map(frames, fn(frame) { frame.message_id })
      == [
        currency_changed.message_id,
        currency_gained.message_id,
        currency_changed.message_id,
        currency_gained.message_id,
        reputation_changed.message_id,
        0x035C,
      ]
      as "credits' 0x919 and 0xDD, the currency's 0x919 and 0xDD, the 0x1A5, then the 0x35C"
    let assert [credits_total, credits_gain, total, gain, reputation, _] =
      frames
    assert currency_changed.decode(credits_total.body)
      == Ok(CurrencyChanged(kind: 0, total: 1500, field_3: 0, field_4: 0))
      as "opcode.0x919: the credits are kind 0, and their total is 1000 plus 500"
    assert currency_gained.decode(credits_gain.body)
      == Ok(CurrencyGained(
        currency_type_id: 1,
        amount: 500,
        signature_amount: 0,
      ))
      as "opcode.0xdd: the credits' gain"
    assert currency_changed.decode(total.body)
      == Ok(CurrencyChanged(
        kind: currency_type_id - 1,
        total: held + amount,
        field_3: 0,
        field_4: 0,
      ))
      as "opcode.0x919: the kind is the currency type minus 1, and the total is the held amount plus the gain"
    assert currency_gained.decode(gain.body)
      == Ok(CurrencyGained(currency_type_id:, amount:, signature_amount: 0))
      as "opcode.0xdd: the type, the amount gained, signature 0"
    assert reputation_changed.decode(reputation.body)
      == Ok(ReputationChanged(
        faction_id: 260,
        delta: float32.to_bits(value: reputation_gain),
      ))
      as "opcode.0x1a5: faction 260 and the gain as float32 bits"
    assert currency.held(currencies: saved, currency_type_id:) == held + amount
      as "the state's currencies hold the new total"
    assert currency.credits(currencies: saved) == 1500
      as "and the credits theirs"
  })
}

pub fn a_currency_reward_the_client_has_no_row_for_is_left_out_with_its_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  // CurrencyType has rows 1 to 7 and 9 to 14: none for 8, for 0 or for 15 (the client keeps
  // types 1 to 14: it logs and drops kinds 14 to 21 of a 0x919, `opcode.0x919`).
  list.each([8, 0, 15], fn(currency_type_id) {
    assert quest_currency_reward.rewarded(
        tables:,
        given: [support.reward_row(3, currency_type_id, 10)],
        held: holding(amounts: []),
      )
      == Rewarded(changes: [], left_out: [currency_type_id])
      as {
        "a row of currency "
        <> int.to_string(currency_type_id)
        <> " gives no change and is left out"
      }
  })
  assert quest_currency_reward.rewarded(
      tables:,
      given: [
        support.reward_row(3, 8, 10),
        support.reward_row(3, 4, 5),
        support.reward_row(3, 15, 1),
        support.reward_row(3, 1, 50),
      ],
      held: holding(amounts: []),
    )
    == Rewarded(
      changes: [CurrencyChange(currency_type_id: 4, held: 0, after: 5)],
      left_out: [8, 15],
    )
    as "a currency with a row is given and the ones without are left out, in row order; credits are neither"
}

pub fn a_currency_whose_total_does_not_change_sends_no_frames_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  assert quest_currency_reward.rewarded(
      tables:,
      given: [support.reward_row(3, 5, 250), support.reward_row(3, 2, 150)],
      held: holding(amounts: [#(5, 12_000)]),
    )
    == Rewarded(
      changes: [CurrencyChange(currency_type_id: 2, held: 0, after: 150)],
      left_out: [],
    )
    as "Prestige held at its cap of 12,000 gives no change, and the Renown beside it does"
  // Quest 9855 for a character holding 12,000 Prestige: the turn-in asks for no change of it,
  // and the only 0x919 and 0xDD are those of the quest's credits.
  use tables <- support.with_changes(changes: [support.receiving(9855)])
  let scene =
    support.Scene(..support.scene(quest_id: 9855), other_currencies: [
      HeldCurrency(currency_type_id: 5, amount: 12_000),
    ])
  let #(turn_in, _) = support.asked(scene:, tables:)
  assert turn_in.currencies == []
    as "the turn-in holds no change for the capped Prestige"
  let #(frames, _) = after_saving(scene:, tables:, perks: [])
  let assert [total, gain, state] = frames
    as "opcode.0x919: nothing changes at the cap, so one total and one gain, the credits', then the 0x35C"
  let assert Ok(changed) = currency_changed.decode(total.body)
  assert #(total.message_id, changed.kind) == #(0x0919, 0)
    as "opcode.0x919: kind 0 is credits, so no total of Prestige is sent"
  assert #(gain.message_id, state.message_id) == #(0x00DD, 0x035C)
}

/// What is wrong with a type 3 row of a currency but credits, taken from a character holding
/// none of it: the row must name a currency the server keeps and give one change of its amount.
fn problem_of(
  tables tables: table_store.Tables,
  row row: Quest2Reward,
) -> Result(String, Nil) {
  let rewarded =
    quest_currency_reward.rewarded(
      tables:,
      given: [row],
      held: holding(amounts: []),
    )
  let described = "Quest2Reward " <> int.to_string(row.id)
  case list.contains(kept_currencies, row.object_id), rewarded {
    False, _ ->
      Ok(
        described
        <> " names currency "
        <> int.to_string(row.object_id)
        <> ", which is not one of 2 to 7 and 9",
      )
    True, Rewarded(changes: [change], left_out: [])
      if change.after == row.object_amount
    -> Error(Nil)
    True, _ -> Ok(described <> " does not give one change of its amount")
  }
}

/// The currencies the client's type 3 rows name besides credits, each with a CurrencyType row.
const kept_currencies = [2, 3, 4, 5, 6, 7, 9]

pub fn every_type_3_row_of_another_currency_names_a_kept_currency_and_every_quest_gives_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client's tables: every type 3 row of a currency but credits goes through the rule from
  // a character holding none. Each names a currency the server keeps (2 to 7 and 9), gives
  // one change of the row's amount, and is not left out.
  let tables = client_tables.shared()
  let rows =
    list.filter(quest2_reward.all(tables), fn(row) {
      row.quest2_reward_type_id == 3 && row.object_id != 1
    })
  assert list.unique(list.map(rows, fn(row) { row.object_id }))
    |> list.sort(int.compare)
    == kept_currencies
    as "the client's rows name each of the seven currencies and no other"
  assert list.filter_map(rows, fn(row) { problem_of(tables:, row:) }) == []
    as "every type 3 row of another currency gives its amount of a kept currency"
}
