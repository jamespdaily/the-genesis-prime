//// The unit's copy of the character's achievement entries: what it starts with and what the
//// character sends it after a change, by the character's rule and the unit's. Expected values
//// come from these places.
//// - `0x14049f770` and `0x14049f810`: prerequisite types 7 and 201 read the entries the client's
////   own manager holds, which are the ones 0x00AE and 0x00AF sent (`achievement_book.view`).
//// - The Achievement rows 1523 (the last boss of Levian Bay) and 1730 (of the Crimson Isle), a
////   Dominion character's; 1730 is earned by the kill of the Megatech Warbot 31792 (the server's
////   marked guess, `achievement_last_boss_test`).

import character/character_loot_support as loot
import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/world_entry
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/unit/copy
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/player/prerequisite_player
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/achievement_support
import support/character_rule_driver_support as driver
import support/character_tables
import tools/owned_test

/// The Megatech Warbot.
const warbot = 31_792

/// Creature2 12516, a creature no achievement here names.
const another_creature = 12_516

/// The achievements copies among the outs, as the messages the unit is sent.
fn copies_sent(outs outs: List(Out)) -> List(unit_message.CharacterMessage) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(
        unit_message.Copy(change: copy.AchievementsChanged(..), ..) as message,
      ) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

/// The entries of each achievements copy among the outs.
fn entries_sent(outs outs: List(Out)) -> List(List(AchievementEntry)) {
  list.filter_map(copies_sent(outs:), fn(message) {
    case message {
      unit_message.Copy(change: copy.AchievementsChanged(entries:), ..) ->
        Ok(entries)
      _ -> Error(Nil)
    }
  })
}

/// The entry the client holds of an achievement of one slot once it is met.
fn met(id id: Int) -> AchievementEntry {
  AchievementEntry(
    achievement_id: id,
    word_a: 1,
    word_b: 0,
    completed_filetime: world_entry_support.filetime,
  )
}

/// The unit after it takes the achievements copies among the outs.
fn taken(
  unit unit: unit_state.State,
  outs outs: List(Out),
) -> unit_state.State {
  list.fold(copies_sent(outs:), unit, fn(unit, message) {
    unit_take_support.take(
      state: unit,
      input: unit_input.FromCharacter(message),
    ).0
  })
}

/// A play of a level 10 Dominion character holding these entries: the character, its rules
/// and its unit.
fn played(
  held held: List(HeldAchievement),
) -> #(State, Rules, unit_state.State) {
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 10)
  let #(_, state, unit) =
    world_entry_support.entry_with_achievements(
      tables:,
      character:,
      achievements: held,
    )
  #(
    world_entry_support.judged(state:),
    world_entry_support.character_rules(character: state, tables:),
    unit,
  )
}

/// The character after one kill of the creature, its input ended and the store's answer: the
/// state and what it did at the answer.
fn killed(
  state state: State,
  rules rules: Rules,
  unit unit: unit_state.State,
  creature creature: Int,
) -> #(State, List(Out)) {
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature:, from: unit.address),
      loot.end_of_input(),
    ])
  achievement_support.saved(state:, rules:)
}

pub fn the_unit_holds_the_achievements_at_entry_and_after_a_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let held = [achievement_support.met(1523)]
  let #(state, rules, unit) = played(held:)
  assert unit.copies.achievements == dict.from_list([#(1523, met(id: 1523))])
    as "a play's unit starts with every entry the client is sent"
  assert prerequisite_player.checker_of(unit).achievements
    == Some(achievement_book.view(tables:, held:))
    as "and its prerequisite checks read them"

  let #(state, outs) = killed(state:, rules:, unit:, creature: warbot)
  assert entries_sent(outs:) == [[met(id: 1730)]]
    as "a kill that earns an achievement sends the unit that entry alone"
  let unit = taken(unit:, outs:)
  assert unit.copies.achievements
    == dict.from_list([#(1523, met(id: 1523)), #(1730, met(id: 1730))])
    as "the unit holds it beside those it had"

  let #(_, outs) = killed(state:, rules:, unit:, creature: warbot)
  assert entries_sent(outs:) == []
    as "a kill that changes nothing sends nothing"
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      driver.a_kill_of(creature: another_creature, from: unit.address),
      loot.end_of_input(),
    ])
  assert entries_sent(outs:) == []

  let assert Ok(#(rejoining, _)) =
    world_entry.rejoining(
      character: state,
      moving: False,
      place: unit.entered_at,
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: world_entry_support.origin(),
    )
    as "the character entered this world once"
  let assert Ok(start) =
    world_entry.start_at_join(
      state: rejoining,
      tables:,
      origin: world_entry_support.origin(),
    )
  assert start.achievements
    == dict.from_list([#(1523, met(id: 1523)), #(1730, met(id: 1730))])
    as "a rejoin's unit starts with every entry, those earned in the stay among them"

  a_turn_in_sends_its_entries()
}

/// A turn-in that ticks an achievement, at its saved answer.
fn a_turn_in_sends_its_entries() -> Nil {
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.listing(id: 20_001, quests: [10_520, 900_002]),
  ])
  let #(entered, rules, facts) =
    dorian_support.a_player_holding_at_dorian(tables:, held: [
      achievement_support.met(1523),
    ])
  let #(state, asked) = dorian_support.turn_in_asked(entered:, rules:, facts:)
  let assert [Ask(kind: character_ask.TurningIn(turn_in:, ..), ..)] = asked
    as "an accepted turn-in asks the store once"
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [dorian_support.saved(turn_in:)])
  assert entries_sent(outs:)
    == [
      [
        AchievementEntry(
          achievement_id: 20_001,
          word_a: 1,
          word_b: 0,
          completed_filetime: 0,
        ),
      ],
    ]
    as "a turn-in sends the unit the entry it ticked alone"
}
