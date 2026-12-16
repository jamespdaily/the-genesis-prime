//// The tables a quest's turn-in reads. Expected values come from the fixture's rows
//// (the client's own tables) and from the client's IsRewardChoiceOffered (`0x140551c60`).
////
//// Quest 2909 has the choice rows 2368 (Item2 13005) and 2369 (Item2 6998) and the fixed
//// row 2370. Item2 13005 has no row in the table; a Quest2Reward row names its object by
//// a plain number, so the tables load all the same.

import character/quest/quest_turn_in_support as support
import genesis_prime/character/quest/communicator
import genesis_prime/character/quest/quest_tradeskill_reward
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_trade.{Log}
import genesis_prime/data/table/id.{
  Item2Id, Quest2RewardId, TradeskillId, TradeskillTierId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/client_tables
import tools/owned_test
import unitest

pub fn reward_choice_without_an_item_row_is_not_offered_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- support.with_changes(changes: [support.receiving(2909)])
  let assert Ok(missing) = quest2_reward.get(tables:, id: Quest2RewardId(2368))
    as "the tables load with the choice row 2368"
  assert quest2_reward.quest2_id(missing).value == 2909
  assert missing.object_id == 13_005
  assert item2.get(tables:, id: Item2Id(13_005)) == Error(Nil)
    as "Item2 13005 has no row"
  let choosing = fn(reward_id) {
    support.Scene(..support.scene(quest_id: 2909), reward_id:)
  }
  let #(effects, logged) = support.refused(scene: choosing(2368), tables:)
  let assert [Log(level: LogWarning, text:)] = effects
    as "the choice without an item row is refused with a log line and nothing sent"
  assert string.contains(text, "not a choice the player is offered")
    as "it is refused as a choice that is not offered, not for what placing its item finds"
  assert set.size(logged) == 1
  let #(_, _) = support.asked(scene: choosing(2369), tables:)
  Nil
}

/// The quests of the client's tables the server completes that have a Quest2Reward row
/// satisfying `of_kind`, in id order.
fn completed_by_server_with_a_reward_row(
  tables tables: table_store.Tables,
  of_kind of_kind: fn(Quest2Reward) -> Bool,
) -> List(Int) {
  let with_rows =
    quest2_reward.all(tables)
    |> list.filter(of_kind)
    |> list.map(fn(reward) { reward.quest2_id })
    |> set.from_list
  quest2.all(tables)
  |> list.filter(fn(quest) {
    set.contains(with_rows, quest.id)
    && communicator.completed_by_server(tables:, quest:)
  })
  |> list.map(fn(quest) { quest.id })
  |> list.sort(by: int.compare)
}

pub fn ten_quests_the_server_completes_offer_a_reward_choice_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // A Quest2Reward row of flags bit 0 is a choice (IsRewardChoiceOffered `0x140551c60`).
  // No dialog lets the player pick one when the server completes the quest, so the rule
  // gives these quests their fixed rows only: the list is pinned here so that a client
  // update that adds one is seen.
  let tables = client_tables.shared()
  assert completed_by_server_with_a_reward_row(tables:, of_kind: fn(reward) {
      int.bitwise_and(reward.flags, 1) != 0
    })
    == [2909, 3489, 3696, 3697, 3724, 3725, 5297, 6596, 7008, 7019]
}

pub fn thirty_four_quests_the_server_completes_give_tradeskill_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Quest2RewardType 4 is tradeskill experience: a fixed row of it is refused for a character
  // with no active entry of its tier row's tradeskill (the client's reader), and given to one
  // that holds it. The expected experience of each entry below is worked from the rows with
  // integer arithmetic (the percent of the tier's questXp, cut to a whole number) and not by the
  // rule's own float rule, so a row where the two differ is seen here.
  let tables = client_tables.shared()
  let quests =
    completed_by_server_with_a_reward_row(
      tables:,
      of_kind: is_fixed_tradeskill_experience,
    )
  assert list.length(quests) == 34
  list.each(quests, fn(quest_id) {
    let fixed =
      list.filter(
        support.reward_rows_of(tables:, quest_id:),
        is_fixed_tradeskill_experience,
      )
    let needed =
      list.filter_map(fixed, fn(reward) {
        tradeskill_book.needed_by(tables:, reward:)
      })
      |> list.unique
      |> list.sort(by: int.compare)
    let book =
      list.map(needed, fn(tradeskill_id) {
        HeldTradeskill(tradeskill_id:, experience: 100, active: True)
      })
    let expected =
      list.map(needed, fn(tradeskill_id) {
        let gained =
          list.fold(fixed, 0, fn(sum, reward) {
            case tradeskill_book.needed_by(tables:, reward:) {
              Ok(id) if id == tradeskill_id ->
                sum + exact_share(tables:, reward:)
              _ -> sum
            }
          })
        HeldTradeskill(tradeskill_id:, experience: 100 + gained, active: True)
      })
      |> list.filter(fn(entry) { entry.experience != 100 })
    let rewarded =
      quest_tradeskill_reward.rewarded(tables:, given: fixed, book:)
    assert rewarded.left_out == []
      as { "quest " <> int.to_string(quest_id) <> " leaves no row out" }
    assert list.sort(rewarded.changes, fn(a, b) {
        int.compare(a.tradeskill_id, b.tradeskill_id)
      })
      == expected
      as {
        "quest "
        <> int.to_string(quest_id)
        <> " changes the entry of each tradeskill its rows name by the rows' shares, and none whose rows give 0"
      }
  })
}

fn is_fixed_tradeskill_experience(reward: quest2_reward.Quest2Reward) -> Bool {
  reward.quest2_reward_type_id == 4 && int.bitwise_and(reward.flags, 1) == 0
}

/// The share of the tier's questXp a type 4 row gives, in integer arithmetic: the whole of it
/// for an amount of 100, otherwise the percent cut to a whole number.
fn exact_share(
  tables tables: table_store.Tables,
  reward reward: Quest2Reward,
) -> Int {
  let assert Ok(tier) =
    tradeskill_tier.get(tables:, id: TradeskillTierId(reward.object_id))
    as "the row names a TradeskillTier row"
  reward.object_amount * tier.quest_xp / 100
}

pub fn every_fixed_type_4_row_names_a_tier_row_and_an_amount_the_client_formula_gives_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // `0x140557000` reads the TradeskillTier row a type 4 row's objectId names and tests the list
  // for that row's tradeSkillId; a row of flags bit 0 is a choice, which it never tests. The
  // amount rule `0x1405be210` reads `objectAmount` as a percent of the tier's questXp: the amounts
  // of the client's rows are 50, 75, 100, 125, 166 and 275, and for each the float rule of the
  // server gives the integer share (checked against integer arithmetic).
  let tables = client_tables.shared()
  let fixed =
    list.filter(quest2_reward.all(tables), is_fixed_tradeskill_experience)
  assert fixed != []
    as "the client's rows hold fixed tradeskill experience rows"
  list.each(fixed, fn(reward) {
    let named = "Quest2Reward " <> int.to_string(reward.id)
    let assert Ok(tier) =
      tradeskill_tier.get(tables:, id: TradeskillTierId(reward.object_id))
      as { named <> " names a TradeskillTier row" }
    assert tradeskill_book.needed_by(tables:, reward:)
      == Ok(tier.trade_skill_id)
      as { named <> " needs the tradeskill of its tier row" }
    assert list.contains([50, 75, 100, 125, 166, 275], reward.object_amount)
      as { named <> " has an amount the client's table uses" }
    assert quest_tradeskill_reward.quest_experience(tables:, reward:)
      == exact_share(tables:, reward:)
      as {
        named
        <> " gives the percent of its tier's questXp, cut to a whole number"
      }
  })
}

pub fn the_type_5_row_names_a_tradeskill_a_trainer_can_teach_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client has one type 5 row (Quest2Reward 3793, quest 6380). Its object is a Tradeskill id
  // (`0x140665c80`), and the Tradeskill row's flags have neither the hobby bit nor the bit of a
  // tradeskill learned at once, so a trainer teaches it and the reward learns it as a trainer does.
  let tables = client_tables.shared()
  let grants =
    list.filter(quest2_reward.all(tables), fn(reward) {
      reward.quest2_reward_type_id == 5
    })
  assert grants != [] as "the client's rows hold a type 5 row"
  list.each(grants, fn(reward) {
    let named = "Quest2Reward " <> int.to_string(reward.id)
    let assert Ok(row) =
      tradeskill.get(tables:, id: TradeskillId(reward.object_id))
      as { named <> " names a Tradeskill row" }
    assert tradeskill_book.trainable(row:)
      as { named <> " names a tradeskill a trainer can teach" }
    assert quest_tradeskill_reward.rewarded(tables:, given: [reward], book: [])
      == quest_tradeskill_reward.Rewarded(
        changes: [
          HeldTradeskill(
            tradeskill_id: reward.object_id,
            experience: 0,
            active: True,
          ),
        ],
        left_out: [],
      )
      as { named <> " learns the tradeskill for a character with none" }
  })
}
