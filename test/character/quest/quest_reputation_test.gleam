//// The reputation a quest turn-in gives (`genesis_prime/character/reputation_standing`, taken
//// through `genesis_prime/character/quest/quest_turn_in`). Expected values come from these places.
//// - `0x140665c80` (Lua Quest:GetRewardData) and Dialog.lua 430-439: a Quest2Reward row of type 2
////   has a Faction2 id in objectId and the amount in objectAmount; each of Quest2's
////   `faction2IdRewardReputation00` and `01` gives `rewardReputationOverride` when above 0, else
////   XpPerLevel `baseRepRewardPerLevel` at the quest's conLevel times Quest2Difficulty
////   `repRewardMultiplier` as a 32-bit float, truncated, and none when that is not above 0;
////   the amounts of one faction are added. `0x140551ac0`: a choice row is given only when it is
////   the one chosen.
//// - `0x1403cada0`: the client skips a Faction2 id that has no row. `0x1403cae70`: a delta of 0
////   does nothing, and any other is added to the standing.
//// - Fixture rows: Quest2Reward 3075 is quest 1808's one row (type 2, faction 260, amount 200);
////   quest 3163 (conLevel 8, difficulty 1: repRewardMultiplier 0.25) names faction 609 in its first
////   slot, and XpPerLevel 8's baseRepRewardPerLevel is 376, so it gives 94; quest 1804 (conLevel
////   49, difficulty 3: 1.0) names factions 919 and 905, and XpPerLevel 49 has 333; quest 5261 has
////   seven choice rows and names faction 260; Quest2Difficulty 6 has multiplier 0.
//// - A faction with no saved standing stands at 0, the server's guess: the client's value for it
////   comes from a call no decode has read (`0x1403cae70`).

import character/quest/quest_turn_in_support as support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/reputation_standing.{Gain}
import genesis_prime/character/vendor/vendor_trade.{type Effect, Log, Send}
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/reputation_changed
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/platform/step/step.{LogDebug, LogWarning}
import genesis_prime/platform/store/store.{CurrencyChange, HeldReputation}
import genesis_prime/shared/unit/unit_facts
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import gleam/string
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/client_tables
import support/facts_support
import support/planted_table.{type Cell, Float, Integer}
import support/quest_request_support
import support/quest_walker_support
import support/vendor_support
import tools/owned_test
import unitest

/// One edit of the client's rows: a table, an id and the cells to replace.
type Change =
  #(String, Int, List(#(String, Cell)))

/// The gains of the turn-in of the scene's quest, which Dorian Walker receives, on the tables
/// with these rows changed.
fn gained_in(
  scene scene: support.Scene,
  changes changes: List(Change),
) -> List(reputation_standing.Gain) {
  use tables <- support.with_changes(changes: [
    support.receiving(scene.quest_id),
    ..changes
  ])
  let #(turn_in, _) = support.asked(scene:, tables:)
  turn_in.gains
}

/// The effects after the items of the store's answer `TurnedIn` to the scene's turn-in.
fn after_saving(
  scene scene: support.Scene,
  tables tables: table_store.Tables,
) -> List(Effect) {
  let #(turn_in, _) = support.asked(scene:, tables:)
  let assert quest_turn_in.Saved(then:, ..) =
    quest_turn_in.answered(
      turn_in:,
      items: [],
      currencies: support.credits(total: scene.credits),
      account_currencies: support.no_account_currencies(),
      answer: store.TurnedIn(
        credits: scene.credits,
        made: [],
        account_currencies: [],
      ),
      now_unix_ms: 0,
    )
    as "the store's answer is saved"
  then
}

/// The ids of the messages among the effects.
fn sent_ids(effects effects: List(Effect)) -> List(Int) {
  list.map(vendor_support.frames(effects:), fn(frame) { frame.message_id })
}

pub fn turn_in_gives_a_fixed_type_2_reward_to_its_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 1808's only row, Quest2Reward 3075, is type 2 and fixed (flags 0): faction 260, 200.
  assert gained_in(scene: support.scene(quest_id: 1808), changes: [])
    == [Gain(faction2_id: 260, amount: 200, after: 200.0)]
    as "Dialog.lua 430-439: objectId is the faction, objectAmount the amount; a faction with no saved standing starts at 0"
}

pub fn turn_in_gives_a_chosen_type_2_reward_and_not_an_unchosen_one_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5261 has seven choice rows (flags 1). Two of them become type 2 rows, faction 927
  // for 100 and faction 755 for 50, and the quest's own reputation column is cleared.
  let changes = [
    #("Quest2Reward", 2196, [
      #("quest2RewardTypeId", Integer(2)),
      #("objectId", Integer(927)),
      #("objectAmount", Integer(100)),
    ]),
    #("Quest2Reward", 2213, [
      #("quest2RewardTypeId", Integer(2)),
      #("objectId", Integer(755)),
      #("objectAmount", Integer(50)),
    ]),
    #("Quest2", 5261, [#("faction2IdRewardReputation00", Integer(0))]),
  ]
  let choosing = fn(reward_id) {
    gained_in(
      scene: support.Scene(..support.scene(quest_id: 5261), reward_id:),
      changes:,
    )
  }
  assert choosing(2196) == [Gain(faction2_id: 927, amount: 100, after: 100.0)]
    as "0x140551ac0: the chosen row is given, and the choice row of faction 755 is not"
  assert choosing(2213) == [Gain(faction2_id: 755, amount: 50, after: 50.0)]
    as "the other choice gives its own faction and not the first"
}

pub fn turn_in_adds_two_rows_of_one_faction_into_one_change_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 1808 has the type 2 row of faction 260 for 200; its first Quest2 slot names the same
  // faction with an override of 30.
  assert gained_in(scene: support.scene(quest_id: 1808), changes: [
      #("Quest2", 1808, [
        #("faction2IdRewardReputation00", Integer(260)),
        #("rewardReputationOverride00", Float(30.0)),
      ]),
    ])
    == [Gain(faction2_id: 260, amount: 230, after: 230.0)]
    as "a row and a column of one faction are one change of 200 + 30"
  // Quest 1804's two slots name factions 919 and 905, each 333; the second is moved to 919.
  assert gained_in(scene: support.scene(quest_id: 1804), changes: [
      #("Quest2", 1804, [#("faction2IdRewardReputation01", Integer(919))]),
    ])
    == [Gain(faction2_id: 919, amount: 666, after: 666.0)]
    as "two slots of one faction are one change of 333 + 333, as 0x140665c80 sums them per faction"
}

pub fn turn_in_gives_the_quest_reputation_columns_by_override_or_level_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #("one slot, no override: 376 x 0.25", 3163, [], [#(609, 94)]),
    #(
      "one slot with an override of 50: the override",
      3163,
      [#("Quest2", 3163, [#("rewardReputationOverride00", Float(50.0))])],
      [#(609, 50)],
    ),
    #(
      "an override of 50.9 is truncated",
      3163,
      [#("Quest2", 3163, [#("rewardReputationOverride00", Float(50.9))])],
      [#(609, 50)],
    ),
    #("two slots, no override: 333 x 1.0 each", 1804, [], [
      #(919, 333),
      #(905, 333),
    ]),
    #(
      "two slots, the second with an override of 7.5",
      1804,
      [#("Quest2", 1804, [#("rewardReputationOverride01", Float(7.5))])],
      [#(919, 333), #(905, 7)],
    ),
    #(
      "a difficulty with multiplier 0 and no override gives nothing",
      3163,
      [#("Quest2", 3163, [#("quest2DifficultyId", Integer(6))])],
      [],
    ),
    #(
      "an override with no XpPerLevel row for the conLevel gives the override: 0x140665c80 reads the row only without one",
      3163,
      [
        #("Quest2", 3163, [
          #("conLevel", Integer(9999)),
          #("rewardReputationOverride00", Float(50.0)),
        ]),
      ],
      [#(609, 50)],
    ),
    #(
      "an override with no Quest2Difficulty row gives nothing: 0x140665c80 looks the row up before both slots",
      3163,
      [
        #("Quest2", 3163, [
          #("quest2DifficultyId", Integer(9999)),
          #("rewardReputationOverride00", Float(50.0)),
        ]),
      ],
      [],
    ),
  ]
  list.each(cases, fn(row) {
    let #(why, quest_id, changes, expected) = row
    assert list.map(
        gained_in(scene: support.scene(quest_id:), changes:),
        fn(gain) { #(gain.faction2_id, gain.amount) },
      )
      == expected
      as why
  })
}

pub fn turn_in_gives_nothing_for_a_faction_with_no_row_test() -> Nil {
  use <- owned_test.run(10_000)
  // The fixture's Faction2 table ends at 1460, so 16,383 has no row.
  let cases = [
    #("a type 2 row", [
      #("Quest2Reward", 3075, [#("objectId", Integer(16_383))]),
    ]),
    #("a Quest2 column", [
      #("Quest2Reward", 3075, [#("objectId", Integer(16_383))]),
      #("Quest2", 1808, [
        #("faction2IdRewardReputation00", Integer(16_383)),
        #("rewardReputationOverride00", Float(10.0)),
      ]),
    ]),
  ]
  list.each(cases, fn(row) {
    let #(why, changes) = row
    use tables <- support.with_changes(changes: [
      support.receiving(1808),
      ..changes
    ])
    let scene = support.scene(quest_id: 1808)
    let assert quest_turn_in.Asks(turn_in:, effects:, logged:) =
      support.taken(scene:, tables:)
      as "the turn-in goes on without the reputation"
    assert turn_in.gains == []
      as { why <> ": 0x1403cada0 skips a faction with no row" }
    let assert [Log(level: LogWarning, text:)] = effects
      as { why <> ": one warning for the faction" }
    assert string.contains(text, "16383")
      as { why <> ": the line names the faction" }
    assert set.size(logged) == 1
    let assert quest_turn_in.Asks(effects: again, ..) =
      support.taken(scene: support.Scene(..scene, logged:), tables:)
    assert list.all(again, fn(effect) {
      case effect {
        Log(level: LogDebug, ..) -> True
        Log(..) | Send(..) | vendor_trade.Refuse(..) -> False
      }
    })
      as { why <> ": the second time on the connection it is a debug line" }
  })
}

pub fn turn_in_sends_no_change_for_zero_reputation_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 1808's row 3075 with an amount of 0.
  use tables <- support.with_changes(changes: [
    support.receiving(1808),
    #("Quest2Reward", 3075, [#("objectAmount", Integer(0))]),
  ])
  let scene = support.scene(quest_id: 1808)
  let #(turn_in, _) = support.asked(scene:, tables:)
  assert turn_in.gains == []
    as "0x1403cae70 returns at a delta of 0, so the server gives no change"
  assert !list.contains(
    sent_ids(effects: after_saving(scene:, tables:)),
    reputation_changed.message_id,
  )
    as "no 0x1A5 is sent for it"
  use tables <- support.with_changes(changes: [
    support.receiving(1808),
    #("Quest2Reward", 3075, [#("objectAmount", Integer(1))]),
  ])
  assert list.contains(
    sent_ids(effects: after_saving(scene:, tables:)),
    reputation_changed.message_id,
  )
    as "a delta of 1 is sent, so the 0 above is left out and not lost"
}

pub fn turn_in_adds_the_delta_to_the_saved_standing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The standing is a 32-bit float; the sums below are exact in it. The client has no limit on
  // a standing (0x1403cae70 adds the delta as it is), so the server keeps none either: a guess.
  let cases = [
    #("no saved standing: the start value 0", [], 200.0),
    #("a saved 50.5", [HeldReputation(faction2_id: 260, value: 50.5)], 250.5),
    #(
      "another faction's standing is not touched",
      [
        HeldReputation(faction2_id: 261, value: 9.0),
        HeldReputation(faction2_id: 260, value: 1000.25),
      ],
      1200.25,
    ),
    #(
      "a negative saved standing",
      [
        HeldReputation(faction2_id: 260, value: -300.0),
      ],
      -100.0,
    ),
  ]
  list.each(cases, fn(row) {
    let #(why, reputations, after) = row
    assert gained_in(
        scene: support.Scene(..support.scene(quest_id: 1808), reputations:),
        changes: [],
      )
      == [Gain(faction2_id: 260, amount: 200, after:)]
      as why
  })
}

pub fn turn_in_still_logs_the_other_left_out_reward_types_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 has two fixed item rows, 4819 and 4821; the first becomes a row of each type.
  let with_row = fn(type_number, object_id, amount) {
    [
      support.receiving(5859),
      #("Quest2Reward", 4819, [
        #("quest2RewardTypeId", Integer(type_number)),
        #("objectId", Integer(object_id)),
        #("objectAmount", Integer(amount)),
      ]),
    ]
  }
  let ending = " the server does not give; the turn-in goes on without it"
  let cases = [
    #(
      "type 3, currency 8, which the client has no CurrencyType row for",
      with_row(3, 8, 10),
      "a reward of a currency but credits",
    ),
    #("type 5, a new tradeskill", with_row(5, 1, 1), "a tradeskill reward"),
    #(
      "type 7 of account currency 0, which has no AccountCurrencyType row",
      with_row(7, 0, 100),
      "a reward of a currency but credits",
    ),
    #(
      "type 10 with object 0 for the scene's level 1 character, below the level 50 every RewardRotationEssence row needs",
      with_row(10, 0, 24),
      "a rotation essence reward",
    ),
  ]
  list.each(cases, fn(row) {
    let #(why, changes, kind) = row
    use tables <- support.with_changes(changes:)
    let #(_, effects) =
      support.asked(scene: support.scene(quest_id: 5859), tables:)
    let assert [Log(level: LogWarning, text:)] = effects
      as { why <> ": one line, for its own kind" }
    assert string.ends_with(text, kind <> ending) as why
  })
  {
    use tables <- support.with_changes(changes: with_row(3, 6, 10))
    let #(turn_in, effects) =
      support.asked(scene: support.scene(quest_id: 5859), tables:)
    assert effects == []
      as "a type 3 row of currency 6 has no left-out line: the server gives it"
    assert turn_in.currencies
      == [CurrencyChange(currency_type_id: 6, held: 0, after: 10)]
      as "and the turn-in holds its change"
  }
  {
    use tables <- support.with_changes(changes: with_row(2, 927, 100))
    let #(turn_in, effects) =
      support.asked(scene: support.scene(quest_id: 5859), tables:)
    assert effects == []
      as "a type 2 row has no left-out line: the server gives it"
    assert turn_in.gains == [Gain(faction2_id: 927, amount: 100, after: 100.0)]
  }
  {
    use tables <- support.with_changes(changes: [
      support.receiving(5859),
      #("Quest2", 5859, [
        #("faction2IdRewardReputation00", Integer(609)),
        #("rewardReputationOverride00", Float(40.0)),
      ]),
    ])
    let #(_, effects) =
      support.asked(scene: support.scene(quest_id: 5859), tables:)
    assert effects == []
      as "a Quest2 reputation column has no left-out line either"
  }
  {
    // A fixed tradeskill experience row (type 4) still refuses the turn-in.
    use tables <- support.with_changes(changes: with_row(4, 1, 10))
    let #(effects, _) =
      support.refused(scene: support.scene(quest_id: 5859), tables:)
    let assert [Log(level: LogWarning, text:)] = effects
      as "a fixed type 4 row refuses"
    assert string.contains(text, "tradeskill experience")
  }
}

pub fn reputation_change_frame_comes_before_0x35c_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- support.with_changes(changes: [support.receiving(1808)])
  let then =
    after_saving(
      scene: support.Scene(..support.scene(quest_id: 1808), credits: 1000),
      tables:,
    )
  let ids = sent_ids(effects: then)
  assert list.last(ids) == Ok(0x035C) as "opcode.0x35c is last"
  assert list.count(ids, fn(id) { id == reputation_changed.message_id }) == 1
    as "one 0x1A5 for the one faction"
  assert list.contains(
    list.take_while(ids, fn(id) { id != 0x035C }),
    reputation_changed.message_id,
  )
    as "the 0x1A5 comes before the 0x35C"
  let assert [frame] =
    list.filter_map(then, fn(effect) {
      case effect {
        Send(frame:) if frame.message_id == reputation_changed.message_id ->
          Ok(frame)
        Send(..) | Log(..) | vendor_trade.Refuse(..) -> Error(Nil)
      }
    })
  assert reputation_changed.decode(frame.body)
    == Ok(reputation_changed.ReputationChanged(
      faction_id: 260,
      delta: 0x43480000,
    ))
    as "opcode.0x1a5: faction 260 and the delta 200.0 as float32 bits (IEEE 754: 0x43480000)"
}

pub fn server_completion_gives_the_same_reputation_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 on the changed rows: its first row a type 2 row of faction 927 for 100, and its
  // Quest2 first slot faction 609 with an override of 40.
  let rows = [
    #("Quest2Reward", 4819, [
      #("quest2RewardTypeId", Integer(2)),
      #("objectId", Integer(927)),
      #("objectAmount", Integer(100)),
    ]),
    #("Quest2", 5859, [
      #("faction2IdRewardReputation00", Integer(609)),
      #("rewardReputationOverride00", Float(40.0)),
    ]),
  ]
  use with_receiver <- support.with_changes(changes: [
    support.receiving(5859),
    ..rows
  ])
  use unreceived <- support.with_changes(changes: [
    support.unreceived_5859(),
    ..rows
  ])
  let scene = support.scene(quest_id: 5859)
  let #(by_server, _) = support.server_asked(scene:, tables: unreceived)
  let #(by_walker, _) = support.asked(scene:, tables: with_receiver)
  assert by_walker.gains
    == [
      Gain(faction2_id: 927, amount: 100, after: 100.0),
      Gain(faction2_id: 609, amount: 40, after: 40.0),
    ]
    as "a turn-in at Dorian Walker's gives the row, then the column"
  assert by_server.gains == by_walker.gains
    as "the server's completion gives the same reputation as the 0x35D"
}

pub fn every_reputation_reward_names_a_faction_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client's tables: every quest's Quest2Reward rows and Quest2 row go through the rule.
  // Each type 2 row (objectId, a Faction2 id) with an amount other than 0 gives its faction a
  // gain (the client's table holds rows of amount 0, which 0x1403cae70 ignores), and no
  // faction of a type 2 row or of a nonzero Quest2 faction2IdRewardReputation00 or 01 is left
  // without a Faction2 row (0x1403cada0 skips an id with no row).
  let tables = client_tables.shared()
  let rows_of_quest =
    list.fold(
      list.reverse(quest2_reward.all(tables)),
      dict.new(),
      fn(by_quest, reward) {
        dict.upsert(by_quest, reward.quest2_id, fn(found) {
          [reward, ..option.unwrap(found, [])]
        })
      },
    )
  let quests = quest2.all(tables)
  assert list.any(quests, fn(row) { row.faction2_id_reward_reputation00 != 0 })
    && list.any(quest2_reward.all(tables), fn(row) {
      row.quest2_reward_type_id == 2
    })
    as "the client's tables hold Quest2 reputation columns and type 2 rows"
  let problems =
    list.flat_map(quests, fn(row) {
      let given = result.unwrap(dict.get(rows_of_quest, row.id), [])
      let rewarded =
        reputation_standing.rewarded(
          tables:,
          row:,
          given:,
          standings: reputation_standing.none(),
        )
      let gained = list.map(rewarded.gains, fn(gain) { gain.faction2_id })
      list.flatten([
        list.map(rewarded.without_row, fn(faction) {
          "quest "
          <> int.to_string(row.id)
          <> " rewards faction "
          <> int.to_string(faction)
          <> ", which has no Faction2 row"
        }),
        list.filter_map(given, fn(reward) {
          case
            reward.quest2_reward_type_id == 2 && reward.object_amount != 0,
            list.contains(gained, reward.object_id)
          {
            True, False ->
              Ok(
                "quest "
                <> int.to_string(row.id)
                <> "'s type 2 row "
                <> int.to_string(reward.id)
                <> " gives its faction nothing",
              )
            _, _ -> Error(Nil)
          }
        }),
      ])
    })
  assert problems == []
    as "every reputation reward names a Faction2 row and every type 2 row gives its faction"
}

/// `0x140787760` reads the standing the player's reputation lookup holds, which has only what the
/// 0x25E list sent (a saved standing) or a 0x1A5 change added (a gain); for any other faction it
/// falls back to the relationship. So `held` answers a standing only for those, and `standing`
/// keeps answering the start value 0 for the rest (the turn-in adds a gain to it).
pub fn held_answers_only_a_sent_standing_test() -> Nil {
  use <- owned_test.run(10_000)
  let loaded =
    reputation_standing.from_held(held: [
      HeldReputation(faction2_id: 260, value: 50.5),
      HeldReputation(faction2_id: 261, value: 0.0),
    ])
  assert reputation_standing.held(standings: loaded, faction2_id: 260)
    == Ok(50.5)
    as "a saved standing is held"
  assert reputation_standing.held(standings: loaded, faction2_id: 261)
    == Ok(0.0)
    as "a saved standing of 0 is held: the 0x25E list sent it"
  assert reputation_standing.held(standings: loaded, faction2_id: 609)
    == Error(Nil)
    as "a faction the list did not send is not held"
  assert reputation_standing.standing(standings: loaded, faction2_id: 609)
    == reputation_standing.start_value
    as "the turn-in still adds a gain to the start value"
  let gained =
    reputation_standing.gained(standings: loaded, gains: [
      Gain(faction2_id: 609, amount: 94, after: 94.0),
    ])
  assert reputation_standing.held(standings: gained, faction2_id: 609)
    == Ok(94.0)
    as "a gained standing is held: the 0x1A5 change added it"
  assert reputation_standing.held(standings: gained, faction2_id: 260)
    == Ok(50.5)
    as "a gain leaves the others held"
  assert reputation_standing.held(standings: gained, faction2_id: 905)
    == Error(Nil)
    as "a faction neither sent nor gained is not held"
  assert reputation_standing.held(
      standings: reputation_standing.none(),
      faction2_id: 260,
    )
    == Error(Nil)
    as "no standing is held for a character with none"
}

/// A Dominion character of class 2 and level 4 whose store holds these standings, quest 3721's
/// item (Item2 6167, in a bag) beside the Novice set and these quest rows, with the rules for
/// it and Dorian Walker in reach.
fn a_dominion_holding(
  tables tables: table_store.Tables,
  reputations reputations: List(store.HeldReputation),
  quests quests: List(store.QuestRow),
) -> #(State, Rules, unit_facts.Facts) {
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 4)
  let #(_, played, _) =
    world_entry_support.entry_at_played_holding_standings(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), [
        support.in_bag(guid: 900, item2_id: 6167, index: 40, count: 1),
      ]),
      quests:,
      reputations:,
      now: world_entry_support.now(),
    )
  #(
    played,
    world_entry_support.character_rules(character: played, tables:),
    facts_support.at(
      picture: quest_walker_support.walker(
        gap: 1.0,
        alive: True,
        hostile: False,
      ),
      now_ms: 0,
    ),
  )
}

/// The client's 0x35B accept of this quest from the giver, as the unit forwards it.
fn accepting(
  quest_id quest_id: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.Quest(asked: character_intent_support.quest(
      message_id: quest_accept.message_id,
      body: quest_request_support.accept_body(
        location: 300,
        bag_index: 4_294_967_295,
        quest_id:,
      ),
    )),
    facts:,
  )
}

/// The client's 0x35D turn-in of this quest to Dorian Walker, with no reward chosen.
fn turning_in(
  quest_id quest_id: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: character_intent_support.turn_in_of(quest_id:),
    facts:,
  )
}

/// Quest 3721 (faction 609 at level 6 or above, comparison 0; Item2 6167) is taken from Dorian
/// Walker (`0x140552eb0` with the standing the character's 0x25E list sent or a 0x1A5 change
/// added, else the relationship): a Dominion character whose saved standing with 609 is 2500
/// is at level 6 (`0x1407a2a00`: 2000 and above), so it may accept; with no standing the
/// relationship 1231 (609 to the Dominion, 5) is below 6 and the accept is refused and logged
/// once with the client's code 6; and after a turn-in of quest 3163 whose reputation column gives 609
/// 2500 (an override), the same accept is taken, as the turn-in's gain is held.
pub fn an_accept_reads_the_characters_saved_and_gained_standings_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- support.with_changes(changes: [
    #("Creature2", 74_812, [#("questIdGiven00", planted_table.Integer(3721))]),
    support.receiving(3163),
    #("Quest2", 3163, [
      #("rewardReputationOverride00", planted_table.Float(2500.0)),
    ]),
  ])
  let accepted = fn(state: State) {
    quest_log.stored_state(log: state.quests, quest_id: 3721) == 1
  }
  // A saved standing of 2500 with faction 609.
  let #(saved, rules, facts) =
    a_dominion_holding(
      tables:,
      reputations: [HeldReputation(faction2_id: 609, value: 2500.0)],
      quests: [],
    )
  let #(after_saved, outs) =
    driver.steps(state: saved, rules:, messages: [accepting(3721, facts:)])
  assert accepted(after_saved)
    as "a saved standing of 2500 with 609 is level 6: the accept is taken"
  assert driver.warnings(outs) == []
    as "an accept the client's check passes logs nothing"
  // No standing: the relationship's level 5 is below 6.
  let #(none, rules, facts) =
    a_dominion_holding(tables:, reputations: [], quests: [])
  let #(after_none, outs) =
    driver.steps(state: none, rules:, messages: [accepting(3721, facts:)])
  assert !accepted(after_none)
    as "with no standing the Dominion's relationship level 5 is below 6: the accept is refused"
  let assert [line] = driver.warnings(outs)
    as "the refusal is logged once, and nothing is sent"
  assert string.contains(line, "refuses with code 6")
    as "the line names the code"
  // A turn-in gives 609 the standing, held from then on.
  let #(none, rules, facts) =
    a_dominion_holding(tables:, reputations: [], quests: [
      support.achieved(quest_id: 3163),
    ])
  let #(turning, asked) =
    driver.steps(state: none, rules:, messages: [turning_in(3163, facts:)])
  let assert [character_rule.Ask(request: store.Items(request), ..)] = asked
    as "the turn-in asks the store to save"
  let assert store.TurnInQuest(credits_after:, ..) = request
    as "the ask is a turn-in"
  let #(turned, _) =
    driver.steps(state: turning, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(
            answer: store.TurnedIn(
              credits: credits_after,
              made: [],
              account_currencies: [],
            ),
          ),
        ),
      ),
    ])
  assert reputation_standing.held(standings: turned.standings, faction2_id: 609)
    == Ok(2500.0)
    as "the turn-in's gain is held"
  let #(after_gain, outs) =
    driver.steps(state: turned, rules:, messages: [accepting(3721, facts:)])
  assert accepted(after_gain)
    as "after the turn-in gave 609 2500 the same accept is taken"
  assert driver.warnings(outs) == []
    as "the accept the client's check passes logs nothing"
}
