//// The throw of a Jumpshroom or a jump pad a player steps on
//// (genesis_prime/unit/movement/step_on), by the unit's own rule. Expected values come from
//// these places.
//// - `Creature2` 38965: the jump pad of the crashed ships of Western Grimvault, and Spell4
////   41115, the spell with its tag. `Spell4Effects` 92042 (gravity x 0.5) and 92043 (speed
////   x 2) for 7 s, 92046 (slow fall x 0.02) for 3 s and 92045, the throw.
//// - The pad's sphere, 4.6 m round the unit: bezgelor 3211739ae.
//// - `Creature2` 70184, 37703, 37681 and 51462: the Jumpshrooms, of CreationTypeEnum 20.
//// - `Spell4Effects` of the spells 79488, 40649 and 52236: a throw of kind 11 and the rows
////   of type 11 that set GravityMultiplier (130), MoveSpeedMultiplier (100) and
////   SlowFallMultiplier (180) for 7 s, or 4 s with no slow fall for 52236.
//// - `Spell4Effects.209254`: the client flies the player on a cast of any caster whose
////   primary target is the player.
//// - `cast.target_node_end`: only the server's 0x7fe ends a cast's buff.
//// - Which creature takes which spell, the sphere (2.3 m round a point 2.9 m above the
////   unit, 2.1 m and 2.6 m for 37681) and 2.5 s between two throws: bezgelor, from two
////   recordings of the live game.
//// - `WorldLocation2` 33429: a spot of World 1061 the tests stand a mushroom on.
//// - `Creature2` 36581: the Tanglewind Dust Devil, a creature of creation type 0. Spell4
////   39913, its throw: `Spell4Effects` 88109 (gravity x 0.5) and 88110 (speed x 2) for 7 s,
////   88112, the launch, and 90480, which advances goal 1 of Quest2 7652 by 1 behind
////   Prerequisite 14656 (the player is in WorldZone 1936). Zone 1941 lies under 1936; 1928,
////   Malgrave, lies above it.
//// - The dust devil's reach, 5 m round its foot: TelegraphDamage 10838, a circle of 5.0, and
////   Spell4AoeTargetConstraints 114, which ends at 5.0, both of Spell4 39913.
//// - The world database's spawn rows 36250, 36251 and 36252: where dust devils stand, the
////   last two 1.5 m apart.

import bots/bot_frames
import bots/game_client
import genesis_prime/character/message as character_message
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_platform.{MovementPlatform}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/spell_finished.{type SpellFinished}
import genesis_prime/data/message/spell_go.{type SpellGo}
import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/table/id.{Creature2Id, UnitProperty2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/quest/objective_advance.{Advance}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/pad
import genesis_prime/unit/movement/step_on
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/pair
import gleam/set
import root/unit_take_support
import shared/creature/spawn_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/portal_support
import support/quest_plan_support
import support/ride_support
import tools/owned_test
import unit/life/player_life_support
import unit/movement/pad_support

/// Creature2 70184, the Jumpshroom of Grimvault.
const jumpshroom = 70_184

/// Creature2 38965, the jump pad of the crashed ships.
const jump_pad = 38_965

/// The unit id of the mushroom a test's player is shown; the player's own is 1.
const mushroom_unit = 90

fn mushroom_place() -> Place {
  quest_plan_support.place_of(33_429)
}

/// The place `x` m beside the middle of the cap and `y` m above it.
fn cap(x x: Float, y y: Float) -> Place {
  pad_support.off(place: mushroom_place(), x:, y: 2.9 +. y, z: 0.0)
}

fn middle() -> Place {
  cap(x: 0.0, y: 0.0)
}

fn beside() -> Place {
  cap(x: 6.0, y: 0.0)
}

/// A ready level 22 player beside the cap, shown a mushroom of `creature_id`.
fn player_beside(creature_id creature_id: Int) -> unit_state.State {
  let player = portal_support.player(level: 22)
  unit_state.State(
    ..player,
    movement: movement.placed(state: player.movement, place: beside()),
  )
  |> portal_support.seeing_as(
    unit_id: mushroom_unit,
    spawn: mushroom_unit,
    creature_id:,
    place: mushroom_place(),
  )
}

/// The place `x` m beside the pad, which stands where the mushroom does.
fn pad_side(x x: Float) -> Place {
  pad_support.off(place: mushroom_place(), x:, y: 0.0, z: 0.0)
}

/// A ready player 10 m beside a jump pad, shown it.
fn player_beside_pad() -> unit_state.State {
  let player = player_beside(jump_pad)
  unit_state.State(
    ..player,
    movement: movement.placed(state: player.movement, place: pad_side(10.0)),
  )
}

/// A player the jump pad threw at 0 ms, and what the throw did.
fn padded() -> #(unit_state.State, List(Out)) {
  walk(unit: player_beside_pad(), to: pad_side(0.0), at_ms: 0)
}

/// The player off the pad half a second before `at_ms` and back onto it then, and what the
/// second step did.
fn stepped_again(
  unit unit: unit_state.State,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  let #(unit, _) = walk(unit:, to: pad_side(10.0), at_ms: at_ms - 500)
  walk(unit:, to: pad_side(0.0), at_ms:)
}

/// The waits of the timers the outs start.
fn waits(outs: List(Out)) -> List(Int) {
  list.map(timers(outs), pair.second)
}

/// The timers the outs start, each with its wait.
fn timers(outs: List(Out)) {
  list.filter_map(outs, fn(one) {
    case one {
      out.StartTimer(timer:, after_ms:) -> Ok(#(timer, after_ms))
      _ -> Error(Nil)
    }
  })
}

/// The throw's timer fired at `at_ms`.
fn fired(
  unit unit: unit_state.State,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  take(
    unit:,
    input: unit_input.TimerFired(timer: unit_input.ThrowTimer),
    at_ms:,
  )
}

fn finished_casts(outs: List(Out)) -> List(Int) {
  list.map(finishes(outs), fn(finished) { finished.cast_id })
}

pub fn a_step_onto_a_jump_pad_casts_its_spell_on_the_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = padded()
  assert list.map(starts(outs), fn(start) {
      #(start.spell4_id, start.caster_unit_id, start.primary_target_unit_id)
    })
    == [#(41_115, mushroom_unit, unit.unit_id)]
}

pub fn a_jump_pads_go_lists_its_throw_and_its_three_changes_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = padded()
  let assert [go] = goes(outs)
  let assert [target] = go.targets
  assert target.unit_id == unit.unit_id
  assert list.map(target.effects, fn(effect) { effect.spell4_effects_id })
    == [92_042, 92_043, 92_045, 92_046]
}

pub fn slow_fall_ends_before_gravity_and_speed_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = padded()
  assert near(values(unit), #(0.5, 2.0, 0.02))
  assert waits(outs) == [3000]
  let assert [start] = starts(outs)

  let #(unit, at_three) = fired(unit:, at_ms: 3000)
  assert told_properties(at_three) == [180]
  assert finished_casts(at_three) == []
  assert near(values(unit), #(0.5, 2.0, 1.0))
  assert waits(at_three) == [4000]

  let #(unit, at_seven) = fired(unit:, at_ms: 7000)
  assert set.from_list(told_properties(at_seven)) == set.from_list([130, 100])
  assert finished_casts(at_seven) == [start.cast_id]
  assert near(values(unit), #(1.0, 1.0, 1.0))
  assert waits(at_seven) == []
}

pub fn a_second_pad_gives_back_what_the_first_still_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(when the player steps on again, whether the first end has fired, what is given back)
  [
    #(2600, False, [130, 100, 180]),
    #(4000, True, [130, 100]),
  ]
  |> list.each(fn(row) {
    let #(at_ms, first_end, given_back) = row
    let #(unit, outs) = padded()
    let assert [first] = starts(outs)
    let unit = case first_end {
      True -> fired(unit:, at_ms: 3000).0
      False -> unit
    }
    let #(unit, again) = stepped_again(unit:, at_ms:)
    // What the step does before it starts the second cast is the end of the first.
    let ending =
      list.take_while(again, fn(one) {
        !list.any(out.frames(outs: [one]), fn(frame) {
          frame.message_id == spell_started.message_id
        })
      })
    assert finished_casts(ending) == [first.cast_id] as int.to_string(at_ms)
    assert set.from_list(told_properties(ending)) == set.from_list(given_back)
      as int.to_string(at_ms)
    assert list.length(told_properties(ending)) == list.length(given_back)
      as int.to_string(at_ms)
    assert near(values(unit), #(0.5, 2.0, 0.02)) as int.to_string(at_ms)
    assert waits(again) == [3000] as int.to_string(at_ms)
  })
}

pub fn a_player_who_dies_in_a_jump_gets_every_value_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = padded()
  let assert [start] = starts(outs)
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  let #(dead, at_three) = fired(unit: dead, at_ms: 3000)
  let #(dead, at_seven) = fired(unit: dead, at_ms: 7000)
  assert near(values(dead), #(1.0, 1.0, 1.0))
  assert finished_casts(list.append(at_three, at_seven)) == [start.cast_id]
}

pub fn who_is_on_a_jump_pad_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(case, the moves from 10 m beside the pad, the throws they make)
  [
    #("4.5 m from the pad", [pad_side(4.5)], 1),
    #("4.7 m from the pad", [pad_side(4.7)], 0),
    #("across the sphere to its other side", [pad_side(-10.0)], 1),
    #("a stand on the pad", [pad_side(0.0), pad_side(0.5)], 1),
  ]
  |> list.each(fn(row) {
    let #(name, moves, expected) = row
    let #(_, throws, _) =
      list.fold(moves, #(player_beside_pad(), 0, 0), fn(walked, to) {
        let #(unit, throws, at_ms) = walked
        let #(unit, outs) = walk(unit:, to:, at_ms:)
        #(unit, throws + list.length(starts(outs)), at_ms + 3000)
      })
    assert throws == expected as name
  })
}

pub fn a_player_who_boards_a_jump_pad_outside_its_sphere_is_thrown_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // The pad is a platform: from 4.9 m beside it, outside the sphere, the client names it and
  // sends the places in its frame (`opcode.0x637.kind_1`).
  let #(unit, outs) =
    walk(unit: player_beside_pad(), to: pad_side(4.9), at_ms: 0)
  assert starts(outs) == []
  let #(unit, outs) = board(unit:, unit_id: mushroom_unit, x: 4.55, at_ms: 125)
  assert list.length(starts(outs)) == 1 as "the step aboard throws"
  let #(_, outs) = board(unit:, unit_id: mushroom_unit, x: 4.0, at_ms: 4000)
  assert starts(outs) == [] as "a step on the pad is no step onto it"
  let other = player_beside(jumpshroom)
  let #(_, outs) =
    board(unit: other, unit_id: mushroom_unit + 1, x: 4.55, at_ms: 125)
  assert starts(outs) == [] as "a platform that is no pad throws nobody"
}

/// The unit after the client's move onto the platform `unit_id`, `x` m from its middle.
fn board(
  unit unit: unit_state.State,
  unit_id unit_id: Int,
  x x: Float,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  moved_in_frame(unit:, unit_id:, x:, y: 0.0, z: 0.0, at_ms:)
}

/// The unit after the client's move off its platform to `to`.
fn step_off(
  unit unit: unit_state.State,
  to to: Place,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  moved_in_frame(
    unit:,
    unit_id: 0,
    x: start_place.x(to),
    y: start_place.y(to),
    z: start_place.z(to),
    at_ms:,
  )
}

/// The unit after the client names the platform `unit_id`, 0 for the world, and a position
/// in its frame.
fn moved_in_frame(
  unit unit: unit_state.State,
  unit_id unit_id: Int,
  x x: Float,
  y y: Float,
  z z: Float,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  take(
    unit:,
    at_ms:,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        movement: intent_unit.PlayerMoved(
          moves: PlayerMovement(client_clock: 2000 + at_ms, commands: [
            movement_command.Platform(MovementPlatform(unit_id:)),
            game_client.position_command(x:, y:, z:),
          ]),
        ),
      ),
    ),
  )
}

fn settings() -> UnitSettings {
  UnitSettings(
    ..unit_take_support.the_unit_settings(),
    cave_pads: pad_support.caps(),
  )
}

fn take(
  unit unit: unit_state.State,
  input input: unit_input.Input,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state: unit,
    input:,
    monotonic_ms: at_ms,
    unit_settings: settings(),
  )
}

/// The unit after the client's move to `to` at `at_ms`, and what it did.
fn walk(
  unit unit: unit_state.State,
  to to: Place,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  portal_support.walked_at(unit:, to:, unit_settings: settings(), at_ms:)
}

/// A player of the Jumpshroom of Grimvault thrown at 0 ms, and what the throw did.
fn thrown() -> #(unit_state.State, List(Out)) {
  walk(unit: player_beside(jumpshroom), to: middle(), at_ms: 0)
}

fn starts(outs: List(Out)) -> List(SpellStarted) {
  bot_frames.decoded(
    out.frames(outs:),
    spell_started.message_id,
    spell_started.decode,
  )
}

fn goes(outs: List(Out)) -> List(SpellGo) {
  bot_frames.decoded(out.frames(outs:), spell_go.message_id, spell_go.decode)
}

fn finishes(outs: List(Out)) -> List(SpellFinished) {
  bot_frames.decoded(
    out.frames(outs:),
    spell_finished.message_id,
    spell_finished.decode,
  )
}

/// The property ids of the 0x93a entries among `outs`, in order.
fn told_properties(outs: List(Out)) -> List(Int) {
  bot_frames.decoded(
    out.frames(outs:),
    unit_properties_changed.message_id,
    unit_properties_changed.decode,
  )
  |> list.flat_map(fn(changed) {
    list.map(changed.properties, fn(entry) { entry.property_id })
  })
}

/// The one timer the outs start and its wait.
fn timer_started(outs: List(Out)) -> #(unit_input.Input, Int) {
  let assert [#(timer, after_ms)] = timers(outs) as "one timer starts"
  assert timer == step_on.timer
  #(unit_input.TimerFired(timer: unit_input.ThrowTimer), after_ms)
}

/// GravityMultiplier, MoveSpeedMultiplier and SlowFallMultiplier of the unit.
fn values(unit: unit_state.State) -> #(Float, Float, Float) {
  let value = fn(id) {
    unit_properties.value(
      properties: unit.properties,
      property: UnitProperty2Id(id),
    )
  }
  #(value(130), value(100), value(180))
}

fn near(
  values: #(Float, Float, Float),
  expected: #(Float, Float, Float),
) -> Bool {
  let close = fn(a, b) { float.loosely_equals(a, b, tolerating: 0.0001) }
  close(values.0, expected.0)
  && close(values.1, expected.1)
  && close(values.2, expected.2)
}

pub fn a_step_onto_the_middle_of_a_cap_throws_the_player_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(mushroom, its spell, the height of its sphere)
  [
    #(70_184, 79_488, 2.9),
    #(37_703, 40_649, 2.9),
    #(37_681, 40_649, 2.6),
    #(51_462, 52_236, 2.9),
  ]
  |> list.each(fn(row) {
    let #(creature_id, spell4_id, height) = row
    let onto =
      pad_support.off(place: mushroom_place(), x: 0.0, y: height, z: 0.0)
    let #(_, outs) = walk(unit: player_beside(creature_id), to: onto, at_ms: 0)
    assert list.map(starts(outs), fn(start) {
        #(start.spell4_id, start.caster_unit_id)
      })
      == [#(spell4_id, mushroom_unit)]
      as int.to_string(creature_id)
  })
}

pub fn a_step_onto_the_rim_throws_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(case, mushroom, metres beside the middle, above the mushroom, throws)
  [
    #("2.6 m from the middle", jumpshroom, 2.6, 2.9, 0),
    #("2.2 m from the middle", jumpshroom, 2.2, 2.9, 1),
    #("2.6 m above the middle", jumpshroom, 0.0, 5.5, 0),
    #("at the foot of the stalk", jumpshroom, 0.0, 0.0, 0),
    #("2.2 m from the middle of the smaller one", 37_681, 2.2, 2.6, 0),
    #("2.0 m from the middle of the smaller one", 37_681, 2.0, 2.6, 1),
  ]
  |> list.each(fn(row) {
    let #(name, creature_id, x, y, expected) = row
    let onto = pad_support.off(place: mushroom_place(), x:, y:, z: 0.0)
    let #(_, outs) = walk(unit: player_beside(creature_id), to: onto, at_ms: 0)
    assert list.length(starts(outs)) == expected as name
  })
}

pub fn a_move_across_the_cap_throws_wherever_it_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let past = fn(z) {
    pad_support.off(place: mushroom_place(), x: -6.0, y: 2.9, z:)
  }
  // From 6 m on one side of the middle to 6 m on the other: #(case, end, throws)
  [
    #("through the middle", past(0.0), 1),
    // The line passes 2.0 m from the middle, then 2.7 m.
    #("near the rim", past(4.24), 1),
    #("beside the rim", past(6.05), 0),
    #("away from the cap", cap(x: 12.0, y: 0.0), 0),
  ]
  |> list.each(fn(row) {
    let #(name, end, expected) = row
    let #(_, outs) = walk(unit: player_beside(jumpshroom), to: end, at_ms: 0)
    assert list.length(starts(outs)) == expected as name
  })
}

pub fn a_player_who_stands_on_the_cap_is_thrown_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, first) = thrown()
  let #(unit, second) = walk(unit:, to: cap(x: 0.5, y: 0.0), at_ms: 3000)
  let #(_, third) = walk(unit:, to: middle(), at_ms: 9000)
  assert list.map([first, second, third], fn(outs) { list.length(starts(outs)) })
    == [1, 0, 0]
}

pub fn a_player_who_lands_on_the_cap_again_is_thrown_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(case, the moves after the throw at 0 ms, the throws they make)
  [
    #("back on at 2.4 s", [#(1000, beside()), #(2400, middle())], 0),
    #("back on at 2.6 s", [#(1000, beside()), #(2600, middle())], 1),
    #(
      "back on at 2.4 s, then off and back",
      [
        #(1000, beside()),
        #(2400, middle()),
        #(2500, beside()),
        #(2600, middle()),
      ],
      1,
    ),
  ]
  |> list.each(fn(row) {
    let #(name, moves, expected) = row
    let #(unit, _) = thrown()
    let #(_, throws) =
      list.fold(moves, #(unit, 0), fn(walked, move) {
        let #(unit, throws) = walked
        let #(unit, outs) = walk(unit:, to: move.1, at_ms: move.0)
        #(unit, throws + list.length(starts(outs)))
      })
    assert throws == expected as name
  })
}

pub fn who_is_not_thrown_test() -> Nil {
  use <- owned_test.run(60_000)
  let player = player_beside(jumpshroom)
  let #(mounted, _) =
    ride_support.mounted(unit: player, spell4_id: ride_support.ground_spell)
  // The client has answered the placement on the mount.
  let mounted = unit_state.State(..mounted, readiness: player.readiness)
  // #(case, unit, throws)
  [
    #("on foot", player, 1),
    #("dead", unit_state.State(..player, life: player_life_support.dead()), 0),
    #("mounted", mounted, 1),
    #(
      "leaving the map",
      unit_state.State(..player, departing: Some(mushroom_place())),
      0,
    ),
  ]
  |> list.each(fn(row) {
    let #(name, unit, expected) = row
    let #(_, outs) = walk(unit:, to: middle(), at_ms: 0)
    assert list.length(starts(outs)) == expected as name
  })
}

pub fn the_cast_starts_before_it_goes_and_names_the_player_as_primary_target_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = thrown()
  assert list.filter_map(out.frames(outs:), fn(frame) {
      let cast = [spell_started.message_id, spell_go.message_id]
      case list.contains(cast, frame.message_id) {
        True -> Ok(frame.message_id)
        False -> Error(Nil)
      }
    })
    == [spell_started.message_id, spell_go.message_id]
  let assert [start] = starts(outs)
  assert start.spell4_id == 79_488
    && start.caster_unit_id == mushroom_unit
    && start.primary_target_unit_id == unit.unit_id
  let assert [go] = goes(outs)
  assert go.cast_id == start.cast_id
}

pub fn the_go_lists_the_throw_on_the_player_with_no_delay_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = thrown()
  let assert [go] = goes(outs)
  let assert [target] = go.targets
  assert target.unit_id == unit.unit_id
  assert list.map(target.effects, fn(effect) {
      #(effect.spell4_effects_id, effect.delay_ms)
    })
    == [#(209_251, 0), #(209_252, 0), #(209_254, 0), #(209_255, 0)]
}

pub fn two_throws_have_two_cast_ids_and_neither_is_the_players_next_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, first) = thrown()
  let #(unit, _) = walk(unit:, to: beside(), at_ms: 1000)
  let #(unit, second) = walk(unit:, to: middle(), at_ms: 3000)
  let ids =
    list.map(list.append(starts(first), starts(second)), fn(start) {
      start.cast_id
    })
  assert ids
    == [
      cast_state.cast_id(unit_id: mushroom_unit, number: 1),
      cast_state.cast_id(unit_id: mushroom_unit, number: 2),
    ]
  let next =
    cast_state.cast_id(unit_id: unit.unit_id, number: unit.cast.presses)
  assert !list.contains(ids, next)
}

pub fn gravity_speed_and_slow_fall_change_for_the_spells_time_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(mushroom, the multipliers of gravity, speed and slow fall, their time)
  [
    #(70_184, #(0.5, 2.0, 0.02), 7000),
    #(51_462, #(0.5, 2.0, 1.0), 4000),
  ]
  |> list.each(fn(row) {
    let #(creature_id, expected, time_ms) = row
    let player = player_beside(creature_id)
    // The player's own values are 1, so the changed ones are the rows' multipliers.
    assert near(values(player), #(1.0, 1.0, 1.0)) as int.to_string(creature_id)
    let #(unit, outs) = walk(unit: player, to: middle(), at_ms: 0)
    assert near(values(unit), expected) as int.to_string(creature_id)
    let #(_, after_ms) = timer_started(outs)
    assert after_ms == time_ms as int.to_string(creature_id)
    let told = set.from_list(told_properties(outs))
    assert set.contains(told, 130) && set.contains(told, 100)
      as int.to_string(creature_id)
    assert set.contains(told, 180) == { expected.2 != 1.0 }
      as int.to_string(creature_id)
  })
}

pub fn the_end_of_a_throw_finishes_the_cast_and_gives_the_values_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = thrown()
  let #(timer, _) = timer_started(outs)
  let assert [start] = starts(outs)
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  [#("a living player", unit), #("one who died in the air", dead)]
  |> list.each(fn(row) {
    let #(name, unit) = row
    let #(ended, after) = take(unit:, input: timer, at_ms: 7000)
    assert list.map(finishes(after), fn(finished) { finished.cast_id })
      == [start.cast_id]
      as name
    assert near(values(ended), #(1.0, 1.0, 1.0)) as name
    assert set.from_list(told_properties(after))
      == set.from_list([130, 100, 180])
      as name
  })
}

pub fn a_second_throw_does_not_halve_gravity_twice_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, first) = thrown()
  let #(unit, _) = walk(unit:, to: beside(), at_ms: 1000)
  let #(unit, second) = walk(unit:, to: middle(), at_ms: 5000)
  assert near(values(unit), #(0.5, 2.0, 0.02))
  let assert [first_start] = starts(first)
  assert list.map(finishes(second), fn(finished) { finished.cast_id })
    == [first_start.cast_id]
}

pub fn the_first_throws_timer_does_not_end_the_second_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = thrown()
  let #(unit, _) = walk(unit:, to: beside(), at_ms: 1000)
  let #(unit, second) = walk(unit:, to: middle(), at_ms: 5000)
  // The first throw's timer is cancelled before the same timer starts for the second.
  assert list.filter(second, fn(one) {
      case one {
        out.StartTimer(..) | out.CancelTimer(..) -> True
        _ -> False
      }
    })
    == [
      out.CancelTimer(timer: step_on.timer),
      out.StartTimer(timer: step_on.timer, after_ms: 7000),
    ]
  assert near(values(unit), #(0.5, 2.0, 0.02))
  let #(unit, _) = take(unit:, input: timer_started(second).0, at_ms: 12_000)
  assert near(values(unit), #(1.0, 1.0, 1.0))
}

/// The load's answer to the one row over `tables`.
fn refused(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
  spell4_id spell4_id: Int,
) -> Bool {
  let row = pad.StepOnRow(creature_id:, spell4_id:, height: 2.9, radius: 2.3)
  case pad.select_step_ons(rows: [row], tables:) {
    Error([refusal]) ->
      refusal.table == pad.step_on_table && refusal.row == RowId(creature_id)
    _ -> False
  }
}

pub fn a_step_on_row_of_an_unknown_creature_or_spell_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert refused(tables:, creature_id: 999_999, spell4_id: 79_488)
    as "no creature"
  assert refused(tables:, creature_id: jumpshroom, spell4_id: 999_999)
    as "no spell"
  // 79490, the throw's child, changes falling damage and throws nobody.
  assert refused(tables:, creature_id: jumpshroom, spell4_id: 79_490)
    as "a spell with no throw"
  let no_time = [#("durationTime", Integer(0))]
  // #(case, the rows of 79488 changed)
  [
    // Row 209251 names a property UnitProperty2 has no row for.
    #("a change the server cannot read", [
      #("Spell4Effects", 209_251, [#("dataBits00", Integer(9999))]),
    ]),
    #("a throw of no kind the client has", [
      #("Spell4Effects", 209_254, [#("dataBits00", Integer(99))]),
    ]),
    #("one change of no time", [#("Spell4Effects", 209_251, no_time)]),
    #("changes that last no time", [
      #("Spell4Effects", 209_251, no_time),
      #("Spell4Effects", 209_252, no_time),
      #("Spell4Effects", 209_255, no_time),
    ]),
  ]
  |> list.each(fn(row) {
    let #(name, edits) = row
    use changed <- fixture_tables.changes(edits:)
    assert refused(tables: changed, creature_id: jumpshroom, spell4_id: 79_488)
      as name
  })
}

pub fn a_quest_row_a_throw_cannot_apply_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert !refused(tables:, creature_id: dust_devil, spell4_id: 39_913)
    as "the client's rows are taken"
  // #(case, a column of Spell4Effects 90480 changed)
  [
    #("it adds nothing", "dataBits02", 0),
    #("a column the client does not read for the type", "dataBits03", 1),
    #("it waits a delay", "delayTime", 1000),
    #("it asks the caster's state", "prerequisiteIdCasterApply", 14_656),
    #("it is aimed at the dust devil alone", "targetFlags", 1),
  ]
  |> list.each(fn(row) {
    let #(name, column, value) = row
    use changed <- fixture_tables.changes(edits: [
      #("Spell4Effects", 90_480, [#(column, Integer(value))]),
    ])
    assert refused(tables: changed, creature_id: dust_devil, spell4_id: 39_913)
      as name
  })
}

pub fn a_jumpshroom_is_sent_as_type_32_with_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let row =
    spawn.Row(
      ..spawn_support.beast_row(number: 1),
      entity_type: 32,
      creature_id: jumpshroom,
      world_id: 1061,
      display_info_id: 26_872,
      faction_id: 219,
      base_faction_id: 219,
    )
  let assert [object] =
    spawn_support.selected_from_client(rows: [row], vendor_creatures: set.new())
    |> spawn_support.objects_in
    as "the row starts an object"
  let assert static_object.CreatedWithChecklist(created) =
    static_object.create(
      object:,
      unit_id: mushroom_unit,
      stand: None,
      server_time_estimate_start: 0,
    )
    as "a simple collidable is created with its checklist"
  assert static_unit_type.to_value(created.unit_type) == 32
  let assert Some(health) = object.health as "it has health"
  assert health.value > 0
}

/// Creature2 36581, the Tanglewind Dust Devil.
const dust_devil = 36_581

/// The unit ids of the dust devils a test's player is shown.
const devil_unit = 91

const second_devil_unit = 92

/// Quest2 7652's goal 13938, its second, one ride more.
const one_ride = Advance(quest_id: 7652, objective_index: 1, amount: 1)

/// A spot of World 1061 in the WorldZone `zone`, `x` m from where the world database's spawn
/// 36250 stands a dust devil.
fn devil_side(zone zone: Int, x x: Float) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 1061,
      world_zone_id: zone,
      x: 2016.286 +. x,
      y: -680.1362,
      z: 3181.292,
      facing: start_place.unturned,
    )
    as "World 1061 is a world"
  place
}

/// `unit` shown a dust devil standing at `at` as the unit `unit_id`, as its 0x262 gives a
/// creature.
fn seeing_devil(
  unit unit: unit_state.State,
  unit_id unit_id: Int,
  at at: Place,
) -> unit_state.State {
  let creature =
    shown.ShownCreature(
      spawn_id: SpawnId(unit_id),
      creature_id: Creature2Id(dust_devil),
      faction_id: 219,
      checklist_index: 0,
      path: creature_path.Standing(at:),
      life: 1,
      alive: True,
      hit_radius: 1.0,
      attackable: creature_combat.Attackable(exile: False, dominion: False),
      hostile_to: creature_combat.Hostile(exile: False, dominion: False),
      area_pickable: False,
      in_combat: False,
      held: [],
      unit_states: [],
      face: None,
      faced_yaw: None,
    )
  unit_state.State(..unit, shown: dict.insert(unit.shown, unit_id, creature))
}

/// A ready player of the zone, 10 m beside a dust devil, shown it.
fn player_beside_devil(zone zone: Int) -> unit_state.State {
  let player = portal_support.player(level: 45)
  unit_state.State(
    ..player,
    movement: movement.placed(
      state: player.movement,
      place: devil_side(zone:, x: 10.0),
    ),
  )
  |> seeing_devil(unit_id: devil_unit, at: devil_side(zone:, x: 0.0))
}

/// The quest advances the outs hand to the character.
fn advances(outs: List(Out)) -> List(objective_advance.Advance) {
  list.flat_map(outs, fn(one) {
    case one {
      out.ToCharacter(message: character_message.Event(
        event: character_message.Advanced(advances:, with: _),
        ..,
      )) -> advances
      _ -> []
    }
  })
}

fn spells_started(outs: List(Out)) -> List(Int) {
  list.map(starts(outs), fn(start) { start.spell4_id })
}

pub fn a_step_into_a_dust_devil_throws_the_player_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(case, where the move from 10 m beside the dust devil ends)
  [#("a move that ends inside 5 m", 4.9), #("a move that crosses it", -10.0)]
  |> list.each(fn(row) {
    let #(name, x) = row
    let player = player_beside_devil(zone: 1936)
    let #(_, outs) =
      walk(unit: player, to: devil_side(zone: 1936, x:), at_ms: 0)
    assert list.map(starts(outs), fn(start) {
        #(start.spell4_id, start.caster_unit_id, start.primary_target_unit_id)
      })
      == [#(39_913, devil_unit, player.unit_id)]
      as name
  })
}

pub fn a_dust_devil_out_of_reach_throws_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let at = fn(x) { devil_side(zone: 1936, x:) }
  let player = player_beside_devil(zone: 1936)
  let standing_in =
    unit_state.State(
      ..player,
      movement: movement.placed(state: player.movement, place: at(1.0)),
    )
  // #(case, unit, where it moves, the spells the move starts)
  [
    #("4.9 m away", player, at(4.9), [39_913]),
    #("5.1 m away", player, at(5.1), []),
    #("stands inside and does not move", standing_in, at(1.0), []),
    #(
      "dead",
      unit_state.State(..player, life: player_life_support.dead()),
      at(1.0),
      [],
    ),
    #(
      "leaving the map",
      unit_state.State(..player, departing: Some(mushroom_place())),
      at(1.0),
      [],
    ),
  ]
  |> list.each(fn(row) {
    let #(name, unit, to, expected) = row
    let #(_, outs) = walk(unit:, to:, at_ms: 0)
    assert spells_started(outs) == expected as name
  })
}

pub fn a_dust_devil_halves_gravity_and_doubles_speed_for_seven_seconds_test() -> Nil {
  use <- owned_test.run(60_000)
  let player = player_beside_devil(zone: 1936)
  assert near(values(player), #(1.0, 1.0, 1.0))
  let #(unit, outs) =
    walk(unit: player, to: devil_side(zone: 1936, x: 0.0), at_ms: 0)
  assert near(values(unit), #(0.5, 2.0, 1.0))
  assert set.from_list(told_properties(outs)) == set.from_list([130, 100])
  let #(timer, after_ms) = timer_started(outs)
  assert after_ms == 7000
  let #(unit, ended) = take(unit:, input: timer, at_ms: 7000)
  assert near(values(unit), #(1.0, 1.0, 1.0))
  assert set.from_list(told_properties(ended)) == set.from_list([130, 100])
}

pub fn a_throw_hands_on_the_quest_rows_of_its_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(case, the player beside the thing, where it steps, the advances the step hands on)
  [
    #(
      "a dust devil in zone 1936",
      player_beside_devil(zone: 1936),
      devil_side(zone: 1936, x: 0.0),
      [one_ride],
    ),
    #(
      "a dust devil in zone 1941, under 1936",
      player_beside_devil(zone: 1941),
      devil_side(zone: 1941, x: 0.0),
      [one_ride],
    ),
    #("a Jumpshroom", player_beside(jumpshroom), middle(), []),
    #("the jump pad", player_beside_pad(), pad_side(0.0), []),
  ]
  |> list.each(fn(row) {
    let #(name, player, to, expected) = row
    let #(_, outs) = walk(unit: player, to:, at_ms: 0)
    assert list.length(starts(outs)) == 1 as name
    assert advances(outs) == expected as name
  })
}

pub fn a_throw_outside_the_rows_zone_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, outs) =
    walk(
      unit: player_beside_devil(zone: 1928),
      to: devil_side(zone: 1928, x: 0.0),
      at_ms: 0,
    )
  assert spells_started(outs) == [39_913] as "the player is thrown"
  assert advances(outs) == [] as "no ride is counted"
}

pub fn a_throw_too_soon_after_the_last_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let at = fn(x) { devil_side(zone: 1936, x:) }
  // The second dust devil 1.5 m from the first, as spawns 36251 and 36252 stand.
  let pair =
    player_beside_devil(zone: 1936)
    |> seeing_devil(unit_id: second_devil_unit, at: at(1.5))
  // #(case, unit, the moves after 10 m beside, each with its time)
  [
    #("a second step within 2.5 s", player_beside_devil(zone: 1936), [
      #(0, at(0.0)),
      #(1000, at(10.0)),
      #(2400, at(0.0)),
    ]),
    #("one step into two dust devils", pair, [#(0, at(0.0))]),
  ]
  |> list.each(fn(row) {
    let #(name, player, moves) = row
    let #(_, thrown, counted) =
      list.fold(moves, #(player, [], []), fn(walked, move) {
        let #(unit, thrown, counted) = walked
        let #(unit, outs) = walk(unit:, to: move.1, at_ms: move.0)
        #(
          unit,
          list.append(thrown, spells_started(outs)),
          list.append(counted, advances(outs)),
        )
      })
    assert thrown == [39_913] as name
    assert counted == [one_ride] as name
  })
}

pub fn a_step_off_a_platform_throws_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let at = fn(x) { devil_side(zone: 1936, x:) }
  // Aboard, the unit's place stays where it boarded, 10 m on one side of the dust devil.
  let #(aboard, _) =
    board(
      unit: player_beside_devil(zone: 1936),
      unit_id: mushroom_unit,
      x: 0.0,
      at_ms: 0,
    )
  // The client names the platform 0 with its first place in the world's frame.
  let #(off, outs) = step_off(unit: aboard, to: at(-40.0), at_ms: 4000)
  assert starts(outs) == [] as "the ride went round the dust devil"
  assert advances(outs) == [] as "and no ride of it is counted"
  let #(_, outs) = walk(unit: off, to: at(0.0), at_ms: 8000)
  assert spells_started(outs) == [39_913] as "the next step on foot throws"
}

pub fn a_moved_creature_is_stepped_on_where_it_is_now_test() -> Nil {
  use <- owned_test.run(60_000)
  let at = fn(x) { devil_side(zone: 1936, x:) }
  let player = player_beside_devil(zone: 1936)
  // The dust devil's owner moved it 30 m on.
  let player =
    unit_state.State(
      ..player,
      shown: shown.with_path(
        picture: player.shown,
        unit_id: devil_unit,
        path: creature_path.Standing(at: at(-30.0)),
      ),
    )
  let #(_, first) = walk(unit: player, to: at(0.0), at_ms: 0)
  assert spells_started(first) == [] as "its first place throws nobody"
  let #(_, moved) = walk(unit: player, to: at(-30.0), at_ms: 0)
  assert spells_started(moved) == [39_913] as "where it is now throws"
}
