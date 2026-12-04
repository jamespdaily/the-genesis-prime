//// The out-of-combat sprint's rule (`genesis_prime/shared/spell/sprint`): when the server's own
//// cast of Spell4 80529 runs. Expected values come from these places.
//// - `opcode.0x63b`: the client sends the move speed setting after each entry, so until it does
////   the setting is the Sprint setting, 2, which the client's own default is; the setting holds
////   0 (Walk), 1 (Run) or 2 (Sprint).
//// - `opcode.0x17e` and `sprint.out_of_combat`: at Run the client sends 0x17E 1 when the key goes
////   down while moving and 0x17E 0 when it goes up; at Sprint, out of combat, it sends none, so
////   the cast ends only by the server; at Walk the key sprints nothing; in combat the key casts
////   Spell4 1316 (the sprint energy step).
//// - Text 687255: combat stops the free sprint.
//// - The start and end timing of the server's own cast is this project's marked guess, as the
////   issue's decision of 2026-12-03 says.

import genesis_prime/shared/spell/sprint.{
  type Effect, type Input, type State, Arrived, CombatChanged, Died, EndCast,
  KeyChanged, SettingChosen, StartCast,
}
import gleam/int
import gleam/list
import tools/owned_test

const walk = 0

const run = 1

const sprint_setting = 2

/// The effects of each input in turn, and the state after them all.
fn after(
  state state: State,
  inputs inputs: List(Input),
) -> #(State, List(List(Effect))) {
  let #(state, steps) =
    list.fold(inputs, #(state, []), fn(so_far, input) {
      let #(state, steps) = so_far
      let #(state, effects) = sprint.take(state:, input:)
      #(state, [effects, ..steps])
    })
  #(state, list.reverse(steps))
}

/// A unit that has arrived out of combat at a setting, running its sprint if the setting asks.
fn arrived_at(setting setting: Int) -> State {
  let #(state, _) =
    after(state: sprint.new(), inputs: [
      Arrived(in_combat: False),
      SettingChosen(setting:),
    ])
  state
}

pub fn move_speed_setting_defaults_to_sprint_until_0x63b_arrives_test() -> Nil {
  use <- owned_test.run(5000)
  assert sprint.setting(state: sprint.new()) == sprint_setting
    as "opcode.0x63b: the client's setting is Sprint until it sends one"
  let #(state, _) =
    after(state: sprint.new(), inputs: [
      Arrived(in_combat: False),
      CombatChanged(in_combat: True),
      CombatChanged(in_combat: False),
      KeyChanged(start: True),
      Died,
    ])
  assert sprint.setting(state:) == sprint_setting
    as "nothing but the client's 0x63B changes the setting"
}

pub fn move_speed_setting_keeps_each_value_0_1_2_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([walk, run, sprint_setting, run, walk], fn(setting) {
    let #(state, _) =
      after(state: sprint.new(), inputs: [SettingChosen(setting:)])
    assert sprint.setting(state:) == setting
      as { "setting " <> int.to_string(setting) <> " is kept" }
  })
  let #(state, _) =
    after(state: sprint.new(), inputs: [
      SettingChosen(setting: run),
      SettingChosen(setting: walk),
    ])
  assert sprint.setting(state:) == walk as "the last setting stands"
}

pub fn sprint_rule_setting_2_out_of_combat_starts_its_own_80529_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, steps) =
    after(state: sprint.new(), inputs: [
      Arrived(in_combat: False),
      SettingChosen(setting: sprint_setting),
      SettingChosen(setting: sprint_setting),
    ])
  assert steps == [[StartCast], [], []]
    as "the arrival out of combat at Sprint starts the cast once: the same setting again starts no second"
  assert sprint.take(state:, input: KeyChanged(start: True)).1 == []
    as "run twice at once, still one cast"
}

pub fn sprint_rule_setting_1_0x17e_1_starts_the_cast_and_0x17e_0_ends_it_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, steps) =
    after(state: arrived_at(setting: run), inputs: [
      KeyChanged(start: True),
      KeyChanged(start: True),
      KeyChanged(start: False),
      KeyChanged(start: False),
      KeyChanged(start: True),
    ])
  assert steps == [[StartCast], [], [EndCast], [], [StartCast]]
    as "opcode.0x17e: 1 starts the cast, a second 1 changes nothing, 0 ends it, a second 0 changes nothing"
  let #(_, ended) = sprint.take(state:, input: KeyChanged(start: False))
  assert ended == [EndCast]
}

pub fn sprint_rule_setting_0_never_sprints_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, steps) =
    after(state: sprint.new(), inputs: [
      Arrived(in_combat: False),
      SettingChosen(setting: walk),
      KeyChanged(start: True),
      CombatChanged(in_combat: True),
      CombatChanged(in_combat: False),
      KeyChanged(start: False),
    ])
  assert steps == [[StartCast], [EndCast], [], [], [], []]
    as "the arrival at the default Sprint starts the cast, Walk ends it, and then Walk starts none, held or not, in combat or out"
  let #(_, arrival) =
    after(state: sprint.new(), inputs: [
      SettingChosen(setting: walk),
      Arrived(in_combat: False),
    ])
  assert arrival == [[], []] as "an arrival at Walk starts none either"
}

pub fn sprint_rule_combat_start_ends_the_servers_own_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, steps) =
    after(state: arrived_at(setting: sprint_setting), inputs: [
      CombatChanged(in_combat: True),
      CombatChanged(in_combat: True),
    ])
  assert steps == [[EndCast], []]
    as "text 687255: combat ends the sprint once, and the client sends nothing on release at Sprint"
  let #(_, held) =
    after(state: arrived_at(setting: run), inputs: [
      KeyChanged(start: True),
      CombatChanged(in_combat: True),
    ])
  assert held == [[StartCast], [EndCast]]
    as "combat ends a held key's sprint too"
}

pub fn sprint_rule_combat_end_at_setting_2_starts_it_again_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, steps) =
    after(state: arrived_at(setting: sprint_setting), inputs: [
      CombatChanged(in_combat: True),
      CombatChanged(in_combat: False),
      CombatChanged(in_combat: False),
    ])
  assert steps == [[EndCast], [StartCast], []]
  let #(_, run_steps) =
    after(state: arrived_at(setting: run), inputs: [
      CombatChanged(in_combat: True),
      CombatChanged(in_combat: False),
    ])
  assert run_steps == [[], []]
    as "at Run with the key up the end of combat starts nothing"
  let #(_, held_steps) =
    after(state: arrived_at(setting: run), inputs: [
      KeyChanged(start: True),
      CombatChanged(in_combat: True),
      CombatChanged(in_combat: False),
    ])
  assert held_steps == [[StartCast], [EndCast], [StartCast]]
    as "at Run with the key still down the end of combat starts it"
}

pub fn sprint_rule_setting_change_away_from_2_ends_the_servers_own_cast_and_a_change_to_2_starts_it_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, steps) =
    after(state: arrived_at(setting: sprint_setting), inputs: [
      SettingChosen(setting: walk),
      SettingChosen(setting: sprint_setting),
      SettingChosen(setting: run),
      SettingChosen(setting: sprint_setting),
    ])
  assert steps == [[EndCast], [StartCast], [EndCast], [StartCast]]
    as "the client sends no release at Sprint, so the server ends its cast when the setting leaves 2"
  let #(_, in_combat) =
    after(state: arrived_at(setting: sprint_setting), inputs: [
      CombatChanged(in_combat: True),
      SettingChosen(setting: walk),
      SettingChosen(setting: sprint_setting),
    ])
  assert in_combat == [[EndCast], [], []]
    as "in combat a setting starts no sprint"
}

pub fn sprint_rule_death_ends_it_and_respawn_out_of_combat_restarts_it_test() -> Nil {
  use <- owned_test.run(5000)
  let #(dead, steps) =
    after(state: arrived_at(setting: sprint_setting), inputs: [
      Died,
      Died,
      CombatChanged(in_combat: False),
      SettingChosen(setting: run),
      SettingChosen(setting: sprint_setting),
    ])
  assert steps == [[EndCast], [], [], [], []]
    as "death ends the cast once, and nothing starts one while dead"
  let #(_, back) =
    after(state: dead, inputs: [
      Arrived(in_combat: True),
      CombatChanged(in_combat: False),
    ])
  assert back == [[], [StartCast]]
    as "a respawn in combat starts none; its end starts it"
  let #(_, out_of_combat) =
    after(state: dead, inputs: [Arrived(in_combat: False)])
  assert out_of_combat == [[StartCast]]
    as "a respawn out of combat at Sprint starts it again"
}

pub fn sprint_rule_0x17e_at_setting_2_out_of_combat_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let state = arrived_at(setting: sprint_setting)
  list.each([True, False], fn(start) {
    let #(next, effects) = sprint.take(state:, input: KeyChanged(start:))
    assert effects == []
      as "the client sends no 0x17E at Sprint out of combat, so one is ignored"
    assert next == state as "and it is not held for a later setting"
  })
  let #(_, steps) =
    after(state:, inputs: [
      KeyChanged(start: True),
      SettingChosen(setting: run),
    ])
  assert steps == [[], [EndCast]]
    as "a key the rule ignored at Sprint is not held when the setting becomes Run"
}
