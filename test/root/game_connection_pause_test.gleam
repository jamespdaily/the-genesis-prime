//// The rest's side of the claim made again with the player in the world: the link tells
//// the character `Pause` when Sessions ends and `Resume` when the claim is answered
//// (`genesis_prime/connection/world`, `genesis_prime/connection/state`). A table
//// of `Session -> Handled` rows. Expected values come from these places: the nine timers
//// of the stay are the ones the guard test `the_save_timer_is_cancelled_while_the_connection_
//// claims_again_and_started_on_the_claim_test` sees cancelled (2, 10, 11, 13 and 17) and
//// started again (the save timer's period is `place_save.save_period_ms`); with the claim's ask out
//// the shell takes no send or timer, so they wait in the mailbox for its answer (`ask_test`).

import character/world_entry_support
import genesis_prime/character/world_entry
import genesis_prime/connection/state.{
  type Session, Entering, FromCharacterSelect, InWorld, NotPlaying, Session,
  Waiting,
} as connection_state
import genesis_prime/connection/world as connection_world
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/link/character_select
import genesis_prime/link/link.{ClaimingSession, Playing, WaitingToClaim} as game_link
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/socket/exchange.{Asking, Continue, Done} as _
import genesis_prime/platform/step/step.{
  CancelTimer, ConnectionId, LogError, OwnEffect, StartTimer, TimerId,
}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/player/place_save
import genesis_prime/unit/exchange
import gleam/list
import gleam/option
import support/game_connection_support
import tools/owned_test

/// A session whose link is at `stage`, for the holds that read what the link is doing.
fn linked(session: Session, stage: game_link.Stage) -> Session {
  Session(
    ..session,
    linking: game_link.staged(
      settings: connection_state.link_settings(
        game_connection_support.settings(),
      ),
      connection: ConnectionId(1),
      cipher: game_connection_support.keyed(),
      stage:,
    ),
  )
}

fn at_claim(
  stage: fn(Holder, Int, game_link.Resume) -> game_link.Stage,
) -> game_link.Stage {
  stage(game_connection_support.holder(), 0, game_link.ResumePlaying)
}

fn selecting() -> game_link.Stage {
  game_link.InCharacterSelect(
    holder: game_connection_support.holder(),
    select: character_select.new(),
  )
}

fn playing(paused paused: Bool) -> Session {
  Session(
    ..game_connection_support.session_in(status: InWorld(
      holder: game_connection_support.holder(),
      character: world_entry_support.a_character(),
      unit: game_connection_support.the_unit(),
    )),
    paused:,
  )
}

fn entering() -> Session {
  let #(entry, _) =
    world_entry.take(
      account_id: AccountId(7),
      request: PlayCharacter(character_id: 42),
      now_unix_ms: 0,
    )
  game_connection_support.session_in(status: Waiting(
    holder: game_connection_support.holder(),
    on: Entering(entry:, from: FromCharacterSelect),
  ))
}

fn not_playing() -> Session {
  game_connection_support.session_in(status: NotPlaying)
}

/// The timers of the stay, the save timer first. The save retry's timer (19) is no stay timer:
/// the character's rule cancels a periodic wait and keeps an end's.
const stay_timers = [2, 10, 11, 13, 17, 21, 18, 23, 25, 27, 28, 30]

/// A timer of the connection that is no timer of the stay: a cast's, a strike's.
const another_timer = 1000

pub fn pause_and_resume_change_the_rests_timers_and_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  let now = world_entry_support.now()
  // Pause: the stay's timers are cancelled and the character is paused.
  let assert Continue(paused, cancelled) =
    connection_world.paused(session: playing(paused: False), now:)
    as "pausing a player in the world goes on"
  assert paused.paused as "the character is paused"
  assert cancelled
    == list.map(stay_timers, fn(timer) {
      OwnEffect(CancelTimer(TimerId(timer)))
    })
    as "the save, quest reset, quest deadline, item expiry, loot holder, challenge, daily login, who list, mail, commodity exchange, friend status and visit timers are cancelled"
  // A pause where no player is held has nothing to pause.
  let assert Continue(unchanged, []) =
    connection_world.paused(session: not_playing(), now:)
    as "pausing with no player does nothing"
  assert !unchanged.paused
  // A pause twice, or one while an ask is out (the shell takes no watch end then), is a bug
  // of the link: the connection ends with an error line.
  list.each(
    [#("a second pause", playing(paused: True)), #("an ask is out", entering())],
    fn(row) {
      let ended = connection_world.paused(session: row.1, now:)
      assert errors_logged(ended) == 1
        as { row.0 <> " is a bug that ends the connection" }
    },
  )
  // The rows of the claim: while it waits on its timer the client still holds the world, so a
  // send is taken (the guard test `a_pending_whisper_and_a_whisper_to_the_player_are_taken_while_
  // the_connection_claims_again_after_sessions_ended`); a stay timer that fires in either is a
  // bug, since the pause cancelled it.
  let holder = game_connection_support.holder()
  let rows = [
    #("running", linked(playing(paused: False), Playing(holder)), True, False),
    #(
      "paused, the claim waits on its timer",
      linked(playing(paused: True), at_claim(WaitingToClaim)),
      True,
      True,
    ),
    #(
      "paused, the claim's ask is out",
      linked(playing(paused: True), at_claim(ClaimingSession)),
      False,
      True,
    ),
    #("no player", linked(not_playing(), selecting()), False, False),
  ]
  list.each(rows, fn(row) {
    let #(name, session, takes_sends, paused) = row
    assert option.is_some(connection_state.held_in_the_world(session))
      == takes_sends
      as { name <> ": a send is taken unless the claim's ask is out" }
    list.each(stay_timers, fn(timer) {
      assert connection_state.stay_timer_fired_paused(
          session:,
          timer: TimerId(timer),
        )
        == paused
        as {
          name
          <> ": a timer of the stay that fires while paused is a bug: it was cancelled"
        }
    })
    assert !connection_state.stay_timer_fired_paused(
      session:,
      timer: TimerId(another_timer),
    )
      as { name <> ": another timer is no stay timer" }
  })
  // Resume: the timers start again and the character is no longer paused.
  let assert Continue(resumed, started) =
    connection_world.claimed_again(session: playing(paused: True), now:)
    as "resuming a paused player goes on"
  assert !resumed.paused as "the character is no longer paused"
  assert list.first(started)
    == Ok(OwnEffect(StartTimer(TimerId(2), place_save.save_period_ms)))
    as "the save timer starts first, with its period"
  assert option.is_some(connection_state.entered_of(resumed.status))
    as "the player is where it was"
  let assert Continue(unchanged, []) =
    connection_world.claimed_again(session: not_playing(), now:)
    as "resuming with no player does nothing"
  assert !unchanged.paused
  // A resume with no pause is a bug of the link.
  let ended =
    connection_world.claimed_again(session: playing(paused: False), now:)
  assert errors_logged(ended) == 1
    as "a resume with no pause is a bug that ends the connection"
}

/// How many error lines the step's effects log: a bug ends the connection with one.
fn errors_logged(handled: exchange.Handled(Session)) -> Int {
  let effects = case handled {
    Continue(effects:, ..) | Asking(effects:, ..) | Done(effects:, ..) ->
      effects
  }
  list.count(effects, fn(effect) {
    case effect {
      step.Log(line) -> line.level == LogError
      OwnEffect(..) | step.Watch(..) | step.Unwatch(..) | step.Stop -> False
    }
  })
}
