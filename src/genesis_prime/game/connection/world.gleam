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
//// - **A 0xC0 leaves the world in this order**: the save timer is cancelled and
////   the place saved (`SavingPlace` with `Camped`), the map's run is asked to
////   take the player out (`LeavingMap`; the 0x355 of its unit is sent to each
////   viewer in the step that asks), the watch on the map is dropped and
////   0x0594 is written with the bit set and reason 0 (opcode.0x594). The client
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
////   not answer cannot keep a connection open. Its status stays `SavingPlace`, so
////   no input after it, a failed write of the notice among them, saves a second
////   time. The server's stop gives the save the shorter of the settings' deadline
////   and the time its own deadline leaves, and asks nothing when none is left
////   (a warning says the place was not saved). The rate and held-bytes limits end
////   the connection inside `client_connection` and save nothing: the last 60 s
////   save stands, which is all a crash of the connection's process leaves too.
////   A stop that cuts the claim short with the player in the world goes back to
////   the world, and the stop that follows saves.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{
  type Answer, type Request, AskMapRun, Continue, Done, FromHandOff, FromMap,
  FromSessions, FromStore,
}
import genesis_prime/game/camp
import genesis_prime/game/character
import genesis_prime/game/character_ask.{
  type AfterSave, Camped, Leaving, Playing,
}
import genesis_prime/game/chat
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/effects.{
  type Decided, Chats, SavesPlace, StartsQuestResetTimer, StartsSaveTimer,
  ToClient,
} as connection_effects
import genesis_prime/game/connection/entry as connection_entry
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/connection/item_expiry as connection_item_expiry
import genesis_prime/game/connection/state.{
  type AfterLeave, type EntryFrom, type Session, Buying, EnteringWorld,
  FromCharacterSelect, FromInWorld, Granting, InWorld, JoinAt, LeavingMap,
  MovingItem, NotPlaying, SavingPlace, Selling, Session, SpendingCharge,
  Summoning, ToCharacterSelect, TurningIn,
} as connection_state
import genesis_prime/game/deadline_timer
import genesis_prime/game/innate_choice
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/inventory
import genesis_prime/game/item_expiry
import genesis_prime/game/movement
import genesis_prime/game/quest_log
import genesis_prime/game/start_place.{type Place}
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/shared/top_zone
import genesis_prime/shared/unit_properties
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type Outcome, type WatchId,
  LogInfo, LogWarning, Unwatch,
}
import genesis_prime/store
import gleam/list
import gleam/option.{type Option}

/// What the camp messages do, taken from inside 0x038C, in the world
/// (genesis_prime/game/camp): the camp is kept, its effects are carried out,
/// and a refusal ends the connection.
pub fn camp_message(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  asked asked: intent_unit.Camp,
) -> client_connection.Handled(Session) {
  case
    camp.take(
      camp: entered.camp,
      asked:,
      countdown_ms: session.settings.game.camp_countdown_ms,
    )
  {
    Ok(#(running, effects)) ->
      connection_effects.carry_out(
        session: Session(
          ..session,
          status: InWorld(
            holder:,
            entered: world_entry.Entered(..entered, camp: running),
          ),
        ),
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
  entered entered: world_entry.Entered,
  chosen chosen: InnateIndexChosen,
) -> client_connection.Handled(Session) {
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
/// world. The three run only while the player is in the world, and a wait that returns
/// the player there holds the firing (genesis_prime/game/connection `timer_fired`), so
/// one that reaches here in a status of a stay that is ending is a firing that was
/// already on its way when the leave or camp cancelled the timers, and is dropped. A
/// firing in any other status is a bug.
fn outside_the_world(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  case session.status {
    SavingPlace(then: Leaving(..), ..)
    | SavingPlace(then: Camped, ..)
    | LeavingMap(..) -> Continue(session, [])
    InWorld(..)
    | NotPlaying
    | EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | SpendingCharge(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(then: Playing, ..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "a timer the rule did not start fired",
      )
  }
}

/// The save timer fired: the player's place is saved and the timer started
/// again, and the player goes on playing once the store answers. The timer
/// runs only while the player is in the world; a firing during a wait that returns
/// the player there is held until the wait ends.
pub fn save_due(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(holder, entered)) ->
      connection_state.saving(
        session:,
        now:,
        holder:,
        entered:,
        then: Playing,
        before: [connection_effects.start_save_timer()],
        within_ms: session.settings.ask_deadline_ms,
      )
    option.None -> outside_the_world(session:, now:)
  }
}

/// What the quest log says about the reset time at `now`: the entered player
/// that remembers the time a reset sent, and the effects, which are the 0x362 when
/// a reset passed since the client was last told and the reset timer started for
/// the next one.
fn reset_effects(
  session session: Session,
  entered entered: world_entry.Entered,
  now now: Now,
) -> #(world_entry.Entered, List(Decided)) {
  case
    quest_log.reset_due(
      log: entered.character.quests,
      numbers: session.settings.numbers,
      now:,
    )
  {
    quest_log.NotYet(after_ms:) -> #(entered, [StartsQuestResetTimer(after_ms:)])
    quest_log.Reset(log:, frame:, after_ms:) -> #(
      world_entry.Entered(
        ..entered,
        character: character.State(..entered.character, quests: log),
      ),
      [ToClient(frame:), StartsQuestResetTimer(after_ms:)],
    )
  }
}

/// The quest reset timer fired: the quest log says whether a reset passed
/// (genesis_prime/game/quest_log `reset_due`); a reset sends 0x362, and the timer
/// starts again for the next one. The timer runs only while the player is in the
/// world; a firing during a wait that returns the player there is held until the
/// wait ends.
pub fn quest_reset_due(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(holder, entered)) -> {
      let #(entered, decided) = reset_effects(session:, entered:, now:)
      connection_effects.carry_out(
        session: Session(..session, status: InWorld(holder:, entered:)),
        now:,
        effects: decided,
        written: [],
      )
    }
    option.None -> outside_the_world(session:, now:)
  }
}

/// The quest deadline timer fired: every quest whose time has run out is botched
/// (genesis_prime/game/quest_log `expire`), the client is told of each with 0x35C
/// state 4, the timer starts again for the next deadline, and the log is saved so
/// the botch outlasts the connection. A firing before the earliest deadline only
/// starts the timer again. The timer runs only while the player is in the world; a
/// firing during a wait that returns the player there is held until the wait ends.
pub fn quest_deadline_due(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(holder, entered)) -> {
      let #(log, botched) =
        quest_log.expire(
          log: entered.character.quests,
          now_ms: now.monotonic_ms,
        )
      connection_effects.carry_out(
        session: Session(
          ..session,
          status: InWorld(
            holder:,
            entered: world_entry.Entered(
              ..entered,
              character: character.State(..entered.character, quests: log),
            ),
          ),
        ),
        now:,
        effects: list.flatten([
          list.map(botched, fn(quest_id) {
            ToClient(frame: quest_log.quest_state_frame(
              quest_id:,
              state: 4,
              objective_id: 0,
            ))
          }),
          list.map(
            deadline_timer.moved(
              before: option.None,
              after: quest_log.next_deadline(log:),
              now_ms: now.monotonic_ms,
            ),
            connection_effects.MovesDeadlineTimer(
              connection_state.quest_deadline_timer,
              _,
            ),
          ),
          case botched {
            [] -> []
            [_, ..] -> [SavesPlace]
          },
        ]),
        written: [],
      )
    }
    option.None -> outside_the_world(session:, now:)
  }
}

/// The effects that start the item expiry timer for the earliest moment a held item runs out,
/// when no timer runs: at entry and when the claim is made again.
fn item_expiry_started(
  entered entered: world_entry.Entered,
  now now: Now,
) -> List(Decided) {
  list.map(
    item_expiry.timer_moved(
      before: [],
      after: entered.character.items,
      now_unix_ms: step.unix_milliseconds(now:),
    ),
    connection_effects.MovesDeadlineTimer(connection_state.item_expiry_timer, _),
  )
}

/// The item expiry timer fired: the first held item whose moment has come is deleted as the
/// player's own delete is, with the reason Expired (genesis_prime/game/item_expiry), and the
/// answer moves the timer on to the next moment. A firing before the earliest moment, or after
/// the item left, only starts the timer again. A firing during a wait that returns the player to
/// the world is held until the wait ends.
pub fn item_expiry_due(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(holder, entered)) ->
      case
        item_expiry.due(
          items: entered.character.items,
          now_unix_ms: step.unix_milliseconds(now:),
        )
      {
        [] ->
          connection_item_expiry.restarted(handled: Continue(session, []), now:)
        [item, ..] -> {
          let moving = inventory.expiring(items: entered.character.items, item:)
          connection_state.ask(
            session: Session(
              ..session,
              status: MovingItem(holder:, entered:, moving:),
            ),
            now:,
            request: client_connection.AskStore(inventory.request(
              moving:,
              account_id: holder.account_id,
              character_id: entered.character.character_id,
              session_epoch: entered.character.saves.session_epoch,
            )),
            before: [],
          )
        }
      }
    option.None -> outside_the_world(session:, now:)
  }
}

/// The link paused the character because Sessions went away: the player's save, quest
/// reset, quest deadline and item expiry timers are cancelled, and what other processes
/// send for the stay and the connection's other timers are held until `Resume`. Only a
/// player in the world is paused: a character in an ask, which the shell takes no watch
/// end in, is a bug; one that holds no player has nothing to pause.
pub fn paused(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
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
) -> client_connection.Handled(Session) {
  case session.status, watch {
    InWorld(..), id if id == connection_state.map_watch ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogWarning,
        text: "the map the player is in ended",
      )
    InWorld(..), _
    | NotPlaying, _
    | EnteringWorld(..), _
    | Summoning(..), _
    | MovingItem(..), _
    | SpendingCharge(..), _
    | Buying(..), _
    | Granting(..), _
    | Selling(..), _
    | TurningIn(..), _
    | SavingPlace(..), _
    | LeavingMap(..), _
    ->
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
) -> client_connection.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(holder, entered)) if session.paused ->
      resumed(session:, now:, holder:, entered:)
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
  holder holder: Holder,
  entered entered: world_entry.Entered,
) -> client_connection.Handled(Session) {
  let #(entered, reset) = reset_effects(session:, entered:, now:)
  connection_effects.carry_out(
    session: Session(
      ..session,
      paused: False,
      status: InWorld(holder:, entered:),
    ),
    now:,
    effects: list.flatten([
      [StartsSaveTimer],
      reset,
      list.map(
        deadline_timer.moved(
          before: option.None,
          after: quest_log.next_deadline(log: entered.character.quests),
          now_ms: now.monotonic_ms,
        ),
        connection_effects.MovesDeadlineTimer(
          connection_state.quest_deadline_timer,
          _,
        ),
      ),
      item_expiry_started(entered:, now:),
    ]),
    written: [],
  )
}

/// The store's answer to the save of the player's place: what it says is
/// logged, and then the player goes on playing or the connection ends, as
/// `then` says. A save that gets no answer is a warning, as for any store ask.
/// The status of a connection that ends stays `SavingPlace`, so an input after
/// its notice, a failed write among them, never saves a second time.
pub fn save_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  then then: AfterSave,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  let lines = case outcome {
    step.Answer(FromStore(store.ForMove(answer))) ->
      Ok(list.map(movement.saved(answer), movement_line(session, _)))
    step.Answer(FromStore(store.Unavailable)) ->
      Ok([
        connection_state.log(
          session:,
          level: LogWarning,
          text: "the place was not saved: the store is unavailable",
        ),
      ])
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      Ok([
        connection_state.log(
          session:,
          level: LogWarning,
          text: "the place was not saved: "
            <> client_connection.without_answer(who: "the store", outcome:),
        ),
      ])
    step.StoppedWaiting -> Ok([])
    step.Answer(FromStore(store.ForLogin(..)))
    | step.Answer(FromStore(store.ForSelect(..)))
    | step.Answer(FromStore(store.ForWorld(..)))
    | step.Answer(FromStore(store.ForItems(..)))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromSessions(..))
    | step.Answer(FromMap(..)) -> Error(Nil)
  }
  case then, lines {
    Playing, Ok(lines) ->
      case outcome {
        step.StoppedWaiting ->
          Done(Session(..session, status: InWorld(holder:, entered:)), [])
        step.Answer(..)
        | step.NotRunning
        | step.NoAnswerInTime
        | step.EndedBeforeAnswer ->
          Continue(
            Session(..session, status: InWorld(holder:, entered:)),
            lines,
          )
      }
    Playing, Error(Nil) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: "the answer is none a save of the player's place asked for",
      )
    Leaving(notice:), Ok(lines) ->
      connection_state.left(session:, lines:, notice:)
    Leaving(notice:), Error(Nil) ->
      connection_state.left(
        session:,
        lines: [
          connection_state.log(
            session:,
            level: step.LogError,
            text: "the answer is none a save of the player's place asked for",
          ),
        ],
        notice:,
      )
    Camped, Ok(lines) ->
      case outcome {
        step.StoppedWaiting -> connection_state.stopped(session, now)
        step.Answer(..)
        | step.NotRunning
        | step.NoAnswerInTime
        | step.EndedBeforeAnswer ->
          leaving_the_map(
            session:,
            now:,
            holder:,
            entered:,
            before: lines,
            then: ToCharacterSelect,
          )
      }
    Camped, Error(Nil) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: "the answer is none a save of the player's place asked for",
      )
  }
}

/// The camp's save is answered, or the player moves to another place
/// (`leaving_to`): the map's run that took the player is asked to take it out,
/// after the effects `before` and the unit's 0x355 to each viewer, and the
/// connection waits in `LeavingMap` for what comes `then`.
fn leaving_the_map(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  before before: List(Effect(ConnectionEffect(Request))),
  then then: AfterLeave,
) -> client_connection.Handled(Session) {
  connection_state.ask(
    session: Session(..session, status: LeavingMap(holder:, entered:, then:)),
    now:,
    request: AskMapRun(
      map: entered.map,
      incarnation: entered.incarnation,
      message: map_message.Leave(unit: entered.address),
    ),
    before:,
  )
}

/// A player in the world moves to `place`, which may be in another world: its
/// unit is removed from its viewers, its chat groups, casts and strikes are left
/// and its stay's timers cancelled (`connection/effects.world_left`), after the
/// effects `before`, and its map is asked to take it out. The join at `place`
/// follows `Left`, with `health` as its saved health (`None` is a full one) and
/// the system line `told` after the entry burst. Nothing is saved: the next stay's
/// timer saves the new place.
pub fn leaving_to(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  before before: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
  let #(session, entered, left_behind) =
    connection_effects.world_left(session:, now:, entered:)
  leaving_the_map(
    session:,
    now:,
    holder:,
    entered:,
    before: list.append(before, left_behind),
    then: JoinAt(place:, health:, told:),
  )
}

/// The map's answer to a leave ask: `Left`, a map that is not running
/// and a run that ended before its answer all put the client back in character
/// select with 0x0594, the map's watch dropped and a new character select; no
/// answer in time ends the connection with 0x036A reason 8, with no second
/// save; the server stopping ends it without one.
pub fn leave_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  then then: AfterLeave,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  case outcome {
    step.Answer(FromMap(map_message.Left))
    | step.NotRunning
    | step.EndedBeforeAnswer ->
      case then {
        JoinAt(place:, health:, told:) ->
          joining_at(session:, now:, holder:, entered:, place:, health:, told:)
        ToCharacterSelect ->
          in_character_select(session:, written: [
            Unwatch(watch: connection_state.map_watch),
          ])
      }
    step.NoAnswerInTime ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text: client_connection.without_answer(who: "the map", outcome:),
      )
    step.StoppedWaiting -> connection_state.stopped(session, now)
    step.Answer(FromMap(map_message.Joined(..)))
    | step.Answer(FromMap(map_message.NotJoined(..)))
    | step.Answer(FromMap(map_message.Summoned(..)))
    | step.Answer(FromMap(map_message.NotSummoned(..)))
    | step.Answer(FromMap(map_message.Noticed(..)))
    | step.Answer(FromMap(map_message.Seen(..)))
    | step.Answer(FromMap(map_message.Unseen(..)))
    | step.Answer(FromMap(map_message.Relayed(..)))
    | step.Answer(FromMap(map_message.Retire))
    | step.Answer(FromMap(map_message.Approached(..)))
    | step.Answer(FromMap(map_message.Withdrew(..)))
    | step.Answer(FromMap(map_message.PlayerDied(..)))
    | step.Answer(FromMap(map_message.CasterGone(..)))
    | step.Answer(FromMap(map_message.ToldCreature(..)))
    | step.Answer(FromStore(..))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromSessions(..)) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: "the answer is none the leave of the map asked for",
      )
  }
}

/// The second step of a move inside the game (the Holocrypt, a departures
/// terminal, a `!go`), after the map's leave: the map of the place's world is asked to
/// take the player at `place` for a new stay, with the earlier stay's movement
/// and `health` as its saved health (`world_entry.rejoining`), the old map's watch
/// dropped, in `EnteringWorld` from the world.
fn joining_at(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
) -> client_connection.Handled(Session) {
  let #(entry, effects) =
    world_entry.rejoining(
      entered:,
      place:,
      health:,
      told:,
      connection: client_connection.connection(session.link),
      tables: session.settings.tables,
      visibility: session.settings.visibility,
    )
  connection_entry.entering_world(
    session:,
    now:,
    holder:,
    entry:,
    from: FromInWorld,
    effects:,
    written: [Unwatch(watch: connection_state.map_watch)],
  )
}

/// A line the movement's answer to the save gives, as a log line of the
/// connection.
fn movement_line(
  session: Session,
  effect: movement.Effect,
) -> Effect(ConnectionEffect(Request)) {
  case effect {
    movement.Fault(text:) ->
      connection_state.log(session:, level: step.LogError, text:)
    movement.Note(text:) ->
      connection_state.log(session:, level: LogInfo, text:)
  }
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
) -> client_connection.Handled(Session) {
  case outcome {
    step.Answer(FromStore(store.Unavailable)) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text: "the store is unavailable",
      )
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
          now:,
        )
      {
        Ok(world_entry.InTheWorld(entered:, effects:, told:)) ->
          in_the_world(session:, now:, holder:, entered:, effects:, told:)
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
    step.Answer(FromStore(store.ForLogin(..)))
    | step.Answer(FromStore(store.ForSelect(..)))
    | step.Answer(FromStore(store.ForMove(..)))
    | step.Answer(FromStore(store.ForItems(..)))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromSessions(..)) -> entry_unasked(session, now)
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text: client_connection.without_answer(
          who: case world_entry.awaiting(entry) {
            world_entry.AwaitingStore -> "the store"
            world_entry.AwaitingMap -> "the map"
          },
          outcome:,
        ),
      )
    step.StoppedWaiting -> connection_state.stopped(session, now)
  }
}

/// The player is in no map any more (the camp's leave, or a refused join at the
/// Holocrypt): after the effects `written`, 0x0594 puts the client in character
/// select, which the link starts anew (`ToSelect`).
fn in_character_select(
  session session: Session,
  written written: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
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
fn entry_unasked(
  session: Session,
  now: Now,
) -> client_connection.Handled(Session) {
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
) -> client_connection.Handled(Session) {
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
  entered entered: world_entry.Entered,
  effects effects: List(world_entry.Effect),
  told told: Option(String),
) -> client_connection.Handled(Session) {
  let #(updated, burst) =
    chat.entered_world(
      chat: entered.character.chat,
      world_zone_id: start_place.world_zone_id(movement.place(entered.movement)),
      top_zones: top_zone.top_zones(session.settings.tables),
    )
  // A play entry has just told the client the latest reset, so nothing is due; a
  // rejoin after the Holocrypt holds the log it left with, and a reset that passed
  // during the transfer is sent now (the reset timer was cancelled on the way out).
  let #(entered, reset) =
    reset_effects(
      session:,
      entered: world_entry.Entered(
        ..entered,
        character: character.State(..entered.character, chat: updated),
      ),
      now:,
    )
  attached(
    handled: connection_effects.carry_out(
      session: Session(..session, status: InWorld(holder:, entered:)),
      now:,
      effects: list.flatten([
        list.map(effects, connection_effects.from_entry),
        [Chats(effects: burst)],
        case told {
          option.Some(text) -> [ToClient(frame: chat.system_line_frame(text:))]
          option.None -> []
        },
        [StartsSaveTimer],
        reset,
        list.map(
          deadline_timer.moved(
            before: option.None,
            after: quest_log.next_deadline(log: entered.character.quests),
            now_ms: now.monotonic_ms,
          ),
          connection_effects.MovesDeadlineTimer(
            connection_state.quest_deadline_timer,
            _,
          ),
        ),
        item_expiry_started(entered:, now:),
      ]),
      written: [],
    ),
    now:,
    entered:,
  )
}

/// The character is told its new unit when it joined at the Holocrypt: it still holds the
/// unit it left and the barrier it kept (`world_entry.rejoining`), and the new unit's start
/// ends every wait on the old one (`Attached`). A play is made attached to its own unit.
fn attached(
  handled handled: client_connection.Handled(Session),
  now now: Now,
  entered entered: world_entry.Entered,
) -> client_connection.Handled(Session) {
  case handled, entered.character.unit == entered.address {
    Continue(session, effects), False ->
      case
        connection_character.taken(
          session:,
          now:,
          message: character_message.Attached(
            address: entered.address,
            revisions: entered.character.barrier.sent,
          ),
        )
      {
        Continue(session, told) -> Continue(session, list.append(effects, told))
        client_connection.Asking(..) | client_connection.Done(..) ->
          panic as "the character asked or ended the connection on Attached"
      }
    Continue(..), True
    | client_connection.Asking(..), _
    | client_connection.Done(..), _
    -> handled
  }
}
