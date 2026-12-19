//// What a turn-in does with each kind of Quest2Reward row (`genesis_prime/character/quest/quest_turn_in`).
//// Expected values come from these places, and never from the helpers that build the input.
//// - `Quest2Reward.quest2RewardTypeId`: the type of a row is 1 an item, 2 reputation, 3 money
////   whose object is a currency type, 4 tradeskill experience, 5 a new tradeskill, 7 an
////   account currency, 10 rotation essence; no row of the client has type 6. The client's
////   native code reads only whether the type is 1 (`0x140551c60`); the rest go to Lua
////   (`0x140665c80`).
//// - `lua.Money.CodeEnumCurrencyType`: currency 1 is the credits.
//// - `0x140557000`: a fixed TradeSkillXp row refuses the turn-in for a player with no learned
////   tradeskill; a type 5 row is not refused (the server's choice, `quest_turn_in`'s own rule).
////   The tradeskill rewards themselves are tested in `quest_tradeskill_reward_rule_test`.
//// - The lines a turn-in leaves out are the server's own text, one per kind, in the order
////   reputation, currency, rotation, tradeskill, contract, each saying the server does not
////   give that reward.
//// - Quest 10520 is the quest Dorian Walker receives: no Quest2Reward row, difficulty 6
////   whose cashRewardMultiplier is 0, so it pays no credits of its own; its rows are
////   added here, each a copy of Quest2Reward 2471 with the cells named.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/vendor/vendor_trade.{Log}
import genesis_prime/data/table/id.{Item2Id, Quest2Id, Quest2RewardId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store.{HeldTradeskill, NewStack, Placed}
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

const quest_id = 10_520

/// The first id of the rows a test adds: above the client's Quest2Reward ids and within the
/// 15 bits of the message's reward id.
const first_added_id = 32_001

/// One Quest2Reward row: its type, object, amount and flags.
type Reward {
  Reward(type_number: Int, object_id: Int, amount: Int, flags: Int)
}

/// Runs the body on tables where quest 10520 has the rewards, in this order.
fn with_rewards(
  rewards rewards: List(Reward),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let rows =
    list.index_fold(rewards, fixture_tables.rows(), fn(rows, reward, index) {
      case
        fixture_tables.add(
          rows:,
          table: "Quest2Reward",
          copy_of: 2471,
          id: first_added_id + index,
          with: [
            #("quest2Id", Integer(quest_id)),
            #("quest2RewardTypeId", Integer(reward.type_number)),
            #("objectId", Integer(reward.object_id)),
            #("objectAmount", Integer(reward.amount)),
            #("flags", Integer(reward.flags)),
          ],
        )
      {
        Ok(added) -> added
        Error(refusal) -> panic as fixture_tables.describe(refusal)
      }
    })
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// The scene of the turn-in: the choice row is the first of flags 1, else no choice.
fn scene_for(rewards rewards: List(Reward)) -> support.Scene {
  let choice =
    list.index_map(rewards, fn(reward, index) { #(reward, index) })
    |> list.find(fn(entry) { { entry.0 }.flags == 1 })
  case choice {
    Ok(#(_, index)) ->
      support.Scene(
        ..support.scene(quest_id:),
        reward_id: first_added_id + index,
      )
    Error(Nil) -> support.scene(quest_id:)
  }
}

/// The turn-in the store is asked to save, and the lines logged for what it leaves out.
fn turned_in(
  rewards rewards: List(Reward),
) -> #(quest_turn_in.TurnIn, List(String)) {
  use tables <- with_rewards(rewards)
  let assert quest_turn_in.Asks(turn_in:, effects:, ..) =
    support.taken(scene: scene_for(rewards:), tables:)
    as "the turn-in passes every check, so the store is asked"
  let lines =
    list.map(effects, fn(effect) {
      let assert Log(level: LogWarning, text:) = effect
        as "each left-out line is a warning the first time"
      text
    })
  #(turn_in, lines)
}

pub fn a_fixed_tradeskill_experience_reward_declines_the_turn_in_and_a_new_tradeskill_does_not_test() -> Nil {
  use <- owned_test.run(10_000)
  let fixed = fn(type_number, object_id) {
    [Reward(type_number:, object_id:, amount: 1, flags: 0)]
  }
  {
    use tables <- with_rewards(fixed(4, 1))
    let #(effects, _) =
      support.refused(scene: support.scene(quest_id:), tables:)
    let assert [Log(level: LogWarning, text:)] = effects
      as "0x140557000: a fixed type 4 row refuses the turn-in with one warning"
    assert string.contains(text, "fixed tradeskill experience reward")
      as "the refusal names the reward"
  }
  let #(turn_in, lines) = turned_in(rewards: fixed(5, 21))
  assert lines == []
    as "a fixed type 5 row does not refuse the turn-in, and the tradeskill it names is learned, so no line"
  assert turn_in.tradeskills == [HeldTradeskill(21, 0, True)]
    as "the turn-in asks the store to save the learned entry"
  let #(_, lines) = turned_in(rewards: fixed(5, 99))
  assert lines
    == [
      "quest 10520 has a reward of the tradeskill 99, which the character does not learn: the Tradeskill table has no row for it; the turn-in goes on without it",
    ]
    as "a fixed type 5 row of a tradeskill the book does not take does not refuse the turn-in; the line says why"
}

/// How a turn-in with a fixed tradeskill experience row ends, as the player meets it.
type Ending {
  /// Declined with the one warning of the refused tradeskill reward.
  Declined
  /// The store is asked, with the credits the turn-in pays and the lines it logs for the
  /// rewards it leaves out.
  Goes(credits: Int, left_out: List(String))
}

/// How a turn-in or a server completion ended: the one warning of a refusal must be the
/// tradeskill's, and the lines of a turn-in that goes on are all its warnings.
fn ending_of(taken taken: quest_turn_in.Taken) -> Ending {
  let texts = fn(effects) {
    list.map(effects, fn(effect) {
      let assert Log(level: LogWarning, text:) = effect
        as "each line is a warning the first time"
      text
    })
  }
  case taken {
    quest_turn_in.Refused(effects:, ..) -> {
      let assert [text] = texts(effects)
        as "a refusal is one warning and nothing sent"
      assert string.contains(text, "fixed tradeskill experience reward")
        as "the refusal names the reward"
      Declined
    }
    quest_turn_in.Asks(turn_in:, effects:, ..) ->
      Goes(
        credits: turn_in.credits_after - turn_in.credits_held,
        left_out: texts(effects),
      )
  }
}

pub fn a_fixed_tradeskill_experience_row_declines_the_turn_in_unless_its_tradeskill_is_held_active_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x140557000` refuses a fixed type 4 row when the character's list holds no active entry of
  // the tradeskill the row's TradeskillTier row names: tier 1 names tradeskill 1 (the committed
  // rows). The client tests no choice row (`Quest2Reward.quest2RewardTypeId.4`), and goes on
  // when the tier row is missing. The server completes a quest no creature receives itself,
  // since the client never sends 0x35D for it, so its check mirrors the client's.
  let tier_1 = Reward(type_number: 4, object_id: 1, amount: 1, flags: 0)
  let chosen_left_out = [
    "quest 10520 has a tradeskill reward the server does not give; the turn-in goes on without it",
  ]
  let held = fn(tradeskill_id, active) {
    [HeldTradeskill(tradeskill_id:, experience: 0, active:)]
  }
  let taking = fn(rewards, book) {
    use tables <- with_rewards(rewards)
    ending_of(taken: support.taken(
      scene: support.Scene(..scene_for(rewards:), tradeskills: book),
      tables:,
    ))
  }
  list.each(
    [
      #(
        [tier_1],
        [],
        Declined,
        "a character with no tradeskill is refused, as the rule has always refused it",
      ),
      #(
        [tier_1],
        held(1, True),
        Goes(credits: 0, left_out: []),
        "an active entry of the tier row's tradeskill lets the turn-in go on, and its experience is given: no line",
      ),
      #(
        [tier_1],
        held(1, False),
        Declined,
        "an entry that is not active does not count",
      ),
      #(
        [tier_1],
        held(12, True),
        Declined,
        "an active entry of another tradeskill does not count",
      ),
      #(
        [tier_1, Reward(type_number: 3, object_id: 1, amount: 50, flags: 0)],
        held(1, True),
        Goes(credits: 50, left_out: []),
        "the credits are given and the tradeskill experience too: no warning",
      ),
      #(
        [Reward(..tier_1, flags: 1)],
        [],
        Goes(credits: 0, left_out: chosen_left_out),
        "a choice row of type 4 is never refused: the client tests no choice row, and the server leaves it out",
      ),
      // No client row of type 4 names a tier id with no TradeskillTier row, so the row is made
      // here: the client's check starts at the tier row and goes on when it is missing.
      #(
        [Reward(..tier_1, object_id: 9999)],
        [],
        Goes(credits: 0, left_out: []),
        "a tier id with no row is not refused, and gives 0 as the client's amount rule does",
      ),
    ],
    fn(row) {
      let #(rewards, book, expected, why) = row
      assert taking(rewards, book) == expected as why
    },
  )
  // Quest 5084 (flags 0x8008, no creature receives it; Quest2Reward 2471 is its fixed type 4
  // row of tier 1, and difficulty 6 pays no credits and no experience) is one the server
  // completes.
  let completing = fn(book) {
    use tables <- support.with_changes(changes: [])
    ending_of(taken: support.server_taken(
      scene: support.Scene(..support.scene(quest_id: 5084), tradeskills: book),
      tables:,
    ))
  }
  assert completing([]) == Declined
    as "the server's completion with no tradeskill is refused, the quest stays Achieved"
  assert completing(held(1, True)) == Goes(credits: 0, left_out: [])
    as "the server's completion with an active entry of tradeskill 1 goes on and gives its experience"
  assert completing(held(1, False)) == Declined
    as "an entry that is not active does not count for the server's completion either"
}

pub fn only_money_of_currency_1_pays_credits_test() -> Nil {
  use <- owned_test.run(10_000)
  let paid = fn(object_id) {
    let #(turn_in, _) =
      turned_in(rewards: [
        Reward(type_number: 3, object_id:, amount: 50, flags: 0),
      ])
    turn_in.credits_after - turn_in.credits_held
  }
  assert paid(1) == 50
    as "lua.Money.CodeEnumCurrencyType: currency 1 is the credits, and the quest's own credits are 0 (difficulty 6)"
  assert paid(2) == 0 as "currency 2 is Renown, not credits"
  assert paid(4) == 0 as "currency 4 is not credits"
  assert paid(0) == 0 as "no currency is not credits"
}

pub fn item_rewards_of_one_item_add_together_and_place_in_order_of_first_appearance_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 6998 holds 100 to a stack and 179 holds one (`quest_turn_in_test`). A reputation
  // and a money row give no item, so they place nothing.
  let #(turn_in, _) =
    turned_in(rewards: [
      Reward(type_number: 2, object_id: 6998, amount: 9, flags: 0),
      Reward(type_number: 1, object_id: 6998, amount: 2, flags: 0),
      Reward(type_number: 3, object_id: 179, amount: 9, flags: 0),
      Reward(type_number: 1, object_id: 179, amount: 1, flags: 0),
      Reward(type_number: 1, object_id: 6998, amount: 3, flags: 0),
    ])
  assert turn_in.placed
    == [
      Placed(Item2Id(6998), grow: [], make: [
        NewStack(
          location: 1,
          bag_index: 0,
          stack_count: 5,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: option.None,
            refund: option.None,
          ),
        ),
      ]),
      Placed(Item2Id(179), grow: [], make: [
        NewStack(
          location: 1,
          bag_index: 1,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: option.None,
            refund: option.None,
          ),
        ),
      ]),
    ]
    as "the two rows of 6998 are one stack of 5, placed first; 179 follows; the reputation and money rows name 6998 and 179 as objects and place nothing"
}

pub fn each_reward_kind_the_turn_in_leaves_out_is_worded_without_an_issue_and_keeps_its_key_test() -> Nil {
  use <- owned_test.run(60_000)
  let left_out = fn(rewards: List(Reward)) {
    use tables <- with_rewards(rewards)
    let assert quest_turn_in.Asks(effects:, logged:, ..) =
      support.taken(scene: scene_for(rewards:), tables:)
      as "the turn-in passes every check, so the store is asked"
    #(
      list.map(effects, fn(effect) {
        let assert Log(text:, ..) = effect as "each line is a log"
        text
      }),
      set.to_list(logged),
    )
  }
  let said = fn(kind: String) {
    "quest 10520 has "
    <> kind
    <> " the server does not give; the turn-in goes on without it"
  }
  // The reward rows, the key each logs under, the kind its text names and why.
  let cases = [
    #(
      [Reward(type_number: 3, object_id: 8, amount: 1, flags: 0)],
      "currency reward",
      "a reward of a currency but credits",
      "type 3 of currency 8, which the client has no CurrencyType row for, is a reward of a currency but credits",
    ),
    #(
      [Reward(type_number: 7, object_id: 0, amount: 1, flags: 0)],
      "currency reward",
      "a reward of a currency but credits",
      "type 7 of account currency 0, which the client has no AccountCurrencyType row for, is a reward of a currency but credits",
    ),
    #(
      [Reward(type_number: 10, object_id: 1, amount: 1, flags: 0)],
      "rotation essence reward",
      "a rotation essence reward",
      "type 10 for a level 1 character, below the level 50 every RewardRotationEssence row needs, is still left out",
    ),
    #(
      [Reward(type_number: 4, object_id: 1, amount: 1, flags: 1)],
      "tradeskill reward kind",
      "a tradeskill reward",
      "type 4 chosen is left out with the tradeskill line",
    ),
    #(
      [Reward(type_number: 5, object_id: 1, amount: 1, flags: 1)],
      "tradeskill reward kind",
      "a tradeskill reward",
      "type 5 chosen is left out with it too",
    ),
  ]
  list.each(cases, fn(row) {
    let #(rewards, key, kind, reason) = row
    assert left_out(rewards) == #([said(kind)], [key]) as reason
  })
  assert left_out([Reward(type_number: 3, object_id: 1, amount: 1, flags: 0)])
    == #([], [])
    as "a credits reward is given, not left out"
  assert left_out([Reward(type_number: 3, object_id: 4, amount: 1, flags: 0)])
    == #([], [])
    as "a reward of currency 4 (Crafting Voucher), which has a CurrencyType row, is given, not left out"
  assert left_out([Reward(type_number: 1, object_id: 179, amount: 1, flags: 0)])
    == #([], [])
    as "an item reward is placed, not left out"
  assert left_out([Reward(type_number: 6, object_id: 1, amount: 1, flags: 0)])
    == #(
      [
        "quest 10520 has a reward of type 6, which the client's tables do not name for the server; the turn-in goes on without it",
      ],
      ["unknown reward type"],
    )
    as "no row of the client has type 6: the one line names the number"
  let #(together, _) =
    left_out([
      Reward(type_number: 6, object_id: 1, amount: 1, flags: 0),
      Reward(type_number: 10, object_id: 1, amount: 1, flags: 0),
      Reward(type_number: 7, object_id: 0, amount: 1, flags: 0),
      Reward(type_number: 5, object_id: 1, amount: 1, flags: 1),
      Reward(type_number: 4, object_id: 1, amount: 1, flags: 1),
    ])
  assert together
    == [
      said("a reward of a currency but credits"),
      said("a rotation essence reward"),
      said("a tradeskill reward"),
      "quest 10520 has a reward of type 6, which the client's tables do not name for the server; the turn-in goes on without it",
    ]
    as "one line for each kind in the order currency, rotation, tradeskill, and the unknown type last, whatever the order of the rows"
  use tables <- support.with_changes(changes: [
    #("Quest2", quest_id, [#("flags", Integer(0x80000))]),
  ])
  let assert quest_turn_in.Asks(effects:, logged:, ..) =
    support.taken(scene: support.scene(quest_id:), tables:)
    as "a contract quest is turned in"
  assert effects == [Log(level: LogWarning, text: said("a contract reward"))]
    as "Quest2 flag 0x80000 is a contract, whose reward is left out"
  assert set.to_list(logged) == ["contract reward"]
}

/// Item2 12078 holds flags 0x4000, a deprecated item; Item2 179 is an ordinary item the other
/// tests place.
const deprecated = 12_078

const plain = 179

/// The turn-in of the rewards with the choice row at `chosen` (its index in the list) named by
/// the message, or reward id 0 for none: the taken result.
fn taken_choosing(
  rewards rewards: List(Reward),
  chosen chosen: option.Option(Int),
  body body: fn(quest_turn_in.Taken) -> a,
) -> a {
  use tables <- with_rewards(rewards)
  let scene = case chosen {
    option.Some(index) ->
      support.Scene(
        ..support.scene(quest_id:),
        reward_id: first_added_id + index,
      )
    option.None -> support.scene(quest_id:)
  }
  body(support.taken(scene:, tables:))
}

/// The item2 ids a turn-in places, in order.
fn placed_ids(turn_in turn_in: quest_turn_in.TurnIn) -> List(Int) {
  list.map(turn_in.placed, fn(placed) {
    let Placed(Item2Id(item2_id), ..) = placed
    item2_id
  })
}

pub fn reward_rows_hold_no_stand_in_test() -> Nil {
  // deadline: the client's whole tables are read once
  use <- owned_test.run(60_000)
  use <- unitest.tags(["real_tables"])
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let deprecated_row = fn(reward) {
    quest_turn_in.is_deprecated_item(tables:, reward:)
  }
  let deprecated_rows = list.filter(quest2_reward.all(tables), deprecated_row)
  assert list.length(deprecated_rows) == 26
    as "the client's Quest2Reward holds 26 item rows of a deprecated item (measured 2026-12-10), so the sweep has rows to refuse"
  let with_deprecated_choice =
    list.filter(quest2.all(tables), fn(quest) {
      list.any(
        quest_turn_in.choices_of(tables:, quest_id: quest.id),
        deprecated_row,
      )
    })
  assert list.map(with_deprecated_choice, fn(quest) { quest.id })
    == [3696, 3697, 8117]
    as "the client's quests with a deprecated item among their choices (measured 2026-12-10)"
  assert list.all(with_deprecated_choice, fn(quest) {
    list.all(
      quest_turn_in.choices_of(tables:, quest_id: quest.id),
      deprecated_row,
    )
  })
    as "each holds only deprecated choices, so the window the client shows names no real item the turn-in could give instead"
}

pub fn fixed_stand_in_reward_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  use taken <- taken_choosing(
    rewards: [
      Reward(type_number: 1, object_id: deprecated, amount: 1, flags: 0),
      Reward(type_number: 1, object_id: plain, amount: 1, flags: 0),
    ],
    chosen: option.None,
  )
  let assert quest_turn_in.Asks(turn_in:, effects:, ..) = taken
    as "the turn-in completes: a deprecated item among the fixed rows does not refuse it"
  assert placed_ids(turn_in:) == [plain]
    as "the fixed deprecated item 12078 is dropped and the other reward 179 still arrives"
  assert effects == [] as "nothing the player sees is left out"
}

pub fn choice_stand_in_not_offered_test() -> Nil {
  use <- owned_test.run(10_000)
  let rewards = [
    Reward(type_number: 1, object_id: deprecated, amount: 1, flags: 1),
    Reward(type_number: 1, object_id: plain, amount: 1, flags: 1),
  ]
  use taken <- taken_choosing(rewards:, chosen: option.Some(1))
  let assert quest_turn_in.Asks(turn_in:, ..) = taken
    as "the other choice is offered and taken"
  assert placed_ids(turn_in:) == [plain] as "choosing 179 places 179 alone"
  use named <- taken_choosing(rewards:, chosen: option.Some(0))
  let assert quest_turn_in.Refused(..) = named
    as "a client that names the deprecated choice while another is left is refused, as for any id not offered"
  Nil
}

pub fn all_stand_in_choices_offer_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let rewards = [
    Reward(type_number: 1, object_id: plain, amount: 1, flags: 0),
    Reward(type_number: 1, object_id: deprecated, amount: 1, flags: 1),
    Reward(type_number: 1, object_id: deprecated, amount: 2, flags: 1),
  ]
  let completes = fn(chosen) {
    use taken <- taken_choosing(rewards:, chosen:)
    let assert quest_turn_in.Asks(turn_in:, ..) = taken
      as "the turn-in completes with the fixed rows only"
    placed_ids(turn_in:)
  }
  assert completes(option.Some(1)) == [plain]
    as "a client that names one of the deprecated choices gets the fixed rows and nothing for the choice"
  assert completes(option.Some(2)) == [plain]
    as "likewise the second deprecated choice"
}

pub fn a_reward_row_with_no_quest_row_is_never_reached_by_a_turn_in_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client attaches a Quest2Reward row to the quest object of its quest2Id and skips a
  // row whose quest2Id has no quest object, with no error (`0x1405a7c90.rewards`). The row
  // here is a fixed type 4 row that refuses quest 10520's turn-in when filed under it
  // (above), filed under a quest id no Quest2 row has.
  let orphan_quest = 4_000_000
  let plain = fixture_tables.shared()
  let assert quest_turn_in.Asks(turn_in: without, ..) =
    support.taken(scene: support.scene(quest_id:), tables: plain)
    as "quest 10520 passes every check on the fixture's own tables"
  let assert Ok(rows) =
    fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "Quest2Reward",
      copy_of: 2471,
      id: first_added_id,
      with: [
        #("quest2Id", Integer(orphan_quest)),
        #("quest2RewardTypeId", Integer(4)),
        #("objectId", Integer(1)),
        #("objectAmount", Integer(1)),
        #("flags", Integer(0)),
      ],
    )
    as "the fixture takes a reward row filed under a quest id no Quest2 row has"
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  assert quest2.get(tables:, id: Quest2Id(orphan_quest)) == Error(Nil)
    as "no Quest2 row has the orphan's quest id"
  assert result.is_ok(quest2_reward.get(
    tables:,
    id: Quest2RewardId(first_added_id),
  ))
    as "the row is in the table"
  assert support.reward_rows_of(tables:, quest_id:)
    == support.reward_rows_of(tables: plain, quest_id:)
    as "quest 10520's own reward rows are the same with the orphan row in the table"
  let assert quest_turn_in.Asks(turn_in: with, ..) =
    support.taken(scene: support.scene(quest_id:), tables:)
    as "the orphan's refusing reward is not reached: quest 10520 is taken"
  assert with == without
    as "the turn-in of quest 10520 asks the store the same with the orphan row in the table"
}
