//// The move of a player to a place within their world on the game connection: a tutorial
//// projector's cast (genesis_prime/unit/movement/projector) and the development command `!go`
//// (genesis_prime/connection/dev_command). At the cast's go the connection asks for the
//// landing the projector names for the player's faction, and a landing the link allows is
//// written as the client's placement (genesis_prime/unit/movement/in_world_move) and told to the
//// player's map; `placed_at` is that write for any place.
////
//// ```
//// cast's go ─▶ link read (before the count) ─▶ the use counted ─▶ moved
////   moved ─ landing ─▶ placed_at
////         └ no landing ─▶ nothing
////   placed_at ─▶ 0x83c, 0x639, 0x638, 0x636(echo); Tell(map, Moved(place, seq: echo))
////                0x638 to each viewer; Tell(map, TellCreature(each fighter, TargetMoved(place, seq: echo)))
//// ```
////
//// - **The echo is the next move number**: the 0x636 carries `move_seq + 1`, the map is told the
////   move with that number, and the connection keeps it, so a later move of the client's
////   own is numbered after it.
//// - **The link is read before the count** because the count can close the objective the
////   link opens, and the move is of the press that was offered.

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/spell/activate.{type Link}
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/movement/portal
import genesis_prime/unit/movement/projector
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/summoned_unit
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list

/// The unit and what is written after the cast of the creature `creature_id` went, with the
/// link its objective had at the press (`link`): the player placed at the creature's landing for
/// the player's faction when the projector is offered, or the unit as it is.
pub fn moved(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  creature_id creature_id: Creature2Id,
  link link: Link,
) -> #(unit_state.State, List(Out)) {
  case
    projector.landing(
      landings: unit_settings.projector_landings,
      creature_id:,
      faction_id: entered.unit.tail.faction_id,
      link:,
    )
  {
    Error(projector.NotAProjector) | Error(projector.NotOffered(..)) -> #(
      entered,
      [],
    )
    Ok(place) -> placed_at(entered:, unit_settings:, now:, place:)
  }
}

/// The unit placed at `place`, and what is written for it: the client's placement frames, the
/// tell of the move to the player's map, the move to each viewer, the place to each creature
/// fighting the player, and the dialog of a dungeon's entrance the move crosses.
pub fn placed_at(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  place place: Place,
) -> #(unit_state.State, List(Out)) {
  let echo_value = entered.move_seq + 1
  let #(placed, frames) =
    in_world_move.begin(entered:, place:, echo_value:, now:)
  let #(placed, walked) =
    portal.walked(
      entered: unit_state.State(
        ..placed,
        move_seq: echo_value,
        summoned: summoned_unit.jumped(placed.summoned),
      ),
      tables: unit_settings.tables,
      from: movement.place(state: entered.movement),
      to: place,
    )
  let hit_radius =
    hit_radius.of_playing(
      tables: unit_settings.tables,
      race_id: placed.identity.race_id,
    )
  #(
    placed,
    list.flatten([
      list.map(frames, out.Write),
      [
        unit_tell.to_the_map(told: map_message.Moved(
          unit: placed.address,
          place:,
          seq: echo_value,
        )),
      ],
      movement_step.sends_the_move_to_the_viewers(
        entered: placed,
        now:,
        commands: in_world_move.commands(place:),
      ),
      list.map(player_life.fighters(life: placed.life), fn(fighter) {
        movement_step.tells_a_fighter_the_place(
          entered: placed,
          fighter:,
          place:,
          seq: echo_value,
          hit_radius:,
        )
      }),
      walked,
    ]),
  )
}
