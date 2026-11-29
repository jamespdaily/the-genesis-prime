//// The player's stay in the world on the game connection
//// (genesis_prime/game/connection): world entry's answers, the camp, the saves
//// of the player's place and their answers, leaving the map, and joining again
//// at another place (the Holocrypt, a departures landing, a `!go`).
////
//// - **Entering the world** is world entry's own feature
////   (genesis_prime/game/world_entry), as character select is: it asks the
////   store and the map, and the rule turns its effects into writes, the asks
////   and its watch on the map. The map's ask goes through Maps, which starts
////   the map when it is not running (genesis_prime/world_map/registry); a map
////   that cannot be reached, ends before its answer or gives none in time
////   ends the connection with reason 8, as the store does.
//// - **In the world** the connection watches its map (watch 2): the map's
////   end, a crash or a restart of Maps, ends the connection with 0x036A
////   reason 8, since the player is gone from the world. The map watches the
////   connection, so a connection that ends leaves its map. A takeover ends
////   it with reason 19, as in character select.
//// - **A 0xC0 leaves the world in this order** (the character's rule, `character_rule` `pull`
////   and `after_save`): its chat groups left, its timers cancelled and its unit's casts and
////   strikes left (the 0x355 of its unit is sent to each viewer), the watch on the map dropped,
////   the place saved (the character's `SavingPlace` with `Camped`), the map's run asked to take the player out
////   (`LeavingMap`), and, once the old unit has ended (`ask_answered`),
////   0x0594 written with the bit set and reason 0 (opcode.0x594). The client
////   can pick a character only after 0x0594, so a play never meets a save still
////   out. The client's 0x07E0 is then answered as at login, on the same
////   connection and claim (opcode.0x594.character_select).
//// - **A save or a leave that fails goes on** when the player is no longer in a
////   map: a save with no answer is a warning, and a leave answered `Left`, to a
////   map that is not running or that ended before its answer is done. A leave
////   with no answer in time, or whose find Maps does not answer in time
////   (genesis_prime/world_map/registry `ask_run`), ends the connection with
////   0x036A reason 8: the map may still hold the player, and drops it by its
////   watch on the connection. The server stopping, and an answer that is none
////   the ask's, end it too, with no second save.
//// - **The connection stays the player's process** through a camp: the client
////   asks for nothing that needs a character to outlive its connection, and
////   no text says how long one stays (`LocalizedEnum.8879`). The camp is the
////   connection's own state, so a character is in the world only while its
////   connection is.
//// - **Saving the place.** The connection is the player's own process, so it
////   keeps the place and saves it: every `movement.save_period_ms`, and when
////   any end reaches a connection that holds a player in the world or claims
////   again with one (`end_with`), whatever the cause: the client closing, a
////   socket that fails, a takeover, the map's end, the server stopping, a
////   client that breaks the protocol, a timer or watch the rule did not open. A
////   save is one store ask with the settings' deadline, and the connection
////   takes no other input while it waits. The 60 s save leaves the player in the
////   world whatever the answer, a warning when there is none; an end writes its
////   notice and stops when the answer comes, whatever it is, so a store that does
////   not answer cannot keep a connection open. Its status stays `Waiting`, so
////   no input after it, a failed write of the notice among them, saves a second
////   time. The server's stop gives the save the shorter of the settings' deadline
////   and the time its own deadline leaves, and asks nothing when none is left
////   (a warning says the place was not saved). The rate and held-bytes limits end
////   the connection inside `client_connection` and save nothing: the last 60 s
////   save stands, which is all a crash of the connection's process leaves too.
////   A stop that cuts the claim short with the player in the world goes back to
////   the world, and the stop that follows saves.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection
import genesis_prime/game/camp
import genesis_prime/game/character
import genesis_prime/game/character_ask.{Camped, Leaving, Playing}
import genesis_prime/game/chat
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/chat as connection_chat
import genesis_prime/game/connection/effects.{
  type Decided, Chats, StartsSaveTimer, ToClient,
} as connection_effects
import genesis_prime/game/connection/entry as connection_entry
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/connection/state.{
  type EntryFrom, type Session, type Status, Asked, Entering,
  FromCharacterSelect, FromInWorld, InWorld, NotPlaying, Session, Waiting,
} as connection_state
import genesis_prime/game/deadline_timer
import genesis_prime/game/innate_choice
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/item_expiry
import genesis_prime/game/movement
import genesis_prime/game/player_life
import genesis_prime/game/quest_log
import genesis_prime/game/start_place.{type Place}
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/link/exchange.{
  type Answer, type Request, Continue, Done, FromHandOff, FromMap, FromSessions,
  FromStore,
}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/shared/top_zone
import genesis_prime/shared/unit_properties
import genesis_prime/shared/unit_report
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type Outcome, type WatchId,
  LogWarning, Unwatch,
}
import genesis_prime/store
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/unit_address
import gleam/list
import gleam/option.{type Option}

/// What the camp messages do, taken from inside 0x038C, in the world
/// (genesis_prime/game/camp): the camp is kept, its effects are carried out,
/// and a refusal ends the connection.
pub fn camp_message(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  asked asked: intent_unit.Camp,
) -> exchange.Handled(Session) {
  case
    camp.take(
      camp: entered.camp,
      asked:,
      countdown_ms: session.settings.game.camp_countdown_ms,
    )
  {
    Ok(#(running, effects)) ->
      connection_effects.carry_out(
        session: connection_state.with_entered(session:, change: fn(_) {
          unit_state.State(..entered, camp: running)
        }),
        now:,
        effects: list.map(effects, connection_effects.from_camp),
        written: [],
      )
    Error(refusal) ->
      connection_state.end_for(session:, now:, text: camp.describe(refusal))
  }
}

/// What the innate message does, taken from inside 0x038C, in the world
/// (genesis_prime/game/innate_choice): its log line is written, and a refusal ends
/// the connection.
pub fn innate_message(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  chosen chosen: InnateIndexChosen,
) -> exchange.Handled(Session) {
  case innate_choice.take(innate: entered.loadout.innate, chosen:) {
    Ok(effects) ->
      Continue(
        session,
        list.map(effects, fn(effect) {
          let innate_choice.Log(level:, text:) = effect
          connection_state.log(session:, level:, text:)
        }),
      )
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: innate_choice.describe(refusal:),
      )
  }
}

/// A save, quest reset or quest deadline timer fired while the player is not in the
/// world. The three run only while the player is in the world, and the shell takes no timer
/// while an ask is out, so one that reaches here in a status of a stay that is ending is a firing
/// that was already on its way when the leave or camp cancelled the timers, and is dropped. A
/// firing in any other status is a bug.
fn outside_the_world(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case session.status {
    Waiting(on: Asked(character:, ..), ..) ->
      case character.asking {
        option.Some(character_ask.SavingPlace(then: Leaving(..)))
        | option.Some(character_ask.SavingPlace(then: Camped))
        | option.Some(character_ask.LeavingMap(..)) -> Continue(session, [])
        option.Some(character_ask.SavingPlace(then: Playing))
        | option.Some(character_ask.TurningIn(..))
        | option.Some(character_ask.MovingItem(..))
        | option.Some(character_ask.Buying(..))
        | option.Some(character_ask.Selling(..))
        | option.Some(character_ask.Granting(..))
        | option.Some(character_ask.Spending(..))
        | option.Some(character_ask.Summoning(..))
        | option.Some(character_ask.Loading)
        | option.Some(character_ask.Joining)
        | option.None ->
          connection_state.end_for(
            session:,
            now:,
            text: "a timer the rule did not start fired",
          )
      }
    InWorld(..) | NotPlaying | Waiting(on: Entering(..), ..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "a timer the rule did not start fired",
      )
  }
}

/// The save timer fired: the player's place is saved and the timer started
/// again, and the player goes on playing once the store answers. The timer
/// runs only while the player is in the world.
pub fn save_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(_) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(timer: character_message.SaveTimer),
      )
    option.None -> outside_the_world(session:, now:)
  }
}

/// What the quest log says about the reset time, decided by the character as its reset timer's
/// firing is: the effects `handled` carried come first, then the 0x362 when a reset passed since
/// the client was last told and the reset timer started for the next one. A step that asks or
/// ends the connection has nothing after it.
fn reset_decided(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  case handled {
    Continue(session, effects) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(
          timer: character_message.QuestResetTimer,
        ),
      )
      |> client_connection.prepended(effects:)
    exchange.Asking(..) | exchange.Done(..) -> handled
  }
}

/// The effects `decided` carried out after what `handled` wrote.
fn then_carried(
  handled handled: exchange.Handled(Session),
  now now: Now,
  decided decided: List(Decided),
) -> exchange.Handled(Session) {
  case handled {
    Continue(session, effects) ->
      connection_effects.carry_out(
        session:,
        now:,
        effects: decided,
        written: list.reverse(effects),
      )
    exchange.Asking(..) | exchange.Done(..) -> handled
  }
}

/// The quest reset timer fired: the quest log says whether a reset passed
/// (genesis_prime/game/quest_log `reset_due`); a reset sends 0x362, and the timer
/// starts again for the next one. The timer runs only while the player is in the
/// world.
pub fn quest_reset_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(_) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(
          timer: character_message.QuestResetTimer,
        ),
      )
    option.None -> outside_the_world(session:, now:)
  }
}

/// The quest deadline timer fired: every quest whose time has run out is botched
/// (genesis_prime/game/quest_log `expire`), the client is told of each with 0x35C
/// state 4, the timer starts again for the next deadline, and the log is saved so
/// the botch outlasts the connection. A firing before the earliest deadline only
/// starts the timer again. The timer runs only while the player is in the world.
pub fn quest_deadline_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(_) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(
          timer: character_message.QuestDeadlineTimer,
        ),
      )
    option.None -> outside_the_world(session:, now:)
  }
}

/// The effects that start the quest deadline timer for the earliest time limit of the log and the
/// item expiry timer for the earliest moment a held item runs out, when no timer runs: at entry
/// and when the claim is made again.
fn stay_timers_started(
  character character: character.State,
  now now: Now,
) -> List(Decided) {
  list.append(
    list.map(
      deadline_timer.moved(
        before: option.None,
        after: quest_log.next_deadline(log: character.quests),
        now_ms: now.monotonic_ms,
      ),
      connection_effects.MovesDeadlineTimer(
        connection_state.quest_deadline_timer,
        _,
      ),
    ),
    item_expiry_started(character:, now:),
  )
}

/// The effects that start the item expiry timer for the earliest moment a held item runs out,
/// when no timer runs: at entry and when the claim is made again.
fn item_expiry_started(
  character character: character.State,
  now now: Now,
) -> List(Decided) {
  list.map(
    item_expiry.timer_moved(
      before: [],
      after: character.items,
      now_unix_ms: step.unix_milliseconds(now:),
    ),
    connection_effects.MovesDeadlineTimer(connection_state.item_expiry_timer, _),
  )
}

/// The item expiry timer fired: the first held item whose moment has come is deleted as the
/// player's own delete is, with the reason Expired (genesis_prime/game/item_expiry), and the
/// answer moves the timer on to the next moment. A firing before the earliest moment, or after
/// the item left, only starts the timer again.
pub fn item_expiry_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(_, _, entered)) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Expiring(facts: connection_state.facts_of(
          entered:,
          now:,
        )),
      )
    option.None -> outside_the_world(session:, now:)
  }
}

/// The link paused the character because Sessions went away: the player's save, quest
/// reset, quest deadline and item expiry timers are cancelled until `Resume`. Only a
/// player in the world is paused: a character in an ask, which the shell takes no watch
/// end in, is a bug; one that holds no player has nothing to pause.
pub fn paused(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(_) if !session.paused ->
      Continue(
        Session(..session, paused: True),
        connection_state.stay_timers_cancelled(),
      )
    // The character left the world before the pause came: the link's legal order.
    option.None if session.status == NotPlaying -> Continue(session, [])
    option.Some(_) | option.None ->
      connection_state.end_for(
        session:,
        now:,
        text: "a watch the rule did not open ended",
      )
  }
}

/// The end of the map's watch: the player is gone from the world, so the client is told
/// the server failed (0x036A reason 8) after the save, and the connection ends. A watch
/// the rule did not open, or one that ends where the connection holds no player in the
/// world, is a bug.
pub fn map_watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> exchange.Handled(Session) {
  case session.status, watch {
    InWorld(..), id if id == connection_state.map_watch ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogWarning,
        text: "the map the player is in ended",
      )
    InWorld(..), _ | NotPlaying, _ | Waiting(..), _ ->
      connection_state.end_for(
        session:,
        now:,
        text: "a watch the rule did not open ended",
      )
  }
}

/// The link claimed the account again after Sessions went away (`Resume`), and the player
/// is in the world as it was: the timers cancelled by the pause start again, the
/// save timer, the quest reset timer, which also sends the 0x362 of a reset that passed
/// during the wait, and the quest deadline timer, which for a quest whose time ran out
/// meanwhile fires at once. A character that holds no player has nothing to resume.
pub fn claimed_again(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(_, character, _)) if session.paused ->
      resumed(session:, now:, character:)
    // The character left the world before the resume came: the link's legal order.
    option.None if session.status == NotPlaying -> Continue(session, [])
    option.Some(_) | option.None ->
      connection_state.end_for(
        session:,
        now:,
        text: "the character was resumed with no pause in the world",
      )
  }
}

fn resumed(
  session session: Session,
  now now: Now,
  character character: character.State,
) -> exchange.Handled(Session) {
  connection_effects.carry_out(
    session: Session(..session, paused: False),
    now:,
    effects: [StartsSaveTimer],
    written: [],
  )
  |> reset_decided(now:)
  |> then_carried(now:, decided: stay_timers_started(character:, now:))
}

/// The store's answer to the save of the player's place: the character takes it by its ask
/// table (genesis_prime/game/character_ask: what the answer says is logged, a save that gets no
/// answer is a warning), and then the player goes on playing or the connection ends, as the
/// ask's `then` says. The status of a connection that ends stays `Waiting`, so an input
/// after its notice, a failed write among them, never saves a second time.
pub fn save_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  let then = connection_state.after_save(character:)
  case connection_character.answered(session:, now:, outcome:) {
    Continue(session, lines) ->
      case then {
        Playing ->
          Continue(
            Session(..session, status: in_world_status(session:, holder:)),
            lines,
          )
        Leaving(notice:) -> connection_state.left(session:, lines:, notice:)
        Camped ->
          panic as "a camp's save goes on to the map's leave inside the character"
      }
    exchange.Asking(..) as ended | Done(..) as ended -> ended
  }
}

/// The status of the player the session holds after the character took the answer to its ask.
fn in_world_status(session session: Session, holder holder: Holder) -> Status {
  case
    connection_state.character_of(session.status),
    connection_state.entered_of(session.status)
  {
    option.Some(character), option.Some(unit) ->
      InWorld(holder:, character:, unit:)
    _, _ -> panic as "the player is in the world while its ask is answered"
  }
}

/// A player in the world moves to `place`, which may be in another world: the character asks
/// the map to take it out (`character_rule` `map_change_taken`: its chat groups and timers and
/// its unit's casts and strikes leave first), and the join at `place` follows the unit's end
/// (`ask_answered`), with `health` as its saved health (`None` is a full one) and the system
/// line `told` after the entry burst. Nothing is saved: the next stay's timer saves the new
/// place. The effects `before` are written first.
pub fn leaving_to(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  connection_character.taken(
    session: connection_state.with_entered(session:, change: fn(_) { entered }),
    now:,
    message: character_message.MapChange(
      from: entered.address,
      place:,
      health:,
      told:,
    ),
  )
  |> client_connection.prepended(effects: before)
}

/// The answer to an ask of the character (a store ask, a summon, the map's leave): the character
/// takes it by its ask table (genesis_prime/game/character_ask), and the player is in the world
/// again with what the answer left. A leave the map has answered goes on once the old unit's end
/// is taken, which in this process is the end of the step: the camp ends in a new character
/// select, a map change joins the map of its place (`rejoin`).
pub fn ask_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  case connection_character.answered_step(session:, now:, outcome:) {
    connection_chat.Taken(handled: exchange.Asking(..) as asked) -> asked
    connection_chat.Taken(handled: Done(..) as ended) -> ended
    connection_chat.Taken(handled: Continue(session, effects)) ->
      case in_world_status(session:, holder:) {
        InWorld(character:, unit:, ..) as status ->
          unit_ended(
            session: Session(..session, status:),
            now:,
            holder:,
            character:,
            entered: unit,
            before: effects,
          )
        NotPlaying | Waiting(..) ->
          panic as "the player is in the world while its ask is answered"
      }
    connection_chat.Rejoin(..) | connection_chat.Command(..) ->
      panic as "an answer is neither a join nor a command"
  }
}

/// The unit that was leaving has ended, when the map has answered its leave: the character
/// takes its end, and goes on to a new character select or to the join. A character with no
/// leave answered has nothing to take.
fn unit_ended(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_state.State,
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  case character.leaving {
    option.Some(character.Leaving(unit:, left: True, ended: False, ..)) -> {
      // The player is in no map now: the watch on it is dropped with the leave's answer.
      let before =
        list.append(before, [Unwatch(watch: connection_state.map_watch)])
      case
        connection_character.step_message(
          session:,
          now:,
          message: character_message.UnitEnded(from: unit),
        )
      {
        connection_chat.Taken(handled:) ->
          client_connection.prepended(handled:, effects: before)
        connection_chat.Rejoin(session:, written:, place:, health:, told:) ->
          rejoin(
            session:,
            now:,
            holder:,
            character:,
            entered:,
            place:,
            health:,
            told:,
            written: list.append(before, written),
          )
        connection_chat.Command(..) ->
          panic as "the end of a unit is no development command"
      }
    }
    option.Some(_) | option.None -> Continue(session, before)
  }
}

/// The second step of a move inside the game (the Holocrypt, a departures terminal, a `!go`),
/// after the old unit's end: the map of the place's world is asked to take the player at `place`
/// for a new stay, with the earlier stay's movement and `health` as its saved health
/// (`world_entry.rejoining`), in `Waiting(Entering)` from the world.
fn rejoin(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_state.State,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  let #(entry, effects) =
    world_entry.rejoining(
      character:,
      unit: entered,
      place:,
      health:,
      told:,
      connection: client_connection.connection(session.link),
      tables: session.settings.tables,
      visibility: session.settings.visibility,
    )
  connection_entry.entering_world(
    session: connection_state.carrying(session:, unit: entered),
    now:,
    holder:,
    entry:,
    from: FromInWorld,
    effects:,
    written:,
  )
}

/// The answer to world entry's ask, which is the store's or the map's: the
/// failures every ask shares tell the client the server failed; any other
/// answer is world entry's to take. A refusal hands the client back to
/// character select.
pub fn entry_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entry entry: world_entry.State,
  from from: EntryFrom,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  case outcome {
    step.Answer(FromStore(store.ForWorld(answer))) -> {
      case
        world_entry.loaded(
          entry,
          answer:,
          connection: client_connection.connection(session.link),
          tables: session.settings.tables,
          visibility: session.settings.visibility,
          spawns: session.settings.loaded_spawns,
        )
      {
        Ok(world_entry.Join(state:, effects:))
        | Ok(world_entry.Fill(state:, effects:)) ->
          connection_entry.entering_world(
            session:,
            now:,
            holder:,
            entry: state,
            from:,
            effects:,
            written: [],
          )
        Ok(world_entry.Refused(character_id:, warning:)) ->
          refused(session:, character_id:, warning:)
        Ok(world_entry.Fault(text:)) ->
          connection_state.told(
            session:,
            now:,
            reason: LostUserServer,
            level: step.LogError,
            text:,
          )
        Error(Nil) -> entry_unasked(session, now)
      }
    }
    step.Answer(FromMap(answer)) ->
      case
        world_entry.joined(
          entry,
          answer:,
          realm_id: session.settings.realm_id,
          next_whisper: session.next_whisper,
          classes: session.settings.class_resources,
          numbers: session.settings.numbers,
          defaults: unit_properties.defaults(tables: session.settings.tables),
          chain: session.settings.tutorial_chain,
          arrival_objectives: session.settings.arrival_objectives,
          scripts: session.settings.script_rows,
          held_objectives: session.settings.held_objectives,
          tables: session.settings.tables,
          origin: origin_of(session:, answer:),
          now:,
        )
      {
        Ok(world_entry.InTheWorld(character:, unit:, effects:, told:)) ->
          in_the_world(
            session:,
            now:,
            holder:,
            character:,
            entered: unit,
            effects:,
            told:,
          )
        Ok(world_entry.GearFault(text:))
        | Ok(world_entry.ActionSlotFault(text:)) ->
          connection_state.told(
            session:,
            now:,
            reason: LostUserServer,
            level: step.LogError,
            text:,
          )
        Ok(world_entry.NotInTheWorld(character_id:, warning:)) ->
          case from {
            FromCharacterSelect -> refused(session:, character_id:, warning:)
            FromInWorld ->
              in_character_select(session:, written: [
                connection_state.log(session:, level: LogWarning, text: warning),
              ])
          }
        Error(Nil) -> entry_unasked(session, now)
      }
    step.Answer(FromStore(store.Unavailable))
    | step.Answer(FromStore(store.ForLogin(..)))
    | step.Answer(FromStore(store.ForSelect(..)))
    | step.Answer(FromStore(store.ForMove(..)))
    | step.Answer(FromStore(store.ForItems(..)))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromSessions(..))
    | step.NotRunning
    | step.NoAnswerInTime
    | step.EndedBeforeAnswer
    | step.StoppedWaiting ->
      entry_not_answered(session:, now:, entry:, outcome:)
  }
}

/// What the unit of a join starts from beside the character: the connection's play, the counters
/// its last unit left, and a seed for its random stream made from its address, which is never
/// issued twice (genesis_prime/random `sub_seed`).
fn origin_of(
  session session: Session,
  answer answer: map_message.Outgoing,
) -> world_entry.Origin {
  let seed = case answer {
    map_message.Joined(address:, incarnation:, ..) ->
      client_connection.sub_seed(session.link, label: <<
        incarnation:size(64),
        unit_address.number(address:):size(64),
      >>)
    map_message.Left
    | map_message.Summoned(..)
    | map_message.NotSummoned(..)
    | map_message.Noticed(..)
    | map_message.Seen(..)
    | map_message.Unseen(..)
    | map_message.Relayed(..)
    | map_message.Retire
    | map_message.Approached(..)
    | map_message.Withdrew(..)
    | map_message.PlayerDied(..)
    | map_message.CasterGone(..)
    | map_message.ToldCreature(..)
    | map_message.NotJoined(..) -> <<>>
  }
  world_entry.Origin(
    play: session.plays,
    move_seq: session.carried.move_seq,
    report_seq: session.carried.report_seq,
    unrelayed_logged: session.carried.unrelayed_logged,
    seed:,
  )
}

/// An outcome of world entry's ask that is none of its own answers: the ask table says what
/// it is (genesis_prime/game/character_ask `Loading` and `Joining`, by the ask that is out).
fn entry_not_answered(
  session session: Session,
  now now: Now,
  entry entry: world_entry.State,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  let kind = case world_entry.awaiting(entry) {
    world_entry.AwaitingStore -> character_ask.Loading
    world_entry.AwaitingMap -> character_ask.Joining
  }
  case
    character_ask.next(
      kind:,
      outcome: connection_character.ask_outcome(outcome:),
    )
  {
    character_ask.Unanswered(text:) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text:,
      )
    character_ask.NotAsked(text:) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text:,
      )
    character_ask.Stopped -> connection_state.stopped(session, now)
    character_ask.Read(..)
    | character_ask.ReadMap(..)
    | character_ask.NoMapHolds
    | character_ask.NotAnswered(..)
    | character_ask.WarnsAndGoesOn(..)
    | character_ask.Lost(..) ->
      panic as "world entry's ask has no other ending in the table"
  }
}

/// The player is in no map any more (the camp's leave, or a refused join at the
/// Holocrypt): after the effects `written`, 0x0594 puts the client in character
/// select, which the link starts anew (`ToSelect`).
fn in_character_select(
  session session: Session,
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  Continue(
    Session(
      ..session,
      status: NotPlaying,
      paused: False,
      to_link: list.append(session.to_link, [
        link_message.ToSelect(frames: [connection_frames.leave_world_frame()]),
      ]),
    ),
    written,
  )
}

/// An answer that is none world entry asked for: a bug, so the client is told
/// the server failed.
fn entry_unasked(session: Session, now: Now) -> exchange.Handled(Session) {
  connection_state.told(
    session:,
    now:,
    reason: LostUserServer,
    level: step.LogError,
    text: "the answer is none world entry asked for",
  )
}

/// The play world entry refused: the link takes the refusal, warns, sends 0x0162
/// and asks for the list again.
fn refused(
  session session: Session,
  character_id character_id: Int,
  warning warning: String,
) -> exchange.Handled(Session) {
  Continue(
    Session(
      ..session,
      status: NotPlaying,
      paused: False,
      to_link: list.append(session.to_link, [
        link_message.Refused(character_id:, warning:),
      ]),
    ),
    [],
  )
}

/// The player is in the world: the messages that put it there are written, then
/// the chat burst and the system line `told`, its map is watched and its place is
/// saved every `movement.save_period_ms`.
fn in_the_world(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  entered entered: unit_state.State,
  effects effects: List(world_entry.Effect),
  told told: Option(String),
) -> exchange.Handled(Session) {
  let #(updated, burst) =
    chat.entered_world(
      chat: character.chat,
      world_zone_id: start_place.world_zone_id(movement.place(entered.movement)),
      top_zones: top_zone.top_zones(session.settings.tables),
    )
  let character = character.State(..character, chat: updated)
  // A play entry has just told the client the latest reset, so nothing is due; a rejoin after
  // the Holocrypt holds the log it left with, and a reset that passed during the transfer is
  // sent now (the reset timer was cancelled on the way out).
  attached(
    handled: connection_effects.carry_out(
      session: Session(
        ..session,
        status: InWorld(holder:, character:, unit: entered),
      ),
      now:,
      effects: list.flatten([
        list.map(effects, connection_effects.from_entry),
        [Chats(effects: burst)],
        case told {
          option.Some(text) -> [ToClient(frame: chat.system_line_frame(text:))]
          option.None -> []
        },
        [StartsSaveTimer],
      ]),
      written: [],
    )
      |> reset_decided(now:)
      |> then_carried(now:, decided: stay_timers_started(character:, now:)),
    now:,
    character:,
    entered:,
  )
}

/// The character is told its new unit when it joined at the Holocrypt: it still holds the
/// unit it left and the barrier it kept (`world_entry.rejoining`), and the new unit's start
/// ends every wait on the old one (`Attached`). A play is made attached to its own unit.
fn attached(
  handled handled: exchange.Handled(Session),
  now now: Now,
  character character: character.State,
  entered entered: unit_state.State,
) -> exchange.Handled(Session) {
  case handled, character.unit == entered.address {
    Continue(session, effects), False ->
      case
        connection_character.taken(
          session:,
          now:,
          message: character_message.Attached(
            address: entered.address,
            revisions: character.barrier.sent,
            report: unit_report.Report(
              revision: 0,
              place: movement.place(state: entered.movement),
              health: option.Some(player_life.saved_health(life: entered.life)),
            ),
          ),
        )
      {
        Continue(session, told) -> Continue(session, list.append(effects, told))
        exchange.Asking(..) | exchange.Done(..) ->
          panic as "the character asked or ended the connection on Attached"
      }
    Continue(..), True | exchange.Asking(..), _ | exchange.Done(..), _ ->
      handled
  }
}
