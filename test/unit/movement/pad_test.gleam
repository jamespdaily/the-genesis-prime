//// The pads of the hidden caves and the teleporter pads of the client's map
//// (`genesis_prime/unit/movement/pad`), by the unit's own rule. Expected values come from
//// these places.
//// - `Creature2.37865`: the pad, a simple collidable with no activate spell and no portal, so
////   a player only steps on it.
//// - `WorldLocation2` 29370 and 44765: the exit marker and the arrival marker of event 262's
////   cave, 2 apart in height, in World 51.
//// - On a pad is within 4 on the ground and 8 in height: a marked guess (bezgelor).
//// - `opcode.0x83c`, `0x636`: the client's placement, which stops the cast it is making
////   before the player is put at the new place.
//// - `WorldLocation2` 33429 and 33464: the teleporter pod under the Bio-Mech Facility and the
////   arrival place of Phagelab Level 1, in World 1061. The client pairs the pod with no
////   landing, so the pair is this server's guess.
//// - `QuestObjective` 15231 (quest 8164): a goal of type 17 whose data is WorldZone 2819,
////   the parent of zone 2336, which 33464 is in.

import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/client_control_echoed
import genesis_prime/data/message/world_loading_screen_shown
import genesis_prime/data/table/id.{QuestObjectiveId}
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/cave_pads.{type Pads, Pads}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/top_zone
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
import support/fixture_tables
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
    #(
      "from outside",
      unit,
      at(6.0, 0.0),
      at(1.0, 0.0),
      Some(pad.Placed(arrival)),
    ),
    #(
      "across its edge",
      unit,
      at(4.1, 0.0),
      at(3.9, 0.0),
      Some(pad.Placed(arrival)),
    ),
    #("short of its edge", unit, at(6.0, 0.0), at(4.1, 0.0), None),
    #("already inside", unit, at(1.0, 0.0), at(2.0, 0.0), None),
    #("out again", unit, at(1.0, 0.0), at(6.0, 0.0), None),
    #(
      "and in again",
      unit,
      at(6.0, 0.0),
      at(1.0, 0.0),
      Some(pad.Placed(arrival)),
    ),
    #("above it", unit, at(6.0, 9.0), at(0.0, 9.0), None),
    #("below it", unit, at(6.0, -9.0), at(0.0, -9.0), None),
    #(
      "just above it",
      unit,
      at(6.0, 7.9),
      at(0.0, 7.9),
      Some(pad.Placed(arrival)),
    ),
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

/// The teleporter pod's row and the one that leads back.
const pod_row =
  pad.TeleporterRow(
    from_world_location2_id: 33_429,
    to_world_location2_id: 33_464,
  )

const lab_row =
  pad.TeleporterRow(
    from_world_location2_id: 33_464,
    to_world_location2_id: 33_429,
  )

/// The pads of the two teleporter rows over the client's fixture tables, with no cave's.
fn lab_pads() -> Pads {
  let assert Ok(by_place) =
    pad.select_teleporters(
      rows: [pod_row, lab_row],
      tables: fixture_tables.shared(),
    )
    as "the two rows select"
  Pads(..pad_support.none(), by_place:)
}

/// The unit after the client's move to `to` with the teleporter pads, and what it did.
fn stepped(
  unit unit: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  portal_support.walked_under(
    unit:,
    to:,
    unit_settings: UnitSettings(
      ..unit_take_support.the_unit_settings(),
      cave_pads: lab_pads(),
    ),
  )
}

/// How many of `outs` start the timer of a move to another map.
fn departure_timers(outs: List(Out)) -> Int {
  list.count(outs, fn(written) {
    written == out.StartTimer(timer: departures.timer, after_ms: 0)
  })
}

pub fn a_pad_row_leads_from_its_marker_to_its_landing_test() -> Nil {
  use <- owned_test.run(30_000)
  let pod = quest_plan_support.place_of(33_429)
  let landing = quest_plan_support.place_of(33_464)
  let at = fn(x) { pad_support.off(place: pod, x:, y: 0.0, z: 0.0) }
  let unit = player_at(pod)
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  let leaving = unit_state.State(..unit, departing: Some(landing))
  // The pod's coordinates in World 51.
  let assert Ok(elsewhere) =
    start_place.place(
      world_id: 51,
      world_zone_id: 694,
      x: start_place.x(pod),
      y: start_place.y(pod),
      z: start_place.z(pod),
      facing: start_place.unturned,
    )
    as "World 51 is a world"
  let outside = pad_support.off(place: elsewhere, x: 6.0, y: 0.0, z: 0.0)
  let carried = Some(pad.Departs(landing))
  // #(case, unit, from, to, where it is moved)
  let rows = [
    #("from off to on", unit, at(6.0), at(1.0), carried),
    #("on to on", unit, at(1.0), at(2.0), None),
    #("on to off", unit, at(1.0), at(6.0), None),
    #("dead", dead, at(6.0), at(1.0), None),
    #("already leaving the map", leaving, at(6.0), at(1.0), None),
    #("the same spot of another world", unit, outside, elsewhere, None),
  ]
  list.each(rows, fn(row) {
    let #(name, unit, from, to, expected) = row
    assert pad.walked(entered: unit, pads: lab_pads(), from:, to:) == expected
      as name
  })
}

pub fn the_phagelab_pod_lands_in_the_goals_zone_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let assert Ok([pod]) = pad.select_teleporters(rows: [pod_row], tables:)
    as "the pod's row makes one pad"
  let assert Ok(goal) =
    quest_objective.get(tables:, id: QuestObjectiveId(15_231))
  assert goal.data == 2819 as "QuestObjective 15231 asks for zone 2819"
  let zones =
    top_zone.chain(
      tables:,
      world_zone_id: start_place.world_zone_id(pod.landing),
    )
  assert list.contains(zones, goal.data)
    as "the landing's zone or one above it is the goal's"
}

pub fn a_wrong_pad_row_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(30_000)
  // #(case, row). WorldLocation2 44765 is in World 51, the pod in World 1061.
  let rows = [
    #(
      "no such marker to step on",
      pad.TeleporterRow(..pod_row, from_world_location2_id: 999_999),
    ),
    #(
      "no such marker to land at",
      pad.TeleporterRow(..pod_row, to_world_location2_id: 999_999),
    ),
    #(
      "two markers of different worlds",
      pad.TeleporterRow(..pod_row, to_world_location2_id: 44_765),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, row) = row
    let assert Error([refusal]) =
      pad.select_teleporters(rows: [row], tables: fixture_tables.shared())
      as name
    assert refusal.row == RowId(row.from_world_location2_id) as name
  })
}

pub fn a_step_onto_the_phagelab_pod_moves_the_player_test() -> Nil {
  use <- owned_test.run(30_000)
  let pod = quest_plan_support.place_of(33_429)
  let landing = quest_plan_support.place_of(33_464)
  let at = fn(x) { pad_support.off(place: pod, x:, y: 0.0, z: 0.0) }
  let #(moved, outs) = stepped(unit: player_at(at(6.0)), to: at(1.0))
  assert moved.departing == Some(landing) as "the move to the labs is kept"
  assert departure_timers(outs) == 1 as "and started"
  assert pad_support.placements(outs) == []
    as "it is a change of map, not a placement inside it"
  let #(away, _) = stepped(unit: moved, to: at(6.0))
  let #(_, outs) = stepped(unit: away, to: at(1.0))
  assert departure_timers(outs) == 0 as "the move starts once"
}

pub fn landing_on_the_lab_pad_moves_nobody_until_a_step_off_test() -> Nil {
  use <- owned_test.run(30_000)
  let pod = quest_plan_support.place_of(33_429)
  let landing = quest_plan_support.place_of(33_464)
  let at = fn(x) { pad_support.off(place: landing, x:, y: 0.0, z: 0.0) }
  // The player as the map change puts them in: on the lab pad.
  let #(still_on, outs) = stepped(unit: player_at(landing), to: at(1.0))
  assert still_on.departing == None && departure_timers(outs) == 0
    as "a move on the pad moves nobody"
  let #(off, outs) = stepped(unit: still_on, to: at(6.0))
  assert off.departing == None && departure_timers(outs) == 0
    as "the step off moves nobody"
  let #(back, outs) = stepped(unit: off, to: at(1.0))
  assert back.departing == Some(pod) && departure_timers(outs) == 1
    as "the step back on leads to the pod"
}
