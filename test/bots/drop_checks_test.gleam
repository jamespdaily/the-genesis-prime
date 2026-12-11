//// What the sitting bot's rule for the quest-item drop check (`bots/sitting_bot/drop_checks`)
//// says of the kills it counts and the items the server grants for them. The client's own check
//// of a quest for a faction, 0x1405529c0, is Quest2 `questPlayerFactionEnum`: 0 Exile only (faction
//// 167), 1 Dominion only (166), 2 both, 3 or more none. A grant is a 0x0111 of the reason 15
//// (Loot). A drop is chance, so the check passes only when the item the quest allows arrives, fails
//// when an item it withholds arrives, and says not seen for every kill that gave neither. The
//// number of kills and the sentences are this tool's own choice.

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/drop_checks.{type State}
import bots/sitting_bot/effects.{DropDied, DropGranted}
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import tools/owned_test

/// The Item2 ids of the items the tests grant, and the `questPlayerFactionEnum` of each one's
/// quest.
const exile_only_item = 6954

const dominion_only_item = 6955

const both_item = 6956

const nobody_item = 6957

/// An item that starts no quest.
const plain_item = 6958

const creature_unit = 11

const other_unit = 12

fn quest_items() -> dict.Dict(Int, Int) {
  dict.from_list([
    #(exile_only_item, 0),
    #(dominion_only_item, 1),
    #(both_item, 2),
    #(nobody_item, 3),
  ])
}

/// A rule for a bot of this faction that has pressed at the creature's unit.
fn bot_of(faction_id faction_id: Int) -> State {
  drop_checks.new(own_faction_id: faction_id, quest_items: quest_items())
  |> drop_checks.pressed(unit_id: creature_unit)
}

/// The state after the rule reads each of these effects, in order.
fn took(
  state state: State,
  effects effects: List(effects.DropEffect),
) -> State {
  list.fold(effects, state, fn(state, effect) {
    drop_checks.took(state:, effect:)
  })
}

fn verdict_of(state: State) -> cast_checks.Verdict {
  drop_checks.outcome(state:).verdict
}

fn reason_of(state: State) -> String {
  drop_checks.outcome(state:).reason
}

pub fn a_drop_check_with_no_kill_made_says_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  let state = bot_of(faction_id: faction_level.dominion_faction)
  assert verdict_of(state) == NotSeen as "a bot that made no kill saw nothing"
  assert string.contains(reason_of(state), "no kill")
    as "the reason says no kill was made"
  assert drop_checks.kills(state:) == 0 as "no kill is counted"
  assert string.starts_with(
    drop_checks.line(drop_checks.outcome(state:)),
    "quest item drop: NOT SEEN.",
  )
    as "the line names the check and the word"
  let pressed_only = drop_checks.pressed(state:, unit_id: other_unit)
  assert verdict_of(pressed_only) == NotSeen
    as "a press that killed nothing is no kill"
  assert drop_checks.kills(state: pressed_only) == 0
    as "a press that killed nothing is no kill"
}

pub fn a_quest_item_of_the_bots_own_faction_granted_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's check 0x1405529c0: quest enum 1 allows the Dominion (166), 0 the Exiles (167).
  let dominion =
    took(bot_of(faction_id: faction_level.dominion_faction), [
      DropDied(unit_id: creature_unit),
      DropGranted(item2_id: dominion_only_item),
    ])
  assert verdict_of(dominion) == Pass
    as "a Dominion bot is granted a Dominion-only quest item"
  assert string.contains(reason_of(dominion), int.to_string(dominion_only_item))
    as "the reason names the item"
  assert string.starts_with(
    drop_checks.line(drop_checks.outcome(state: dominion)),
    "quest item drop: PASS.",
  )
    as "the line says PASS"
  let exile =
    took(bot_of(faction_id: faction_level.exile_faction), [
      DropGranted(item2_id: exile_only_item),
    ])
  assert verdict_of(exile) == Pass
    as "an Exile bot is granted an Exile-only quest item"
  let both =
    took(bot_of(faction_id: faction_level.dominion_faction), [
      DropGranted(item2_id: both_item),
    ])
  assert verdict_of(both) == NotSeen
    as "an item of a quest for either faction says nothing of the faction check"
}

pub fn a_quest_item_of_the_other_faction_granted_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let dominion =
    took(bot_of(faction_id: faction_level.dominion_faction), [
      DropDied(unit_id: creature_unit),
      DropGranted(item2_id: exile_only_item),
    ])
  assert verdict_of(dominion) == Fail
    as "a Dominion bot is granted an Exile-only quest item"
  assert string.contains(reason_of(dominion), int.to_string(exile_only_item))
    as "the reason names the item"
  assert string.starts_with(
    drop_checks.line(drop_checks.outcome(state: dominion)),
    "quest item drop: FAIL.",
  )
    as "the line says FAIL"
  let exile =
    took(bot_of(faction_id: faction_level.exile_faction), [
      DropGranted(item2_id: dominion_only_item),
    ])
  assert verdict_of(exile) == Fail
    as "an Exile bot is granted a Dominion-only quest item"
  let nobody =
    took(bot_of(faction_id: faction_level.dominion_faction), [
      DropGranted(item2_id: nobody_item),
    ])
  assert verdict_of(nobody) == Fail
    as "an item of a quest that allows no faction is withheld from both"
  let both_arrived =
    took(bot_of(faction_id: faction_level.dominion_faction), [
      DropGranted(item2_id: dominion_only_item),
      DropGranted(item2_id: exile_only_item),
    ])
  assert verdict_of(both_arrived) == Fail
    as "a withheld item arriving fails the check whatever else arrived"
}

pub fn kills_with_no_grant_at_all_stay_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  // A drop is chance: the bot kills, nothing arrives, and the check cannot pass.
  let killed = [DropDied(unit_id: creature_unit)]
  let state =
    took(bot_of(faction_id: faction_level.dominion_faction), killed)
    |> took([DropDied(unit_id: other_unit)])
  assert drop_checks.kills(state:) == 1
    as "only a unit the bot pressed at counts, once"
  assert verdict_of(state) == NotSeen as "a kill with no grant is not a pass"
  assert string.contains(reason_of(state), "1 kill")
    as "the reason counts the kills"
  let many =
    int.range(
      from: 1,
      to: drop_checks.kills_wanted + 1,
      with: state,
      run: fn(state, unit) {
        drop_checks.pressed(state:, unit_id: 100 + unit)
        |> took([DropDied(unit_id: 100 + unit)])
      },
    )
  assert verdict_of(many) == NotSeen
    as "however many kills, no grant is not a pass"
  let plain =
    took(many, [
      DropGranted(item2_id: plain_item),
      DropGranted(item2_id: both_item),
    ])
  assert verdict_of(plain) == NotSeen
    as "a drop that starts no quest, or a quest for either faction, is no evidence"
}
