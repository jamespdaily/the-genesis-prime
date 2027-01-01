//// The unit's taker: the one function that decides every input of the unit, by what it is, the
//// stage the unit is in and who sent it. The host carries the outs it returns; it decides
//// nothing.
////
//// ```
//// Input ─▶ take(state, rules, now) ─▶ #(state, List(Out))
////            │ Ended: a client message, a send and a timer are dropped
////            │ Entering: what the leaf writes is held for `begin` (`entry.holding`)
////            │ a character's message: its `from` is the attached character, or it is dropped
////            ▼
////          the leaf of its kind (movement, casting, copy, report, leave, entry, unit_sent, unit_timer)
//// ```
////
//// - **A client message of the unit** (`Intended`) is the leaf of its intent; a camp's
////   finish tells the character to save the place with the camp to follow (`camp.take`).
//// - **A character's message** is taken only from the character the unit is attached to
////   (`unit/state` `character`); `Begin` checks it itself (`unit/entry` `begin`).
//// - **A `Begin` writes the burst and starts the standing spells in one step** (`begun`): the
////   spells follow the burst, before any frame of the character's.
//// - **A `Place` stops the current cast and places the unit in one step** (`placed`), as a
////   development command's `!go` in the player's world does (0x83c, then the placement's frames).
//// - **A report is answered in every stage**, an `Ended` unit's too: the camp's pull sends the
////   leave and then the pull of the report, and saves the report it gets.
//// - **`Left`, `MapEnded`, `MapLost` and `CharacterEnded` end the unit**: `Left` tells the
////   character `UnitEnded`, `MapEnded` gives the last report, `MapLost` gives the last report
////   and the counters the next stay goes on from, `CharacterEnded` gives nothing.
//// - **A copy the unit cannot take** ends the connection with the client told reason 8
////   (`Out.End` with a notice); the character keeps the state the copy's step made, and the
////   place and health saved are the unit's last report.
//// - **A copy of the attached character that is not above the held revision** is a panic, as
////   the senders never make one (`connection/copy` `applied`); another character's is dropped
////   before its revision is read.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/client_request
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogDebug}
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/path_target
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/copy
import genesis_prime/unit/entry
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_life
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/dash_step
import genesis_prime/unit/movement/departures as connection_departures
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/movement/pad
import genesis_prime/unit/movement/portal
import genesis_prime/unit/movement/step_on
import genesis_prime/unit/movement/touch
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/camp
import genesis_prime/unit/player/copy as connection_copy
import genesis_prime/unit/player/duel
import genesis_prime/unit/player/forward
import genesis_prime/unit/player/innate_choice
import genesis_prime/unit/player/leave as connection_leave
import genesis_prime/unit/player/objective as unit_objective
import genesis_prime/unit/player/report as connection_report
import genesis_prime/unit/player/weapons
import genesis_prime/unit/sight/held_target
import genesis_prime/unit/sight/unit_sent
import genesis_prime/unit/sight/visibility_check
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/level_up_step
import genesis_prime/unit/spell/sprint_step
import genesis_prime/unit/stage.{Ended, Entered, Entering, Stopped}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/drive
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import genesis_prime/unit/unit_timer
import gleam/bool
import gleam/list
import gleam/option.{None, Some}

/// The unit after `input`, and what it does, in order. An `End` of a leaf ends the walk: what it
/// made before it stands, then the unit stops with `UnitFailed` as its last message (or, before it
/// has begun, with the error logged and no message: the host takes the unit's loss).
pub fn take(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  input input: unit_input.Input,
) -> #(unit_state.State, List(Out)) {
  let #(next, outs) = decided(state:, unit_settings:, now:, input:)
  failed(after: next, outs:)
}

/// What the unit does after each input it has taken and has not stopped on, in this order: the
/// casts whose persistence stopped holding end (`casting.persisted`), the sprint rule is told of
/// a combat cast that ended with them (`sprint_step.settled`), each creature is told what the
/// casts now hold on it (`casting.creatures_settled`, with the cast state it compared kept),
/// the sight is rechecked (`visibility_check.checked`), and the values a group is due go to the
/// character (`report.to_group`). The host's `input_settled` runs the same
/// leaves until the unit is a process; its own function and the unit's own are one.
pub fn settled(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let #(persisted, persisted_outs) =
    connection_casting.persisted(entered: state, unit_settings:, now:)
  let #(sprinted, sprint_outs) =
    sprint_step.settled(entered: persisted, unit_settings:, now:)
  let #(driven, bot_outs) =
    drive.settled(entered: sprinted, unit_settings:, now:)
  let #(compared, told) = connection_casting.creatures_settled(entered: driven)
  let #(checked, sight) =
    visibility_check.checked(
      entered: unit_state.State(..driven, cast: compared),
      unit_settings:,
    )
  let #(reported, grouped) = connection_report.to_group(entered: checked, now:)
  #(
    reported,
    list.flatten([persisted_outs, sprint_outs, bot_outs, told, sight, grouped]),
  )
}

/// What the unit does with `input`, before an `End` is turned into its last message.
fn decided(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  input input: unit_input.Input,
) -> #(unit_state.State, List(Out)) {
  case input {
    unit_input.FromLink(message: unit_message.Client(seq:, intent:)) ->
      while_alive(state:, then: fn() {
        forward.forwarded(
          entered: state,
          tables: unit_settings.tables,
          now:,
          seq:,
          intent:,
        )
      })
    unit_input.Intended(intent:) ->
      while_alive(state:, then: fn() {
        intended(state:, unit_settings:, now:, intent:)
      })
    unit_input.FromCharacter(message:) ->
      from_character(state:, unit_settings:, now:, message:)
    unit_input.Sent(address:, sent:) ->
      while_alive(state:, then: fn() {
        unit_sent.taken(entered: state, unit_settings:, now:, address:, sent:)
      })
    unit_input.TimerFired(timer:) ->
      while_alive(state:, then: fn() {
        unit_timer.fired(entered: state, unit_settings:, now:, timer:)
      })
    unit_input.MapEnded -> finishing(state:, unit_settings:, now:, end: MapEnd)
    unit_input.MapLost -> finishing(state:, unit_settings:, now:, end: MapLoss)
    unit_input.CharacterEnded ->
      finishing(state:, unit_settings:, now:, end: CharacterEnd)
    unit_input.Left -> finishing(state:, unit_settings:, now:, end: LeftByMap)
  }
}

/// Why a unit that has begun finishes, which decides its last message.
type End {
  /// The map took the unit out after the character's leave.
  LeftByMap
  /// The map's run ended, or the world's restart stopped the unit.
  MapEnd
  /// The map's run crashed: its DOWN reason was no stop a supervisor asks for.
  MapLoss
  /// The character's connection ended.
  CharacterEnd
}

/// A unit that ends (`Left`, `MapEnded`, `MapLost`, `CharacterEnded`) gives up its stay once and sends its
/// last message, with the final report taken after the cleanup, and stops. Whichever of the leave
/// and the end comes first runs the cleanup: a unit already left only reports. A unit that has
/// not begun ends silent: the client was given nothing and the character's entry report stands.
/// A unit already stopped drops the input.
fn finishing(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  end end: End,
) -> #(unit_state.State, List(Out)) {
  case state.stage {
    Stopped -> dropped(state:)
    Entering(..) -> #(entry.stopped(state:), [])
    // A unit that has left only reports: its end after the leave is its end whatever ended it.
    Ended -> last_message(state:, before: [], end: LeftByMap)
    Entered -> {
      let #(left, cleanup) =
        connection_leave.left(entered: state, unit_settings:, now:)
      last_message(state: left, before: cleanup, end:)
    }
  }
}

/// The unit's last message after `before`: the final report taken now and the counters the next
/// stay goes on from, and the unit stopped.
fn last_message(
  state state: unit_state.State,
  before before: List(Out),
  end end: End,
) -> #(unit_state.State, List(Out)) {
  let #(reported, report) = unit_state.reported(entered: state)
  let message = case end {
    MapEnd -> character_message.MapEnded(from: reported.address, report:)
    MapLoss ->
      character_message.MapLost(
        from: reported.address,
        carried: unit_state.carried(entered: reported),
        report:,
      )
    LeftByMap | CharacterEnd ->
      character_message.UnitEnded(
        from: reported.address,
        carried: unit_state.carried(entered: reported),
        report: Some(report),
      )
  }
  #(
    entry.stopped(state: reported),
    list.append(before, [out.ToCharacter(message:)]),
  )
}

/// An input for a unit that has stopped: dropped with a debug line.
fn dropped(state state: unit_state.State) -> #(unit_state.State, List(Out)) {
  #(state, [
    out.Log(
      level: LogDebug,
      text: "an input for a unit that has stopped is dropped",
    ),
  ])
}

/// What the unit made, with an `End` of a leaf turned into the unit's last message: what came
/// before the `End` stands and the unit stops. A unit that has not begun logs the error instead
/// and sends no message.
pub fn failed(
  after after: unit_state.State,
  outs outs: List(Out),
) -> #(unit_state.State, List(Out)) {
  case list.split_while(outs, fn(each) { !is_end(out: each) }) {
    #(_, []) -> #(after, outs)
    #(before, [out.End(text:, notice:), ..]) ->
      case after.stage {
        Entering(..) -> #(
          entry.stopped(state: after),
          list.append(before, [out.Log(level: step.LogError, text:)]),
        )
        Entered | Ended | Stopped -> {
          let #(reported, report) = unit_state.reported(entered: after)
          #(
            entry.stopped(state: reported),
            list.append(before, [
              out.ToCharacter(message: character_message.UnitFailed(
                from: after.address,
                text:,
                notice:,
                report:,
              )),
            ]),
          )
        }
      }
    #(_, [_, ..]) -> #(after, outs)
  }
}

fn is_end(out out: Out) -> Bool {
  case out {
    out.End(..) -> True
    out.Write(..)
    | out.TellMap(..)
    | out.TellMove(..)
    | out.StartTimer(..)
    | out.CancelTimer(..)
    | out.Log(..)
    | out.ToCharacter(..) -> False
  }
}

/// What the unit does with a message of the character: dropped when it is not from the attached
/// character, else the leaf of its kind.
fn from_character(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  message message: unit_message.CharacterMessage,
) -> #(unit_state.State, List(Out)) {
  case message {
    unit_message.Copy(from:, revision:, change:, before:) ->
      attached(state:, from:, then: fn() {
        holding(taken: copied(
          state:,
          unit_settings:,
          now:,
          revision:,
          change:,
          before:,
        ))
      })
    unit_message.ReportNow(from:, request:) ->
      attached(state:, from:, then: fn() {
        case state.stage {
          Stopped -> #(state, [])
          Entering(..) | Entered | Ended ->
            connection_report.pulled(entered: state, request:)
        }
      })
    unit_message.TellMap(from:, told:) ->
      attached(state:, from:, then: fn() {
        #(state, [unit_tell.to_the_map(told: map_message.FromCharacter(told:))])
      })
    unit_message.Leave(from:) ->
      attached(state:, from:, then: fn() {
        case state.stage {
          Entering(..) | Entered ->
            ending(
              state:,
              taken: connection_leave.left(entered: state, unit_settings:, now:),
            )
          Ended | Stopped -> dropped(state:)
        }
      })
    unit_message.Begin(from:, block:, quests:) ->
      begun(state:, unit_settings:, now:, from:, block:, quests:)
    unit_message.Place(from:, place:) ->
      attached(state:, from:, then: fn() {
        while_alive(state:, then: fn() {
          placed(state:, unit_settings:, now:, place:)
        })
      })
    unit_message.Probe(from:, probe:) ->
      attached(state:, from:, then: fn() {
        case state.stage {
          Stopped -> #(state, [])
          Entering(..) | Entered | Ended -> #(state, [
            out.ToCharacter(message: character_message.Faced(
              from: state.address,
              probe:,
              facts: unit_state.facts_of(entered: state, now:),
            )),
          ])
        }
      })
    unit_message.EntranceAnswered(from:, visit:, in_use:) ->
      attached(state:, from:, then: fn() {
        while_alive(state:, then: fn() {
          portal.entrance_answered(entered: state, number: visit, in_use:)
        })
      })
    unit_message.ResetAnswered(from:, visit:, world_id:, done:) ->
      attached(state:, from:, then: fn() {
        while_alive(state:, then: fn() {
          portal.reset_answered(entered: state, number: visit, world_id:, done:)
        })
      })
    unit_message.MovedOut(from:) ->
      attached(state:, from:, then: fn() {
        while_alive(state:, then: fn() {
          connection_life.moved_out(entered: state, unit_settings:, now:)
        })
      })
    unit_message.BindHeld(from:) ->
      attached(state:, from:, then: fn() {
        while_alive(state:, then: fn() {
          #(unit_state.State(..state, bind_held: True), [])
        })
      })
    unit_message.DepartureHeld(from:, move:) ->
      attached(state:, from:, then: fn() {
        while_alive(state:, then: fn() {
          #(unit_state.State(..state, held_move: Some(move)), [
            out.StartTimer(
              timer: departures.timer,
              after_ms: connection_departures.retry_ms,
            ),
          ])
        })
      })
  }
}

/// The burst a `Begin` writes, and for a unit that began, the standing spells (the innate's
/// passive and the worn items' equip spells, which the client never casts) started in the same
/// step, after the burst and before any frame of the character's (`entry` `begin_with`).
fn begun(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  from from: CharacterAddress,
  block block: List(Frame),
  quests quests: copy.Quests,
) -> #(unit_state.State, List(Out)) {
  let #(unit, burst) =
    entry.begin_with(state:, from:, block:, quests:, unit_settings:, now:)
  case state.stage, unit.stage {
    Entering(..), Entered -> {
      let #(unit, standing) =
        connection_casting.standing_changed(entered: unit, unit_settings:, now:)
      let #(unit, rentals) =
        connection_casting.rentals_lent(entered: unit, unit_settings:, now:)
      let #(unit, sprinting) = arrived(entered: unit, unit_settings:, now:)
      let #(unit, charges) =
        connection_casting.charges_told(entered: unit, unit_settings:, now:)
      #(unit, list.flatten([burst, standing, rentals, sprinting, charges]))
    }
    Entering(..), Entering(..)
    | Entering(..), Ended
    | Entering(..), Stopped
    | Entered, _
    | Ended, _
    | Stopped, _
    -> #(unit, burst)
  }
}

/// The player entered the world: a living player is out of combat, and its sprint rule starts
/// (genesis_prime/shared/spell/sprint). A player that enters dead has no sprint.
fn arrived(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case player_life.state(life: entered.life) {
    player_life.Alive ->
      sprint_step.took(
        entered:,
        unit_settings:,
        now:,
        input: sprint_rule.Arrived(in_combat: False),
      )
    player_life.Dead -> #(entered, [])
  }
}

/// The player placed at `place` by a development command's `!go`, a pad or a house door: the
/// current cast stopped as the client's 0x83c stops it, then the placement's frames and tells.
fn placed(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  place place: Place,
) -> #(unit_state.State, List(Out)) {
  let #(stopped, stop) =
    connection_casting.stopped_by_placement(
      entered: state,
      unit_settings:,
      now:,
    )
  let #(unit, moved) =
    connection_casting.server_moved(
      entered: stopped,
      unit_settings:,
      now:,
      place:,
    )
  #(unit, list.append(stop, moved))
}

/// Whether a use of a unit counts now: for an open objective of the quest log, or for a path
/// mission of the character's path (`path_target.offers`).
fn use_targets_of(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
) -> fn(target_group.Unit, Int, objective_event.SpawnedUnit) -> Bool {
  let quests = unit_settings.use_targets(state.copies.quests.view)
  fn(unit, index, spawned) {
    quests(unit, index, spawned)
    || path_target.offers(
      tables: unit_settings.tables,
      path: state.copies.path,
      unit:,
    )
  }
}

/// What the unit does with a message of the client's it decides itself.
fn intended(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  intent intent: intent_unit.Intent,
) -> #(unit_state.State, List(Out)) {
  case intent {
    intent_unit.Moving(movement: asked) -> {
      // The procs follow the movement's outs. A movement's `Moved`, `ZoneChanged` or
      // `TerrainReady` makes no character step that asks: none makes a `RunCommand` (only
      // `chat.take` does) and no objective rule asks on them.
      let #(moved, outs, chosen) =
        movement_step.take(
          entered: state,
          unit_settings:,
          now:,
          movement: asked,
        )
      let #(raised, procs) =
        connection_casting.moved(
          entered: moved,
          unit_settings:,
          now:,
          from: state.movement,
        )
      let #(sprinting, sprint_outs) = case chosen {
        Some(setting) ->
          sprint_step.took(
            entered: raised,
            unit_settings:,
            now:,
            input: sprint_rule.SettingChosen(setting:),
          )
        None -> #(raised, [])
      }
      let #(stepped, pad_outs) = case
        pad.walked(
          entered: sprinting,
          pads: unit_settings.cave_pads,
          from: state.movement,
          to: moved.movement,
        )
      {
        Some(pad.WithinTheMap(place:)) ->
          placed(state: sprinting, unit_settings:, now:, place:)
        Some(pad.ToAnotherMap(place:)) ->
          connection_departures.begin(entered: sprinting, to: place)
        Some(pad.Thrown(unit_id:, place:, throw:)) ->
          step_on.begin(
            entered: sprinting,
            unit_settings:,
            now:,
            unit_id:,
            place:,
            throw:,
          )
        None -> #(sprinting, [])
      }
      // The goals the move passed into, told ahead of a pad's outs: a pad that takes the
      // player to another map ends what the character reads from this unit.
      let touch_outs =
        touch.crossed(
          entered: sprinting,
          tables: unit_settings.tables,
          goals: unit_settings.touch_goals,
          from: movement.place(state: state.movement),
          to: movement.place(state: moved.movement),
          now_ms: now.monotonic_ms,
        )
        |> list.flat_map(fn(event) {
          unit_objective.counted(entered: stepped, unit_settings:, now:, event:).1
        })
      #(stepped, list.flatten([outs, procs, sprint_outs, touch_outs, pad_outs]))
    }
    intent_unit.Camping(camp:) -> camped(state:, unit_settings:, asked: camp)
    intent_unit.Casting(cast:) ->
      connection_casting.cast_message(
        entered: state,
        unit_settings:,
        now:,
        asked: cast,
      )
    intent_unit.Activating(press:) ->
      connection_casting.activate_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.Binding(press:) ->
      connection_casting.bind_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.Recalling(press:) ->
      connection_casting.recall_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.RapidTransporting(press:) ->
      connection_casting.rapid_transport_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.Crafting(press:) ->
      connection_casting.craft_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.ShortcutPressed(press:) ->
      connection_casting.shortcut_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.BarShortcutPressed(press:) ->
      connection_casting.bar_shortcut_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.PetAsked(request:) ->
      connection_casting.pet_asked(
        entered: state,
        unit_settings:,
        now:,
        base: Spell4BaseId(request.spell4_base_id),
      )
    intent_unit.RideLeaveAsked ->
      connection_casting.ride_stepped(
        entered: state,
        unit_settings:,
        now:,
        input: ride.LeaveAsked,
      )
    intent_unit.Asked(request:) ->
      asked(entered: state, unit_settings:, now:, request:)
    intent_unit.UnitActivated(activation:) ->
      connection_casting.activate_unit_message(
        entered: state,
        unit_settings:,
        now:,
        activation:,
        use_targets: use_targets_of(state:, unit_settings:),
      )
    intent_unit.TargetChosen(chosen:) ->
      case
        held_target.chosen(
          held: state.held_target,
          tables: unit_settings.tables,
          picture: state.shown,
          own_units: held_target.own_units(
            unit_id: state.unit_id,
            life: state.life,
          ),
          unit_id: chosen.unit_id,
        )
      {
        Ok(held) -> #(unit_state.State(..state, held_target: held), [])
        Error(refusal) -> #(state, [
          out.End(text: held_target.describe(refusal:), notice: None),
        ])
      }
    intent_unit.ItemUsed(request:) ->
      connection_casting.item_use_message(
        entered: state,
        unit_settings:,
        now:,
        press: request,
      )
    intent_unit.ResurrectionChosen(choice:) ->
      connection_life.life_message(
        entered: state,
        unit_settings:,
        now:,
        chosen: choice,
      )
    intent_unit.LevelReplayed(asked:) ->
      level_up_step.take_message(entered: state, unit_settings:, now:, asked:)
    intent_unit.InnateChosen(chosen:) ->
      case innate_choice.take(innate: state.loadout.innate, chosen:) {
        Ok(effects) -> #(
          state,
          list.map(effects, fn(effect) {
            let innate_choice.Log(level:, text:) = effect
            out.Log(level:, text:)
          }),
        )
        Error(refusal) -> #(state, [
          out.End(text: innate_choice.describe(refusal:), notice: None),
        ])
      }
    intent_unit.Dashing(kind:, direction:) ->
      dash_step.take_message(entered: state, unit_settings:, kind:, direction:)
    intent_unit.Sprinting(sprint:) ->
      sprint_step.took(
        entered: state,
        unit_settings:,
        now:,
        input: sprint_rule.KeyChanged(start: sprint.start == 1),
      )
    intent_unit.ToggledWeapons(toggle:) -> weapons.took(entered: state, toggle:)
    intent_unit.PortalChosen(choice:) ->
      portal.answered(entered: state, tables: unit_settings.tables, choice:)
    intent_unit.PortalDialogClosed -> #(
      portal.dialog_closed(entered: state),
      [],
    )
    intent_unit.PortalReset(choice:) ->
      portal.reset_chosen(entered: state, tables: unit_settings.tables, choice:)
    intent_unit.CircuitFinishing(press:) ->
      connection_casting.circuit_finish_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
    intent_unit.GridFinishing(press:) ->
      connection_casting.grid_finish_message(
        entered: state,
        unit_settings:,
        now:,
        press:,
      )
  }
}

/// A message of a feature of the unit, handed to its feature.
fn asked(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  request request: client_request.ForUnit,
) -> #(unit_state.State, List(Out)) {
  case request {
    client_request.Duel(asked:) -> duel.asked(entered:, now:, asked:)
    client_request.PetBar(asked:) ->
      drive.asked(entered:, unit_settings:, now:, asked:)
  }
}

/// What a camp message does: the camp is kept, a request is answered with the setting's
/// countdown, a finish tells the character to save the place and take the camp on to the map's
/// leave (it writes no frame), and a finish with no camp ends the connection.
fn camped(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  asked asked: intent_unit.Camp,
) -> #(unit_state.State, List(Out)) {
  case
    camp.take(
      camp: state.camp,
      asked:,
      countdown_ms: unit_settings.camp_countdown_ms,
    )
  {
    Ok(#(running, effects)) -> #(
      unit_state.State(..state, camp: running),
      list.map(effects, fn(effect) {
        case effect {
          camp.Write(frame:) -> out.Write(frame:)
          camp.LeaveWorld ->
            out.ToCharacter(message: character_message.Save(
              then: after_save.Camped,
            ))
        }
      }),
    )
    Error(refusal) -> #(state, [
      out.End(text: camp.describe(refusal), notice: None),
    ])
  }
}

/// The copy of the character's value: applied above the revision held, then the procs the
/// change raised, then the standing spells it changes, then the charges held when the tiers
/// held changed, then the answer to the character; a copy
/// the unit cannot take ends the connection with reason 8.
fn copied(
  state state: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  revision revision: Int,
  change change: copy.Change,
  before before: List(Frame),
) -> #(unit_state.State, List(Out)) {
  case
    connection_copy.applied(
      entered: state,
      unit_settings:,
      now:,
      revision:,
      change:,
      before:,
    )
  {
    Error(error) -> #(state, [
      out.End(text: gear.describe(error:), notice: Some(LostUserServer)),
    ])
    Ok(done) -> {
      // A worn item that cut the Focus pool clamped the Focus, a fall the held procs fire for
      // before the standing spells follow the new gear.
      let #(fell, fired) =
        connection_casting.raised(entered: done.state, unit_settings:, now:)
      let #(unit, standing) = case done.standing {
        True ->
          connection_casting.standing_changed(
            entered: fell,
            unit_settings:,
            now:,
          )
        False -> #(fell, [])
      }
      // The client's count of an ability stays across a tier change, and its row can have a
      // different most, so a change of the held tiers tells the numbers held.
      let #(unit, charges) = case
        state.copies.bars.held_tiers == done.state.copies.bars.held_tiers
      {
        True -> #(unit, [])
        False ->
          connection_casting.charges_told(entered: unit, unit_settings:, now:)
      }
      // A bot whose button the active set no longer holds ends.
      let #(unit, unsummoned) = case
        state.copies.bars.bar == done.state.copies.bars.bar
      {
        True -> #(unit, [])
        False ->
          connection_casting.action_set_changed(
            entered: unit,
            unit_settings:,
            now:,
          )
      }
      #(
        unit,
        list.flatten([
          done.outs,
          fired,
          standing,
          charges,
          unsummoned,
          [
            out.ToCharacter(message: character_message.Applied(
              from: state.address,
              kind: copy.kind_of(change:),
              revision:,
            )),
          ],
        ]),
      )
    }
  }
}

/// What the unit does with `then` while it is not ended: a client message, a send and a timer of
/// an ended unit are dropped. The connection holds an `Ended` unit while a camp's save waits to
/// be asked again, so a send or a timer can reach it then. Otherwise none does: the camp's
/// `Leave` is followed in its step by the save and the map's leave ask, the map change sends the
/// leave and asks in its step, `MapEnded` is followed by the save and the end of the connection,
/// and a camp's save that meets the stop ends it. An `Entering` unit's `entry.holding` changes
/// nothing, for `Begin` is the first input of the step that starts the unit.
fn while_alive(
  state state: unit_state.State,
  then then: fn() -> #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  case state.stage {
    Ended | Stopped -> #(state, [
      out.Log(
        level: LogDebug,
        text: "an input for a unit that has ended is dropped",
      ),
    ])
    Entering(..) | Entered -> holding(taken: then())
  }
}

/// What the unit does with `then` when `from` is the character it is attached to; a message of
/// any other character is dropped.
fn attached(
  state state: unit_state.State,
  from from: CharacterAddress,
  then then: fn() -> #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  use <- bool.lazy_guard(when: from == state.character, return: then)
  #(state, [
    out.Log(
      level: LogDebug,
      text: "a message from a character the unit is not attached to is dropped",
    ),
  ])
}

/// What a leaf of the unit made while the unit is `Entering`: its writes wait for the burst.
fn holding(
  taken taken: #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  entry.holding(state: taken.0, outs: taken.1)
}

/// What a leaf made, and the unit ended: the writes it held are dropped with it.
fn ending(
  state _state: unit_state.State,
  taken taken: #(unit_state.State, List(Out)),
) -> #(unit_state.State, List(Out)) {
  let #(held, outs) = holding(taken:)
  #(entry.ended(state: held), outs)
}
