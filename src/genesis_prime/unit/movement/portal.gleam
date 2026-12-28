//// A dungeon's entrance, by the unit's own rule: a player that walks in, or clicks a
//// clicked one, is shown the dialog once the character has said whether its copy is in use,
//// and Enter and Reset answer it.
////
//// ```
//// a move from outside to inside, at the level ─▶ EntranceAsked(visit) to the character
//// the click's finished cast, at the level     ─▶ EntranceAsked(visit), a new one each time
////                                below it     ─▶ 0x0158 (opcode.0x158)
//// EntranceAnswered of the visit still going on ─▶ 0x0164, the dialog (opcode.0x164)
//// a move from inside to outside               ─▶ 0x00D3, hide it (opcode.0xd3)
//// a move out of the reach of a clicked visit  ─▶ 0x00D3, hide it
//// the map left from inside, or in a visit     ─▶ 0x00D3, hide it
//// 0x0163 Enter (opcode.0x163)                 ─▶ State.departing = the dungeon's start
//// 0x0153 Reset (opcode.0x153)                 ─▶ ResetAsked(visit) to the character
//// ResetAnswered of the dialog still open      ─▶ 0x0155 done, or 0x0154 not
//// ```
////
//// - **Inside** is within the portal's hit radius on the ground, 4 m for Creature2 33528,
////   and within `half_height` above or below its origin: this project's marked guess. A
////   dungeon whose record holds a circle asks within that circle on the ground instead,
////   at the same heights (genesis_prime/data/world/dungeon). The
////   origin is the middle of a tall vortex, and the floor a player walks in on lies about
////   23 m below it.
//// - **A clicked entrance** (Skullcano's boat, Infestation's shuttles) asks for no walk.
////   Its click is held to its spell's range as any activate cast, 3.0 edge to edge
////   (`opcode.0x97.range`). Its Enter is taken, and its visit goes on, within the entrance's
////   reach, the 9.0 the client holds the dialog to (genesis_prime/data/world/dungeon). Below
////   the boat's level of 32 the client offers no use of it (`prerequisiteIdAnimState`
////   19502), and below 17 none of a shuttle (5564, `Creature2.22988`). The client can close
////   the dialog without a word, so an open visit alone bars nothing. The client's 0x07EA of
////   kind 0x24, sent for a portal of type 1 (`0x1403b9720`), is left unanswered.
//// - **A visit** is one stay inside, or one click. An answer for another visit, or for a
////   dialog that Enter, 0x00D2 or a walk away closed, shows nothing: 0x0154 and 0x0155 with
////   no dialog open raise a Lua error in the client (`opcode.0x154`, `opcode.0x155`).
//// - **The level** is the minimum of the portal's InstancePortal row. A player above its
////   maximum may still enter, and nothing scales its level down (the dialog's scaling
////   level is 0): a marked guess.
//// - **Normal only:** the dialog offers Normal. Existing difficulty 0 shows the copy in use,
////   with Reset and Enter, and 2 a new one (`opcode.0x164`).
//// - **A refused answer** tells the player nothing: the server logs it, and which message
////   the client shows for a refused entry is an open question.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/instance_reset_failed.{InstanceResetFailed}
import genesis_prime/data/message/instance_reset_request.{
  type InstanceResetRequest,
}
import genesis_prime/data/message/instance_reset_result.{InstanceResetResult}
import genesis_prime/data/message/instance_restricted_show.{
  InstanceRestrictedShow,
}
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
import genesis_prime/data/world/public_event
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/spell/activate
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/departures
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The dialog's allowed difficulties: bit 0, Normal.
const normal_only = 1

/// The answer's Normal difficulty.
const normal = 0

/// The dialog's existing difficulty for a copy that is in use: Normal.
const in_use_instance = 0

/// The dialog's existing difficulty for a copy that is not in use.
const no_saved_instance = 2

/// How far above or below the portal's origin a player is still inside, in metres: half of
/// the 83 m the vortex model of Creature2 33528 is high.
const half_height = 42.0

/// Where a shown entrance takes a player.
type Asks {
  /// Inside the circle on the ground, at the heights of the portal's place.
  InCircle(circle: public_event.Circle)
  /// Within `reach` of the portal, whose hit radius is `radius`, edge to edge.
  Reached(reach: Float, radius: Float)
}

/// A shown dungeon entrance and the portal's place.
type Entrance {
  Entrance(
    unit_id: Int,
    creature_id: Creature2Id,
    place: Place,
    asks: Asks,
    dungeon: Dungeon,
  )
}

/// The shown unit as a dungeon entrance, or `Error(Nil)` for any other.
fn entrance(
  tables tables: table_store.Tables,
  unit_id unit_id: Int,
  shown shown: shown.Shown,
) -> Result(Entrance, Nil) {
  case shown {
    shown.ShownObject(creature_id:, place:, hit_radius:, ..) ->
      dungeon.by_entrance(tables:, creature_id:)
      |> result.map(fn(built) {
        let asks = case built.entry {
          dungeon.WalkedInto(circle:) ->
            InCircle(option.unwrap(
              circle,
              public_event.Circle(
                x: start_place.x(place),
                z: start_place.z(place),
                radius: hit_radius,
              ),
            ))
          dungeon.Clicked(reach:) -> Reached(reach:, radius: hit_radius)
        }
        Entrance(unit_id:, creature_id:, place:, asks:, dungeon: built)
      })
    _ -> Error(Nil)
  }
}

/// Whether the player of `entered`, standing at `place`, is where the entrance takes one.
fn inside(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  entrance entrance: Entrance,
  place place: Place,
) -> Bool {
  case entrance.asks {
    InCircle(circle:) ->
      in_circle(circle:, centre: entrance.place, place:, half_height:)
    Reached(reach:, radius:) -> {
      let race_id = entered.identity.race_id
      activate.range_of(
        limits: activate.reach_limits(max: reach),
        caster: activate.Body(
          place:,
          radius: hit_radius.of_playing(tables:, race_id:),
        ),
        target: activate.Body(place: entrance.place, radius:),
      )
      == activate.Within
    }
  }
}

/// Whether the player's visit is of this entrance.
fn visiting(
  entered entered: unit_state.State,
  entrance entrance: Entrance,
) -> Bool {
  case entered.visit {
    Some(visit) -> visit.unit_id == entrance.unit_id
    None -> False
  }
}

/// Whether `place` is within `radius` of `centre` on the ground and within `half_height`
/// above or below it.
pub fn within(
  centre centre: Place,
  place place: Place,
  radius radius: Float,
  half_height half_height: Float,
) -> Bool {
  in_circle(
    circle: public_event.Circle(
      x: start_place.x(centre),
      z: start_place.z(centre),
      radius:,
    ),
    centre:,
    place:,
    half_height:,
  )
}

/// Whether `place` is in `circle` on the ground and within `half_height` above or below
/// `centre`.
fn in_circle(
  circle circle: public_event.Circle,
  centre centre: Place,
  place place: Place,
  half_height half_height: Float,
) -> Bool {
  let dy = start_place.y(place) -. start_place.y(centre)
  public_event.inside(
    circle,
    x: start_place.x(place),
    z: start_place.z(place),
    radii: 1.0,
  )
  && float.absolute_value(dy) <=. half_height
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

/// What a move of the player from `from` to `to` does at the entrances it shows: a visit of
/// a walked entrance begins and asks the character, or a visit ends and hides the dialog. A
/// player first seen inside an entrance crossed no edge, so it gets none.
pub fn walked(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  from from: Place,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  use #(entered, outs), unit_id, picture <- dict.fold(
    entered.shown,
    #(entered, []),
  )
  case entrance(tables:, unit_id:, shown: picture) {
    Error(Nil) -> #(entered, outs)
    Ok(entrance) -> {
      let #(entered, more) = crossed(entered:, tables:, entrance:, from:, to:)
      #(entered, list.append(outs, more))
    }
  }
}

fn crossed(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  entrance entrance: Entrance,
  from from: Place,
  to to: Place,
) -> #(unit_state.State, List(Out)) {
  case entrance.asks {
    InCircle(..) ->
      case
        inside(entered:, tables:, entrance:, place: from),
        inside(entered:, tables:, entrance:, place: to)
      {
        False, True -> visit_asked(entered:, tables:, entrance:)
        True, False -> visit_ended(entered:)
        True, True | False, False -> #(entered, [])
      }
    Reached(..) ->
      case
        visiting(entered:, entrance:)
        && !inside(entered:, tables:, entrance:, place: to)
      {
        True -> visit_ended(entered:)
        False -> #(entered, [])
      }
  }
}

/// The visit ends, and the dialog is hidden.
fn visit_ended(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  #(unit_state.State(..entered, visit: None), [hide()])
}

/// A new visit of the entrance, which asks the character, or for a player below its level
/// what says so.
fn visit_asked(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  entrance entrance: Entrance,
) -> #(unit_state.State, List(Out)) {
  case high_enough(entered:, tables:, entrance:) {
    True -> {
      let number = entered.visits + 1
      let visit =
        unit_state.Visit(number:, unit_id: entrance.unit_id, open: False)
      #(unit_state.State(..entered, visit: Some(visit), visits: number), [
        out.ToCharacter(message: character_message.EntranceAsked(
          from: entered.address,
          visit: number,
          world_id: entrance.dungeon.world_id,
          return_location_id: clicked_return(entrance:),
        )),
      ])
    }
    False -> #(entered, [restricted()])
  }
}

/// The return row of the clicked transport, which the character keeps: `None` for an
/// entrance walked into.
fn clicked_return(entrance entrance: Entrance) -> Option(Int) {
  case entrance.dungeon.entry {
    dungeon.WalkedInto(..) -> None
    dungeon.Clicked(..) ->
      list.find(entrance.dungeon.entrances, fn(way) {
        way.creature_id == entrance.creature_id.value
      })
      |> result.map(fn(way) { way.return_location_id })
      |> option.from_result
  }
}

/// What the finished cast of the activate spell at the unit `unit_id` does: at a clicked
/// entrance whose dialog would still be in reach, a new visit; at any other unit, nothing.
pub fn clicked(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  unit_id unit_id: Int,
) -> #(unit_state.State, List(Out)) {
  let place = movement.place(state: entered.movement)
  case shown_entrance(entered:, tables:, unit_id:) {
    Ok(Entrance(asks: Reached(..), ..) as entrance) ->
      case inside(entered:, tables:, entrance:, place:) {
        True -> visit_asked(entered:, tables:, entrance:)
        False -> #(entered, [])
      }
    Ok(Entrance(asks: InCircle(..), ..)) | Error(Nil) -> #(entered, [])
  }
}

/// The character's answer for the visit `number`: the dialog is shown while that visit goes on
/// and the player is alive and not leaving.
pub fn entrance_answered(
  entered entered: unit_state.State,
  number number: Int,
  in_use in_use: Bool,
) -> #(unit_state.State, List(Out)) {
  case entered.visit, player_life.state(life: entered.life), entered.departing {
    Some(visit), player_life.Alive, None if visit.number == number -> #(
      unit_state.State(
        ..entered,
        visit: Some(unit_state.Visit(..visit, open: True)),
      ),
      [show(unit_id: visit.unit_id, in_use:)],
    )
    Some(_), player_life.Alive, _ | Some(_), player_life.Dead, _ | None, _, _ -> #(
      entered,
      [],
    )
  }
}

/// The dialog is closed: by Enter, or by the client's 0x00D2.
pub fn dialog_closed(entered entered: unit_state.State) -> unit_state.State {
  unit_state.State(
    ..entered,
    visit: option.map(entered.visit, fn(visit) {
      unit_state.Visit(..visit, open: False)
    }),
  )
}

/// The entrance the player is shown as the unit `unit_id`.
fn shown_entrance(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  unit_id unit_id: Int,
) -> Result(Entrance, Nil) {
  dict.get(entered.shown, unit_id)
  |> result.try(entrance(tables:, unit_id:, shown: _))
}

/// The number of the visit whose dialog of the portal `unit_id` is open, `Error(Nil)` when
/// none of it is.
fn open_visit(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
) -> Result(Int, Nil) {
  case entered.visit {
    Some(unit_state.Visit(number:, unit_id: shown, open: True))
      if shown == unit_id
    -> Ok(number)
    Some(_) | None -> Error(Nil)
  }
}

/// 0x0153, the dialog's Reset: the character is asked to reset the copy, when the dialog of
/// that portal is open.
pub fn reset_chosen(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  choice choice: InstanceResetRequest,
) -> #(unit_state.State, List(Out)) {
  case
    open_visit(entered:, unit_id: choice.unit_id),
    shown_entrance(entered:, tables:, unit_id: choice.unit_id)
  {
    Ok(number), Ok(entrance) -> #(entered, [
      out.ToCharacter(message: character_message.ResetAsked(
        from: entered.address,
        visit: number,
        world_id: entrance.dungeon.world_id,
      )),
    ])
    _, _ -> #(entered, [
      out.Log(
        level: LogWarning,
        text: "0x0153 for unit "
          <> int.to_string(choice.unit_id)
          <> " is refused: no dialog of it is open",
      ),
    ])
  }
}

/// The answer to the reset of the visit `number`, told only while that visit's dialog is open.
pub fn reset_answered(
  entered entered: unit_state.State,
  number number: Int,
  world_id world_id: Int,
  done done: Bool,
) -> #(unit_state.State, List(Out)) {
  case entered.visit {
    Some(unit_state.Visit(number: open, open: True, ..)) if open == number -> #(
      entered,
      [reset_told(world_id:, done:)],
    )
    Some(_) | None -> #(entered, [])
  }
}

fn reset_told(world_id world_id: Int, done done: Bool) -> Out {
  out.Write(case done {
    True ->
      Frame(
        message_id: instance_reset_result.message_id,
        body: bit_stream.must(
          InstanceResetResult(world_id:, success: 1),
          instance_reset_result.encode,
        ),
      )
    False ->
      Frame(
        message_id: instance_reset_failed.message_id,
        body: bit_stream.must(
          InstanceResetFailed(unread_1: 0),
          instance_reset_failed.encode,
        ),
      )
  })
}

/// 0x0158, "You don't meet the requirements to enter".
fn restricted() -> Out {
  out.Write(Frame(
    message_id: instance_restricted_show.message_id,
    body: bit_stream.must(
      InstanceRestrictedShow(unread_1: 0),
      instance_restricted_show.encode,
    ),
  ))
}

/// The hide of the dialog for a player who leaves the map from inside a walked entrance, or
/// in a visit of a clicked one. The client closes the dialog by itself only for a type 1
/// portal (`opcode.0xd3`).
pub fn left(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
) -> List(Out) {
  let place = movement.place(state: entered.movement)
  let stands_inside =
    list.any(dict.to_list(entered.shown), fn(shown) {
      case entrance(tables:, unit_id: shown.0, shown: shown.1) {
        Ok(Entrance(asks: InCircle(circle:), place: centre, ..)) ->
          in_circle(circle:, centre:, place:, half_height:)
        Ok(Entrance(asks: Reached(..), ..) as entrance) ->
          visiting(entered:, entrance:)
        Error(Nil) -> False
      }
    })
  case stands_inside {
    True -> [hide()]
    False -> []
  }
}

fn show(unit_id unit_id: Int, in_use in_use: Bool) -> Out {
  out.Write(Frame(
    message_id: instance_settings_show.message_id,
    body: bit_stream.must(
      InstanceSettingsShow(
        unit_id:,
        allowed_difficulties: normal_only,
        flags: 0,
        existing_difficulty: case in_use {
          True -> in_use_instance
          False -> no_saved_instance
        },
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
    Ok(place) -> departures.begin(entered: dialog_closed(entered:), to: place)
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
  NotClicked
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
    NotClicked -> "no dialog of its click is open"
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
    shown_entrance(entered:, tables:, unit_id: choice.unit_id)
    |> result.replace_error(NoShownEntrance),
  )
  use <- bool.guard(
    !inside(
      entered:,
      tables:,
      entrance:,
      place: movement.place(state: entered.movement),
    ),
    Error(OutsideTheEntrance),
  )
  use <- bool.guard(
    case entrance.asks {
      Reached(..) ->
        result.is_error(open_visit(entered:, unit_id: entrance.unit_id))
      InCircle(..) -> False
    },
    Error(NotClicked),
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
