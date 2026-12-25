//// When a player's unit gives its values to its group, and which values they are. Expected
//// values come from these places.
//// - `0x1406054d0` (`GroupLib.GetGroupMember`): the values a frame shows of a member the
////   client has no unit for: level, health, shield, interrupt armor, absorption, mana and
////   healing absorb, each with its maximum, and the path. `0x140426bc0`: the place and the
////   combat bit of the map's marker.
//// - A member far away is updated at most once a second: a guess the server makes, since
////   the client gives no rate.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/data/world/start_place
import genesis_prime/platform/groups/groups_rule.{type MemberValues}
import genesis_prime/platform/step/step.{type TimerId, Now}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copies
import genesis_prime/unit/player/group_report
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import gleam/list
import gleam/option
import gleam/set
import root/unit_take_support
import support/path_change_support as path_support
import tools/owned_test
import unit/life/player_life_support

/// The unit after it took the copy of its group `group_id`, as its character's revision
/// `revision`.
fn grouped(
  unit unit: unit_state.State,
  group_id group_id: Int,
  revision revision: Int,
) -> unit_state.State {
  path_support.told_copy(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    revision:,
    change: copy.GroupChanged(group_id:),
  ).0
}

/// A unit in the group 7.
fn member() -> unit_state.State {
  grouped(unit: unit_take_support.entered(), group_id: 7, revision: 1)
}

/// What follows every input of the unit (`take.settled`), at the monotonic time `at_ms`.
fn settles(
  unit unit: unit_state.State,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  unit_take.settled(
    state: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: Now(..world_entry_support.now(), monotonic_ms: at_ms),
  )
}

/// The unit's report timer fires at `at_ms`, and what follows that input.
fn fires(
  unit unit: unit_state.State,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(unit_out.Out)) {
  let #(unit, fired) =
    unit_take_support.take_at(
      state: unit,
      input: unit_input.TimerFired(timer: unit_input.GroupReportTimer),
      monotonic_ms: at_ms,
    )
  let #(unit, after) = settles(unit:, at_ms:)
  #(unit, list.append(fired, after))
}

fn reports(outs outs: List(unit_out.Out)) -> List(MemberValues) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.ToCharacter(message: character_message.MemberReport(values:, ..)) ->
        Ok(values)
      _ -> Error(Nil)
    }
  })
}

/// How long each start of the report's timer waits.
fn waits(outs outs: List(unit_out.Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      unit_out.StartTimer(timer:, after_ms:) ->
        report_timer_wait(timer:, after_ms:)
      _ -> Error(Nil)
    }
  })
}

fn report_timer_wait(
  timer timer: TimerId,
  after_ms after_ms: Int,
) -> Result(Int, Nil) {
  case timer == group_report.timer {
    True -> Ok(after_ms)
    False -> Error(Nil)
  }
}

/// The unit at `health` of its 736.
fn at_health(unit: unit_state.State, health: Int) -> unit_state.State {
  unit_state.State(
    ..unit,
    life: unit_take_support.life_entering(saved: option.Some(health)),
  )
}

pub fn a_unit_with_no_group_reports_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  let #(unit, at_start) = settles(unit:, at_ms: 0)
  let #(_, changed) = settles(unit: at_health(unit, 100), at_ms: 5000)
  assert reports(at_start) == [] && reports(changed) == []
    as "a unit with no group reports nothing, whatever changes"
  assert waits(changed) == [] as "and starts no timer"

  // A unit that has left its group is a unit with none.
  let #(member, first) = settles(unit: member(), at_ms: 0)
  assert list.length(reports(first)) == 1 as "a member reports"
  let out = grouped(unit: member, group_id: 0, revision: 2)
  let #(_, after) = settles(unit: at_health(out, 100), at_ms: 5000)
  assert reports(after) == [] as "one that left reports nothing"
}

pub fn a_unit_reports_at_once_then_once_a_second_with_the_last_values_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, joined) = settles(unit: member(), at_ms: 0)
  assert list.map(reports(joined), fn(values) { values.health }) == [736]
    as "a new member reports at once"

  let #(unit, same) = settles(unit:, at_ms: 500)
  assert reports(same) == [] && waits(same) == []
    as "no change gives no report and no timer"

  // Three changes inside one second: one timer to its end, then the last values.
  let #(unit, first) = settles(unit: at_health(unit, 600), at_ms: 100)
  let #(unit, second) = settles(unit: at_health(unit, 500), at_ms: 300)
  let #(unit, third) = settles(unit: at_health(unit, 400), at_ms: 600)
  assert list.flat_map([first, second, third], reports) == []
    as "nothing inside the second"
  assert list.flat_map([first, second, third], waits) == [900]
    as "one timer, to the second's end"
  let #(unit, ended) = fires(unit:, at_ms: 1000)
  assert list.map(reports(ended), fn(values) { values.health }) == [400]
    as "one report at the second's end, with the last values"

  let #(_, later) = settles(unit: at_health(unit, 300), at_ms: 2000)
  assert list.map(reports(later), fn(values) { values.health }) == [300]
    as "a change 1,000 ms after the last report is reported at once"
  assert waits(later) == []
}

/// The one report a change of `change` makes, settled long after the unit's last.
fn reported_after(
  change change: fn(unit_state.State) -> unit_state.State,
) -> #(MemberValues, MemberValues) {
  let #(unit, joined) = settles(unit: member(), at_ms: 0)
  let assert [before] = reports(joined) as "a new member reports once"
  let #(_, unchanged) = settles(unit:, at_ms: 2000)
  assert reports(unchanged) == [] as "no change makes no report"
  let #(_, changed) = settles(unit: change(unit), at_ms: 2000)
  let assert [after] = reports(changed) as "the change makes one report"
  #(before, after)
}

pub fn each_value_a_party_frame_shows_makes_a_report_test() -> Nil {
  use <- owned_test.run(60_000)
  let source =
    unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(178_144))

  let #(before, after) = reported_after(at_health(_, 100))
  assert before.health == 736 && after.health == 100 && after.max_health == 736
    as "health"

  let #(before, after) =
    reported_after(fn(unit) {
      let #(life, _) =
        player_life.entering(
          saved: option.Some(736),
          max_health: 736,
          shield: 400,
          regeneration: player_life_support.regeneration,
          place: movement.place(state: unit.movement),
        )
      unit_state.State(..unit, life:)
    })
  assert before.shield != after.shield && after.shield == 400 as "shield"

  let #(before, after) =
    reported_after(fn(unit) {
      let #(properties, _) =
        unit_properties.apply(
          properties: unit.properties,
          source:,
          modifier: unit_properties.interrupt_armor_modifier(points: 2),
        )
      let #(life, _) =
        player_life.properties_changed(life: unit.life, properties:)
      unit_state.State(..unit, life:, properties:)
    })
  assert before.interrupt_armor == 0
    && after.interrupt_armor == 2
    && after.max_interrupt_armor == 2
    as "interrupt armor and its maximum"

  let #(before, after) =
    reported_after(fn(unit) {
      let #(life, _) =
        player_life.absorb_started(
          life: unit.life,
          source:,
          amount: 50,
          mask: 7,
        )
      unit_state.State(..unit, life:)
    })
  assert before.absorption == 0
    && after.absorption == 50
    && after.max_absorption == 50
    as "absorption, whose maximum is what its pools started with"

  // The unit is a Medic, who holds Focus.
  let #(before, after) =
    reported_after(fn(unit) {
      let #(resources, _) =
        class_resource.pay(resources: unit.resources, payments: [
          class_resource.Payment(slot: class_resource.focus_slot, amount: 10),
        ])
      unit_state.State(..unit, resources:)
    })
  assert after.mana == before.mana -. 10.0
    && after.max_mana == before.max_mana
    && before.max_mana >. 0.0
    as "mana"

  let #(before, after) =
    reported_after(fn(unit) {
      unit_state.State(
        ..unit,
        unit: player_unit.with_integer_stat(
          record: unit.unit,
          stat_id: unit_fields.level_stat,
          value: 2,
        ),
      )
    })
  assert before.level == 1 && after.level == 2 as "level"

  let #(before, after) =
    reported_after(fn(unit) {
      let path = { unit.copies.path + 1 } % 4
      unit_state.State(..unit, copies: copies.Copies(..unit.copies, path:))
    })
  assert after.path == { before.path + 1 } % 4 as "path"

  let #(before, after) =
    reported_after(fn(unit) {
      let place = movement.place(state: unit.movement)
      unit_state.State(
        ..unit,
        movement: movement.placed(
          state: unit.movement,
          place: start_place.moved(place:, x: 1.5, y: 2.0, z: -3.0),
        ),
      )
    })
  assert #(after.x, after.y, after.z) == #(1.5, 2.0, -3.0)
    && before.world_id == after.world_id
    && after.world_id != 0
    as "place"

  let #(before, after) =
    reported_after(fn(unit) {
      let #(life, _) =
        player_life.threatened(
          life: unit.life,
          unit_id: 900,
          creature_life: 1,
          gone: set.new(),
        )
      unit_state.State(..unit, life:)
    })
  assert !before.in_combat && after.in_combat as "combat"
}
