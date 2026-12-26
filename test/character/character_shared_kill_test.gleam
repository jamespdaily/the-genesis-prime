//// What a player's character takes of a shared kill (`genesis_prime/character/character_rule`):
//// a full credit as the killer's own, and a quest-only credit (a member of a dungeon copy that
//// is dead or far) as quests, collect items and path missions alone. Jim's decisions of
//// 2026-12-22 and 2026-12-25; that a quest-only credit earns no achievement and counts for no
//// challenge is a marked guess.

import character/character_loot_support as loot
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule.{type Out, type Rules, Ask, Rules}
import genesis_prime/character/experience
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/data/message/experience_gained
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/store/store.{PathExperience}
import genesis_prime/shared/combat/kill_credit.{
  type Share, Credit, Full, QuestOnly,
}
import genesis_prime/shared/combat/kill_share.{Hit, Member}
import genesis_prime/shared/creature/first_hit
import gleam/list
import gleam/option
import gleam/set
import map/map_support
import support/achievement_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/message_support
import support/place_support
import support/planted_table
import support/quest_support
import tools/owned_test

/// The Virtual Battle Beast. The test plants it as what objective 9658 of quest 6296 counts.
const beast = 73_464

/// The creature of quest 5474's collect pane, and the item its kill owes.
const chompy = 23_428

const collected = 13_391

/// The creature challenge 220 counts, and the zone the challenge is restricted to.
const challenged_creature = 22_499

const challenge = 220

const restriction_zone = 141

/// The creature PathMission 1790 and 1792 count.
const path_creature = 32_807

const stimpack = 14_838

/// An item of the Coldburrow Xenobreeder's page (`loot.xenobreeder_page`).
const other_drop = 8195

/// A kill of this creature owed to the player of `from` with `share`, the creature's
/// checklist index `index`, told with no picture of the creature.
fn owed(
  creature creature: Int,
  from from: UnitAddress,
  share share: Share,
  index index: Int,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.Killed(credit: Credit(
      unit_id: driver.killed_unit_id,
      creature_id: Creature2Id(creature),
      faction_id: Faction2Id(219),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms: driver.corpse_for_ms,
      share:,
      checklist_index: index,
    )),
  )
}

/// The kill, then the end of the input: the state and everything both steps asked.
fn taken(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, State, List(Out)) {
  let #(killed, on_kill) = driver.steps(state:, rules:, messages: [message])
  let #(ended, on_end) =
    driver.steps(state: killed, rules:, messages: [loot.end_of_input()])
  #(killed, ended, list.append(on_kill, on_end))
}

/// The 0x1ac gains among the outs.
fn gains(outs: List(Out)) -> List(Int) {
  list.filter_map(loot.written(outs:), fn(frame) {
    case frame.message_id == experience_gained.message_id {
      True -> {
        let assert Ok(gain) = experience_gained.decode(frame.body)
          as "a 0x1ac decodes"
        Ok(gain.experience)
      }
      False -> Error(Nil)
    }
  })
}

pub fn quest_only_credit_counts_quests_and_path_and_nothing_else_test() -> Nil {
  use <- owned_test.run(60_000)
  quest_kill_and_the_rest()
  challenge_kill()
  collect_kill()
  path_kill()
}

/// A kill that counts for a quest objective, an achievement, a drop and experience.
fn quest_kill_and_the_rest() -> Nil {
  use tables <- achievement_support.with_listed_after(
    changes: [
      #("QuestObjective", 9658, [
        #("type", planted_table.Integer(2)),
        #("data", planted_table.Integer(beast)),
        #("count", planted_table.Integer(5)),
      ]),
    ],
    listed: [
      achievement_support.creature_listing(id: 20_001, creatures: [beast]),
    ],
  )
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.active(
        quest_id: 6296,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 2,
        progress: [0, 4, 0],
      ),
    ])
  let rules =
    Rules(
      ..rules,
      drops: loot.lists_for(creature: beast, items: [#(stimpack, 3)]),
    )
  let kill = fn(share) {
    driver.steps(state: entered.character, rules:, messages: [
      owed(creature: beast, from: entered.unit.address, share:, index: 0),
    ])
  }
  let #(full, full_outs) = kill(Full)
  let #(quest_only, quest_outs) = kill(QuestOnly)
  assert loot.quest_frames(outs: full_outs) != []
  assert loot.quest_frames(outs: quest_outs)
    == loot.quest_frames(outs: full_outs)
    as "the quest objective counts as for a full credit"
  assert gains(full_outs) != [] && gains(quest_outs) == [] as "no experience"
  assert quest_only.experience == entered.character.experience
  assert full.loot_owed != [] && quest_only.loot_owed == [] as "no loot"
  assert full.achievements_owed != [] && quest_only.achievements_owed == []
    as "no achievement"
}

/// A started challenge of the player counts a full kill and no quest-only one.
fn challenge_kill() -> Nil {
  let #(entered, rules) =
    driver.a_player_in(tables: character_tables.shared(), level: 3, quests: [])
  let from = entered.unit.address
  let #(started, _) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: restriction_zone, from:),
      character_message.ChallengeChosen(challenge_id: challenge, choice: 1),
    ])
  let records = fn(share) {
    let #(_, outs) =
      driver.steps(state: started, rules:, messages: [
        owed(creature: challenged_creature, from:, share:, index: 0),
      ])
    list.filter(driver.link_frames(outs:), fn(frame) {
      frame.message_id == 0x00C7
    })
  }
  assert records(Full) != []
  assert records(QuestOnly) == [] as "no challenge count"
  Nil
}

/// A quest-only kill owes its collect item straight into the bags.
fn collect_kill() -> Nil {
  let #(entered, rules) = driver.a_player_with(quests: [loot.collecting()])
  let rules =
    Rules(
      ..rules,
      drops: loot.lists_for(creature: chompy, items: [#(stimpack, 3)]),
    )
  let #(_, asked, outs) =
    taken(
      state: entered.character,
      rules:,
      message: owed(
        creature: chompy,
        from: entered.unit.address,
        share: QuestOnly,
        index: 0,
      ),
    )
  assert !list.any(outs, loot.is_draw) as "no drop is rolled"
  assert loot.asked_item(outs:) == Ok(collected)
    as "the collect item is asked of the store, as for a use"
  let #(held, _) =
    driver.steps(state: asked, rules:, messages: [
      loot.answered(
        store.Bought(amount: 0, made: [
          loot.made(item2: collected, guid: 900, count: 1),
        ]),
      ),
    ])
  assert list.map(held.loot_holder.drops, fn(drop) { drop.item2_id }) == []
    as "nothing waits in the loot holder"
  assert held.items != entered.character.items as "the item is in the bags"
}

/// A quest-only kill moves the player's path missions.
fn path_kill() -> Nil {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: fixture_tables.shared(),
      faction: 166,
      level: 3,
      quests: [],
    )
  let state =
    State(
      ..player.character,
      loaded: store.Character(..player.character.loaded, path: 0),
      path_experience: PathExperience(
        ..player.character.path_experience,
        soldier: 0,
      ),
      path_book: path_mission.Book(
        rows: [],
        held: set.from_list([253]),
        current: option.None,
        owed: [],
      ),
    )
  let #(_, _, outs) =
    taken(
      state:,
      rules:,
      message: owed(
        creature: path_creature,
        from: player.unit.address,
        share: QuestOnly,
        index: 0,
      ),
    )
  assert list.any(outs, fn(out) {
    case out {
      Ask(request: store.PathMissions(..), ..) -> True
      _ -> False
    }
  })
    as "the missions the kill moved are saved"
}

pub fn a_checklist_quest_counts_a_kill_the_member_did_not_see_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_group(
    group: 1322,
    creature: 11_251,
    edits: [],
  )
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 3, quests: [
      quest_support.accepted(quest_id: 3487, progress: [0, 0, 0]),
    ])
  let rows = [
    #(Full, "a full credit"),
    #(QuestOnly, "a quest-only credit"),
  ]
  list.each(rows, fn(row) {
    let #(share, reason) = row
    let #(_, outs) =
      driver.steps(state: entered.character, rules:, messages: [
        owed(creature: 11_251, from: entered.unit.address, share:, index: 3),
      ])
    assert loot.quest_frames(outs:)
      == [
        message_support.quest_progress_frame(quest: 3487, index: 0, progress: 8),
      ]
      as {
        reason
        <> ": the picture holds no unit of the credit, and the credit's index 3 sets bit 3"
      }
  })
}

pub fn two_members_roll_their_own_loot_and_earn_by_their_own_level_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let addresses = fn(level) {
    let #(entered, rules) = driver.a_player_in(tables:, level:, quests: [])
    let rules =
      Rules(
        ..rules,
        drops: loot.lists_for(creature: beast, items: [
          #(stimpack, 1),
          #(other_drop, 1),
        ]),
      )
    #(entered, rules)
  }
  let first = addresses(1)
  let second = addresses(3)
  // The map's rule owes both members of the party the kill, each in full.
  let member = fn(address) {
    Member(
      address:,
      place: place_support.live_character_place(),
      alive: True,
      group_id: 7,
    )
  }
  let other = map_support.address(number: 99)
  let owed_to =
    kill_share.recipients(
      hits: [
        Hit(
          address: { first.0 }.unit.address,
          unit_id: 1,
          group_id: 7,
          away: False,
        ),
      ],
      members: [member({ first.0 }.unit.address), member(other)],
      corpse: place_support.live_character_place(),
      rule: first_hit.FirstHit,
      dungeon: False,
    )
  assert list.map(owed_to, fn(one) { one.1 }) == [Full, Full]
    as "one credit for each of the two members"
  let rolled = fn(player: #(driver.Player, Rules), share, entropy: BitArray) {
    let #(entered, rules) = player
    let #(killed, on_kill) =
      driver.steps(state: entered.character, rules:, messages: [
        owed(creature: beast, from: entered.unit.address, share:, index: 0),
      ])
    let #(done, _) =
      driver.steps(state: killed, rules:, messages: [
        loot.end_of_input(),
        loot.drawn(entropy),
      ])
    let expected =
      experience.credited(
        progress: experience.Progress(
          experience: entered.character.experience,
          level: entered.character.loaded.level,
          rest_experience: entered.character.rest_experience,
        ),
        credit: Credit(
          unit_id: driver.killed_unit_id,
          creature_id: Creature2Id(beast),
          faction_id: Faction2Id(219),
          level: 1,
          place: place_support.live_character_place(),
          corpse_for_ms: driver.corpse_for_ms,
          share:,
          checklist_index: 0,
        ),
        tables:,
        numbers: rules.numbers,
      )
    #(
      list.map(done.loot_holder.drops, fn(drop) { drop.item2_id }),
      gains(on_kill),
      expected.progress.experience - entered.character.experience,
    )
  }
  let assert [#(_, first_share), #(_, second_share)] = owed_to
  let #(first_drops, first_gains, first_expected) =
    rolled(first, first_share, <<0:32>>)
  let #(second_drops, second_gains, second_expected) =
    rolled(second, second_share, <<0xFFFFFFFF:32>>)
  assert first_drops == [Item2Id(stimpack)]
    && second_drops == [Item2Id(other_drop)]
    as "each member rolls with its own entropy"
  assert first_gains == [first_expected] && second_gains == [second_expected]
    as "each member earns by its own level"
  assert first_expected != second_expected
}
