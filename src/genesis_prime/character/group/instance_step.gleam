//// The character's dungeons: the entrance, the reset, the group finder's requests, the sync to
//// the group and the move into a match.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, AskCopy, Log, ToLink, ToUnit,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsCarried, AsFrame}
import genesis_prime/character/chat/chat
import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/group/group_step
import genesis_prime/character/instance
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/character/travel_step
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/instance_asked.{type InstanceAsked}
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogInfo, LogWarning}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// What became of an ask about a dungeon's copy (`character_ask.InstanceMapReading`).
pub fn map_answered(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  reading reading: character_ask.InstanceMapReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadCopyUse(visit:, in_use:) -> #(state, [
      ToUnit(unit_message.EntranceAnswered(from: state.address, visit:, in_use:)),
    ])
    character_ask.ReadCopyReset(asker:, world_id:, rest:, kept:, done:) ->
      reset_answered(state:, asker:, world_id:, rest:, kept:, done:)
  }
}

/// A message of the feature `instance` (`instance.take`), forwarded by the unit: it is settled
/// first, for a move or an ask ends the step.
pub fn instance_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: InstanceAsked,
) -> #(State, List(Out)) {
  let settled = fn(frames) { ToLink(link_message.Settled(seq:, frames:)) }
  let decision =
    instance.take(
      tables: rules.tables,
      asked:,
      life: facts.life,
      stands: state.group.stands,
      group_id: group.held_id(group: state.group),
      leads: group.leads(group: state.group),
    )
  case decision {
    instance.Answers(frames:) -> #(state, [settled(frames)])
    instance.Refuses(why:) -> #(state, [
      Log(level: LogWarning, text: why <> " was refused"),
      settled([]),
    ])
    instance.Tells(group_id:, result:) -> #(state, [
      settled(operation_result(state:, group_id:, result:)),
    ])
    instance.RemovesNow -> {
      let #(state, outs) =
        group_step.group_decided(
          state:,
          decided: group.leave_asked(group: state.group),
        )
      #(state, [settled([]), ..outs])
    }
    instance.SyncsTo(copy:) -> {
      let #(state, outs) = synced_to(state:, rules:, facts:, copy:)
      #(state, [settled([]), ..outs])
    }
    instance.ResetsAll ->
      reset_next(
        state:,
        asker: character_ask.ByCommand(seq:),
        worlds: dungeon.worlds(rules.tables),
        kept: False,
      )
    instance.NotTheLeader -> #(state, [
      settled([
        chat.system_line_frame(
          text: "only the leader of your group can reset its instances",
        ),
      ]),
    ])
  }
}

/// A message of the feature `finder` (`finder.asked`), forwarded by the unit.
pub fn finder_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: FinderAsked,
) -> #(State, List(Out)) {
  let player =
    finder.Player(
      tables: rules.tables,
      level: state.loaded.level,
      class_id: state.loaded.class_id.value,
      dead: facts.life.dead,
      stands: state.group.stands,
    )
  let #(decided, effects) =
    group.finder_asked(
      group: state.group,
      connection: rules.connection,
      card: group_step.card_of(state:, rules:),
      player:,
      asked:,
    )
  // A frame written here answers the client's message, so it settles it.
  let #(_, answers, rest) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        group.Send(frame:) -> AsFrame(frame:)
        group.Log(..)
        | group.Shell(..)
        | group.Chats(..)
        | group.CopiesToUnit(..)
        | group.MovesOut
        | group.Enters(..) -> AsCarried(effect)
      }
    })
  let #(state, outs) =
    group_step.group_decided(state:, decided: #(decided, rest))
  #(state, [ToLink(link_message.Settled(seq:, frames: answers)), ..outs])
}

/// The dungeon's event of the map the player is in has ended, which finishes the finder
/// match that plays there.
pub fn dungeon_ended(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  group_step.group_decided(
    state:,
    decided: group.dungeon_ended(
      group: state.group,
      connection: rules.connection,
      card: group_step.card_of(state:, rules:),
    ),
  )
}

/// 0x443 about the player itself, none before it entered the world.
fn operation_result(
  state state: State,
  group_id group_id: Int,
  result result: GroupActionResult,
) -> List(Frame) {
  case group.me(group: state.group) {
    None -> []
    Some(member) -> [group.operation_result(group_id:, member:, result:)]
  }
}

/// Sync to Group: the move to the start of the dungeon in the group's copy, which the join
/// starts when it is not running.
fn synced_to(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  copy copy: MapId,
) -> #(State, List(Out)) {
  let start = {
    use built <- result.try(dungeon.by_world(
      tables: rules.tables,
      world_id: copy.world_id,
    ))
    dungeon.start(tables: rules.tables, dungeon: built)
  }
  case state.paused, state.leaving, start {
    False, None, Ok(place) -> {
      let state = way_back_held(state:, rules:, facts:, copy:)
      let stand = residence_map.stand(tables: rules.tables, map: copy)
      let #(state, departed) =
        group_step.group_decided(
          state:,
          decided: group.syncs(group: state.group, copy:, stand:),
        )
      let #(state, moved) =
        travel_step.map_change_taken(
          state:,
          place:,
          health: Some(facts.life.saved_health),
          told: None,
          kind: character_message.Ordered,
        )
      #(state, list.append(departed, moved))
    }
    _, _, _ -> #(state, [
      Log(
        level: LogInfo,
        text: "a sync to the group of a player that is moving",
      ),
    ])
  }
}

/// The player walked into the entrance of the dungeon `world_id`, or clicked its transport: whether its owner's copy is
/// in use is asked, for the dialog of the visit. The answer goes to the unit, which alone
/// knows whether the visit goes on: the character takes no message while its ask is out, so its
/// unit, its group and a leave are then as they are now.
pub fn entrance_asked(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  from from: UnitAddress,
  visit visit: Int,
  world_id world_id: Int,
  return_location_id return_location_id: Option(Int),
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(from != state.unit, fn() {
    character_step.dropped(state:, what: "an entrance's question")
  })
  // A clicked transport's place is kept, to return the player to it. A dialog closed without
  // entering leaves it, and the next click or recall replaces it. An entrance walked into names
  // no row, and the load refuses a dungeon whose return row is missing (dungeon_rows.select).
  let kept =
    return_location_id
    |> option.to_result(Nil)
    |> result.try(start_place.place_of_row(tables: rules.tables, location_id: _))
  let state = case kept {
    Ok(place) ->
      State(
        ..state,
        saves: character.Saves(..state.saves, return_place: Some(place)),
      )
    Error(Nil) -> state
  }
  let kind = character_ask.Visiting(visit:)
  #(State(..state, asking: Some(kind)), [
    AskCopy(
      map: own_copy(state:, world_id:),
      message: map_message.InUse(saved_at_unix_ms: None),
      kind:,
    ),
  ])
}

/// The copy of the dungeon `world_id` that the player, or its group, would enter.
fn own_copy(state state: State, world_id world_id: Int) -> MapId {
  MapId(
    world_id:,
    instance: residence_map.copy_instance(
      character_id: state.character_id,
      group_id: group.held_id(group: state.group),
    ),
  )
}

/// The Reset button of the entrance's dialog: only the group's leader, or a player alone,
/// resets the copy.
pub fn reset_asked(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  from from: UnitAddress,
  visit visit: Int,
  world_id world_id: Int,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(from != state.unit, fn() {
    character_step.dropped(state:, what: "a reset")
  })
  let asker = character_ask.ByDialog(visit:)
  case group.leads(group: state.group) {
    True -> reset_next(state:, asker:, worlds: [world_id], kept: False)
    False -> #(state, [
      ToUnit(unit_message.ResetAnswered(
        from: state.address,
        visit:,
        world_id:,
        done: False,
      )),
    ])
  }
}

/// The first of the dungeons `worlds` is asked to reset the player's copy. With none left the
/// command is answered by one line, which says whether any copy was `kept`.
fn reset_next(
  state state: State,
  asker asker: character_ask.ResetAsker,
  worlds worlds: List(Int),
  kept kept: Bool,
) -> #(State, List(Out)) {
  case worlds, asker {
    [world_id, ..rest], _ -> {
      let kind = character_ask.Resetting(asker:, world_id:, rest:, kept:)
      #(State(..state, asking: Some(kind)), [
        AskCopy(
          map: own_copy(state:, world_id:),
          message: map_message.ResetCopy(unless_made_since_unix_ms: reset_since(
            asker,
          )),
          kind:,
        ),
      ])
    }
    [], character_ask.ByCommand(seq:) -> {
      let text = case kept {
        True -> "not every instance was reset"
        False -> "your instances were reset"
      }
      #(state, [
        ToLink(
          link_message.Settled(seq:, frames: [chat.system_line_frame(text:)]),
        ),
      ])
    }
    [], character_ask.ByDialog(..) | [], character_ask.ByMatch(..) -> #(
      state,
      [],
    )
  }
}

/// What a reset asked by `asker` leaves alone: a match's, a copy made new since its start.
fn reset_since(asker: character_ask.ResetAsker) -> Option(Int) {
  case asker {
    character_ask.ByMatch(started_unix_ms:, ..) -> Some(started_unix_ms)
    character_ask.ByDialog(..) | character_ask.ByCommand(..) -> None
  }
}

/// The copy's answer to a reset: the dialog that asked is told of it, and the command goes on to
/// the next dungeon.
pub fn reset_answered(
  state state: State,
  asker asker: character_ask.ResetAsker,
  world_id world_id: Int,
  rest rest: List(Int),
  kept kept: Bool,
  done done: Bool,
) -> #(State, List(Out)) {
  case asker {
    character_ask.ByCommand(..) ->
      reset_next(state:, asker:, worlds: rest, kept: kept || !done)
    // A copy that would not reset is entered as it is.
    character_ask.ByMatch(copy:, ..) ->
      character_step.fired(state:, trigger: character_message.MatchMove(copy:))
    character_ask.ByDialog(visit:) -> #(state, [
      ToUnit(unit_message.ResetAnswered(
        from: state.address,
        visit:,
        world_id:,
        done:,
      )),
    ])
  }
}

/// The unit's facts for a move into a match's copy came. When the move is still owed, the copy
/// is asked to reset first if it is to be, and the move is decided once it answered; then a
/// living player goes there as Sync to Group takes one to its group's copy, and the move is
/// owed no longer.
pub fn match_moved(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  facts facts: unit_facts.Facts,
  copy copy: MapId,
) -> #(State, List(Out)) {
  case character_step.between_maps(state), group.owed_move(state.group, copy:) {
    True, _ | False, None -> #(state, [])
    False, Some(finder.ResetFirst(started_unix_ms:)) ->
      reset_next(
        state: group_step.match_move_owed(
          state:,
          copy:,
          owed: Some(finder.AsItIs),
        ),
        asker: character_ask.ByMatch(copy:, started_unix_ms:),
        worlds: [copy.world_id],
        kept: False,
      )
    False, Some(finder.AsItIs) -> {
      let state = group_step.match_move_owed(state:, copy:, owed: None)
      case facts.life.dead || state.group.stands == Some(copy) {
        True -> #(state, [])
        False -> synced_to(state:, rules:, facts:, copy:)
      }
    }
  }
}

/// This project's own choice, which no client row names: a player moved into `copy` from the
/// open world comes out where it stood, one moved on from its match's copy where it stood
/// before that, and one from any other dungeon or a plot at the entrance.
fn way_back_held(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  copy copy: MapId,
) -> State {
  let world_id = start_place.world_id(facts.place)
  let way_back = case
    dungeon.is_dungeon(tables: rules.tables, world_id:)
    || residence_map.on_a_plot(place: facts.place)
  {
    True ->
      option.to_result(state.group.stands, Nil)
      |> result.try(fn(map) { group.way_back_from(group: state.group, map:) })
      |> result.map(fn(back) { group.WayBack(..back, copy:) })
      |> option.from_result
    False -> Some(group.WayBack(copy:, place: facts.place))
  }
  State(..state, group: group.State(..state.group, way_back:))
}
