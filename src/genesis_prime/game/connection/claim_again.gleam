//// The claim on Sessions made again with the player in the world (genesis_prime/
//// game/connection): the rest's half of the claim, until the link pauses and
//// resumes the character (`Pause`, `Resume`).
////
//// - **Sessions ending** while the player is in the world: the player's save, quest reset,
////   quest deadline and item expiry timers are cancelled (`stay_timers_cancelled`) and the
////   connection waits on the claim timer, then claims again (`ClaimingAgain`), with the
////   frames it holds waiting for the answer. `Claimed` starts the timers again
////   (`connection/world.claimed_again`); `TakenOver` ends the connection after the save of
////   the player's place; Sessions not running is waited out up to `claim_retries` times.
//// - **The map's end**, in any of the three statuses that hold the player in the world,
////   tells the client the server failed (0x036A reason 8) after the save.
//// - The claim, the wait and the timer are the link's (genesis_prime/game/link): its
////   constants name the watch and the timer, and its stages hold the same claim with no player.

import genesis_prime/account_session
import genesis_prime/client_connection.{
  type Answer, AskSessions, Done, FromHandOff, FromMap, FromSessions, FromStore,
}
import genesis_prime/game/connection/state.{
  type Session, Buying, ClaimingAgain, EnteringWorld, Granting, InWorld,
  LeavingMap, MovingItem, NotPlaying, SavingPlace, Selling, Session,
  SpendingCharge, Summoning, TurningIn, WaitingToClaimAgain,
} as connection_state
import genesis_prime/game/connection/world as connection_world
import genesis_prime/game/link as game_link
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/disconnect_reason.{
  AccountDisconnected, LostUserServer,
}
import genesis_prime/step.{
  type Now, type Outcome, type TimerId, type WatchId, LogInfo, LogWarning,
  OwnEffect, StartTimer, Unwatch, Watch,
}
import gleam/list

/// Sessions' answer to the claim made again: `Claimed` puts the player back where it was
/// and the timers start again; `TakenOver` means a newer login holds the slot, so the
/// connection ends as a takeover does. Sessions not running is waited out up to
/// `claim_retries` times, with the watch dropped; any other failure tells the client the
/// server failed, as the store's do.
pub fn claim_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  retries retries: Int,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  case outcome {
    step.Answer(FromSessions(account_session.Claimed)) ->
      connection_world.claimed_again(session:, now:, holder:, entered:)
    step.Answer(FromSessions(account_session.TakenOver)) ->
      taken_over(session:, now:)
    step.Answer(FromStore(..))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromMap(..)) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: "Sessions' answer is none a claim gets",
      )
    step.NotRunning if retries < game_link.claim_retries ->
      Done(
        Session(
          ..session,
          status: WaitingToClaimAgain(holder:, entered:, retries: retries + 1),
        ),
        [
          Unwatch(watch: game_link.sessions_watch),
          OwnEffect(StartTimer(
            timer: game_link.claim_timer,
            after_ms: game_link.claim_wait_ms,
          )),
        ],
      )
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text: client_connection.without_answer(who: "Sessions", outcome:),
      )
    // The stop that cut the claim short comes as the shell's next input and
    // saves the player, so the player goes back to the world.
    step.StoppedWaiting ->
      Done(Session(..session, status: InWorld(holder:, entered:)), [])
  }
}

/// A newer login of the account holds the session: the client is told its account was
/// disconnected (0x036A reason 19) and the connection ends, after the save of the player's
/// place.
fn taken_over(
  session session: Session,
  now now: Now,
) -> client_connection.Handled(Session) {
  connection_state.told(
    session:,
    now:,
    reason: AccountDisconnected,
    level: LogInfo,
    text: game_link.taken_over_text,
  )
}

/// The end of a watch while the player is in the world: Sessions' starts the wait on the
/// claim timer, with the stay's timers cancelled; the player's map's tells the client the
/// server failed; any other is a watch the rule did not open.
pub fn watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> client_connection.Handled(Session) {
  case session.status, watch {
    InWorld(holder:, entered:), id if id == game_link.sessions_watch ->
      Done(
        Session(
          ..session,
          status: WaitingToClaimAgain(holder:, entered:, retries: 0),
        ),
        list.append(connection_state.stay_timers_cancelled(), [
          OwnEffect(StartTimer(
            timer: game_link.claim_timer,
            after_ms: game_link.claim_wait_ms,
          )),
        ]),
      )
    InWorld(..), id
    | ClaimingAgain(..), id
    | WaitingToClaimAgain(..), id
      if id == connection_state.map_watch
    ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text: "the map the player is in ended",
      )
    InWorld(..), _
    | ClaimingAgain(..), _
    | WaitingToClaimAgain(..), _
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

/// The claim timer fired with the player in the world: the connection claims again.
/// A timer the rule did not start, or one that fires when the connection is not waiting
/// on it, is a bug.
pub fn claim_wait_over(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> client_connection.Handled(Session) {
  case session.status {
    WaitingToClaimAgain(holder:, entered:, retries:)
      if timer == game_link.claim_timer
    ->
      connection_state.ask(
        session: Session(
          ..session,
          status: ClaimingAgain(holder:, entered:, retries:),
        ),
        now:,
        request: AskSessions(account_session.Claim(
          account: holder.account_id,
          connection: client_connection.connection(session.link),
        )),
        before: [Watch(watch: game_link.sessions_watch, target: step.Sessions)],
      )
    WaitingToClaimAgain(..)
    | ClaimingAgain(..)
    | InWorld(..)
    | NotPlaying
    | EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | SpendingCharge(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "a timer the rule did not start fired",
      )
  }
}

/// What Sessions sent the connection while the player is in the world: `TakenOver` ends
/// it as a takeover does; `Claimed` is an answer, never sent, and is a bug.
pub fn sessions_sent(
  session session: Session,
  now now: Now,
  message message: account_session.Outgoing,
) -> client_connection.Handled(Session) {
  case message {
    account_session.TakenOver -> taken_over(session:, now:)
    account_session.Claimed ->
      connection_state.end_for(
        session:,
        now:,
        text: "Sessions sent an answer as a message",
      )
  }
}
