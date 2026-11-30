//// What the game connection's features decide, carried out by its rule
//// (genesis_prime/game/connection): character select's, the camp's and world
//// entry's effects as the rule's own decisions, the leave of a stay in the
//// world and the save timer.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/camp
import genesis_prime/game/character_ask.{Camped, Playing}
import genesis_prime/game/chat
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/chat as connection_chat
import genesis_prime/game/connection/life_effect as connection_life_effect
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/connection/unit_host
import genesis_prime/game/deadline_timer
import genesis_prime/game/movement
import genesis_prime/game/player_life
import genesis_prime/game/world_entry
import genesis_prime/link/exchange.{type Request, AskMap, AskStore, Continue}
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type TimerId, LogWarning,
  OwnEffect, StartTimer, Watch,
}
import genesis_prime/store
import genesis_prime/world_map/map_id.{type MapId}
import gleam/list
import gleam/option.{None, Some}

/// What a feature of the rule decided that the rule carries out, in order.
pub type Decided {
  /// Send the client a message, in the game wrapper under the cipher the
  /// connection holds.
  ToClient(frame: Frame)
  /// Log a warning.
  Warning(text: String)
  /// Make the connection's next ask, which ends the step.
  Asks(request: Request)
  /// Watch the run of the map that holds the player (`map_watch`).
  WatchesMap(map: MapId, incarnation: Int)
  /// Start the timer that saves the player's place (`save_timer`).
  StartsSaveTimer
  /// Start or cancel a deadline timer: `quest_deadline_timer` fires when the earliest
  /// running quest's time runs out, `item_expiry_timer` when the earliest held timed item
  /// runs out.
  MovesDeadlineTimer(timer: TimerId, move: deadline_timer.DeadlineTimer)
  /// Save the player's place and the quest log, which ends the step; the player goes
  /// on playing once the store answers.
  SavesPlace
  /// What the life of the player the connection holds decided
  /// (genesis_prime/game/player_life), carried out as a fight's are
  /// (genesis_prime/game/connection/life_effect).
  Lives(effects: List(player_life.Effect))
  /// Start the player's standing spells that do not stand and end those no longer wanted
  /// (genesis_prime/game/connection/casting `standing_changed`).
  StartsStanding
  /// What the chat decided: writes, tells, watches and group joins.
  Chats(effects: List(chat.Effect))
  /// The player leaves the world for character select: the save timer is
  /// cancelled and the place saved, the map's run is asked to take the player
  /// out, and 0x0594 is written (the camp's finish).
  LeavesWorld
}

pub fn from_camp(effect: camp.Effect) -> Decided {
  case effect {
    camp.Write(frame:) -> ToClient(frame:)
    camp.LeaveWorld -> LeavesWorld
  }
}

pub fn from_entry(effect: world_entry.Effect) -> Decided {
  case effect {
    world_entry.Send(frame:) -> ToClient(frame:)
    world_entry.AskStore(request:) ->
      Asks(request: AskStore(store.World(request)))
    world_entry.AskMap(map:, message:) -> Asks(request: AskMap(map:, message:))
    world_entry.WatchMap(map:, incarnation:) -> WatchesMap(map:, incarnation:)
    world_entry.Life(effects:) -> Lives(effects:)
    world_entry.StartStanding -> StartsStanding
    world_entry.Warn(text:) -> Warning(text:)
  }
}

/// Turns what a feature decided into writes, log lines and a watch, and into
/// its ask, which ends the step with what was decided before it; `written`
/// are the effects so far, the last first.
pub fn carry_out(
  session session: Session,
  now now: Now,
  effects effects: List(Decided),
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  case effects {
    [] -> Continue(session, list.reverse(written))
    [ToClient(frame:), ..rest] ->
      carry_out(session:, now:, effects: rest, written: [
        connection_state.to_client(session, frame),
        ..written
      ])
    [Warning(text:), ..rest] ->
      carry_out(session:, now:, effects: rest, written: [
        connection_state.log(session:, level: LogWarning, text:),
        ..written
      ])
    [WatchesMap(map:, incarnation:), ..rest] ->
      carry_out(session:, now:, effects: rest, written: [
        Watch(
          watch: connection_state.map_watch,
          target: step.Map(map:, incarnation:),
        ),
        ..written
      ])
    [Lives(effects: decided), ..rest] -> {
      let assert Some(entered) = connection_state.entered_of(session.status)
        as "a life decided while the connection holds a player"
      let #(session, converted) =
        unit_host.written(
          session:,
          now:,
          unit: entered,
          outs: connection_life_effect.life_effects(
            entered:,
            rules: unit_host.rules(session:),
            now:,
            effects: decided,
          ),
        )
      carry_out(
        session:,
        now:,
        effects: rest,
        written: list.append(list.reverse(converted), written),
      )
    }
    [StartsStanding, ..rest] -> {
      let #(session, converted) =
        connection_casting.standing_changed(session:, now:)
      carry_out(
        session:,
        now:,
        effects: rest,
        written: list.append(list.reverse(converted), written),
      )
    }
    [Chats(effects: chat_decided), ..rest] -> {
      let #(session, converted) =
        connection_chat.chat_effects(session:, effects: chat_decided)
      carry_out(
        session:,
        now:,
        effects: rest,
        written: list.append(list.reverse(converted), written),
      )
    }
    [StartsSaveTimer, ..rest] ->
      carry_out(session:, now:, effects: rest, written: [
        start_save_timer(),
        ..written
      ])
    [MovesDeadlineTimer(timer:, move:), ..rest] ->
      carry_out(session:, now:, effects: rest, written: [
        connection_state.deadline_timer_move(timer:, move:),
        ..written
      ])
    [SavesPlace, ..] ->
      case connection_state.holds_a_player(session.status) {
        Some(#(holder, character, entered)) ->
          connection_state.saving(
            session:,
            now:,
            holder:,
            character:,
            entered:,
            then: Playing,
            before: list.reverse(written),
            within_ms: session.settings.ask_deadline_ms,
          )
        None ->
          connection_state.end_for(
            session:,
            now:,
            text: "a feature saved the place with no player in it",
          )
      }
    [LeavesWorld, ..] ->
      case connection_state.holds_a_player(session.status) {
        Some(_) ->
          // The camp is the character's: it gives up the stay, saves the place, and asks the
          // map to take the player out (`character_rule` `pull`, `after_save`).
          connection_character.taken(
            session:,
            now:,
            message: character_message.Save(then: Camped),
          )
          |> client_connection.prepended(effects: list.reverse(written))
        None ->
          connection_state.end_for(
            session:,
            now:,
            text: "a feature left the world with no player in it",
          )
      }
    [Asks(request:), ..] ->
      connection_state.ask(
        session:,
        now:,
        request:,
        before: list.reverse(written),
      )
  }
}

/// Starts the timer that saves the player's place every `movement.save_period_ms`.
pub fn start_save_timer() -> Effect(ConnectionEffect(Request)) {
  OwnEffect(StartTimer(
    timer: connection_state.save_timer,
    after_ms: movement.save_period_ms,
  ))
}
