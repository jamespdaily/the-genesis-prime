//// A dungeon's entrance, by the unit's own rule: the dialog a player gets when it walks
//// in, and its answer. The unit holds no dialog state, so 0x00D2, the dialog closed, does
//// nothing (`opcode.0xd2`).
////
//// ```
//// a move from outside to inside, at the level ─▶ 0x0164, the dialog (opcode.0x164)
//// a move from inside to outside              ─▶ 0x00D3, hide it (opcode.0xd3)
//// 0x0163 the client could give (opcode.0x163) ─▶ State.departing = the dungeon's start
//// ```
////
//// - **The radius** is half the portal's hit radius, 2 m for Creature2 33528: another
////   server's rule and a marked guess.
//// - **The level** is the minimum of the portal's InstancePortal row. A player above its
////   maximum may still enter, and nothing scales its level down (the dialog's scaling
////   level is 0): a marked guess.
//// - **Normal only:** the dialog offers Normal, and existing difficulty 2 says no saved
////   instance (`opcode.0x164`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/instance_settings_chosen.{
  type InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_hide.{InstanceSettingsHide}
import genesis_prime/data/message/instance_settings_show.{InstanceSettingsShow}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/instance_portal
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon.{type Dungeon}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/creature/creature_path
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/departures
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result

/// The dialog's allowed difficulties: bit 0, Normal.
const normal_only = 1

/// The answer's Normal difficulty.
const normal = 0

/// The dialog's existing difficulty for a player with no saved instance.
const no_saved_instance = 2

/// A shown dungeon entrance.
type Entrance {
  Entrance(
    unit_id: Int,
    creature_id: Creature2Id,
    place: Place,
    radius: Float,
    dungeon: Dungeon,
  )
}

/// The shown unit as a dungeon entrance, or `Error(Nil)` for any other.
fn entrance(
  unit_id unit_id: Int,
  shown shown: shown.Shown,
) -> Result(Entrance, Nil) {
  case shown {
    shown.ShownObject(creature_id:, place:, hit_radius:, ..) ->
      dungeon.by_entrance(creature_id:)
      |> result.map(fn(dungeon) {
        Entrance(
          unit_id:,
          creature_id:,
          place:,
          radius: hit_radius /. 2.0,
          dungeon:,
        )
      })
    shown.ShownCreature(..) | shown.ShownPlayer(..) -> Error(Nil)
  }
}

fn inside(entrance entrance: Entrance, place place: Place) -> Bool {
  creature_path.distance(from: place, to: entrance.place) <=. entrance.radius
}

/// Whether the player's level is the entrance's InstancePortal minimum or more.
fn high_enough(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  entrance entrance: Entrance,
) -> Bool {
  let portal = {
    use row <- result.try(creature2.get(tables:, id: entrance.creature_id))
    instance_portal.get(tables:, id: creature2.instance_portal_id(row))
  }
  case portal {
    Ok(portal) -> unit_state.level_of(entered:) >= portal.min_level
    Error(Nil) -> False
  }
}

/// The dialog frames of a move of the player from `from` to `to`. A player first seen
/// inside an entrance crossed no edge, so it gets none.
pub fn walked(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  from from: Place,
  to to: Place,
) -> List(Out) {
  dict.to_list(entered.shown)
  |> list.filter_map(fn(shown) { entrance(unit_id: shown.0, shown: shown.1) })
  |> list.filter_map(fn(entrance) {
    case inside(entrance:, place: from), inside(entrance:, place: to) {
      False, True ->
        case high_enough(entered:, tables:, entrance:) {
          True -> Ok(show(unit_id: entrance.unit_id))
          False -> Error(Nil)
        }
      True, False -> Ok(hide())
      True, True | False, False -> Error(Nil)
    }
  })
}

fn show(unit_id unit_id: Int) -> Out {
  out.Write(Frame(
    message_id: instance_settings_show.message_id,
    body: bit_stream.must(
      InstanceSettingsShow(
        unit_id:,
        allowed_difficulties: normal_only,
        flags: 0,
        existing_difficulty: no_saved_instance,
        max_prime_level_world: 0,
        max_prime_level_group: 0,
        scaling_level: 0,
        existing_scaling: 0,
        existing_prime_level: 0,
        is_raid: 0,
        prime_allowed: 0,
      ),
      instance_settings_show.encode,
    ),
  ))
}

fn hide() -> Out {
  out.Write(Frame(
    message_id: instance_settings_hide.message_id,
    body: bit_stream.must(
      InstanceSettingsHide(unread_1: 0),
      instance_settings_hide.encode,
    ),
  ))
}

/// The unit and what it does after the player's 0x0163: a move to the dungeon's start, or
/// a logged refusal of an answer the client's dialog could not give here and now. The
/// connection goes on either way.
pub fn answered(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  choice choice: InstanceSettingsChosen,
) -> #(unit_state.State, List(Out)) {
  case destination(entered:, tables:, choice:) {
    Ok(place) -> departures.begin(entered:, to: place)
    Error(refusal) -> #(entered, [
      out.Log(
        level: LogWarning,
        text: "0x0163 for unit "
          <> int.to_string(choice.unit_id)
          <> " is refused: "
          <> describe(refusal:),
      ),
    ])
  }
}

/// Why an answer moves nobody.
type Refusal {
  PlayerDead
  AlreadyLeaving
  NoShownEntrance
  OutsideTheEntrance
  BelowTheLevel
  NotOffered
  NoStart
}

fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    PlayerDead -> "the player is dead"
    AlreadyLeaving -> "the player is already leaving"
    NoShownEntrance -> "it is no shown dungeon entrance"
    OutsideTheEntrance -> "the player is outside the entrance"
    BelowTheLevel -> "the player is below the portal's level"
    NotOffered ->
      "the dialog offers Normal alone, with no prime level and no flag"
    NoStart -> "the dungeon's start is not in the tables"
  }
}

/// The dungeon's start the answer moves the player to, or why it moves nobody.
fn destination(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  choice choice: InstanceSettingsChosen,
) -> Result(Place, Refusal) {
  use <- bool.guard(
    player_life.state(life: entered.life) == player_life.Dead,
    Error(PlayerDead),
  )
  use <- bool.guard(entered.departing != None, Error(AlreadyLeaving))
  use entrance <- result.try(
    dict.get(entered.shown, choice.unit_id)
    |> result.try(entrance(unit_id: choice.unit_id, shown: _))
    |> result.replace_error(NoShownEntrance),
  )
  use <- bool.guard(
    !inside(entrance:, place: movement.place(state: entered.movement)),
    Error(OutsideTheEntrance),
  )
  use <- bool.guard(
    !high_enough(entered:, tables:, entrance:),
    Error(BelowTheLevel),
  )
  use <- bool.guard(
    choice.difficulty != normal || choice.prime_level != 0 || choice.flags != 0,
    Error(NotOffered),
  )
  dungeon.start(tables:, dungeon: entrance.dungeon)
  |> result.replace_error(NoStart)
}
