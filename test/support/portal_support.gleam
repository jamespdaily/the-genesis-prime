//// A player beside the entrance of the Ruins of Kel Voreth, by the unit's own rule: the unit,
//// the portal shown to it, a move of its client and what the entrance's messages say. The
//// tests read their expected values from the rows they name, never from these builders.

import bots/game_client
import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/instance_settings_hide
import genesis_prime/data/message/instance_settings_show.{InstanceSettingsShow}
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/quest/objective_event
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/dict
import gleam/list
import gleam/result
import root/unit_take_support
import support/character_tables

/// `Creature2.33528`: the entrance.
pub const entrance_creature = 33_528

/// The unit id the portal is shown under.
pub const portal_unit = 9

/// A ready player of the level, at the place the take tests start a unit at.
pub fn player(level level: Int) -> unit_state.State {
  unit_state.State(
    ..unit_take_support.entered_as(class_id: 4, level:),
    readiness: readiness.ClientReady,
  )
}

pub fn here(unit: unit_state.State) -> Place {
  movement.place(state: unit.movement)
}

/// The place `metres` along x from where the player of `unit` stands.
pub fn along_x(unit unit: unit_state.State, metres metres: Float) -> Place {
  let at = here(unit)
  start_place.moved(
    place: at,
    x: start_place.x(at) +. metres,
    y: start_place.y(at),
    z: start_place.z(at),
  )
}

/// The right-click of the object shown to the unit under `portal_unit`, under these unit
/// settings.
pub fn pressed(
  unit unit: unit_state.State,
  client_cast_id client_cast_id: Int,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state: unit,
    monotonic_ms: 0,
    unit_settings:,
    input: unit_input.Intended(
      intent: intent_unit.Activating(press: CastActivate(
        client_cast_id:,
        target_unit_id: portal_unit,
      )),
    ),
  )
}

/// The server's cast ids of the casts confirmed among the outs.
pub fn confirmed(outs outs: List(Out)) -> List(Int) {
  list.filter_map(out.frames(outs:), fn(frame) {
    case frame.message_id == spell_cast_confirmed.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(sent) = spell_cast_confirmed.decode(frame.body)
          as "the confirmation decodes"
        Ok(sent.server_cast_id)
      }
    }
  })
}

/// The player's `answer` to the yes-or-no question of the cast `cast_id`, whose spell's base
/// is `spell4_base_id`.
pub fn question_answered(
  unit unit: unit_state.State,
  cast_id cast_id: Int,
  answer answer: InteractionResult,
  spell4_base_id spell4_base_id: Int,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state: unit,
    monotonic_ms: 0,
    unit_settings:,
    input: unit_input.Intended(
      intent: intent_unit.Casting(
        cast: intent_unit.Answered(answer: ClientSideInteractionResult(
          cast_id:,
          result: answer,
          spell4_base_id_plus_one: spell4_base_id + 1,
        )),
      ),
    ),
  )
}

/// `unit` shown an object of `creature_id` at `place`.
pub fn seeing(
  unit unit: unit_state.State,
  creature_id creature_id: Int,
  place place: Place,
) -> unit_state.State {
  seeing_as(
    unit:,
    unit_id: portal_unit,
    spawn: portal_unit,
    creature_id:,
    place:,
  )
}

/// `unit` shown an object of `creature_id` as the unit `unit_id`, of the spawn, at `place`.
pub fn seeing_as(
  unit unit: unit_state.State,
  unit_id unit_id: Int,
  spawn spawn: Int,
  creature_id creature_id: Int,
  place place: Place,
) -> unit_state.State {
  let object =
    shown.ShownObject(
      spawn_id: SpawnId(spawn),
      creature_id: Creature2Id(creature_id),
      faction_id: 219,
      checklist_index: 0,
      place:,
      hit_radius: 4.0,
      hostile_to: creature_combat.Hostile(exile: False, dominion: False),
    )
  unit_state.State(..unit, shown: dict.insert(unit.shown, unit_id, object))
}

/// The unit after the client's move to `to`, and what it did.
pub fn walked(
  unit unit: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  walked_under(unit:, to:, unit_settings: unit_take_support.the_unit_settings())
}

/// As `walked`, under these unit settings.
pub fn walked_under(
  unit unit: unit_state.State,
  to to: Place,
  unit_settings unit_settings: UnitSettings,
) -> #(unit_state.State, List(Out)) {
  walked_at(unit:, to:, unit_settings:, at_ms: 0)
}

/// The same when the unit's monotonic clock reads `at_ms`, the client's that much on.
pub fn walked_at(
  unit unit: unit_state.State,
  to to: Place,
  unit_settings unit_settings: UnitSettings,
  at_ms at_ms: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take_under(
    state: unit,
    monotonic_ms: at_ms,
    unit_settings:,
    input: unit_input.Intended(
      intent: intent_unit.Moving(
        movement: intent_unit.PlayerMoved(
          moves: PlayerMovement(client_clock: 2000 + at_ms, commands: [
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
pub fn dialog_frames(outs: List(Out)) -> List(Frame) {
  list.filter(out.frames(outs:), fn(frame) {
    frame.message_id == instance_settings_show.message_id
    || frame.message_id == instance_settings_hide.message_id
  })
}

/// The world and the visit the unit asks its character about among `outs`, `Error(Nil)` for
/// none. A unit that asks shows no dialog yet.
pub fn asked(outs: List(Out)) -> Result(#(Int, Int), Nil) {
  list.find_map(outs, fn(written) {
    case written {
      out.ToCharacter(character_message.EntranceAsked(visit:, world_id:, ..)) -> {
        assert dialog_frames(outs) == []
        Ok(#(world_id, visit))
      }
      _ -> Error(Nil)
    }
  })
}

/// The visit the unit asks about for Kel Voreth, `Error(Nil)` for none.
pub fn visit(outs: List(Out)) -> Result(Int, Nil) {
  use #(world_id, visit) <- result.map(asked(outs))
  assert world_id == 1336
  visit
}

/// A level 22 player that walked from 10 m away into the entrance, which stands 100 m along
/// x from where it started: the unit it started as, the unit inside, and the visit it asked
/// about.
pub fn walked_in() -> #(unit_state.State, unit_state.State, Int) {
  let start = player(level: 22)
  let unit =
    seeing(
      unit: start,
      creature_id: entrance_creature,
      place: along_x(unit: start, metres: 100.0),
    )
  let #(near, _) = walked(unit:, to: along_x(unit: start, metres: 90.0))
  let #(inside, outs) =
    walked(unit: near, to: along_x(unit: start, metres: 99.0))
  let assert Ok(number) = visit(outs) as "the entrance asks"
  #(start, inside, number)
}

/// The character's answer about the visit `visit`: the copy is in use or not.
pub fn answered(
  unit unit: unit_state.State,
  visit visit: Int,
  in_use in_use: Bool,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state: unit,
    input: unit_input.FromCharacter(unit_message.EntranceAnswered(
      from: unit.character,
      visit:,
      in_use:,
    )),
  )
}

/// The existing difficulty of the dialog `outs` shows, `Error(Nil)` for no dialog; every other
/// field is the entrance's (`opcode.0x164`).
pub fn shown_existing(outs: List(Out)) -> Result(Int, Nil) {
  case dialog_frames(outs) {
    [] -> Error(Nil)
    [frame] -> {
      assert frame.message_id == instance_settings_show.message_id
      let assert Ok(InstanceSettingsShow(existing_difficulty:, ..) as shown) =
        instance_settings_show.decode(frame.body)
        as "the dialog decodes"
      assert shown
        == InstanceSettingsShow(
          unit_id: portal_unit,
          allowed_difficulties: 1,
          flags: 0,
          existing_difficulty:,
          max_prime_level_world: 0,
          max_prime_level_group: 0,
          scaling_level: 0,
          existing_scaling: 0,
          existing_prime_level: 0,
          is_raid: 0,
          prime_allowed: 0,
        )
      Ok(existing_difficulty)
    }
    _ -> panic as "one dialog frame for one input"
  }
}

/// A ready player of the side and level, as the entry of its character makes the unit.
pub fn player_of(faction faction: Int, level level: Int) -> unit_state.State {
  let #(_, entered) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 1, faction:, level:),
    )
  unit_state.State(..entered, readiness: readiness.ClientReady)
}

/// The uses the unit tells its character among `outs`.
pub fn used(outs outs: List(Out)) -> List(objective_event.Event) {
  list.filter_map(outs, fn(out) {
    case out {
      out.ToCharacter(character_message.Event(
        event: character_message.Counted(objective_event.Used(..) as event),
        ..,
      )) -> Ok(event)
      _ -> Error(Nil)
    }
  })
}
