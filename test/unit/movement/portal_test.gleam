//// A dungeon's entrance and exit (`genesis_prime/unit/movement/portal`), by the unit's own rule.
//// Expected values come from these places.
//// - `Creature2.33528`: the entrance of the Ruins of Kel Voreth, a portal of InstancePortal 26,
////   which holds a type of 0 and a minimum level of 22. Its Creature2DisplayInfo row 22237 has a
////   hit radius of 4.0. The player is inside within that radius on the ground and 42 m of its
////   origin in height, half of the vortex model's 83 m (this project's marked guess).
//// - `WorldLocation2 24997`: the floor of the stairs beside the entrance, at y -817.8, 23 m
////   below the portal's stored y of -794.98.
//// - `opcode.0x164`: the dialog the server shows, its 82 bits. Allowed difficulties bit 0 is
////   Normal; an existing difficulty of 2 is no saved instance.
//// - `opcode.0xd3`: the server hides the dialog of a portal that is not of type 1.
//// - `opcode.0x163`: the answer. The stock dialog sends Normal with prime level 0 and no flag.
//// - `opcode.0xd2`: the dialog closed; the server holds no dialog.
//// - `WorldLocation2 40297`: the dungeon's start (another server's value, a marked guess).
//// - `Creature2.40771`: the exit portal, whose activate spell 1817 casts for 2,000 ms.

import bots/game_client
import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/cancel_cast.{CancelCast}
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/instance_settings_chosen.{
  type InstanceSettingsChosen, InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_hide
import genesis_prime/data/message/instance_settings_show.{InstanceSettingsShow}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/table/id.{Creature2Id, WorldLocation2Id}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/player/departures
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/projector_step
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/leave
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_timer
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/fixture_tables
import tools/owned_test
import unit/life/player_life_support

const entrance_creature = 33_528

const exit_creature = 40_771

/// The unit id the portal is shown under.
const portal_unit = 9

/// A ready player of the level, at the place the take tests start a unit at.
fn player(level level: Int) -> unit_state.State {
  unit_state.State(
    ..unit_take_support.entered_as(class_id: 4, level:),
    readiness: readiness.ClientReady,
  )
}

fn here(unit: unit_state.State) -> Place {
  movement.place(state: unit.movement)
}

/// The place `metres` along x from where the player of `unit` stands.
fn along_x(unit unit: unit_state.State, metres metres: Float) -> Place {
  let at = here(unit)
  start_place.moved(
    place: at,
    x: start_place.x(at) +. metres,
    y: start_place.y(at),
    z: start_place.z(at),
  )
}

/// `place` moved up by `metres`.
fn up(place place: Place, metres metres: Float) -> Place {
  start_place.moved(
    place:,
    x: start_place.x(place),
    y: start_place.y(place) +. metres,
    z: start_place.z(place),
  )
}

/// `unit` shown an object of `creature_id` at `place`.
fn seeing(
  unit unit: unit_state.State,
  creature_id creature_id: Int,
  place place: Place,
) -> unit_state.State {
  let object =
    shown.ShownObject(
      spawn_id: SpawnId(portal_unit),
      creature_id: Creature2Id(creature_id),
      faction_id: 219,
      checklist_index: 0,
      place:,
      hit_radius: 4.0,
      hostile_to: creature_combat.Hostile(exile: False, dominion: False),
    )
  unit_state.State(..unit, shown: dict.insert(unit.shown, portal_unit, object))
}

/// The unit after the client's move to `to`, and what it did.
fn walked(
  unit unit: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state: unit,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        movement: intent_unit.PlayerMoved(
          moves: PlayerMovement(client_clock: 2000, commands: [
            game_client.position_command(
              x: start_place.x(to),
              y: start_place.y(to),
              z: start_place.z(to),
            ),
          ]),
        ),
      ),
    ),
  )
}

/// The frames among `outs` that show or hide the entrance's dialog.
fn dialog_frames(outs: List(Out)) -> List(Frame) {
  list.filter(out.frames(outs:), fn(frame) {
    frame.message_id == instance_settings_show.message_id
    || frame.message_id == instance_settings_hide.message_id
  })
}

fn asked(outs: List(Out)) -> Bool {
  case dialog_frames(outs) {
    [] -> False
    [frame] -> {
      assert frame.message_id == instance_settings_show.message_id
      assert instance_settings_show.decode(frame.body)
        == Ok(InstanceSettingsShow(
          unit_id: portal_unit,
          allowed_difficulties: 1,
          flags: 0,
          existing_difficulty: 2,
          max_prime_level_world: 0,
          max_prime_level_group: 0,
          scaling_level: 0,
          existing_scaling: 0,
          existing_prime_level: 0,
          is_raid: 0,
          prime_allowed: 0,
        ))
      True
    }
    _ -> panic as "one dialog frame for one move"
  }
}

fn hidden(outs: List(Out)) -> Bool {
  list.any(dialog_frames(outs), fn(frame) {
    frame.message_id == instance_settings_hide.message_id
  })
}

pub fn walking_into_the_entrance_asks_once_and_again_only_after_leaving_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let start = player(level: 22)
  // The entrance stands 100 m from the player.
  let entrance = along_x(unit: start, metres: 100.0)
  let outside = along_x(unit: start, metres: 90.0)
  let inside = along_x(unit: start, metres: 99.0)
  let deeper = along_x(unit: start, metres: 100.5)
  let unit =
    seeing(unit: start, creature_id: entrance_creature, place: entrance)

  let #(near, outs) = walked(unit:, to: outside)
  assert dialog_frames(outs) == [] as "10 m away asks nothing"
  let #(entered, outs) = walked(unit: near, to: inside)
  assert asked(outs) as "from outside to inside, level 22: the dialog"
  let #(still, outs) = walked(unit: entered, to: deeper)
  assert dialog_frames(outs) == [] as "a move inside asks no second time"
  let #(closed, outs) =
    unit_take_support.take(
      state: still,
      input: unit_input.Intended(intent: intent_unit.PortalDialogClosed),
    )
  assert outs == [] as "0x00D2 does nothing"
  let #(closed, outs) = walked(unit: closed, to: inside)
  assert dialog_frames(outs) == []
    as "closed and still inside: no second dialog"
  let #(away, outs) = walked(unit: closed, to: outside)
  assert hidden(outs) as "from inside to outside hides the dialog"
  assert instance_settings_hide.decode({
      let assert [frame] = dialog_frames(outs)
      frame.body
    })
    == Ok(instance_settings_hide.InstanceSettingsHide(unread_1: 0))
  let #(_, outs) = walked(unit: away, to: inside)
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
        seeing(
          unit: near,
          creature_id: entrance_creature,
          place: up(place: entrance, metres:),
        )
      let #(_, outs) = walked(unit:, to: inside)
      assert asked(outs) == asks as why
    },
  )

  let low =
    seeing(
      unit: player(level: 21),
      creature_id: entrance_creature,
      place: entrance,
    )
  let #(low, _) = walked(unit: low, to: outside)
  let #(_, outs) = walked(unit: low, to: inside)
  assert !asked(outs) as "level 21 is below the portal's 22"

  let seen_inside =
    seeing(unit: start, creature_id: entrance_creature, place: here(start))
  let #(_, outs) = walked(unit: seen_inside, to: along_x(start, 0.5))
  assert dialog_frames(outs) == [] as "a player first seen inside has no edge"

  let dead = unit_state.State(..near, life: player_life_support.dead())
  let #(_, outs) = walked(unit: dead, to: inside)
  assert dialog_frames(outs) == [] as "a dead player's move is dropped"
}

/// `opcode.0xd3`: the client leaves the dialog open unless the server hides it.
pub fn a_player_moved_out_of_the_entrance_has_the_dialog_hidden_test() -> Nil {
  use <- owned_test.run(30_000)
  let start = player(level: 22)
  let inside =
    seeing(unit: start, creature_id: entrance_creature, place: here(start))
  let beside =
    seeing(
      unit: start,
      creature_id: entrance_creature,
      place: along_x(unit: start, metres: 5.0),
    )
  let left = fn(unit: unit_state.State) {
    leave.left(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
    ).1
  }
  assert hidden(left(inside)) as "a leave of the map from inside"
  assert dialog_frames(left(beside)) == [] as "a leave from outside"

  let placed = fn(unit: unit_state.State, place: Place) {
    projector_step.placed_at(
      entered: unit,
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      place:,
    ).1
  }
  assert hidden(placed(inside, along_x(unit: start, metres: 50.0)))
    as "the server places the player outside"
  assert asked(placed(beside, along_x(unit: start, metres: 5.0)))
    as "the server places the player inside"
}

/// Normal difficulty, as the stock dialog sends it.
fn normal() -> InstanceSettingsChosen {
  InstanceSettingsChosen(
    unit_id: portal_unit,
    difficulty: 0,
    prime_level: 0,
    flags: 0,
  )
}

fn answered(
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
  let start = player(level: 22)
  let inside =
    seeing(unit: start, creature_id: entrance_creature, place: here(start))
  let #(leaving, outs) = answered(unit: inside, choice: normal())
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
    seeing(
      unit: player(level: 21),
      creature_id: entrance_creature,
      place: here(start),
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
      seeing(unit: start, creature_id: 1, place: here(start)),
      normal(),
    ),
    #(
      "outside the radius",
      seeing(
        unit: start,
        creature_id: entrance_creature,
        place: along_x(unit: start, metres: 5.0),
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
    let #(after, outs) = answered(unit:, choice:)
    assert after.departing == None as why
    assert out.frames(outs:) == [] as why
    assert only_logs(outs) as why
  })
  let #(twice, outs) = answered(unit: leaving, choice: normal())
  assert twice.departing == leaving.departing
  assert only_logs(outs)
    as "a second answer finds the unit leaving and does nothing"
}

/// The player's right-click of the exit portal, shown 3 m off: the unit, the cast's timer and
/// the id the server confirmed the cast under.
fn pressed_exit() -> #(unit_state.State, TimerId, Int) {
  let start = player(level: 22)
  let unit =
    seeing(
      unit: start,
      creature_id: exit_creature,
      place: along_x(unit: start, metres: 3.0),
    )
  let #(casting, outs) =
    unit_take_support.take(
      state: unit,
      input: unit_input.Intended(
        intent: intent_unit.Activating(press: CastActivate(
          client_cast_id: 9,
          target_unit_id: portal_unit,
        )),
      ),
    )
  let assert [timer] =
    list.filter_map(outs, fn(out) {
      case out {
        out.StartTimer(timer:, after_ms: 2000) -> Ok(timer)
        _ -> Error(Nil)
      }
    })
    as "the activate cast lasts 2,000 ms"
  let assert Ok(confirmed) =
    list.find(out.frames(outs:), fn(frame) {
      frame.message_id == spell_cast_confirmed.message_id
    })
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  #(casting, timer, confirmed.server_cast_id)
}

fn fired(
  unit unit: unit_state.State,
  timer timer: TimerId,
) -> #(unit_state.State, List(Out)) {
  let assert Ok(family) = unit_timer.of(timer:)
  unit_take_support.take_at(
    state: unit,
    input: unit_input.TimerFired(timer: family),
    monotonic_ms: world_entry_support.now().monotonic_ms + 2000,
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
          target_unit_id: portal_unit,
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
  let #(cancelled, _) =
    unit_take_support.take(
      state: casting,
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
  let #(after, _) = fired(unit: cancelled, timer:)
  assert after.departing == None as "an interrupted cast moves nobody"
}

fn square(value: Float) -> Float {
  value *. value
}
