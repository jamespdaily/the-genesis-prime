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
//// - `0x140787690` (FactionStandingTo): a faction with no held standing starts at the threshold
////   (`0x1407a2950`) of the first Faction2Relationship level between the player's base faction and
////   it, else 32000 for the base faction itself, else 0. `0x1403cae70` adds a change to that start,
////   and drops a change for the player's own base faction.
//// - `0x140665c80`: a column reward is listed only when the player's level toward the faction is
////   3 or higher; a type 2 row needs only a Faction2 row. The server gives what the client lists
////   (a marked guess).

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
import genesis_prime/data/message/float32
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/reputation.{Reputation}
import genesis_prime/data/message/reputation_changed
import genesis_prime/data/table/faction2
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest2_reward
import genesis_prime/platform/step/step.{LogDebug, LogWarning}
import genesis_prime/platform/store/store.{CurrencyChange, HeldReputation}
import genesis_prime/shared/quest/prerequisite.{Factions}
import genesis_prime/shared/unit/faction_level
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
import support/character_tables
import support/client_tables
import support/facts_support
import support/planted_table.{type Cell, Float, Integer}
import support/quest_request_support
import support/quest_walker_support
import support/vendor_support
import tools/coverage/gaps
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
      tables: character_tables.shared(),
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

/// The scene's player with this base faction, which is also the current faction (a marked guess
/// of the server: it holds no other).
fn as_base(scene scene: support.Scene, base base: Int) -> support.Scene {
  support.Scene(..scene, factions: Factions(current: base, base:))
}

/// The scene of a quest for an Exile that holds the standing 0.0 with each of these factions, so
/// a column reward of one is listed whatever the faction starts at.
fn holding_zero(
  scene scene: support.Scene,
  factions factions: List(Int),
) -> support.Scene {
  support.Scene(
    ..scene,
    reputations: list.map(factions, fn(faction2_id) {
      HeldReputation(faction2_id:, value: 0.0)
    }),
  )
}

/// Each gain's faction and amount.
fn pairs(gains gains: List(reputation_standing.Gain)) -> List(#(Int, Int)) {
  list.map(gains, fn(gain) { #(gain.faction2_id, gain.amount) })
}

/// The 0x1A5 changes among the effects, each as its faction and the float32 bits of its delta.
fn changes_sent(effects effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(vendor_support.frames(effects:), fn(frame) {
    case frame.message_id == reputation_changed.message_id {
      True -> {
        let assert Ok(change) = reputation_changed.decode(frame.body)
          as "a 0x1A5 the rule built decodes"
        Ok(#(change.faction_id, change.delta))
      }
      False -> Error(Nil)
    }
  })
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
  // The client lists a type 2 row and a column of one faction as two lines and has no rule to
  // merge them; the server sums them into one change, a marked guess. The sum is read for the
  // factions the client lists: 0x140665c80 hides a column at level 2 or lower.
  // Quest 9512: a type 2 row of faction 480 for 1337 and a column of 480 (conLevel 8: 376, the
  // difficulty's multiplier 2.0). An Exile (base 167) stands at level 8 with 480, which starts at
  // 8000; a Dominion (166) at level 0, which starts at -32000 and hides the column.
  let by_base = fn(quest_id, base) {
    // Quest 9404 has item choice rows (flags 1); the first, row 5780, is the one chosen.
    let reward_id = case quest_id {
      9404 -> 5780
      _ -> 0
    }
    gained_in(
      scene: as_base(
        support.Scene(..support.scene(quest_id:), reward_id:),
        base:,
      ),
      changes: [],
    )
  }
  assert by_base(9512, 167)
    == [Gain(faction2_id: 480, amount: 2089, after: 10_089.0)]
    as "the row 1337 and the column 752 are one change of 2089 on the start 8000"
  assert by_base(9512, 166)
    == [Gain(faction2_id: 480, amount: 1337, after: -30_663.0)]
    as "a Dominion's column is hidden, so only the row is given, on the start -32000"
  // Quest 9404 names faction 925 in both columns (conLevel 48: 333 each); a Dominion starts it
  // at 0 and an Exile at -32000.
  assert by_base(9404, 166)
    == [Gain(faction2_id: 925, amount: 666, after: 666.0)]
    as "two slots of one faction are one change of 333 + 333, as 0x140665c80 sums them per faction"
  assert by_base(9404, 167) == [] as "an Exile's two columns of 925 are hidden"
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
    // The Exile holds 0.0 with each factions named, so the amounts are the only thing read.
    let scene =
      holding_zero(scene: support.scene(quest_id:), factions: [609, 919, 905])
    assert pairs(gains: gained_in(scene:, changes:)) == expected as why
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
  let scene =
    holding_zero(scene: support.scene(quest_id: 5859), factions: [609])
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
    list.flat_map(
      list.flat_map(quests, fn(row) { [#(row, 166), #(row, 167)] }),
      fn(pair) {
        let #(row, base) = pair
        let given = result.unwrap(dict.get(rows_of_quest, row.id), [])
        let rewarded =
          reputation_standing.rewarded(
            tables:,
            row:,
            given:,
            standings: reputation_standing.none(),
            base_faction: base,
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
      },
    )
  assert problems == []
    as "every reputation reward names a Faction2 row and every type 2 row gives its faction"
  // 0x140665c80 lists no column of a faction whose flags have bit 0, and
  // 0x1403cae70 drops a change for the player's own base faction, so the server's filter reads
  // neither: no column may name such a faction, and no reward may name 166 or 167.
  let faction_rows =
    list.fold(faction2.all(tables), dict.new(), fn(found, row) {
      dict.insert(found, row.id, row)
    })
  let named =
    list.flat_map(quests, fn(row) {
      let from_rows =
        list.filter_map(
          result.unwrap(dict.get(rows_of_quest, row.id), []),
          fn(reward) {
            case reward.quest2_reward_type_id == 2 {
              True -> Ok(#(row.id, "row", reward.object_id))
              False -> Error(Nil)
            }
          },
        )
      let from_columns =
        list.filter_map(
          [
            row.faction2_id_reward_reputation00,
            row.faction2_id_reward_reputation01,
          ],
          fn(faction) {
            case faction {
              0 -> Error(Nil)
              _ -> Ok(#(row.id, "column", faction))
            }
          },
        )
      list.append(from_rows, from_columns)
    })
  let named_problems =
    list.filter_map(named, fn(reward) {
      let #(quest_id, kind, faction) = reward
      let hidden = case dict.get(faction_rows, faction) {
        Ok(found) ->
          kind == "column"
          && {
            int.bitwise_and(found.flags, 1) == 1
            || found.localized_text_id_name == 0
          }
        Error(Nil) -> False
      }
      case hidden || faction == 166 || faction == 167 {
        True ->
          Ok(
            "quest "
            <> int.to_string(quest_id)
            <> "'s "
            <> kind
            <> " names faction "
            <> int.to_string(faction),
          )
        False -> Error(Nil)
      }
    })
  // The rule's output over the same rows: a faction given by a column only is one the client lists
  // for the base faction, at level 3 or higher.
  let levels = faction_level.build(tables:)
  let hidden_gains =
    list.flat_map(
      list.flat_map(quests, fn(row) { [#(row, 166), #(row, 167)] }),
      fn(pair) {
        let #(row, base) = pair
        let given = result.unwrap(dict.get(rows_of_quest, row.id), [])
        let from_rows =
          list.filter_map(given, fn(reward) {
            case reward.quest2_reward_type_id == 2 {
              True -> Ok(reward.object_id)
              False -> Error(Nil)
            }
          })
        reputation_standing.rewarded(
          tables:,
          row:,
          given:,
          standings: reputation_standing.none(),
          base_faction: base,
        ).gains
        |> list.filter_map(fn(gain) {
          let level =
            faction_level.level(levels:, from: base, to: gain.faction2_id)
          case
            list.contains(from_rows, gain.faction2_id)
            || faction_level.disposition_of_level(level:)
            != faction_level.Hostile
          {
            True -> Error(Nil)
            False ->
              Ok(
                "quest "
                <> int.to_string(row.id)
                <> " gives faction "
                <> int.to_string(gain.faction2_id)
                <> " to base "
                <> int.to_string(base)
                <> " at level "
                <> int.to_string(level),
              )
          }
        })
      },
    )
  assert hidden_gains == []
    as "a column reward is given only for a faction the client lists, at level 3 or higher"
  assert named_problems == []
    as "no column names a faction the client hides, and no reward names a player faction"
}

/// `0x140787760` reads the standing the player's reputation lookup holds, which has only what the
/// 0x25E list sent (a saved standing) or a 0x1A5 change added (a gain); for any other faction it
/// falls back to the relationship. So `held` answers a standing only for those.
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

pub fn a_first_gain_starts_from_the_relationship_threshold_test() -> Nil {
  use <- owned_test.run(10_000)
  // FactionStandingTo (`0x140787690`) on the fixture's Faction2 and Faction2Relationship rows:
  // the threshold (`0x1407a2950`) of the first relationship level between the base faction and
  // the target or its parents; else 32000 for the faction itself; else 0.
  use tables <- support.with_changes(changes: [])
  let levels = faction_level.build(tables:)
  let cases = [
    #(
      "166 and 1150: the relationship is on 1150's parent, level 10",
      166,
      1150,
      32_000.0,
    ),
    #("167 and 786: level 8", 167, 786, 8000.0),
    #("167 and 838: level 6", 167, 838, 2000.0),
    #("166 and 260: level 0", 166, 260, -32_000.0),
    #("166 and 838: no relationship, level 5", 166, 838, 0.0),
    #("166 and 754: level 5", 166, 754, 0.0),
    #("a faction against itself: level 10 (166)", 166, 166, 32_000.0),
    #("a faction against itself: level 10 (167)", 167, 167, 32_000.0),
    #(
      "a faction with no Faction2 row (16383) has no entry: 0",
      167,
      16_383,
      0.0,
    ),
  ]
  list.each(cases, fn(row) {
    let #(why, base, faction, expected) = row
    assert faction_level.start_standing(levels:, from: base, to: faction)
      == expected
      as why
  })
}

pub fn a_first_turn_in_saves_start_plus_gain_and_sends_only_the_gain_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5026 for an Exile names factions 905 and 786 (conLevel 23: 266, difficulty multiplier
  // 0.5: 133 each). 905 starts at 0 and 786 at 8000 (level 8). `0x1403cae70` stores the start
  // plus the delta and the 0x1A5 carries the delta only.
  use tables <- support.with_changes(changes: [support.receiving(5026)])
  let scene = as_base(support.scene(quest_id: 5026), base: 167)
  let #(turn_in, _) = support.asked(scene:, tables:)
  assert reputation_standing.saved(gains: turn_in.gains)
    == [
      HeldReputation(faction2_id: 905, value: 133.0),
      HeldReputation(faction2_id: 786, value: 8133.0),
    ]
    as "the store is asked to save the start plus the gain"
  assert changes_sent(effects: after_saving(scene:, tables:))
    == [
      #(905, float32.to_bits(value: 133.0)),
      #(786, float32.to_bits(value: 133.0)),
    ]
    as "opcode.0x1a5 carries the gain, 133.0, and not the new total, for each faction"
}

pub fn the_login_list_holds_the_standing_the_client_showed_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x1403cab70` stores the 0x25E list's float as it is sent, so the list the next login sends
  // must hold the standing the first gain left the client with: 8000 + 133 for 786.
  use tables <- support.with_changes(changes: [support.receiving(5026)])
  let scene = as_base(support.scene(quest_id: 5026), base: 167)
  let #(turn_in, _) = support.asked(scene:, tables:)
  let at_login =
    reputation_standing.from_held(held: reputation_standing.saved(
      gains: turn_in.gains,
    ))
  assert reputation_standing.list_of(standings: at_login).reputations
    == [
      Reputation(faction_id: 786, value: float32.to_bits(value: 8133.0)),
      Reputation(faction_id: 905, value: float32.to_bits(value: 133.0)),
    ]
    as "opcode.0x25e: the login list holds the totals the client showed after the gains"
  assert reputation_standing.list_of(standings: reputation_standing.gained(
      standings: reputation_standing.none(),
      gains: turn_in.gains,
    ))
    == reputation_standing.list_of(standings: at_login)
    as "the list of the session that gained them is the list of the next login"
}

pub fn the_level_after_a_first_gain_matches_the_clients_ladder_test() -> Nil {
  use <- owned_test.run(10_000)
  // ReputationToLevel (`0x1407a2a00`) reads 8000 and above as level 8, and a standing above
  // -32000 as level 1: -32000 is level 0 and -31900 (-32000 + 100) is level 1.
  use tables <- support.with_changes(changes: [])
  let levels = faction_level.build(tables:)
  let level_after = fn(base, faction, gain) {
    faction_level.of_reputation(reputation: float32.sum(
      left: faction_level.start_standing(levels:, from: base, to: faction),
      right: gain,
    ))
  }
  assert level_after(167, 786, 200.0) == 8 as "8000 + 200 is level 8, Popular"
  assert level_after(166, 786, 0.0) == 0 as "the start -32000 alone is level 0"
  assert level_after(166, 786, 100.0) == 1
    as "-32000 + 100 = -31900 is level 1: only -32000 and below is level 0"
}

pub fn a_column_reward_is_given_only_when_the_client_lists_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x140665c80 lists a column reward only when the player's level toward the faction is 3 or
  // higher (`0x140787830`: not Hostile). The server gives what the client lists, a marked guess.
  // The level is the held standing's, else the start standing's (the relationship's level).
  let cases = [
    #("quest 1804 for a Dominion: 919 only", 1804, 166, [], [#(919, 333)]),
    #("quest 1804 for an Exile: 905 only", 1804, 167, [], [#(905, 333)]),
    #("quest 5026 for an Exile: 905 and 786", 5026, 167, [], [
      #(905, 133),
      #(786, 133),
    ]),
    #("quest 7173 for a Dominion: 922 only", 7173, 166, [], [#(922, 294)]),
    #("quest 7173 for an Exile: 909 only", 7173, 167, [], [#(909, 294)]),
    #(
      "a held standing of 0 with 919 lists it for an Exile, whose relationship level hides it",
      1804,
      167,
      [HeldReputation(faction2_id: 919, value: 0.0)],
      [#(919, 333), #(905, 333)],
    ),
    #(
      "a held standing of -32000 with 905 hides it for an Exile, whose relationship level lists it",
      1804,
      167,
      [HeldReputation(faction2_id: 905, value: -32_000.0)],
      [],
    ),
    #(
      "a held -8000 is level 2 and hides it",
      1804,
      167,
      [HeldReputation(faction2_id: 905, value: -8000.0)],
      [],
    ),
    #(
      "a held -7999 is level 3 and lists it",
      1804,
      167,
      [HeldReputation(faction2_id: 905, value: -7999.0)],
      [#(905, 333)],
    ),
  ]
  list.each(cases, fn(row) {
    let #(why, quest_id, base, reputations, expected) = row
    let scene =
      support.Scene(..as_base(support.scene(quest_id:), base:), reputations:)
    assert pairs(gains: gained_in(scene:, changes: [])) == expected as why
  })
}

pub fn a_type_2_row_is_given_without_the_level_check_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x140665c80` lists a type 2 row for a faction with a Faction2 row and tests no level. Quest
  // 6241's row is faction 1135 for 1, and 1135 stands at level 0 toward both player factions,
  // which start it at -32000.
  [166, 167]
  |> list.each(fn(base) {
    let gains =
      gained_in(
        scene: as_base(support.scene(quest_id: 6241), base:),
        changes: [],
      )
    assert list.find(gains, fn(gain) { gain.faction2_id == 1135 })
      == Ok(Gain(faction2_id: 1135, amount: 1, after: -31_999.0))
      as { "a level 0 faction's row is given for base " <> int.to_string(base) }
  })
}

pub fn a_gain_for_the_players_own_base_faction_is_not_stored_or_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x1403cae70 drops a change for the player's own base faction (unit word 0x110). Quest 1808's
  // type 2 row 3075 is changed to name each player faction in turn.
  let naming = fn(faction) {
    [#("Quest2Reward", 3075, [#("objectId", Integer(faction))])]
  }
  let cases = [#(167, 167, 166), #(166, 166, 167)]
  list.each(cases, fn(row) {
    let #(base, own, other) = row
    let scene = as_base(support.scene(quest_id: 1808), base:)
    use tables <- support.with_changes(changes: [
      support.receiving(1808),
      ..naming(own)
    ])
    let #(turn_in, _) = support.asked(scene:, tables:)
    assert turn_in.gains == []
      as "a gain for the base faction is neither stored nor sent"
    assert changes_sent(effects: after_saving(scene:, tables:)) == []
      as "no 0x1A5 is sent for it"
    use tables <- support.with_changes(changes: [
      support.receiving(1808),
      ..naming(other)
    ])
    let #(turn_in, _) = support.asked(scene:, tables:)
    assert pairs(gains: turn_in.gains) == [#(other, 200)]
      as "the other player faction is an ordinary faction and is given"
  })
}

pub fn a_flags_bit_0_faction_is_stored_and_sent_and_shown_nowhere_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 4046's type 2 row names faction 703, whose Faction2 flags have bit 0. 0x1403cae70 has
  // no flags test, so a change for it is stored on its start standing and the client keeps it;
  // 0x140665c80 lists no column of a faction with bit 0, so the quest window shows it nowhere.
  // The fixture's relationship row 1385 (703 and 166, level 5) is changed to level 9, so the
  // faction starts at 16000 for a Dominion and the start is part of what is stored.
  use tables <- support.with_changes(changes: [
    support.receiving(4046),
    #("Faction2Relationship", 1385, [#("factionLevel", Integer(9))]),
  ])
  let scene = as_base(support.scene(quest_id: 4046), base: 166)
  let #(turn_in, _) = support.asked(scene:, tables:)
  assert list.find(turn_in.gains, fn(gain) { gain.faction2_id == 703 })
    == Ok(Gain(faction2_id: 703, amount: 100, after: 16_100.0))
    as "the faction with flags bit 0 is given and stored on its start"
  assert list.contains(
    list.map(changes_sent(effects: after_saving(scene:, tables:)), fn(change) {
      change.0
    }),
    703,
  )
    as "and its change is sent"
}

pub fn the_accept_check_reads_the_same_start_standing_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quests 3721, 3724 and 3725 each need faction 609 at level 6 or above. The accept check reads
  // the level of a character that holds no standing from the relationship, and the first gain
  // starts from that relationship's threshold: the two must name one level.
  use tables <- support.with_changes(changes: [])
  let levels = faction_level.build(tables:)
  list.each([3721, 3724, 3725], fn(quest_id) {
    let assert Ok(row) = quest2.get(tables:, id: id.Quest2Id(quest_id))
      as "the fixture holds the quest"
    assert row.faction_id_preq0 == 609
      || row.faction_id_preq01 == 609
      || row.faction_id_preq02 == 609
      as "the quest needs faction 609"
    list.each([166, 167], fn(base) {
      assert faction_level.level_with(
          levels:,
          held: fn(_) { Error(Nil) },
          from: base,
          to: 609,
        )
        == faction_level.of_reputation(reputation: faction_level.start_standing(
          levels:,
          from: base,
          to: 609,
        ))
        as "the start standing makes the level the accept check reads"
    })
  })
}

pub fn the_coverage_measure_lists_the_override_pair_and_code_8_as_gaps_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries = gaps.registry()
  assert gaps.breaches(entries) == []
    as "no entry is blank, repeated or holds a change-log word"
  let text = string.join(list.map(entries, fn(entry) { entry.missing }), "\n")
  list.each(
    [
      "0x8d7", "0x885", "condition code 8", "0x1a9", "no limit", "base faction",
      "saved row",
    ],
    fn(words) {
      assert string.contains(text, words) as { "the registry names " <> words }
    },
  )
}
