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
////   arrival place of Phagelab Level 1, in World 1061, two markers for the rule's own rows.
//// - `WorldLocation2` 33438 and 33463: the exit marker of the Divergence (WorldZone 2299),
////   where the pod leads, and the Divergence's pad to Level 1.
//// - `QuestObjective` 16181 (quest 8159): a goal of type 5 whose data is WorldZone 2299.
//// - `QuestObjective` 15231 (quest 8164): a goal of type 17 whose data is WorldZone 2819,
////   the parent of zone 2336, which 33464 is in.
//// - `WorldLocation2` 40798 and 41220: the Crumbling Floor above the Nursery and the hall's
////   arrival place.
//// - `WorldLocation2` 41245 to 41250 and 41251 to 41256: the Transfusion Chamber's pads and
////   the six chambers of quest 9016 (bezgelor).
//// - `WorldLocation2` 33436 and 33753: the Inner Core Chamber's pad, which QuestDirection
////   489 names, in World 1061, and The Core's exit marker (`WorldZone` 2306), in World 1982.
//// - `WorldLocation2` 21761 and 21763: the door of Exo-Lab 71 on Everstar Grove's hillside,
////   which `QuestDirection` 600 names, and the lab's exit marker (`WorldZone` 1477), in World
////   990. `QuestObjective` 15806 and 13594 are type 17 goals of zone 1477.
//// - The world database's spawn row 10688: Creature2 28454 on that hillside, at height
////   -942.2574.

import genesis_prime/character/message as character_message
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/message/cast_activate.{CastActivate}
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
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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

/// A carry to `place` inside the player's map.
fn here(place: Place) -> Option(pad.Carry) {
  Some(pad.WithinTheMap(place:))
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
  unit_take_support.echoed(unit:, value:, unit_settings: settings())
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
    #("from outside", unit, at(6.0, 0.0), at(1.0, 0.0), here(arrival)),
    #("across its edge", unit, at(4.1, 0.0), at(3.9, 0.0), here(arrival)),
    #("short of its edge", unit, at(6.0, 0.0), at(4.1, 0.0), None),
    #("already inside", unit, at(1.0, 0.0), at(2.0, 0.0), None),
    #("out again", unit, at(1.0, 0.0), at(6.0, 0.0), None),
    #("and in again", unit, at(6.0, 0.0), at(1.0, 0.0), here(arrival)),
    #("above it", unit, at(6.0, 9.0), at(0.0, 9.0), None),
    #("below it", unit, at(6.0, -9.0), at(0.0, -9.0), None),
    #("just above it", unit, at(6.0, 7.9), at(0.0, 7.9), here(arrival)),
    #("dead", dead, at(6.0, 0.0), at(1.0, 0.0), None),
    #("already leaving the map", leaving, at(6.0, 0.0), at(1.0, 0.0), None),
    #("a unit that is no pad", other, at(6.0, 0.0), at(1.0, 0.0), None),
  ]
  list.each(rows, fn(row) {
    let #(name, unit, from, to, expected) = row
    assert pad_support.walked(
        entered: unit,
        pads: pad_support.pads(),
        from:,
        to:,
      )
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

/// A row and the one that leads back, for the rule.
const pod_row =
  pad.TeleporterRow(
    from_world_location2_id: 33_429,
    to_world_location2_id: 33_464,
    faction_id: None,
  )

const lab_row =
  pad.TeleporterRow(
    from_world_location2_id: 33_464,
    to_world_location2_id: 33_429,
    faction_id: None,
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

/// The unit after the client's move to `to` with the pads, and what it did.
fn stepped(
  pads pads: Pads,
  unit unit: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  portal_support.walked_under(
    unit:,
    to:,
    unit_settings: UnitSettings(..settings(), cave_pads: pads),
  )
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
  let carried = here(landing)
  // #(case, unit, from, to, where it is moved)
  let rows = [
    #("from off to on", unit, at(6.0), at(1.0), carried),
    #("across its edge", unit, at(2.1), at(1.9), carried),
    #("to a quest's unit in the ring round it", unit, at(6.0), at(2.5), None),
    #("on to on", unit, at(1.0), at(1.9), None),
    #("on to off", unit, at(1.0), at(6.0), None),
    #("dead", dead, at(6.0), at(1.0), None),
    #("already leaving the map", leaving, at(6.0), at(1.0), None),
    #("the same spot of another world", unit, outside, elsewhere, None),
  ]
  list.each(rows, fn(row) {
    let #(name, unit, from, to, expected) = row
    assert pad_support.walked(entered: unit, pads: lab_pads(), from:, to:)
      == expected
      as name
  })
}

/// Where the pad at WorldLocation2 `location_id` leads.
fn landing_from(pads pads: Pads, location_id location_id: Int) -> Place {
  let at = quest_plan_support.place_of(location_id)
  let assert Ok(teleporter) =
    list.find(pads.by_place, fn(teleporter) { teleporter.pad == at })
    as "a pad at the marker"
  teleporter.landing
}

pub fn the_phagelab_pod_lands_in_the_goals_zone_test() -> Nil {
  use <- owned_test.run(30_000)
  // #(goal, the zone it asks for, the pad on the way to it)
  lands_in_the_goals_zone([#(16_181, 2299, 33_429), #(15_231, 2819, 33_463)])
}

pub fn the_door_of_exo_lab_71_lands_in_the_goals_zone_test() -> Nil {
  use <- owned_test.run(30_000)
  // #(goal, the zone it asks for, the pad on the way to it): quest 8804's and 7499's first
  // goal.
  lands_in_the_goals_zone([#(15_806, 1477, 21_761), #(13_594, 1477, 21_761)])
}

/// Each row's goal asks for its zone, and the stored pad at its marker lands in that zone or
/// in one under it.
fn lands_in_the_goals_zone(rows: List(#(Int, Int, Int))) -> Nil {
  let tables = fixture_tables.shared()
  let pads = pad_support.stored_teleporters()
  list.each(rows, fn(row) {
    let #(objective_id, zone_id, pad_marker) = row
    let name = "QuestObjective " <> int.to_string(objective_id)
    let assert Ok(goal) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as name
    assert goal.data == zone_id as name
    let landing = landing_from(pads:, location_id: pad_marker)
    let zones =
      top_zone.chain(tables:, world_zone_id: start_place.world_zone_id(landing))
    assert list.contains(zones, goal.data)
      as "the landing's zone or one above it is the goal's"
  })
}

pub fn a_step_onto_the_door_of_exo_lab_71_moves_the_player_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  let hillside = quest_plan_support.place_of(21_761)
  let lab = quest_plan_support.place_of(21_763)
  // The height of Creature2 28454 on the hillside (spawn row 10688 of the world database),
  // 4.7 below its marker.
  let ground =
    pad_support.off(
      place: hillside,
      x: 0.0,
      y: -942.2574 -. start_place.y(hillside),
      z: 0.0,
    )
  let at = fn(place, x) { pad_support.off(place:, x:, y: 0.0, z: 0.0) }
  // #(case, from, to, where it is moved)
  let rows = [
    #("in from the hillside", at(ground, 6.0), at(ground, 1.0), here(lab)),
    #("back out from inside", at(lab, 6.0), at(lab, 1.0), here(hillside)),
    #("beside the door", at(ground, 6.0), at(ground, 2.5), None),
  ]
  list.each(rows, fn(row) {
    let #(name, from, to, expected) = row
    assert pad_support.walked(entered: player_at(from), pads:, from:, to:)
      == expected
      as name
  })
}

pub fn a_step_onto_the_crumbling_floor_lands_in_the_nursery_hall_test() -> Nil {
  use <- owned_test.run(30_000)
  let floor = quest_plan_support.place_of(40_798)
  let at = fn(x) { pad_support.off(place: floor, x:, y: 0.0, z: 0.0) }
  let #(moved, outs) =
    stepped(
      pads: pad_support.stored_teleporters(),
      unit: player_at(at(6.0)),
      to: at(1.0),
    )
  assert list.length(pad_support.placements(outs)) == 1
    && movement.place(state: moved.movement)
    == quest_plan_support.place_of(41_220)
    as "the client is placed in the hall, once"
}

pub fn the_way_into_each_chamber_of_9016_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  // #(chamber, the Transfusion Chamber's pad, the chamber's arrival marker)
  let rows = [
    #("Primal Fire", 41_245, 41_251),
    #("Primal Air", 41_246, 41_252),
    #("Primal Logic", 41_247, 41_253),
    #("Primal Water", 41_250, 41_254),
    #("Primal Earth", 41_249, 41_255),
    #("Primal Life", 41_248, 41_256),
  ]
  list.each(rows, fn(row) {
    let #(name, pad_marker, landing_marker) = row
    let on = quest_plan_support.place_of(pad_marker)
    let at = fn(x) { pad_support.off(place: on, x:, y: 0.0, z: 0.0) }
    assert pad_support.walked(
        entered: player_at(at(6.0)),
        pads:,
        from: at(6.0),
        to: at(1.0),
      )
      == here(quest_plan_support.place_of(landing_marker))
      as name
  })
}

pub fn a_wrong_pad_row_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(30_000)
  // #(case, row).
  let rows = [
    #(
      "no such marker to step on",
      pad.TeleporterRow(..pod_row, from_world_location2_id: 999_999),
    ),
    #(
      "no such marker to land at",
      pad.TeleporterRow(..pod_row, to_world_location2_id: 999_999),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, row) = row
    let assert Error([refusal]) =
      pad.select_teleporters(rows: [row], tables: fixture_tables.shared())
      as name
    assert refusal.row == RowId(row.from_world_location2_id) as name
  })
  // The refusals of the caves and of the teleporter pads are told together.
  let refused = fn(table) {
    [refusal.Refusal(table:, row: RowId(1), rule: "a rule")]
  }
  let assert Error([cave, teleporter]) =
    pad.with_teleporters(
      caves: Error(refused(pad.table)),
      teleporters: Error(refused(pad.teleporter_table)),
    )
    as "both refusals stay"
  assert #(cave.table, teleporter.table) == #(pad.table, pad.teleporter_table)
}

pub fn a_step_onto_the_phagelab_pod_moves_the_player_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  let pod = quest_plan_support.place_of(33_429)
  let landing = quest_plan_support.place_of(33_438)
  let at = fn(x) { pad_support.off(place: pod, x:, y: 0.0, z: 0.0) }
  let #(moved, outs) = stepped(pads:, unit: player_at(at(6.0)), to: at(1.0))
  assert list.length(pad_support.placements(outs)) == 1
    && movement.place(state: moved.movement) == landing
    as "the client is placed in the Divergence, once"
  let #(_, outs) = stepped(pads:, unit: moved, to: at(0.5))
  assert pad_support.placements(outs) == []
    as "a move sent before the client took the placement moves nobody"
}

pub fn landing_on_the_lab_pad_moves_nobody_until_a_step_off_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  let pod = quest_plan_support.place_of(33_429)
  let landing = quest_plan_support.place_of(33_438)
  let at = fn(x) { pad_support.off(place: landing, x:, y: 0.0, z: 0.0) }
  // The player where the placement puts them: on the pad that leads back.
  let #(still_on, outs) = stepped(pads:, unit: player_at(landing), to: at(1.0))
  assert pad_support.placements(outs) == [] as "a move on the pad moves nobody"
  let #(off, outs) = stepped(pads:, unit: still_on, to: at(6.0))
  assert pad_support.placements(outs) == [] as "the step off moves nobody"
  let #(back, outs) = stepped(pads:, unit: off, to: at(1.0))
  assert list.length(pad_support.placements(outs)) == 1
    && movement.place(state: back.movement) == pod
    as "the step back on leads to the pod"
}

/// The unit after its departures timer fired, and what it did.
fn departed(unit: unit_state.State) -> #(unit_state.State, List(Out)) {
  take(unit:, input: unit_input.TimerFired(timer: unit_input.DeparturesTimer))
}

/// A player in the ring off the pad at WorldLocation2 `marker`, and the step onto it.
fn stepping_onto(marker: Int) -> #(unit_state.State, Place) {
  let on = quest_plan_support.place_of(marker)
  let at = fn(x) { pad_support.off(place: on, x:, y: 0.0, z: 0.0) }
  #(player_at(at(6.0)), at(1.0))
}

pub fn a_pad_to_another_world_starts_a_change_of_map_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  // #(case, the pad stepped on, the marker the player comes out at)
  let rows = [
    #("into The Core", 33_436, 33_753),
    #("and out of it", 33_753, 33_436),
  ]
  list.each(rows, fn(row) {
    let #(name, pad_marker, landing_marker) = row
    let landing = quest_plan_support.place_of(landing_marker)
    let #(unit, onto) = stepping_onto(pad_marker)
    let #(leaving, outs) = stepped(pads:, unit:, to: onto)
    assert leaving.departing == Some(landing) as name
    assert list.contains(
      outs,
      out.StartTimer(timer: departures.timer, after_ms: 0),
    )
      as "the departures timer starts the move"
    assert pad_support.placements(outs) == []
      as "the client is not placed inside the map it leaves"
    let #(_, outs) = departed(leaving)
    let assert [out.ToCharacter(character_message.MapChange(move:, ..))] = outs
      as name
    assert move.place == landing as name
    assert move.kind == character_message.Landing as name
  })
}

pub fn a_dead_or_leaving_player_takes_no_pad_to_another_world_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  let landing = quest_plan_support.place_of(33_753)
  let #(unit, onto) = stepping_onto(33_436)
  let dead = unit_state.State(..unit, life: player_life_support.dead())
  let leaving =
    unit_state.State(..unit, departing: Some(pad_support.surface_place()))
  // #(case, unit, where it is carried)
  let rows = [
    #("alive and staying", unit, Some(pad.ToAnotherMap(landing))),
    #("dead", dead, None),
    #("already leaving the map", leaving, None),
  ]
  list.each(rows, fn(row) {
    let #(name, unit, expected) = row
    assert pad_support.walked(
        entered: unit,
        pads:,
        from: movement.place(state: unit.movement),
        to: onto,
      )
      == expected
      as name
  })
  // A player who dies between the step and the timer goes nowhere.
  let #(stepped_on, _) = stepped(pads:, unit:, to: onto)
  assert stepped_on.departing == Some(landing)
  let #(stayed, outs) =
    departed(unit_state.State(..stepped_on, life: player_life_support.dead()))
  assert stayed.departing == None as "the landing is dropped"
  assert outs == [] as "and no map change is asked"
}

pub fn a_player_who_lands_in_the_core_stays_until_a_step_off_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  let landing = quest_plan_support.place_of(33_753)
  let at = fn(x) { pad_support.off(place: landing, x:, y: 0.0, z: 0.0) }
  // The player as the next map's entry puts them: on the pad that leads back.
  let #(still_on, _) = stepped(pads:, unit: player_at(landing), to: at(1.0))
  assert still_on.departing == None as "a move on the pad moves nobody"
  let #(off, _) = stepped(pads:, unit: still_on, to: at(6.0))
  assert off.departing == None as "the step off moves nobody"
  let #(back, _) = stepped(pads:, unit: off, to: at(1.0))
  assert back.departing == Some(quest_plan_support.place_of(33_436))
    as "the step back on leads to the Inner Core Chamber"
}

/// Pads of a side: from 38712 to Thayd's marker (40023) for the Exiles and to Illium's
/// (40027) for the Dominion, and one from 38927 for both.
const sided_rows = [
  pad.TeleporterRow(38_712, 40_023, Some(167)),
  pad.TeleporterRow(38_712, 40_027, Some(166)),
  pad.TeleporterRow(38_927, 40_023, None),
]

pub fn a_pad_of_one_side_leads_only_that_side_test() -> Nil {
  use <- owned_test.run(30_000)
  let assert Ok(by_place) =
    pad.select_teleporters(rows: sided_rows, tables: fixture_tables.shared())
    as "the three rows select"
  let pads = Pads(..pad_support.none(), by_place:)
  // #(what, Faction2, the pad, where it leads)
  [
    #("the Exiles' pad", 167, 38_712, 40_023),
    #("the Dominion's pad", 166, 38_712, 40_027),
    #("a pad with no side, an Exile", 167, 38_927, 40_023),
    #("a pad with no side, a Dominion player", 166, 38_927, 40_023),
  ]
  |> list.each(fn(row) {
    let #(what, faction, from_marker, to_marker) = row
    let on = quest_plan_support.place_of(from_marker)
    let off = pad_support.off(place: on, x: 6.0, y: 0.0, z: 0.0)
    let player = portal_support.player_of(faction:, level: 45)
    assert pad_support.walked(entered: player, pads:, from: off, to: on)
      == Some(pad.ToAnotherMap(place: quest_plan_support.place_of(to_marker)))
      as what
  })
}

pub fn a_marker_with_a_pad_for_both_sides_and_one_side_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = [
    pad.TeleporterRow(38_712, 40_023, None),
    pad.TeleporterRow(38_712, 40_027, Some(166)),
    pad.TeleporterRow(38_927, 40_023, Some(167)),
  ]
  let assert Error([refusal]) =
    pad.select_teleporters(rows:, tables: fixture_tables.shared())
    as "the marker with both is refused, and only it"
  assert refusal.row == RowId(38_712)
  let assert Error([refusal]) =
    pad.select_teleporters(
      rows: [pad.TeleporterRow(38_712, 40_023, Some(1))],
      tables: fixture_tables.shared(),
    )
    as "a pad of a faction no player has"
  assert refusal.row == RowId(38_712)
}
