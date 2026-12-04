//// The cast rule (`genesis_prime/unit/cast/cast`) for the sprint the server casts itself: Spell4
//// 80529 "Sprint - Tier 2", started and ended on a clock the test drives. Expected values come
//// from these places.
//// - Spell4 80529 (`table_rows`): castTime 0, castBarType 0, global cooldown kind 3, tier 2 of
////   Spell4Base 1316, stack group 26 (Spell4Base 1316's group; Spell4StackGroup 26 has cap 1).
//// - `sprint.spell_effects`: the spell's two Spell4Effects rows (213328 and 213333) are type 11
////   rows of property 100, flags 2 (a lasting node: bit 2 never ends by time), multiplier 1.0
////   and flat 0.5 or 0.65, 213328 for a caster without the Sprinter special (Prerequisite
////   22421, type 129, comparison 2) and 213333 for one under it (22422, comparison 1). The
////   Sprinter special is Spell4 52950, stack group 539.
//// - `opcode.0x7ff`, `opcode.0x7f4` and `opcode.0x7fe`: a start with no 0x7fd, the go and the
////   finish that takes the node off.
//// - `opcode.0x93a`: the change of property 100 reaches the client as the caster's change
////   (`CasterChangeStarts`, `CasterChangeEnds`).

import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/unit/unit_news.{CastFinished}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import genesis_prime/unit/spell/sprint_spell
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None}
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// The unit id of the caster of `support.caster()`.
const caster_unit = 7

/// The Spell4 of the sprint the server casts itself.
const sprint_id = 80_529

/// The Spell4 of the Sprinter item special.
const sprinter_id = 52_950

/// The property 100, MoveSpeedMultiplier.
const move_speed = 100

fn sprint() -> Spell {
  sprint_spell.spell(tables: fixture_tables.shared())
}

fn sprinter() -> Spell {
  let tables = fixture_tables.shared()
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id: sprinter_id,
      chain: [],
    )
    as "the Sprinter special is planned"
  spell
}

/// The state and effects of the sprint started at `ms`, its go answered.
fn started(state state: State, at ms: Int) -> #(State, List(Effect)) {
  let #(state, effects) =
    cast.sprint_started(
      cast: state,
      caster: support.caster(),
      spell: sprint(),
      now: support.at(ms:),
    )
  support.answered_with_no_targets(state:, effects:, at: ms)
}

/// The state of a caster that holds the Sprinter special as an item's spell stands.
fn wearing_the_sprinter() -> State {
  let #(state, effects) =
    cast.standing_changed(
      cast: cast_state.new(),
      caster: support.caster(),
      wanted: support.without_item(spells: [sprinter()]),
      now: support.at(ms: 500),
    )
  let #(state, _) = support.answered_with_no_targets(state:, effects:, at: 500)
  state
}

/// The modifier of property 100 that a start gives: its source's effect row and its flat
/// amount, or the list of every such modifier.
fn speed_changes(effects effects: List(Effect)) -> List(#(Int, Float)) {
  list.filter_map(support.property_starts(effects:), fn(start) {
    case start.1 {
      unit_properties.Change(property: UnitProperty2Id(100), flat:, ..) ->
        Ok(#({ start.0 }.effect_id.value, flat))
      unit_properties.Change(..) | unit_properties.Conversion(..) -> Error(Nil)
    }
  })
}

fn near(value value: Float, wanted wanted: Float) -> Bool {
  float.absolute_value(value -. wanted) <. 0.000001
}

pub fn sprint_cast_starts_as_0x7ff_without_0x7fd_and_no_global_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = started(state: cast_state.new(), at: 1000)
  let ids = support.ids(frames: support.writes(effects:))
  assert list.first(ids) == Ok(0x07FF)
    as "opcode.0x7ff: the cast starts with its start"
  assert !list.contains(ids, 0x07FD)
    as "no 0x7fd: that answers a press, and nothing pressed this"
  let assert [start] = support.started_in(effects:)
  assert start.spell4_id == sprint_id && start.root_spell4_id == sprint_id
    as "Spell4 80529 is spell and root"
  assert start.parent_spell4_id == 0
    && start.caster_unit_id == caster_unit
    && start.primary_target_unit_id == caster_unit
    as "no parent, the caster its own primary target"
  let assert [go] = support.goes_in(effects:)
  assert go.cast_id == start.cast_id
    as "castTime 0: the go answers the start at once"
  assert state.global_cooldown_ends_ms == None
    as "global cooldown kind 3 starts none"
  assert support.started_timers(effects:) == []
    as "a lasting node never ends by time, so no timer"
  assert dict.size(state.casts) + dict.size(state.lingering) == 1
    as "one cast stands"
}

pub fn sprint_cast_raises_property_100_by_half_and_its_end_restores_1_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = started(state: cast_state.new(), at: 1000)
  let assert [start] = support.started_in(effects:)
  assert speed_changes(effects:) == [#(213_328, 0.5)]
    as "sprint.spell_effects: one row of property 100 applies, +0.5, the one for a caster without the Sprinter special"
  let assert [#(source, modifier)] = support.property_starts(effects:)
  assert source == support.source_of(cast_id: start.cast_id, effect_id: 213_328)
  assert modifier
    == unit_properties.Change(
      property: UnitProperty2Id(move_speed),
      mode: 3,
      multiplier: 1.0,
      flat: 0.5,
      per_level: 0.0,
    )
    as "x becomes x * 1.0 + 0.5: the 1.0 of a unit is 1.5"
  let #(_, ended) =
    cast.sprint_ended(cast: state, spell: sprint(), now: support.at(ms: 9000))
  assert support.caster_change_ends(effects: ended) == [source]
    as "the end takes the modifier off, so property 100 is 1.0 again"
}

pub fn sprint_cast_with_the_sprinter_prerequisite_raises_it_by_0_65_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, effects) = started(state: wearing_the_sprinter(), at: 1000)
  let assert [#(effect_id, flat)] = speed_changes(effects:)
  assert effect_id == 213_333
    as "Prerequisite 22422 (type 129, comparison 1): the row for a caster holding the Sprinter special"
  assert near(value: flat, wanted: 0.65)
    as "sprint.spell_effects: dataBits03 1059481190 is 0.65"
  let #(_, without) = started(state: cast_state.new(), at: 1000)
  assert speed_changes(effects: without) == [#(213_328, 0.5)]
    as "Prerequisite 22421 (comparison 2): without it the row is 0.5"
}

pub fn sprint_cast_ends_with_0x7fe_and_leaves_no_lingering_node_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = started(state: cast_state.new(), at: 1000)
  let assert [start] = support.started_in(effects:)
  let #(state, ended) =
    cast.sprint_ended(cast: state, spell: sprint(), now: support.at(ms: 20_000))
  assert support.finished_ids(support.writes(effects: ended)) == [start.cast_id]
    as "opcode.0x7fe: the server ends the cast, since a lasting node never ends by time"
  assert list.any(support.tells(effects: ended), fn(tell) {
    tell == CastFinished(cast_id: start.cast_id)
  })
    as "the map is told the finish"
  assert state.casts == dict.new() && state.lingering == dict.new()
    as "no live cast and no lingering node after"
  let #(state, again) =
    cast.sprint_ended(cast: state, spell: sprint(), now: support.at(ms: 20_001))
  assert again == [] as "ending it again, with none standing, does nothing"
  assert state.casts == dict.new() && state.lingering == dict.new()
}

pub fn sprint_cast_replaces_another_of_stack_group_26_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(sprint().groups, 26)
    as "Spell4Base 1316's stack group is 26, whose cap is 1"
  let #(state, first) = started(state: cast_state.new(), at: 1000)
  let assert [first_start] = support.started_in(effects: first)
  let #(state, second) = started(state:, at: 2000)
  let assert [second_start] = support.started_in(effects: second)
  assert second_start.cast_id != first_start.cast_id
  assert support.removed_targets(support.writes(effects: second))
    == [#(first_start.cast_id, [caster_unit])]
    as "a second cast of the group takes the first off the caster with a 0x811"
  assert support.caster_change_ends(effects: second)
    == [support.source_of(cast_id: first_start.cast_id, effect_id: 213_328)]
    as "and the first's property change ends"
  assert dict.size(state.casts) + dict.size(state.lingering) == 1
    as "one sprint cast stands"
}
