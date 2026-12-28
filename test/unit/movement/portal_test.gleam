//// A dungeon's entrance and exit (`genesis_prime/unit/movement/portal`), by the unit's own rule.
//// Expected values come from these places.
//// - `Creature2.33528`: the entrance of the Ruins of Kel Voreth, a portal of InstancePortal 26,
////   which holds a type of 0 and a minimum level of 22. Its Creature2DisplayInfo row 22237 has a
////   hit radius of 4.0. The player is inside within that radius on the ground and 42 m of its
////   origin in height, half of the vortex model's 83 m (this project's marked guess).
//// - `WorldLocation2 24997`: the floor of the stairs beside the entrance, at y -817.8, 23 m
////   below the portal's stored y of -794.98.
//// - `opcode.0x153`, `0x154`, `0x155`: the dialog's Reset and its two answers. `opcode.0x158`:
////   the restricted form of the dialog, for a player below the level.
//// - `opcode.0x164`: the dialog the server shows, its 82 bits. Allowed difficulties bit 0 is
////   Normal; an existing difficulty of 2 is no saved instance.
//// - `opcode.0xd3`: the server hides the dialog of a portal that is not of type 1.
//// - `opcode.0x163`: the answer. The stock dialog sends Normal with prime level 0 and no flag.
//// - `opcode.0xd2`: the dialog closed; the server holds no dialog.
//// - `WorldLocation2 40297`: the dungeon's start (another server's value, a marked guess).
//// - `Creature2.40771`: the exit portal, whose activate spell 1817 casts for 2,000 ms.
//// - `Creature2.32444`: the boat to Skullcano, a portal of InstancePortal 28, which holds a
////   type of 1 (clicked) and a minimum level of 32, with activate spell 70322 and a cast of
////   4,000 ms. `WorldLocation2 17870`: the dungeon's start.
//// - `Creature2.22988`: the Exile shuttle to Infestation, and 36831 the Dominion's, with
////   prerequisite 5564, level 17.
//// - `opcode.0x97.range`: a click is held to the spell's targetMaxRange, 3.0 between the two
////   bodies' edges, with nothing added. `0x140c48b70`, `0x1403add00` and
////   `0x1403e85d0.interaction_check`: the client holds the open dialog up to 9.0.
//// - `Creature2.25368`: the console of Skullcano's lift, used for 500 ms. That it moves its
////   user to WorldLocation2 18120 once the goal of PublicEventObjective 323 (Octog) is done
////   is this project's guess.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/data/message/cancel_cast.{CancelCast}
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/instance_reset_failed
import genesis_prime/data/message/instance_reset_request.{InstanceResetRequest}
import genesis_prime/data/message/instance_reset_result
import genesis_prime/data/message/instance_restricted_show
import genesis_prime/data/message/instance_settings_chosen.{
  type InstanceSettingsChosen, InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_hide
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus, Active, Succeeded,
}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/table/id.{
  PublicEventId, PublicEventObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_rows.{Selected}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/platform/store/store
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/shared/player/departures
import genesis_prime/shared/public_event/news.{
  ObjectiveChanged, ObjectiveNews, Snapshot,
}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/projector_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/leave
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import genesis_prime/unit/unit_timer
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import gleam/pair
import gleam/result
import root/unit_take_support
import support/dungeon_scene_support
import support/fixture_tables
import support/message_support
import support/owned_key
import support/portal_support
import tools/owned_test
import unit/life/player_life_support

const exit_creature = 40_771

const boat_creature = 32_444

const console_creature = 25_368

/// `place` moved up by `metres`.
fn up(place place: Place, metres metres: Float) -> Place {
  start_place.moved(
    place:,
    x: start_place.x(place),
    y: start_place.y(place) +. metres,
    z: start_place.z(place),
  )
}

/// Whether the unit asks its character about the copy, which is how the entrance begins.
fn asked(outs: List(Out)) -> Bool {
  result.is_ok(portal_support.visit(outs))
}

fn hidden(outs: List(Out)) -> Bool {
  list.any(portal_support.dialog_frames(outs), fn(frame) {
    frame.message_id == instance_settings_hide.message_id
  })
}

pub fn walking_into_the_entrance_asks_once_and_again_only_after_leaving_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let start = portal_support.player(level: 22)
  // The entrance stands 100 m from the player.
  let entrance = portal_support.along_x(unit: start, metres: 100.0)
  let outside = portal_support.along_x(unit: start, metres: 90.0)
  let inside = portal_support.along_x(unit: start, metres: 99.0)
  let deeper = portal_support.along_x(unit: start, metres: 100.5)
  let unit =
    portal_support.seeing(
      unit: start,
      creature_id: portal_support.entrance_creature,
      place: entrance,
    )

  let #(near, outs) = portal_support.walked(unit:, to: outside)
  assert portal_support.dialog_frames(outs) == [] as "10 m away asks nothing"
  let #(entered, outs) = portal_support.walked(unit: near, to: inside)
  let assert Ok(first) = portal_support.visit(outs)
    as "from outside to inside, level 22: the question"
  let #(entered, outs) =
    portal_support.answered(unit: entered, visit: first, in_use: False)
  assert portal_support.shown_existing(outs) == Ok(2)
    as "and the dialog at the answer"
  let #(still, outs) = portal_support.walked(unit: entered, to: deeper)
  assert portal_support.dialog_frames(outs) == []
    as "a move inside asks no second time"
  let #(closed, outs) =
    unit_take_support.take(
      state: still,
      input: unit_input.Intended(intent: intent_unit.PortalDialogClosed),
    )
  assert outs == [] as "0x00D2 does nothing"
  let #(closed, outs) = portal_support.walked(unit: closed, to: inside)
  assert portal_support.dialog_frames(outs) == []
    as "closed and still inside: no second dialog"
  let #(away, outs) = portal_support.walked(unit: closed, to: outside)
  assert hidden(outs) as "from inside to outside hides the dialog"
  assert instance_settings_hide.decode({
      let assert [frame] = portal_support.dialog_frames(outs)
      frame.body
    })
    == Ok(instance_settings_hide.InstanceSettingsHide(unread_1: 0))
  let #(_, outs) = portal_support.walked(unit: away, to: inside)
  assert asked(outs) as "back in after leaving asks again"

  // The portal's origin is the middle of its vortex, so the floor is far below it.
  list.each(
    [
      #("the stairs' floor, 23 m below the origin", 23.0, True),
      #("a ledge 43 m below the origin", 43.0, False),
      #("a ledge 43 m above the origin", -43.0, False),
    ],
    fn(row) {
      let #(why, metres, asks) = row
      let unit =
        portal_support.seeing(
          unit: near,
          creature_id: portal_support.entrance_creature,
          place: up(place: entrance, metres:),
        )
      let #(_, outs) = portal_support.walked(unit:, to: inside)
      assert asked(outs) == asks as why
    },
  )

  let low =
    portal_support.seeing(
      unit: portal_support.player(level: 21),
      creature_id: portal_support.entrance_creature,
      place: entrance,
    )
  let #(low, _) = portal_support.walked(unit: low, to: outside)
  let #(_, outs) = portal_support.walked(unit: low, to: inside)
  assert !asked(outs) as "level 21 is below the portal's 22"

  let seen_inside =
    portal_support.seeing(
      unit: start,
      creature_id: portal_support.entrance_creature,
      place: portal_support.here(start),
    )
  let #(_, outs) =
    portal_support.walked(
      unit: seen_inside,
      to: portal_support.along_x(start, 0.5),
    )
  assert portal_support.dialog_frames(outs) == []
    as "a player first seen inside has no edge"

  let dead = unit_state.State(..near, life: player_life_support.dead())
  let #(_, outs) = portal_support.walked(unit: dead, to: inside)
  assert portal_support.dialog_frames(outs) == []
    as "a dead player's move is dropped"
}

/// `opcode.0xd3`: the client leaves the dialog open unless the server hides it.
pub fn a_player_moved_out_of_the_entrance_has_the_dialog_hidden_test() -> Nil {
  use <- owned_test.run(30_000)
  let start = portal_support.player(level: 22)
  let inside =
    portal_support.seeing(
      unit: start,
      creature_id: portal_support.entrance_creature,
      place: portal_support.here(start),
    )
  let beside =
    portal_support.seeing(
      unit: start,
      creature_id: portal_support.entrance_creature,
      place: portal_support.along_x(unit: start, metres: 5.0),
    )
  let left = fn(unit: unit_state.State) {
    leave.left(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
    ).1
  }
  assert hidden(left(inside)) as "a leave of the map from inside"
  assert portal_support.dialog_frames(left(beside)) == []
    as "a leave from outside"

  let placed = fn(unit: unit_state.State, place: Place) {
    projector_step.placed_at(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      place:,
    ).1
  }
  assert hidden(placed(
    inside,
    portal_support.along_x(unit: start, metres: 50.0),
  ))
    as "the server places the player outside"
  assert asked(placed(beside, portal_support.along_x(unit: start, metres: 5.0)))
    as "the server places the player inside"
}

/// Normal difficulty, as the stock dialog sends it.
fn normal() -> InstanceSettingsChosen {
  InstanceSettingsChosen(
    unit_id: portal_support.portal_unit,
    difficulty: 0,
    prime_level: 0,
    flags: 0,
  )
}

fn chose(
  unit unit: unit_state.State,
  choice choice: InstanceSettingsChosen,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state: unit,
    input: unit_input.Intended(intent: intent_unit.PortalChosen(choice:)),
  )
}

/// The place WorldLocation2 40297 gives, the dungeon's start.
fn dungeon_start() -> Place {
  let assert Ok(row) =
    world_location2.get(
      tables: fixture_tables.shared(),
      id: WorldLocation2Id(40_297),
    )
  let assert Ok(place) = start_place.of_row(row:)
  place
}

/// Whether `outs` holds nothing but log lines.
fn only_logs(outs: List(Out)) -> Bool {
  list.all(outs, fn(out) {
    case out {
      out.Log(..) -> True
      _ -> False
    }
  })
}

pub fn a_portal_answer_the_client_could_not_give_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  let start = portal_support.player(level: 22)
  let inside =
    portal_support.seeing(
      unit: start,
      creature_id: portal_support.entrance_creature,
      place: portal_support.here(start),
    )
  let #(leaving, outs) = chose(unit: inside, choice: normal())
  assert leaving.departing == Some(dungeon_start())
    as "Normal inside the entrance moves the player to the dungeon's start"
  assert list.filter(outs, fn(out) {
      case out {
        out.StartTimer(..) -> True
        _ -> False
      }
    })
    == [out.StartTimer(timer: departures.timer, after_ms: 0)]

  let low =
    portal_support.seeing(
      unit: portal_support.player(level: 21),
      creature_id: portal_support.entrance_creature,
      place: portal_support.here(start),
    )
  let rows = [
    #("Veteran", inside, InstanceSettingsChosen(..normal(), difficulty: 1)),
    #(
      "a prime level",
      inside,
      InstanceSettingsChosen(..normal(), prime_level: 1),
    ),
    #("the scaling flag", inside, InstanceSettingsChosen(..normal(), flags: 1)),
    #("unit id 0", inside, InstanceSettingsChosen(..normal(), unit_id: 0)),
    #(
      "a unit that is no portal",
      portal_support.seeing(
        unit: start,
        creature_id: 1,
        place: portal_support.here(start),
      ),
      normal(),
    ),
    #(
      "outside the radius",
      portal_support.seeing(
        unit: start,
        creature_id: portal_support.entrance_creature,
        place: portal_support.along_x(unit: start, metres: 5.0),
      ),
      normal(),
    ),
    #("below the level", low, normal()),
    #(
      "a dead player",
      unit_state.State(..inside, life: player_life_support.dead()),
      normal(),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, unit, choice) = row
    let #(after, outs) = chose(unit:, choice:)
    assert after.departing == None as why
    assert out.frames(outs:) == [] as why
    assert only_logs(outs) as why
  })
  let #(twice, outs) = chose(unit: leaving, choice: normal())
  assert twice.departing == leaving.departing
  assert only_logs(outs)
    as "a second answer finds the unit leaving and does nothing"
}

/// The right-click of the object of `creature`, shown 3 m from the player of `unit`: the
/// unit, the cast's timer of `cast_ms` and the id the server confirmed the cast under.
fn pressed(
  unit start: unit_state.State,
  creature creature: Int,
  cast_ms cast_ms: Int,
) -> #(unit_state.State, TimerId, Int) {
  pressed_at(unit: start, creature:, cast_ms:, at_ms: 0)
}

/// As `pressed`, when the unit's monotonic clock reads `at_ms`.
fn pressed_at(
  unit start: unit_state.State,
  creature creature: Int,
  cast_ms cast_ms: Int,
  at_ms at_ms: Int,
) -> #(unit_state.State, TimerId, Int) {
  let unit =
    portal_support.seeing(
      unit: start,
      creature_id: creature,
      place: portal_support.along_x(unit: start, metres: 3.0),
    )
  let #(casting, outs) = right_clicked(unit:, at_ms:)
  let assert [timer] =
    list.filter_map(outs, fn(out) {
      case out {
        out.StartTimer(timer:, after_ms:) if after_ms == cast_ms -> Ok(timer)
        _ -> Error(Nil)
      }
    })
    as "the activate cast lasts the creature's cast time"
  let assert Ok(confirmed) =
    list.find(out.frames(outs:), fn(frame) {
      frame.message_id == spell_cast_confirmed.message_id
    })
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  #(casting, timer, confirmed.server_cast_id)
}

/// The unit's right-click of the object shown to it, when its monotonic clock reads `at_ms`.
fn right_clicked(
  unit unit: unit_state.State,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_at(
    state: unit,
    input: unit_input.Intended(
      intent: intent_unit.Activating(press: CastActivate(
        client_cast_id: 9,
        target_unit_id: portal_support.portal_unit,
      )),
    ),
    monotonic_ms: at_ms,
  )
}

/// The player's right-click of the exit portal, whose cast lasts 2,000 ms.
fn pressed_exit() -> #(unit_state.State, TimerId, Int) {
  // Inside Kel Voreth: the exit is found by the player's world.
  let unit = portal_support.player(level: 22)
  let inside =
    movement.placed(
      state: unit.movement,
      place: dungeon_scene_support.deep_inside(),
    )
  pressed(
    unit: unit_state.State(..unit, movement: inside),
    creature: exit_creature,
    cast_ms: 2000,
  )
}

/// The timer fired once the longest cast here, the boat's 4,000 ms, is over.
fn fired(
  unit unit: unit_state.State,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  fired_at(unit:, timer:, pressed_at_ms: 0)
}

/// As `fired`, for a cast pressed when the unit's monotonic clock read `pressed_at_ms`.
fn fired_at(
  unit unit: unit_state.State,
  timer timer: TimerId,
  pressed_at_ms pressed_at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  let assert Ok(family) = unit_timer.of(timer:)
  unit_take_support.take_at(
    state: unit,
    input: unit_input.TimerFired(timer: family),
    monotonic_ms: world_entry_support.now().monotonic_ms + pressed_at_ms + 4000,
  )
}

/// The place the fixture's WorldLocation2 row gives.
fn place_of_row(location_id: Int) -> Place {
  let assert Ok(place) =
    start_place.place_of_row(tables: fixture_tables.shared(), location_id:)
    as "the row is in the fixture"
  place
}

/// A level 40 player in the world of `place`, standing at it.
fn standing_at(place: Place) -> unit_state.State {
  let unit = portal_support.player(level: 40)
  unit_state.State(
    ..unit,
    movement: movement.placed(state: unit.movement, place:),
  )
}

/// The place of `unit`'s world at these coordinates.
fn at(unit: unit_state.State, x: Float, y: Float, z: Float) -> Place {
  start_place.moved(place: portal_support.here(unit), x:, y:, z:)
}

/// Each walk-in entrance asks inside its own circle on the ground: Stormtalon's Lair within
/// 2.5 m of (5592.87, -1783.6), 5.7 m from the portal's stored place, and the Sanctuary
/// within 4 m of (549.6, -3801.0). Kel Voreth records no circle and asks within its portal's
/// hit radius. The entrances' stored places are the world database's rows of Creature2 23700
/// and 52411 and Kel Voreth's portal.
pub fn a_walk_in_entrance_asks_inside_its_own_circle_test() -> Nil {
  use <- owned_test.run(30_000)
  let kel_voreth = #(33_528, -756.6497, -794.98, -435.6624)
  let stormtalon = #(23_700, 5597.29, -997.71, -1787.27)
  let swordmaiden = #(52_411, 549.62, -520.93, -3800.95)
  list.each(
    [
      #("Kel Voreth, 3.5 m along x", kel_voreth, -753.15, -435.6624, Ok(1336)),
      #("Kel Voreth, 4.5 m along x", kel_voreth, -752.15, -435.6624, Error(Nil)),
      #(
        "Stormtalon, the circle's centre",
        stormtalon,
        5592.87,
        -1783.6,
        Ok(382),
      ),
      #(
        "Stormtalon, 2.4 m from the centre toward the portal",
        stormtalon,
        5594.72,
        -1785.13,
        Ok(382),
      ),
      #(
        "Stormtalon, 2.6 m from the centre and 3.1 m from the portal",
        stormtalon,
        5594.87,
        -1785.26,
        Error(Nil),
      ),
      #("the Sanctuary, 3.5 m along x", swordmaiden, 553.1, -3801.0, Ok(1271)),
      #("the Sanctuary, 4.5 m along x", swordmaiden, 554.1, -3801.0, Error(Nil)),
    ],
    fn(row) {
      let #(why, #(creature, px, py, pz), x, z, expected) = row
      let start = portal_support.player(level: 40)
      let unit =
        portal_support.seeing(
          unit: start,
          creature_id: creature,
          place: at(start, px, py, pz),
        )
      let #(away, outs) =
        portal_support.walked(unit:, to: at(start, px +. 20.0, py, pz))
      assert portal_support.asked(outs) == Error(Nil) as why
      let #(_, outs) =
        portal_support.walked(unit: away, to: at(start, x, py, z))
      assert result.map(portal_support.asked(outs), pair.first) == expected
        as why
    },
  )
}

/// The departure of `leaving` asks the character for the map change to `landing`, which
/// keeps a player, alone or grouped, in the copy it holds.
fn departs_inside_the_copy(
  leaving leaving: unit_state.State,
  landing landing: Place,
  copy copy: MapId,
  tables tables: table_store.Tables,
) -> Nil {
  let #(_, outs) = fired(unit: leaving, timer: departures.timer)
  let assert [out.ToCharacter(character_message.MapChange(move:, ..))] = outs
    as "the departure asks the character for the map change"
  assert move.place == landing
  list.each([#("alone", 0), #("grouped", 7)], fn(row) {
    let #(why, group_id) = row
    assert residence_map.map_of(
        tables:,
        place: move.place,
        residence: None,
        character_id: store.character_id(7),
        group_id:,
        held: Some(copy),
      )
      == copy
      as why
  })
}

/// A cast that finishes while the unit is already leaving for `elsewhere` moves it nowhere
/// else.
fn stays_leaving_for(
  casting casting: unit_state.State,
  timer timer: TimerId,
  elsewhere elsewhere: Place,
) -> Nil {
  let #(still, outs) =
    fired(unit: unit_state.State(..casting, departing: Some(elsewhere)), timer:)
  assert still.departing == Some(elsewhere) as "a unit already leaving stays so"
  assert !list.contains(
    outs,
    out.StartTimer(timer: departures.timer, after_ms: 0),
  )
}

/// `Creature2.42801`, 42803 and 42804: the teleport pads of the Sanctuary's wings, used for
/// 2,500 ms with the exit portal's spell 1817. That each moves its user to WorldLocation2
/// 22069, outside the sanctum door, inside the copy it is in, is this project's guess.
pub fn a_teleport_pad_moves_its_user_inside_the_copy_test() -> Nil {
  use <- owned_test.run(30_000)
  let landing = place_of_row(22_069)
  let user = standing_at(place_of_row(34_428))
  let copy = MapId(world_id: 1271, instance: 3)
  list.each([42_801, 42_803, 42_804], fn(pad) {
    let #(casting, timer, _) = pressed(unit: user, creature: pad, cast_ms: 2500)
    assert casting.departing == None as "the cast's start moves nobody"
    let #(leaving, _) = fired(unit: casting, timer:)
    assert leaving.departing == Some(landing) as "the finished cast moves it"
    departs_inside_the_copy(
      leaving:,
      landing:,
      copy:,
      tables: fixture_tables.shared(),
    )
  })

  let #(casting, timer, server_cast_id) =
    pressed(unit: user, creature: 42_801, cast_ms: 2500)
  stays_leaving_for(casting:, timer:, elsewhere: place_of_row(34_428))

  let #(after, _) = broken(unit: casting, server_cast_id:, timer:)
  assert after.departing == None as "a broken cast moves nobody"
}

/// Below the Sanctuary's fall height of -900 lies the pit, whose ground is at -1156.6 (the
/// client's files); its lowest platform is near -858. That a living player under it is moved
/// to the dungeon's start is this project's guess.
pub fn a_player_below_the_fall_height_is_moved_to_the_start_test() -> Nil {
  use <- owned_test.run(30_000)
  let start = place_of_row(34_428)
  let platform = standing_at(start)
  let lair = standing_at(place_of_row(17_697))
  let elsewhere = Some(place_of_row(22_069))
  list.each(
    [
      #("on a platform, above the height", platform, -870.0, None),
      #("below the height", platform, -950.0, Some(start)),
      #(
        "a dead player below it",
        unit_state.State(..platform, life: player_life_support.dead()),
        -950.0,
        None,
      ),
      #(
        "a player already leaving",
        unit_state.State(..platform, departing: elsewhere),
        -950.0,
        elsewhere,
      ),
      #("a dungeon with no fall height", lair, -5000.0, None),
    ],
    fn(row) {
      let #(why, unit, y, departing) = row
      let here = portal_support.here(unit)
      let to = at(unit, start_place.x(here), y, start_place.z(here))
      let #(after, outs) = portal_support.walked(unit:, to:)
      assert after.departing == departing as why
      assert list.contains(
          outs,
          out.StartTimer(timer: departures.timer, after_ms: 0),
        )
        == { departing != unit.departing }
        as why
    },
  )
}

pub fn the_exit_portals_finished_cast_returns_the_player_beside_the_entrance_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(casting, timer, _) = pressed_exit()
  assert casting.departing == None as "the cast's start moves nobody"
  let #(leaving, _) = fired(unit: casting, timer:)
  let assert Some(to) = leaving.departing
    as "the finished cast moves the player"
  assert start_place.world_id(to) == 22 as "back to the world of the entrance"
  let assert Ok(from_entrance) =
    float.square_root(
      square(start_place.x(to) -. -756.6497)
      +. square(start_place.z(to) -. -435.6624),
    )
  assert from_entrance >. 4.0 as "outside the entrance's radius: no dialog"
  assert from_entrance <. 10.0 as "beside the entrance"
  assert float.absolute_value(start_place.y(to) -. -817.8) <. 0.1
    as "on the floor of the stairs, not at the portal's own height"
  let #(_, outs) = fired(unit: leaving, timer: departures.timer)
  let assert [out.ToCharacter(character_message.MapChange(move:, ..))] = outs
    as "the departure asks the character for the map change"
  assert move.place == to

  // The same portal used again while the player leaves.
  let #(again, outs) =
    unit_take_support.take(
      state: leaving,
      input: unit_input.Intended(
        intent: intent_unit.Activating(press: CastActivate(
          client_cast_id: 10,
          target_unit_id: portal_support.portal_unit,
        )),
      ),
    )
  let #(after, outs_of_again) =
    list.fold(outs, #(again, []), fn(done, out) {
      case out {
        out.StartTimer(timer:, after_ms: 2000) -> fired(unit: done.0, timer:)
        _ -> done
      }
    })
  assert after.departing == leaving.departing as "the second use does nothing"
  assert list.filter(outs_of_again, fn(out) {
      out == out.StartTimer(timer: departures.timer, after_ms: 0)
    })
    == []

  let #(casting, timer, server_cast_id) = pressed_exit()
  let #(after, _) = broken(unit: casting, server_cast_id:, timer:)
  assert after.departing == None as "an interrupted cast moves nobody"
}

fn square(value: Float) -> Float {
  value *. value
}

/// The player in the entrance with the dialog open, the visit it was shown for, and what the
/// answer `in_use` showed.
fn at_the_dialog(
  in_use in_use: Bool,
) -> #(unit_state.State, Int, Result(Int, Nil)) {
  let #(_, inside, number) = portal_support.walked_in()
  let #(shown, outs) =
    portal_support.answered(unit: inside, visit: number, in_use:)
  #(shown, number, portal_support.shown_existing(outs))
}

pub fn the_entrance_shows_a_copy_in_use_as_an_existing_instance_test() -> Nil {
  use <- owned_test.run(30_000)
  // An existing difficulty of 0 is a saved instance of Normal, 2 none.
  list.each([#(True, 0), #(False, 2)], fn(row) {
    let #(in_use, existing) = row
    assert at_the_dialog(in_use:).2 == Ok(existing)
  })
}

/// The unit's 0x0153, the dialog's Reset of the portal shown to it.
fn reset_pressed(unit: unit_state.State) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state: unit,
    input: unit_input.Intended(
      intent: intent_unit.PortalReset(choice: InstanceResetRequest(
        unit_id: portal_support.portal_unit,
      )),
    ),
  )
}

pub fn a_reset_answer_is_told_only_to_the_dialog_that_asked_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(open, number, _) = at_the_dialog(in_use: True)
  let #(asking, outs) = reset_pressed(open)
  let assert [
    out.ToCharacter(character_message.ResetAsked(visit:, world_id: 1336, ..)),
  ] = outs
    as "the open dialog's Reset asks the character"
  assert visit == number

  let taken = fn(unit, intent) {
    unit_take_support.take(state: unit, input: unit_input.Intended(intent:)).0
  }
  let off = portal_support.along_x(unit: asking, metres: -9.0)
  let walked_off = portal_support.walked(unit: asking, to: off).0
  let rows = [
    #("the dialog is open", asking, True),
    #("closed", taken(asking, intent_unit.PortalDialogClosed), False),
    #("walked off", walked_off, False),
    #(
      "walked off and back",
      portal_support.walked(unit: walked_off, to: portal_support.here(asking)).0,
      False,
    ),
    #("entered", taken(asking, intent_unit.PortalChosen(normal())), False),
  ]
  let answers = [
    #(
      True,
      Frame(
        message_id: instance_reset_result.message_id,
        body: message_support.packed([#(15, 1336), #(1, 1)]),
      ),
    ),
    #(
      False,
      Frame(
        message_id: instance_reset_failed.message_id,
        body: message_support.packed([#(32, 0)]),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    list.each(answers, fn(answer) {
      let #(why, unit, told) = row
      let #(done, frame) = answer
      let #(_, outs) =
        unit_take_support.take(
          state: unit,
          input: unit_input.FromCharacter(unit_message.ResetAnswered(
            from: unit.character,
            visit:,
            world_id: 1336,
            done:,
          )),
        )
      let expected = case told {
        True -> [frame]
        False -> []
      }
      assert #(why, done, out.frames(outs:)) == #(why, done, expected)
    })
  })

  // With no dialog open the button asks nothing.
  let #(_, outs) = reset_pressed(taken(open, intent_unit.PortalDialogClosed))
  assert list.all(outs, fn(written) {
    case written {
      out.ToCharacter(..) -> False
      _ -> True
    }
  })
}

pub fn a_player_below_the_level_is_told_it_cannot_enter_test() -> Nil {
  use <- owned_test.run(30_000)
  let entering = fn(level: Int) {
    let start = portal_support.player(level:)
    let entrance = portal_support.along_x(unit: start, metres: 100.0)
    let unit =
      portal_support.seeing(
        unit: start,
        creature_id: portal_support.entrance_creature,
        place: entrance,
      )
    let #(near, _) =
      portal_support.walked(
        unit:,
        to: portal_support.along_x(unit: start, metres: 90.0),
      )
    portal_support.walked(
      unit: near,
      to: portal_support.along_x(unit: start, metres: 99.0),
    ).1
  }
  let restricted = fn(outs: List(Out)) {
    list.count(out.frames(outs:), fn(frame) {
      frame.message_id == instance_restricted_show.message_id
    })
  }
  let outs = entering(21)
  assert restricted(outs) == 1
    && !asked(outs)
    && portal_support.dialog_frames(outs) == []
    as "level 21 is below the portal's 22: 0x158 and no question"
  let outs = entering(22)
  assert restricted(outs) == 0 && asked(outs)
}

/// The break of the player's own cast, confirmed under `server_cast_id`, and then its timer.
fn broken(
  unit unit: unit_state.State,
  server_cast_id server_cast_id: Int,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  let #(cancelled, _) =
    unit_take_support.take(
      state: unit,
      input: unit_input.Intended(
        intent: intent_unit.Casting(
          cast: intent_unit.Cancelled(cancel: CancelCast(
            cast_id: server_cast_id,
            reason: cast_result.SpellCancelled,
            cancelled: 1,
          )),
        ),
      ),
    )
  fired(unit: cancelled, timer:)
}

/// `unit` shown the boat `metres` along x from it.
fn with_boat(
  unit unit: unit_state.State,
  metres metres: Float,
) -> unit_state.State {
  portal_support.seeing(
    unit:,
    creature_id: boat_creature,
    place: portal_support.along_x(unit:, metres:),
  )
}

/// The finished click of the boat by the player of `unit`, pressed at `at_ms`: the visit it
/// asks about.
fn clicked_by(
  unit unit: unit_state.State,
  at_ms at_ms: Int,
) -> #(unit_state.State, Int) {
  let #(casting, timer, _) =
    pressed_at(unit:, creature: boat_creature, cast_ms: 4000, at_ms:)
  let #(clicked, outs) = fired_at(unit: casting, timer:, pressed_at_ms: at_ms)
  let assert Ok(#(1263, visit)) = portal_support.asked(outs)
    as "the finished cast asks about Skullcano"
  #(clicked, visit)
}

pub fn a_clicked_entrance_asks_after_its_cast_test() -> Nil {
  use <- owned_test.run(30_000)
  let player = portal_support.player(level: 32)

  let #(clicked, visit) = clicked_by(unit: player, at_ms: 0)
  let #(_, outs) = portal_support.answered(unit: clicked, visit:, in_use: False)
  assert portal_support.shown_existing(outs) == Ok(2)
    as "and the dialog at the answer"

  let #(casting, timer, server_cast_id) =
    pressed(unit: player, creature: boat_creature, cast_ms: 4000)
  let #(after, outs) = broken(unit: casting, server_cast_id:, timer:)
  assert portal_support.asked(outs) == Error(Nil)
    as "a broken cast asks nothing"
  let #(_, outs) = portal_support.answered(unit: after, visit: 1, in_use: False)
  assert portal_support.dialog_frames(outs) == []
    as "a broken cast leaves no visit"

  // Below level 32 the boat's animation prerequisite fails, so the client offers no use of
  // it, and the server takes none.
  let low = with_boat(unit: portal_support.player(level: 31), metres: 3.0)
  let #(after, outs) = right_clicked(unit: low, at_ms: 0)
  assert list.map(out.frames(outs:), fn(frame) { frame.message_id })
    == [spell_cast_refused.message_id]
    as "level 31 is below the boat's 32: the click is refused"
  assert after.visit == None && portal_support.asked(outs) == Error(Nil)
  // So does each shuttle's to Infestation, below 17.
  list.each(
    [#(22_988, 16, True), #(36_831, 16, True), #(22_988, 17, False)],
    fn(row) {
      let #(shuttle, level, refused) = row
      let player = portal_support.player(level:)
      let #(_, outs) =
        portal_support.seeing(
          unit: player,
          creature_id: shuttle,
          place: portal_support.along_x(unit: player, metres: 3.0),
        )
        |> right_clicked(at_ms: 0)
      let refusals =
        list.filter(out.frames(outs:), fn(frame) {
          frame.message_id == spell_cast_refused.message_id
        })
      assert #(row, refusals != []) == #(row, refused)
    },
  )

  let unit = with_boat(unit: player, metres: 100.0)
  list.fold([90.0, 99.0, 100.0, 110.0], unit, fn(unit, metres) {
    let #(unit, outs) =
      portal_support.walked(
        unit:,
        to: portal_support.along_x(unit: player, metres:),
      )
    assert portal_support.asked(outs) == Error(Nil)
      && portal_support.dialog_frames(outs) == []
      as "a walk up to and past the boat asks nothing"
    unit
  })
  Nil
}

/// `opcode.0x163`: the answer of the dialog. The boat stands 3 m along x from where the
/// player clicked it, and its hit radius is 4.0.
pub fn a_clicked_entrance_is_entered_from_the_clicks_reach_test() -> Nil {
  use <- owned_test.run(30_000)
  let player = portal_support.player(level: 32)
  let start = place_of_row(17_870)
  let #(clicked, visit) = clicked_by(unit: player, at_ms: 0)
  let #(open, outs) =
    portal_support.answered(unit: clicked, visit:, in_use: False)
  assert portal_support.shown_existing(outs) == Ok(2)

  let #(leaving, _) = chose(unit: open, choice: normal())
  assert leaving.departing == Some(start)
    as "Enter beside the boat moves the player to the start"

  let walk = fn(unit, metres) {
    portal_support.walked(
      unit:,
      to: portal_support.along_x(unit: player, metres:),
    )
  }
  // The boat's hit radius, 4.0, and the player's, 1.2, lie between the centres, and the
  // boat stands at x 3: the gap at x -11 is 8.8, and at x -11.4 it is 9.2.
  let #(near, outs) = walk(open, -11.0)
  assert portal_support.dialog_frames(outs) == []
    as "a gap of 8.8 keeps the dialog"
  assert chose(unit: near, choice: normal()).0.departing == Some(start)
    as "Enter at a gap of 8.8"

  let #(away, outs) = walk(open, -11.4)
  assert hidden(outs) as "a gap of 9.2 hides the dialog"
  let #(after, outs) = chose(unit: away, choice: normal())
  assert after.departing == None && only_logs(outs)
    as "Enter from out of reach is refused"
  let #(back, outs) = walk(away, 0.0)
  assert portal_support.asked(outs) == Error(Nil)
    && portal_support.dialog_frames(outs) == []
  assert chose(unit: back, choice: normal()).0.departing == None
    as "walking out of reach ended the visit"

  let #(second, again) = clicked_by(unit: open, at_ms: 10_000)
  assert again != visit as "a second click is a new visit"
  let #(_, outs) = portal_support.answered(unit: second, visit:, in_use: False)
  assert portal_support.dialog_frames(outs) == [] as "which replaces the first"
  let #(_, outs) =
    portal_support.answered(unit: second, visit: again, in_use: False)
  assert portal_support.shown_existing(outs) == Ok(2)

  let unclicked = with_boat(unit: player, metres: 3.0)
  assert chose(unit: unclicked, choice: normal()).0.departing == None
    as "Enter with no visit is refused"

  let reset = fn(unit) {
    list.filter_map(reset_pressed(unit).1, fn(written) {
      case written {
        out.ToCharacter(character_message.ResetAsked(world_id:, ..)) ->
          Ok(world_id)
        _ -> Error(Nil)
      }
    })
  }
  assert reset(open) == [1263] as "Reset with a visit open"
  assert reset(unclicked) == [] as "Reset with none"

  // A click from 8.0 m leaves a gap of 2.8, inside the spell's 3.0; one from 8.4 m a gap of
  // 3.2.
  list.each([#(8.0, True), #(8.4, False)], fn(row) {
    let #(metres, accepted) = row
    let #(_, outs) =
      right_clicked(unit: with_boat(unit: player, metres:), at_ms: 0)
    assert list.contains(
        out.frames(outs:) |> list.map(fn(frame) { frame.message_id }),
        spell_cast_confirmed.message_id,
      )
      == accepted
      as float.to_string(metres)
  })
}

/// The unit after the map's news that the objective `objective` stands at `status`.
fn told(
  unit unit: unit_state.State,
  objective objective: Int,
  status status: PublicEventObjectiveStatus,
) -> unit_state.State {
  heard(unit:, news: ObjectiveChanged(objective_news(objective:, status:)))
}

fn objective_news(
  objective objective: Int,
  status status: PublicEventObjectiveStatus,
) -> news.ObjectiveNews {
  ObjectiveNews(
    id: PublicEventObjectiveId(objective),
    status:,
    count: 0,
    needed: 1,
    counted: 0,
    dynamic_required: 0,
    elapsed_ms: 0,
    place: None,
  )
}

fn heard(
  unit unit: unit_state.State,
  news news: news.News,
) -> unit_state.State {
  viewers.map_sent(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    notice: map_message.PublicEvent(news:),
  ).0
}

pub fn the_lift_works_only_after_its_goal_test() -> Nil {
  use <- owned_test.run(30_000)
  let landing = place_of_row(18_120)
  let user = standing_at(place_of_row(17_870))
  let used = fn(unit) {
    let #(casting, timer, _) =
      pressed(unit:, creature: console_creature, cast_ms: 500)
    fired(unit: casting, timer:)
  }
  let rejoined =
    news.Joined(
      Snapshot(
        event_id: PublicEventId(148),
        team_id: 1,
        elapsed_ms: 0,
        objectives: [objective_news(objective: 323, status: Succeeded)],
        places: [],
      ),
    )
  // All the map tells a player who arrives once Mordechai has died.
  let done =
    news.Left(
      event_id: PublicEventId(148),
      reason: LeftArea,
      done: list.map([322, 323, 324], PublicEventObjectiveId),
    )
  list.each(
    [
      #("before Octog's death", user, None),
      #("while Octog lives", told(user, 323, Active), None),
      #("after another goal", told(user, 322, Succeeded), None),
      #("after Octog's death", told(user, 323, Succeeded), Some(landing)),
      #("after joining again", heard(user, rejoined), Some(landing)),
      #("arrives after the run is done", heard(user, done), Some(landing)),
    ],
    fn(row) {
      let #(why, unit, departing) = row
      assert #(why, used(unit).0.departing) == #(why, departing)
    },
  )

  let #(leaving, _) = used(told(user, 323, Succeeded))
  departs_inside_the_copy(
    leaving:,
    landing:,
    copy: MapId(world_id: 1263, instance: 3),
    tables: fixture_tables.shared(),
  )

  let #(casting, timer, _) =
    pressed(
      unit: told(user, 323, Succeeded),
      creature: console_creature,
      cast_ms: 500,
    )
  stays_leaving_for(casting:, timer:, elsewhere: place_of_row(17_870))
}

/// The unit settings over Deep Space Exploration (World 2188, PublicEvent 447) alone: its
/// start, WorldLocation2 38906, and the four landings of another server's data (a marked
/// guess), each with the goal that opens it. Nothing reads its entrances or its exit.
fn deep_space_settings() -> UnitSettings {
  let key = owned_key.new_fixture_key()
  let landings =
    [#(1851, 39_183), #(1965, 39_172), #(1853, 39_178), #(1968, 39_512)]
    |> list.map(fn(one) {
      dungeon.Landing(PublicEventObjectiveId(one.0), one.1)
    })
  content_dungeon.put(
    key:,
    selected: Selected(pads: [], events: [], dungeons: [
      dungeon.Dungeon(
        world_id: 2188,
        entrances: [],
        exit_creature_id: 0,
        start_location_id: 38_906,
        entry: dungeon.WalkedInto(None),
        fall_height: None,
        finder_map_id: None,
        landings:,
      ),
    ]),
  )
  let settings = unit_take_support.the_unit_settings()
  UnitSettings(
    ..settings,
    tables: table_store.with_content(tables: settings.tables, key:),
  )
}

/// A player that entered the world at `place` and stands there.
fn entered_at(place: Place) -> unit_state.State {
  unit_state.State(..standing_at(place), entered_at: place)
}

fn dead(unit: unit_state.State) -> unit_state.State {
  unit_state.State(..unit, life: player_life_support.dead())
}

fn leaving_for(unit: unit_state.State, place: Place) -> unit_state.State {
  unit_state.State(..unit, departing: Some(place))
}

fn hears(
  unit: unit_state.State,
  unit_settings: UnitSettings,
  news: news.News,
) -> #(unit_state.State, List(Out)) {
  viewers.map_sent(
    entered: unit,
    unit_settings:,
    now: world_entry_support.now(),
    notice: map_message.PublicEvent(news:),
  )
}

/// Deep Space Exploration as a player that enters finds it, with these goals opened.
fn joining(goals: List(#(Int, PublicEventObjectiveStatus))) -> news.News {
  news.Joined(
    Snapshot(
      event_id: PublicEventId(447),
      team_id: 1,
      elapsed_ms: 0,
      objectives: list.map(goals, fn(goal) {
        objective_news(objective: goal.0, status: goal.1)
      }),
      places: [],
    ),
  )
}

fn changed(objective: Int, status: PublicEventObjectiveStatus) -> news.News {
  ObjectiveChanged(objective_news(objective:, status:))
}

/// Whether the unit asks for the timer that starts its departure.
fn departing_asked(outs: List(Out)) -> Bool {
  list.contains(outs, out.StartTimer(timer: departures.timer, after_ms: 0))
}

/// PublicEventObjective 1844 is the goal before the first move and 1851 the one that opens
/// with it, landing at WorldLocation2 39183; 2118 is a goal with no landing.
pub fn a_goal_that_opens_moves_the_player_to_its_landing_test() -> Nil {
  use <- owned_test.run(30_000)
  let settings = deep_space_settings()
  let start = place_of_row(38_906)
  let landing = place_of_row(39_183)
  let in_the_event = fn(unit, goals) { hears(unit, settings, joining(goals)).0 }
  let player = in_the_event(entered_at(start), [#(1844, Active)])
  assert player.departing == None as "no landing has opened"
  let #(leaving, _) = hears(player, settings, changed(1851, Active))
  let walked_on =
    unit_state.State(
      ..in_the_event(entered_at(landing), [#(1851, Active)]),
      movement: player.movement,
    )
  let elsewhere = place_of_row(39_172)
  // #(why, the unit, the news, where it is leaving for after it, whether it asks to leave)
  list.each(
    [
      #("a living player", player, changed(1851, Active), Some(landing), True),
      #(
        "a goal that is done as it opens",
        player,
        changed(1851, Succeeded),
        Some(landing),
        True,
      ),
      #("a dead player", dead(player), changed(1851, Active), None, False),
      #(
        "a player already leaving",
        leaving_for(player, elsewhere),
        changed(1851, Active),
        Some(elsewhere),
        False,
      ),
      #("a goal with no landing", player, changed(2118, Active), None, False),
      #(
        "the news twice, the player leaving",
        leaving,
        changed(1851, Active),
        Some(landing),
        False,
      ),
      #(
        "the news again at the landing",
        in_the_event(entered_at(landing), [#(1851, Active)]),
        changed(1851, Active),
        None,
        False,
      ),
      #(
        "a count of the open goal, the player walked on",
        walked_on,
        changed(1851, Active),
        None,
        False,
      ),
      #(
        "a goal of an event the player takes no part in",
        entered_at(start),
        changed(1851, Active),
        None,
        False,
      ),
    ],
    fn(row) {
      let #(why, unit, news, departing, asked) = row
      let #(after, outs) = hears(unit, settings, news)
      assert #(why, after.departing, departing_asked(outs))
        == #(why, departing, asked)
    },
  )
  departs_inside_the_copy(
    leaving:,
    landing:,
    copy: MapId(world_id: 2188, instance: 3),
    tables: settings.tables,
  )
}

/// Deep Space Exploration's start, WorldLocation2 38906, and its four landings: 39183 as
/// 1851 opens, 39172 as 1965 does, 39178 as 1853 does and 39512 as 1968 does.
pub fn a_player_behind_the_group_is_taken_after_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let settings = deep_space_settings()
  let start = place_of_row(38_906)
  let starlab_on_end = place_of_row(39_183)
  let chamber = place_of_row(39_172)
  let airlock = place_of_row(39_178)
  let starlab = place_of_row(39_512)
  let near_the_first =
    start_place.moved(
      place: starlab_on_end,
      x: start_place.x(starlab_on_end) +. 30.0,
      y: start_place.y(starlab_on_end),
      z: start_place.z(starlab_on_end),
    )
  let before_any = joining([#(1844, Active)])
  let first = joining([#(1844, Succeeded), #(1851, Active)])
  let second =
    joining([#(1851, Succeeded), #(2000, Succeeded), #(1965, Active)])
  let last =
    joining([
      #(1851, Succeeded),
      #(1965, Succeeded),
      #(1853, Succeeded),
      #(1968, Active),
    ])
  // All a player who arrives at a finished run is told.
  let finished = fn(done) {
    news.Left(
      event_id: PublicEventId(447),
      reason: LeftArea,
      done: list.map(done, PublicEventObjectiveId),
    )
  }
  // #(why, the unit, what it is told on arrival, where it is leaving for after it)
  list.each(
    [
      #("before the first landing", entered_at(start), before_any, None),
      #(
        "at the start, one landing open",
        entered_at(start),
        first,
        Some(starlab_on_end),
      ),
      #("at that landing", entered_at(starlab_on_end), first, None),
      #("nearer to that landing", entered_at(near_the_first), first, None),
      #("at the start, two open", entered_at(start), second, Some(chamber)),
      #("in an earlier part", entered_at(starlab_on_end), second, Some(chamber)),
      #("at the second landing", entered_at(chamber), second, None),
      #("in the part before the last", entered_at(airlock), last, Some(starlab)),
      #("at the last landing", entered_at(starlab), last, None),
      #("a dead player", dead(entered_at(start)), first, None),
      #(
        "a player already leaving",
        leaving_for(entered_at(start), airlock),
        first,
        Some(airlock),
      ),
      #(
        "a finished run",
        entered_at(start),
        finished([1844, 1851, 1965, 1853, 1968]),
        Some(starlab),
      ),
      #("an area left with nothing done", entered_at(start), finished([]), None),
    ],
    fn(row) {
      let #(why, unit, news, departing) = row
      let #(after, outs) = hears(unit, settings, news)
      let asked = departing != None && departing != unit.departing
      assert #(why, after.departing, departing_asked(outs))
        == #(why, departing, asked)
    },
  )
}
