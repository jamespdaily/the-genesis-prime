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
//// - The combat sprint: in combat the client's key casts Spell4 1316 itself at every setting
////   (`sprint.in_combat`: the setting is not checked), and its release ends the cast; the
////   server carries both out as a `StartCombatCast` and an `EndCombatCast`. When combat ends
////   or the unit dies the cast ends, and the free sprint follows by the setting and the key
////   (the decision of 2026-12-04, a marked guess).
//// - The start and end timing of the server's own cast is this project's marked guess, as the
////   issue's decision of 2026-12-03 says.

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/shared/spell/sprint.{
  type Effect, type Input, type Riding, type State, Arrived, CombatCastGone,
  CombatChanged, Died, EndCast, EndCombatCast, KeyChanged, OnFoot, OnHoverboard,
  OnMount, RideChanged, SettingChosen, StartCast, StartCombatCast,
}
import genesis_prime/unit/spell/sprint_spell
import gleam/int
import gleam/list
import support/fixture_tables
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
  assert steps == [[StartCast(OnFoot)], [], []]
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
  assert steps
    == [[StartCast(OnFoot)], [], [EndCast(OnFoot)], [], [StartCast(OnFoot)]]
    as "opcode.0x17e: 1 starts the cast, a second 1 changes nothing, 0 ends it, a second 0 changes nothing"
  let #(_, ended) = sprint.take(state:, input: KeyChanged(start: False))
  assert ended == [EndCast(OnFoot)]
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
  assert steps == [[StartCast(OnFoot)], [EndCast(OnFoot)], [], [], [], []]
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
  assert steps == [[EndCast(OnFoot)], []]
    as "text 687255: combat ends the sprint once, and the client sends nothing on release at Sprint"
  let #(_, held) =
    after(state: arrived_at(setting: run), inputs: [
      KeyChanged(start: True),
      CombatChanged(in_combat: True),
    ])
  assert held == [[StartCast(OnFoot)], [EndCast(OnFoot)]]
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
  assert steps == [[EndCast(OnFoot)], [StartCast(OnFoot)], []]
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
  assert held_steps
    == [[StartCast(OnFoot)], [EndCast(OnFoot)], [StartCast(OnFoot)]]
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
  assert steps
    == [
      [EndCast(OnFoot)],
      [StartCast(OnFoot)],
      [EndCast(OnFoot)],
      [StartCast(OnFoot)],
    ]
    as "the client sends no release at Sprint, so the server ends its cast when the setting leaves 2"
  let #(_, in_combat) =
    after(state: arrived_at(setting: sprint_setting), inputs: [
      CombatChanged(in_combat: True),
      SettingChosen(setting: walk),
      SettingChosen(setting: sprint_setting),
    ])
  assert in_combat == [[EndCast(OnFoot)], [], []]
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
  assert steps == [[EndCast(OnFoot)], [], [], [], []]
    as "death ends the cast once, and nothing starts one while dead"
  let #(_, back) =
    after(state: dead, inputs: [
      Arrived(in_combat: True),
      CombatChanged(in_combat: False),
    ])
  assert back == [[], [StartCast(OnFoot)]]
    as "a respawn in combat starts none; its end starts it"
  let #(_, out_of_combat) =
    after(state: dead, inputs: [Arrived(in_combat: False)])
  assert out_of_combat == [[StartCast(OnFoot)]]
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
  assert steps == [[], [EndCast(OnFoot)]]
    as "a key the rule ignored at Sprint is not held when the setting becomes Run"
}

/// A unit that has arrived in combat at a setting.
fn in_combat_at(setting setting: Int) -> State {
  let #(state, _) =
    after(state: sprint.new(), inputs: [
      SettingChosen(setting:),
      Arrived(in_combat: True),
    ])
  state
}

pub fn a_key_press_in_combat_starts_the_combat_cast_at_every_setting_and_the_release_ends_it_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([walk, run, sprint_setting], fn(setting) {
    let #(state, steps) =
      after(state: in_combat_at(setting:), inputs: [
        KeyChanged(start: True),
        KeyChanged(start: False),
      ])
    assert steps == [[StartCombatCast(OnFoot)], [EndCombatCast(OnFoot)]]
      as {
        "the client's key in combat casts Spell4 1316 at setting "
        <> int.to_string(setting)
        <> " and its release ends it"
      }
    assert !sprint.combat_cast(state)
      as "after the release no combat cast stands"
    let #(pressed, _) =
      sprint.take(state: in_combat_at(setting:), input: KeyChanged(start: True))
    assert sprint.combat_cast(pressed)
      as "after the press the rule holds the combat cast"
  })
  let #(_, out_of_combat) =
    after(state: arrived_at(setting: run), inputs: [
      KeyChanged(start: True),
      KeyChanged(start: False),
    ])
  assert out_of_combat == [[StartCast(OnFoot)], [EndCast(OnFoot)]]
    as "out of combat the key is the free sprint's, not the combat cast's"
}

pub fn a_second_press_while_the_combat_cast_lives_starts_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, steps) =
    after(state: in_combat_at(setting: sprint_setting), inputs: [
      KeyChanged(start: True),
      KeyChanged(start: True),
      KeyChanged(start: True),
    ])
  assert steps == [[StartCombatCast(OnFoot)], [], []]
    as "the cast lives, so a press again asks for no second one"
  assert sprint.combat_cast(state) as "and the one cast stands"
  let #(_, released) = sprint.take(state:, input: KeyChanged(start: False))
  assert released == [EndCombatCast(OnFoot)] as "one release ends the one cast"
}

pub fn combat_ending_ends_the_combat_cast_and_the_free_sprint_follows_by_the_setting_and_the_key_test() -> Nil {
  use <- owned_test.run(5000)
  // Rows: the setting the unit holds when combat ends, and whether its key is down.
  // The setting is chosen after the press for the rows the press at that setting cannot
  // reach: a setting chosen drops the key (`SettingChosen`), and the cast stays.
  let pressed_at = fn(setting) {
    let #(state, steps) =
      after(state: in_combat_at(setting:), inputs: [KeyChanged(start: True)])
    assert steps == [[StartCombatCast(OnFoot)]]
    state
  }
  let ended = fn(state) {
    let #(next, effects) =
      sprint.take(state:, input: CombatChanged(in_combat: False))
    assert !sprint.combat_cast(next) as "combat's end leaves no combat cast"
    effects
  }
  assert ended(pressed_at(sprint_setting))
    == [EndCombatCast(OnFoot), StartCast(OnFoot)]
    as "setting 2: the free sprint follows the end of combat"
  assert ended(pressed_at(run)) == [EndCombatCast(OnFoot), StartCast(OnFoot)]
    as "setting 1 with the key down: the free sprint follows"
  let #(run_up, chosen) =
    after(state: pressed_at(sprint_setting), inputs: [
      SettingChosen(setting: run),
    ])
  assert chosen == [[]]
    as "choosing a setting in combat starts and ends nothing: the combat cast stands"
  assert ended(run_up) == [EndCombatCast(OnFoot)]
    as "setting 1 with the key up: nothing follows the cast's end"
  let #(walking, _) =
    after(state: pressed_at(run), inputs: [SettingChosen(setting: walk)])
  assert ended(walking) == [EndCombatCast(OnFoot)]
    as "setting 0: nothing follows"
}

pub fn combat_starting_with_the_key_already_down_starts_no_combat_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, steps) =
    after(state: arrived_at(setting: run), inputs: [
      KeyChanged(start: True),
      CombatChanged(in_combat: True),
    ])
  assert steps == [[StartCast(OnFoot)], [EndCast(OnFoot)]]
    as "the client sends no press when combat starts under a held key: the free sprint ends and no combat cast starts"
  assert !sprint.combat_cast(state) as "and none stands"
  let #(_, released) = sprint.take(state:, input: KeyChanged(start: False))
  assert released == []
    as "the release then ends nothing: there is no combat cast"
  let #(_, pressed_again) = sprint.take(state:, input: KeyChanged(start: True))
  assert pressed_again == [StartCombatCast(OnFoot)]
    as "a press after a release, still in combat, starts one"
}

pub fn death_ends_the_combat_cast_and_a_dead_units_press_starts_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(dead, steps) =
    after(state: in_combat_at(setting: sprint_setting), inputs: [
      KeyChanged(start: True),
      Died,
      Died,
      KeyChanged(start: True),
      KeyChanged(start: False),
    ])
  assert steps
    == [[StartCombatCast(OnFoot)], [EndCombatCast(OnFoot)], [], [], []]
    as "death ends the combat cast once, and a dead unit's press starts nothing"
  assert !sprint.combat_cast(dead) as "none stands"
  let #(_, back) =
    after(state: dead, inputs: [
      Arrived(in_combat: True),
      KeyChanged(start: True),
    ])
  assert back == [[], [StartCombatCast(OnFoot)]]
    as "the unit that came back starts its next combat cast by a press"
}

pub fn a_combat_cast_gone_input_lets_the_next_press_start_again_test() -> Nil {
  use <- owned_test.run(5000)
  let #(refused, steps) =
    after(state: in_combat_at(setting: sprint_setting), inputs: [
      KeyChanged(start: True),
      CombatCastGone,
    ])
  assert steps == [[StartCombatCast(OnFoot)], []]
    as "a refused press or a persistence end gives the rule no effect back"
  assert !sprint.combat_cast(refused) as "but the rule no longer holds the cast"
  let #(_, again) =
    after(state: refused, inputs: [
      KeyChanged(start: False),
      KeyChanged(start: True),
    ])
  assert again == [[], [StartCombatCast(OnFoot)]]
    as "the release ends nothing and the next press starts again"
  let #(_, without) =
    after(state: in_combat_at(setting: sprint_setting), inputs: [
      KeyChanged(start: True),
      KeyChanged(start: True),
    ])
  assert without == [[StartCombatCast(OnFoot)], []]
    as "without the input the rule thinks 1316 still lives and starts nothing"
}

/// The Spell4 the server casts for the rule's one start effect.
fn spell_of(effects effects: List(Effect)) -> Int {
  let tables = fixture_tables.shared()
  let spell = case effects {
    [StartCast(riding:)] -> sprint_spell.spell(tables:, riding:)
    [StartCombatCast(riding:)] -> sprint_spell.combat_spell(tables:, riding:)
    _ -> panic as "the rule asks for one start"
  }
  let Spell4Id(spell4_id) = spell.spell4_id
  spell4_id
}

/// GameFormula 1227 (out of combat) and 415 (in combat) hold the sprint's Spell4 by the ride:
/// dataint0 on foot, dataint01 a hoverboard, dataint03 another mount (`0x1403982a0`).
pub fn each_ride_sprints_with_its_own_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(OnFoot, 80_529, 1316),
      #(OnHoverboard, 80_531, 56_621),
      #(OnMount, 80_530, 56_476),
    ],
    fn(row) {
      let #(riding, free, combat) = row
      let #(_, free_steps) =
        after(state: sprint.new(), inputs: [
          RideChanged(riding),
          Arrived(in_combat: False),
        ])
      let assert [[], started] = free_steps
        as "the arrival out of combat at Sprint starts the sprint of the ride"
      assert spell_of(started) == free as "out of combat"
      let #(_, combat_steps) =
        after(state: in_combat_at(setting: sprint_setting), inputs: [
          RideChanged(riding),
          KeyChanged(start: True),
        ])
      let assert [[], pressed] = combat_steps
        as "a press in combat starts the combat cast of the ride"
      assert spell_of(pressed) == combat as "in combat"
    },
  )
}

pub fn boarding_while_sprinting_swaps_the_sprint_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([OnHoverboard, OnMount], fn(riding: Riding) {
    let #(_, free) =
      after(state: arrived_at(setting: sprint_setting), inputs: [
        RideChanged(riding),
        RideChanged(riding),
        RideChanged(OnFoot),
      ])
    assert free
      == [
        [EndCast(OnFoot), StartCast(riding)],
        [],
        [EndCast(riding), StartCast(OnFoot)],
      ]
      as "a change of ride ends the running sprint and starts the new ride's, once"
    let #(_, held) =
      after(state: in_combat_at(setting: sprint_setting), inputs: [
        KeyChanged(start: True),
        RideChanged(riding),
        RideChanged(OnFoot),
        KeyChanged(start: False),
        RideChanged(riding),
      ])
    assert held
      == [
        [StartCombatCast(OnFoot)],
        [EndCombatCast(OnFoot), StartCombatCast(riding)],
        [EndCombatCast(riding), StartCombatCast(OnFoot)],
        [EndCombatCast(OnFoot)],
        [],
      ]
      as "in combat the new ride's cast starts only while the key is down"
  })
}
