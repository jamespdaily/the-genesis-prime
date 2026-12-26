//// The pads of the hidden caves (`genesis_prime/unit/movement/pad`), by the unit's own rule.
//// Expected values come from these places.
//// - `Creature2.37865`: the pad, a simple collidable with no activate spell and no portal, so
////   a player only steps on it.
//// - `WorldLocation2` 29370 and 44765: the exit marker and the arrival marker of event 262's
////   cave, 2 apart in height, in World 51.
//// - On a pad is within 4 on the ground and 8 in height: a marked guess (bezgelor).
//// - `opcode.0x83c`, `0x636`: the client's placement, which stops the cast it is making
////   before the player is put at the new place.

import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/client_control_echoed
import genesis_prime/data/message/world_loading_screen_shown
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/pad
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/portal_support
import support/quest_plan_support
import tools/owned_test
import unit/life/player_life_support
import unit/movement/pad_support

/// A ready level 22 player standing at `place`.
fn player_at(place: Place) -> unit_state.State {
  let player = portal_support.player(level: 22)
  unit_state.State(
    ..player,
    movement: movement.placed(state: player.movement, place:),
  )
}

/// `unit` shown both pads of event 262.
fn seeing_the_pads(unit: unit_state.State) -> unit_state.State {
  unit
  |> portal_support.seeing_as(
    unit_id: 90,
    spawn: pad_support.surface_spawn,
    creature_id: pad_support.pad_creature,
    place: pad_support.surface_place(),
  )
  |> portal_support.seeing_as(
    unit_id: 91,
    spawn: pad_support.cave_spawn,
    creature_id: pad_support.pad_creature,
    place: quest_plan_support.place_of(29_370),
  )
}

/// The take tests' unit settings with event 262's pads.
fn settings() -> UnitSettings {
  UnitSettings(
    ..unit_take_support.the_unit_settings(),
    cave_pads: pad_support.pads(),
  )
}

fn take(
  unit unit: unit_state.State,
  input input: unit_input.Input,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state: unit,
    input:,
    monotonic_ms: 0,
    unit_settings: settings(),
  )
}

/// The unit after the client's move to `to` with event 262's pads, and what it did.
fn walked(
  unit unit: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  portal_support.walked_under(unit:, to:, unit_settings: settings())
}

/// The echo the client sends back for the placement's value.
fn echoed(unit unit: unit_state.State, value value: Int) -> unit_state.State {
  take(
    unit:,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        movement: intent_unit.ControlEchoed(
          echoed: client_control_echoed.ClientControlEchoed(echo_value: value),
        ),
      ),
    ),
  ).0
}

pub fn a_step_onto_a_pad_moves_the_player_once_test() -> Nil {
  use <- owned_test.run(30_000)
  let pad = pad_support.surface_place()
  let arrival = quest_plan_support.place_of(44_765)
  let unit = seeing_the_pads(player_at(pad))
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  let leaving = unit_state.State(..unit, departing: Some(arrival))
  let other =
    portal_support.seeing_as(
      unit: player_at(pad),
      unit_id: 90,
      spawn: 77,
      creature_id: pad_support.pad_creature,
      place: pad,
    )
  let at = fn(x, y) { pad_support.off(place: pad, x:, y:, z: 0.0) }
  // #(case, unit, from, to, where it is moved)
  let rows = [
    #("from outside", unit, at(6.0, 0.0), at(1.0, 0.0), Some(arrival)),
    #("across its edge", unit, at(4.1, 0.0), at(3.9, 0.0), Some(arrival)),
    #("short of its edge", unit, at(6.0, 0.0), at(4.1, 0.0), None),
    #("already inside", unit, at(1.0, 0.0), at(2.0, 0.0), None),
    #("out again", unit, at(1.0, 0.0), at(6.0, 0.0), None),
    #("and in again", unit, at(6.0, 0.0), at(1.0, 0.0), Some(arrival)),
    #("above it", unit, at(6.0, 9.0), at(0.0, 9.0), None),
    #("below it", unit, at(6.0, -9.0), at(0.0, -9.0), None),
    #("just above it", unit, at(6.0, 7.9), at(0.0, 7.9), Some(arrival)),
    #("dead", dead, at(6.0, 0.0), at(1.0, 0.0), None),
    #("already leaving the map", leaving, at(6.0, 0.0), at(1.0, 0.0), None),
    #("a unit that is no pad", other, at(6.0, 0.0), at(1.0, 0.0), None),
  ]
  list.each(rows, fn(row) {
    let #(name, unit, from, to, expected) = row
    assert pad.walked(entered: unit, pads: pad_support.pads(), from:, to:)
      == expected
      as name
  })

  // The same, by the unit's step: one placement, and the moves the client sends before it
  // takes it are dropped, so no second step is seen.
  let near = seeing_the_pads(player_at(at(6.0, 0.0)))
  let #(moved, outs) = walked(unit: near, to: at(1.0, 0.0))
  assert pad_support.placements(outs) == [moved.move_seq]
    as "opcode.0x636: one placement for the step"
  assert movement.place(state: moved.movement) == arrival
    as "at the cave's arrival marker"
  let #(away, _) = walked(unit: moved, to: at(6.0, 0.0))
  let #(_, outs) = walked(unit: away, to: at(1.0, 0.0))
  assert pad_support.placements(outs) == []
    as "a move sent before the placement was taken moves nobody"
}

pub fn landing_on_the_other_pad_moves_nobody_test() -> Nil {
  use <- owned_test.run(30_000)
  let surface = pad_support.surface_place()
  let cave = quest_plan_support.place_of(29_370)
  // #(case, where the step starts, the pad stepped on, the floor the player falls to)
  let rows = [
    #(
      "in",
      pad_support.off(place: surface, x: 6.0, y: 0.0, z: 0.0),
      surface,
      cave,
    ),
    #(
      "out",
      pad_support.off(place: cave, x: 6.0, y: 0.0, z: 0.0),
      cave,
      surface,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, from, stepped_on, floor) = row
    let unit = seeing_the_pads(player_at(from))
    let #(placed, outs) = walked(unit:, to: stepped_on)
    let assert [value] = pad_support.placements(outs) as name
    let arrived = movement.place(state: placed.movement)
    assert start_place.x(arrived) != start_place.x(from) as name
    // The client takes the placement and falls onto the other pad.
    let #(landed, outs) = walked(unit: echoed(unit: placed, value:), to: floor)
    assert pad_support.placements(outs) == [] as name
    assert movement.place(state: landed.movement) != arrived
      as "the fall was taken as a move"
  })
}

pub fn a_pad_stops_the_cast_before_it_moves_test() -> Nil {
  use <- owned_test.run(30_000)
  let surface = pad_support.surface_place()
  let from = pad_support.off(place: surface, x: 6.0, y: 0.0, z: 0.0)
  // Creature2 40771, a portal whose activate spell casts for 2,000 ms.
  let unit =
    player_at(from)
    |> seeing_the_pads
    |> portal_support.seeing(
      creature_id: 40_771,
      place: pad_support.off(place: from, x: 3.0, y: 0.0, z: 0.0),
    )
  let #(casting, _) =
    take(
      unit:,
      input: unit_input.Intended(
        intent: intent_unit.Activating(press: CastActivate(
          client_cast_id: 9,
          target_unit_id: 9,
        )),
      ),
    )
  assert casting.cast.current != None as "the setup: a cast is under way"
  let #(moved, outs) = walked(unit: casting, to: surface)
  assert moved.cast.current == None as "the cast is over"
  let ids = list.map(out.frames(outs:), fn(frame) { frame.message_id })
  let assert [_, ..] = list.filter(ids, fn(id) { id == 0x07FE })
    as "opcode.0x7fe ends the cast on the client"
  let before_the_placement =
    list.take_while(ids, fn(id) { id != world_loading_screen_shown.message_id })
  assert list.contains(ids, world_loading_screen_shown.message_id)
    && list.contains(before_the_placement, 0x07FE)
    as "the cast's end is written before the placement"
}
