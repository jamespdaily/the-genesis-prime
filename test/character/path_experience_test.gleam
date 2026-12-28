//// A character's experience on each of the four paths in the rules: every save of the character
//// passes the loaded values back, and world entry sends them in the 0x6BC. Expected values come
//// from these places.
//// - Fact `opcode.0x6bc` (reader `0x14008d480`; `CreatePlayerPath` `0x14056e070`): the body is
////   the path in 3 bits, then the experience on the Soldier, Settler, Scientist and Explorer
////   paths in 32 bits each, in that order, the unlocked paths in 4 bits and the days since the
////   last path change as float32 bits. The client derives each level from the experience
////   (`PathLevel`), so no level is sent. Only the character's own path is unlocked, so the
////   unlocked bits are the bit of its path, and -1.0 days (0xBF800000) leave no change cooldown
////   (GameFormula 2366: 1800 seconds).
//// - The contract in the doc comments of `PathExperience`, `SavePlace` and `TurnInQuest`
////   (`genesis_prime/platform/store/store`): each save writes the four values the character
////   holds, unchanged, so a save never loses them, whatever the save is for.

import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_settings
import genesis_prime/character/message as character_message
import genesis_prime/data/message/player_path.{type PlayerPath, PlayerPath}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type PathExperience, PathExperience}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/life/player_life
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import tools/owned_test

/// Four values that differ from each other, so a save that swaps two of them or gives one to
/// each is seen.
const distinct =
  PathExperience(
    soldier: 1111,
    settler: 22_222,
    scientist: 333_333,
    explorer: 4_444_444,
  )

/// The four values a save out asks the store to keep.
fn kept_by_the_save(outs outs: List(Out)) -> PathExperience {
  let assert [kept] =
    list.filter_map(outs, fn(out) {
      case out {
        Ask(request: store.Move(store.SavePlace(path_experience:, ..)), ..) ->
          Ok(path_experience)
        Ask(request: store.Items(store.TurnInQuest(path_experience:, ..)), ..) ->
          Ok(path_experience)
        _ -> Error(Nil)
      }
    })
    as "the step asks the store for one save"
  kept
}

/// The values each save of the character asks the store to keep, by the name of the save: a
/// place save of the periodic pull, the save of a quest turn-in and the save that ends the play,
/// each taken by `held` in the Dorian world.
fn kept_by_each_save(
  held held: character.State,
  entered entered: driver.Player,
  rules rules: character_settings.Rules,
  facts facts: unit_facts.Facts,
) -> List(#(String, PathExperience)) {
  let unit = entered.unit.address
  let report =
    unit_report.Report(
      revision: 1,
      place: entered.unit.entered_at,
      health: Some(player_life.saved_health(life: entered.unit.life)),
    )
  let pull = character_message.Timer(timer: character_message.SaveTimer)
  let turn_in =
    character_message.Forwarded(
      seq: 1,
      intent: character_intent_support.turn_in_of(quest_id: 10_520),
      facts:,
    )
  let rows = [
    #("a place save of the periodic pull", [pull], [
      character_message.Reported(from: unit, request: 1, report:),
    ]),
    #("the save of a quest turn-in", [], [turn_in]),
    #("the save that ends the play, on camp", [], [
      character_message.Camped(from: unit, report:),
    ]),
  ]
  list.map(rows, fn(row) {
    let #(name, before, last) = row
    let #(ready, _) = driver.steps(state: held, rules:, messages: before)
    let #(after, outs) = driver.steps(state: ready, rules:, messages: last)
    // A turn-in first asks for the values its rolls need.
    let outs = case outs {
      [character_out.Draw(count:)] ->
        driver.steps(state: after, rules:, messages: [
          character_message.Drawn(entropy: dorian_support.zeros(count:)),
        ]).1
      _ -> outs
    }
    #(name, kept_by_the_save(outs:))
  })
}

pub fn every_save_returns_the_loaded_path_experience_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules, facts) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let held = character.State(..entered.character, path_experience: distinct)
  list.each(kept_by_each_save(held:, entered:, rules:, facts:), fn(row) {
    assert row.1 == distinct as row.0
  })
}

/// Four totals that differ from each other and are each below the 49,470 of path level 30, so a
/// gain on any of them is added.
const partway =
  PathExperience(
    soldier: 1111,
    settler: 2222,
    scientist: 33_333,
    explorer: 44_444,
  )

/// The character of the Dorian world on the Scientist path (2) holding `partway`, after a
/// `!pathxp 270`.
fn raised_on_the_scientist_path(
  entered entered: driver.Player,
  rules rules: character_settings.Rules,
) -> character.State {
  let held =
    character.State(
      ..entered.character,
      loaded: store.Character(..entered.character.loaded, path: 2),
      path_experience: partway,
      unlocked_paths: int.bitwise_shift_left(1, 2),
    )
  driver.steps(state: held, rules:, messages: [
    character_message.PathExperienceAdd(amount: 270),
  ]).0
}

pub fn the_next_save_keeps_the_raised_path_total_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules, facts) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let raised = raised_on_the_scientist_path(entered:, rules:)
  list.each(kept_by_each_save(held: raised, entered:, rules:, facts:), fn(row) {
    assert row.1 == PathExperience(..partway, scientist: 33_603)
      as {
        row.0
        <> ": the four values ride the ask, and the raised total is in the Scientist field alone"
      }
  })
}

/// The 0x6BC body among the frames a world entry sends.
fn path_message_of(entered entered: List(Frame)) -> PlayerPath {
  let frame =
    world_entry_support.only_frame(
      frames: entered,
      message_id: player_path.message_id,
    )
  let assert Ok(message) = player_path.decode(frame.body)
    as "the 0x6BC the entry sends is one the codec reads"
  message
}

pub fn world_entry_sends_the_loaded_experiences_in_the_four_fields_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let base = world_entry_support.character(class: 4, faction: 166, level: 1)
  // The active path moves through all four, and each is the bit of the unlocked paths.
  list.each([0, 1, 2, 3], fn(path) {
    let #(effects, played) =
      world_entry_support.entry_with_path_experience(
        tables:,
        character: store.Character(..base, path:),
        path_experience: distinct,
      )
    assert played.path_experience == distinct
      as "the character the entry builds holds the loaded experiences, so its first save writes them back"
    assert path_message_of(entered: world_entry_support.frames_of(effects:))
      == PlayerPath(
        path:,
        soldier_experience: 1111,
        settler_experience: 22_222,
        scientist_experience: 333_333,
        explorer_experience: 4_444_444,
        unlocked_paths: int.bitwise_shift_left(1, path),
        last_path_change_days: 0xBF800000,
      )
      as "opcode.0x6bc: each stored experience in the field of its path, in the order Soldier, Settler, Scientist, Explorer, whatever the active path; only the active path unlocked; -1.0 days"
  })
}

pub fn world_entry_sends_zero_with_none_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(frames, _) = world_entry_support.entering(class_id: 4, level: 1)
  assert path_message_of(entered: frames)
    == PlayerPath(
      path: 3,
      soldier_experience: 0,
      settler_experience: 0,
      scientist_experience: 0,
      explorer_experience: 0,
      unlocked_paths: 8,
      last_path_change_days: 0xBF800000,
    )
    as "opcode.0x6bc: the stored path 3 (Explorer); experience 0 on each path, which is path level 1 (PathLevel), when the store holds none; only the character's own path unlocked, bit 3 is 8; -1.0 days (0xBF800000), so no path change cooldown is left (GameFormula 2366: 1800 seconds)"
}

pub fn a_rejoin_after_a_gain_sends_the_raised_total_in_0x6bc_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, rules, _) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let raised = raised_on_the_scientist_path(entered:, rules:)
  let #(_, _, effects) =
    world_entry_support.rejoined(character: raised, entered: entered.unit)
  assert path_message_of(entered: world_entry_support.frames_of(effects:))
    == PlayerPath(
      path: 2,
      soldier_experience: 1111,
      settler_experience: 2222,
      scientist_experience: 33_603,
      explorer_experience: 44_444,
      unlocked_paths: 4,
      last_path_change_days: 0xBF800000,
    )
    as "opcode.0x6bc: the raised total in the field of the active path (2, Scientist), the other three as they were, only the active path unlocked (bit 2 is 4), -1.0 days"
}
