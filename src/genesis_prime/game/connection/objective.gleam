//// A talk to a creature, a use of one or a kill of one on the game connection
//// (genesis_prime/game/objective): the rule decides, and this keeps the quest log it
//// returns, tells the client each objective's progress (0x0361) and a quest's state
//// (0x035C) in the rule's order, and moves the quest deadline timer when the log's
//// earliest deadline moved, since a quest that is achieved no longer runs out
//// (genesis_prime/game/quest_log `next_deadline`; genesis_prime/game/deadline_timer `moved`).

import genesis_prime/client_connection.{type Request}
import genesis_prime/game/character
import genesis_prime/game/connection/prerequisite_player
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/deadline_timer
import genesis_prime/game/departures
import genesis_prime/game/movement
import genesis_prime/game/objective
import genesis_prime/game/quest_advance
import genesis_prime/game/quest_log
import genesis_prime/game/target_group
import genesis_prime/game/world_entry
import genesis_prime/shared/kill_credit
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, OwnEffect, StartTimer,
}
import genesis_prime/table/creature2
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The session and what is written after the player's blow killed the creature of
/// the credit. The unit is the creature as the credit names it: its Creature2 row, the
/// Faction2 its spawn gave it (which a type 3 TargetGroup tests) and the race of its row.
pub fn killed(
  session session: Session,
  now now: Now,
  credit credit: kill_credit.Credit,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let assert Ok(row) =
    creature2.get(tables: session.settings.tables, id: credit.creature_id)
    as "the kill's creature row was read by the experience rule a moment ago"
  counted(
    session:,
    now:,
    event: objective.Killed(target_group.Unit(
      creature_id: credit.creature_id,
      faction_id: credit.faction_id,
      unit_race_id: creature2.unit_race_id(row),
    )),
  )
}

/// The session and what is written after the player's yes finished a cast that used the
/// unit `target`: the use, `event` of `objective.Used`, is counted (`counted`),
/// and when the unit is a departures terminal whose landing the player's log still opens
/// (`departures.landing`, asked before the count, which can finish the quest), the landing
/// is kept in `Entered.departing` and the 0 ms timer that starts the move is asked for
/// (`connection/departures.due`). A use `by_item` counts for no objective that waits for the
/// creature's own activate cast (`objective.Used`). A use that counts a unit new to an
/// objective ends with the effect `objective.ReleaseUnit`, which `told` sends to the
/// player's map after the written frames (`TellReleased`), taking the unit out of sight
/// for the release time. A player not in the world counts nothing.
pub fn used(
  session session: Session,
  now now: Now,
  target target: target_group.Unit,
  event event: objective.Event,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let landing = case connection_state.entered_of(session.status) {
    None -> Error(departures.NotATerminal)
    Some(entered) ->
      departures.landing(
        tables: session.settings.tables,
        quests: quest_log.view(log: entered.character.quests),
        creature_id: target.creature_id,
      )
  }
  let #(session, written) = counted(session:, now:, event:)
  case landing {
    Ok(place) -> #(
      connection_state.with_entered(session:, change: fn(entered) {
        world_entry.Entered(..entered, departing: Some(place))
      }),
      list.append(written, [
        OwnEffect(StartTimer(timer: departures.timer, after_ms: 0)),
      ]),
    )
    Error(departures.NotATerminal) | Error(departures.TravelClosed) -> #(
      session,
      written,
    )
  }
}

/// The session and what is written after the player did this to a creature, and then
/// after what that opened is counted as well (`settled`). A connection with no player
/// in the world counts nothing.
pub fn counted(
  session session: Session,
  now now: Now,
  event event: objective.Event,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  advanced_by(session:, now:, advancing: fn(entered) {
    objective.advance(
      log: entered.character.quests,
      tables: session.settings.tables,
      event:,
      reused: session.settings.reused_unit_objectives,
      scripts: session.settings.script_rows,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The session and what is written after a cast's QuestAdvanceObjective rows advanced the
/// player's objectives (genesis_prime/game/quest_advance), `with` the event of the cast's own
/// use or cast when it made one, and then after what that opened is counted as well
/// (`settled`). A connection with no player in the world counts nothing.
pub fn advanced(
  session session: Session,
  now now: Now,
  advances advances: List(quest_advance.Advance),
  with with: Option(objective.Event),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  advanced_by(session:, now:, advancing: fn(entered) {
    quest_advance.advance(
      log: entered.character.quests,
      tables: session.settings.tables,
      advances:,
      with:,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The session and what is written after `advancing` moved the log of the player in the
/// world, and after what that opened is counted as well (`settled`).
fn advanced_by(
  session session: Session,
  now now: Now,
  advancing advancing: fn(world_entry.Entered) -> objective.Advanced,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case connection_state.entered_of(session.status) {
    None -> #(session, [])
    Some(entered) -> {
      let advanced = advancing(entered)
      let settled = settle(session:, entered:, log: advanced.log, now:)
      told(
        session:,
        now:,
        before: entered.character.quests,
        advanced: objective.Advanced(
          log: settled.log,
          effects: list.append(advanced.effects, settled.effects),
        ),
      )
    }
  }
}

/// The session and what is written after what the player holds or the zone they stand
/// in changed: a pickup, a drop, a purchase, a sale, a move out of the counted
/// locations, a quest taken or a zone entered (`objective.settle`). A connection with no
/// player in the world counts nothing.
pub fn settled(
  session session: Session,
  now now: Now,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case connection_state.entered_of(session.status) {
    None -> #(session, [])
    Some(entered) ->
      told(
        session:,
        now:,
        before: entered.character.quests,
        advanced: settle(
          session:,
          entered:,
          log: entered.character.quests,
          now:,
        ),
      )
  }
}

/// `objective.settle` for the items the player holds and the zones they stand in.
fn settle(
  session session: Session,
  entered entered: world_entry.Entered,
  log log: quest_log.QuestLog,
  now now: Now,
) -> objective.Advanced {
  let tables = session.settings.tables
  objective.settle(
    log:,
    tables:,
    items: entered.character.items,
    zones: prerequisite_player.of(tables:, entered:).zones,
    place: movement.place(state: entered.movement),
    shown: entered.shown,
    numbers: session.settings.numbers,
    arrival_objectives: session.settings.arrival_objectives,
    scripts: session.settings.script_rows,
    held_objectives: session.settings.held_objectives,
    unix_ms: step.unix_milliseconds(now:),
    now_ms: now.monotonic_ms,
  )
}

/// The session keeping the log the rule returned and what is written for it: its
/// messages in the rule's order, then the quest deadline timer's move when the log's
/// earliest deadline moved.
fn told(
  session session: Session,
  now now: Now,
  before before: quest_log.QuestLog,
  advanced advanced: objective.Advanced,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let held = case connection_state.entered_of(session.status) {
    Some(entered) -> entered.character.buttons
    None -> set.new()
  }
  let buttons =
    objective.buttons(log: advanced.log, tables: session.settings.tables)
  // The server's completion of a quest sends nothing here: it is queued once, and
  // `connection/quest_turn_in.completing` takes it when the connection is back in the
  // world.
  let session =
    connection_state.with_entered(session:, change: fn(entered) {
      world_entry.Entered(
        ..entered,
        character: character.State(
          ..entered.character,
          quests: advanced.log,
          buttons:,
          completing: list.fold(
            advanced.effects,
            entered.character.completing,
            fn(queued, effect) {
              case effect {
                objective.CompleteByServer(quest_id:) ->
                  case list.contains(queued, quest_id) {
                    True -> queued
                    False -> list.append(queued, [quest_id])
                  }
                objective.SendProgress(..)
                | objective.SendState(..)
                | objective.ReleaseUnit(..) -> queued
              }
            },
          ),
        ),
      )
    })
  #(
    session,
    list.flatten([
      list.map(objective.frames(effects: advanced.effects), fn(frame) {
        connection_state.to_client(session, frame)
      }),
      // The buttons that closed are taken away and those that opened are given, after
      // the progress and state that closed or opened them.
      list.map(objective.button_changes(held:, now: buttons), fn(change) {
        connection_state.to_client(session, world_entry.button_frame(change:))
      }),
      list.map(
        deadline_timer.moved(
          before: quest_log.next_deadline(log: before),
          after: quest_log.next_deadline(log: advanced.log),
          now_ms: now.monotonic_ms,
        ),
        connection_state.deadline_timer_move(
          connection_state.quest_deadline_timer,
          _,
        ),
      ),
      // The used units go out of sight for everyone, after everything written.
      case connection_state.entered_of(session.status) {
        Some(entered) ->
          list.filter_map(advanced.effects, fn(effect) {
            case effect {
              objective.ReleaseUnit(unit_id:) ->
                Ok(connection_state.tells_the_map(
                  entered:,
                  request: client_connection.TellReleased(unit_id:),
                ))
              objective.SendProgress(..)
              | objective.SendState(..)
              | objective.CompleteByServer(..) -> Error(Nil)
            }
          })
        None -> []
      },
    ]),
  )
}
