//// The rewards that are claimed: the daily login, a reward track's milestones and a
//// challenge's.

import genesis_prime/character/challenge/challenge
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Breaks, Ends, Log, MovesDeadline, OfChallenge, StartsDailyLoginTimer,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/daily_login
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/character/reward/contract_track.{
  type TrackOwner, TrackOwner,
}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type Now, LogDebug, LogError, LogWarning,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer
import gleam/int
import gleam/list
import gleam/option.{type Option, None}

/// The answer to an ask of this feature (`character_ask.RewardReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.RewardReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadClaimingDailyLogin(placed:, answer:) ->
      daily_login_answered(state:, rules:, now:, placed:, answer:)
    character_ask.ReadClaimingRewardTrack(grow:, credits_held:, answer:) ->
      reward_track_claim_answered(
        state:,
        rules:,
        now:,
        grow:,
        credits_held:,
        answer:,
      )
  }
}

/// The account's daily login row at `now`, with the day counted, and the rewards the client
/// counts (`daily_login.counted`).
fn login_counted(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(daily_login.Reward)) {
  let rewards = daily_login.rewards(tables: rules.tables)
  let held =
    daily_login.counted(
      held: state.daily_login,
      unix_ms: step.unix_milliseconds(now:),
      last_day: daily_login.last_day(rewards:),
    )
  #(State(..state, daily_login: held), rewards)
}

/// The frame of the account's daily login state as the client's window reads it at `now`.
fn login_update_frame(state state: State, now now: Now) -> Frame {
  daily_login.update_frame(update: daily_login.update(
    held: state.daily_login,
    unix_ms: step.unix_milliseconds(now:),
  ))
}

/// The state of the window and the result `result` of the claim's operation, for a claim that
/// saved nothing.
fn login_refused(
  state state: State,
  now now: Now,
  result result: Int,
) -> #(State, List(Out)) {
  character_step.event_outs(
    state:,
    told: Told(..character_step.quiet, frames: [
      login_update_frame(state:, now:),
      daily_login.result_frame(
        operation: daily_login.operation_request_rewards,
        result:,
      ),
    ]),
  )
}

/// The frames written, then the timer for the next login day.
fn login_told(
  state state: State,
  now now: Now,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, written) = character_step.writing(state:, frames:)
  let #(state, tail, _) =
    character_step.tail_outs(state:, told: character_step.quiet)
  #(
    state,
    list.flatten([
      written,
      [
        StartsDailyLoginTimer(
          after_ms: daily_login.ms_to_next_day(unix_ms: step.unix_milliseconds(
            now:,
          )),
        ),
      ],
      tail,
    ]),
  )
}

/// The player entered the world: the day is counted, the state sent and the timer set for the
/// next UTC midnight. A player the state was already sent to in this stay (a rejoin after the
/// Holocrypt, a resume) is sent it again only when a day was counted meanwhile; the client keeps
/// the window's state across the join, so the timer alone starts again.
pub fn daily_login_entered(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let held = state.daily_login
  let #(state, _) = login_counted(state:, rules:, now:)
  let frames = case state.daily_login_told && state.daily_login == held {
    True -> []
    False -> [login_update_frame(state:, now:)]
  }
  login_told(state: State(..state, daily_login_told: True), now:, frames:)
}

/// The day timer fired. Before the entry told the player nothing is counted or written, for the
/// entry counts the day itself; after it the new day is counted and the state sent again.
pub fn daily_login_due(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  case state.daily_login_told {
    False -> #(state, [])
    True -> {
      let #(state, _) = login_counted(state:, rules:, now:)
      login_told(state:, now:, frames: [login_update_frame(state:, now:)])
    }
  }
}

/// The client's 0x78F: the day is counted at the claim's time (the client's own timer may have
/// counted it first), and every waiting day is claimed. No day waiting is answered with the state
/// and GenericFail; else the store saves the claim and the answer tells the client.
pub fn daily_login_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let #(state, rewards) = login_counted(state:, rules:, now:)
  case inventory.size(items: state.items, tables: rules.tables) {
    Ok(size) -> daily_login_claim_asked(state:, rules:, now:, rewards:, size:)
    Error(refusal) -> #(state, [
      Ends(
        level: LogError,
        text: "the claim of the daily login days, whose bags are not read: "
          <> inventory.describe(refusal:),
      ),
    ])
  }
}

/// The claim of the waiting days against the bags of `size` slots.
fn daily_login_claim_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  rewards rewards: List(daily_login.Reward),
  size size: Int,
) -> #(State, List(Out)) {
  let unix_ms = step.unix_milliseconds(now:)
  let claim =
    daily_login.claim(
      rewards:,
      held: state.daily_login,
      bags: state.items,
      place: fn(bags, item2_id, amount) {
        item_placement.place(
          tables: rules.tables,
          items: bags,
          size:,
          item2_id: Item2Id(item2_id),
          amount:,
          item_flags: 0,
          unix_ms:,
        )
      },
    )
  case claim {
    Error(daily_login.NothingWaiting) ->
      login_refused(state:, now:, result: daily_login.result_generic_fail)
    Ok(claim) -> {
      let #(state, asked) =
        character_step.asks_store(
          state:,
          request: store.Items(store.ClaimDailyLogin(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            expected_claimed_through: state.daily_login.claimed_through,
            daily_login: claim.daily_login,
            placed: claim.placed,
            held_days: claim.held_days,
          )),
          kind: character_ask.ClaimingDailyLogin(placed: claim.placed),
        )
      // An item the tables do not read keeps its day with the account, and the log says so.
      #(state, list.append(list.map(claim.unread, unread_day_log), asked))
    }
  }
}

/// The error line for a plain login day whose reward item the tables do not read.
fn unread_day_log(unread: daily_login.UnreadDay) -> Out {
  Log(
    level: LogError,
    text: "the claim of daily login day "
      <> int.to_string(unread.login_day)
      <> ", whose reward item "
      <> int.to_string(unread.item2_id)
      <> " is not read, so the day stays in the account's inventory: "
      <> unread.text,
  )
}

/// The store answered a daily login claim. Saved: the stacks the claim made and grew join the
/// bags, and the client is told the items, the row and the result Ok. A claim another sitting
/// made first leaves the bags alone: the row the store holds (with today counted) is sent with
/// the result AlreadyClaimed. A claim the store did not save ends the connection, the state kept.
pub fn daily_login_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  placed placed: List(store.Placed),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let unix_ms = step.unix_milliseconds(now:)
  case answer {
    store.DailyLoginClaimed(
      made:,
      daily_login: held,
      held_items:,
      account_currencies:,
    ) -> {
      let #(state, added) =
        holding_step.account_items_added(
          state: State(..state, daily_login: held),
          rules:,
          added: held_items,
          account_currencies:,
        )
      holding_step.claim_saved(
        state:,
        now:,
        seq: None,
        grow: list.flat_map(placed, fn(one) { one.grow }),
        made:,
        frames: daily_login.claimed_frames(
          tables: rules.tables,
          placed:,
          made:,
          held:,
          added:,
          unix_ms:,
        ),
      )
    }
    store.DailyLoginAlreadyClaimed(daily_login: stored) -> {
      // The stored row is counted for today as the character's own row is, with the cap of the
      // last reward day, not the character's own count.
      let #(state, _) =
        login_counted(state: State(..state, daily_login: stored), rules:, now:)
      login_refused(state:, now:, result: daily_login.result_already_claimed)
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the claim of the daily login days",
        answer:,
        held: "the account's daily login or the bags",
        asked: "a daily login claim",
      )
  }
}

/// The client's 0x7CE: the claim of a reward track milestone. `contract_track.claim` holds the
/// client's own check (`RewardTrackCanClaim`) and what the tables give; a claim it refuses is
/// logged and answered with nothing, as the client sends no such claim. The client's check does
/// not test the bags, so a claim of an item the bags have no room for is sent: it is answered
/// with the 0x106 code 27 (a full bag) as a quest turn-in is, a marked guess, as the client holds
/// no answer for it, and nothing changes. A claim that passes is saved by the store, the item and
/// the credits with the milestone's bit, and the client is told when the store answers. A fault
/// of the server's own data (bags or an item it does not read, a track the tables give no reward
/// for, a currency it does not pay) is logged as an error; the bags not read end the connection
/// as the daily login's claim does.
pub fn reward_track_claim_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reward_id reward_id: Int,
  choice_index choice_index: Int,
) -> #(State, List(Out)) {
  let refused = fn(level, text) {
    #(state, [Log(level:, text: "the reward track claim: " <> text)])
  }
  let credits_held = currency.credits(currencies: state.currencies)
  case
    contract_track.claim(
      tables: rules.tables,
      owner: track_owner(state:),
      held: state.reward_tracks,
      reward_id:,
      choice_index:,
      credits_held:,
    )
  {
    Error(why) ->
      refused(
        case why {
          contract_track.NotJudged(..) | contract_track.CurrencyNotRead(..) ->
            LogError
          contract_track.NoSuchReward(..)
          | contract_track.NotSentToThisCharacter(..)
          | contract_track.AlreadyClaimed(..)
          | contract_track.CostNotReached(..)
          | contract_track.NoSuchChoice(..)
          | contract_track.ChoiceNotRead(..) -> LogWarning
        },
        contract_track.refusal_text(refusal: why),
      )
    Ok(claim) -> {
      let asked = fn(reward, grow) {
        character_step.asks_store(
          state:,
          request: store.Items(store.ClaimRewardTrack(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            expected_claimed_mask: claim.expected_mask,
            row: claim.row,
            reward:,
            credits_held:,
            credits_after: claim.credits_after,
          )),
          kind: character_ask.ClaimingRewardTrack(grow:, credits_held:),
        )
      }
      case claim.choice {
        contract_track.ChosenAccountItem(account_item_id:) ->
          asked(store.TrackAccountItem(account_item_id:), [])
        contract_track.ChosenItem(item2_id:, amount:) ->
          holding_step.placed_item(
            state:,
            rules:,
            now:,
            seq: None,
            item2_id: Item2Id(item2_id),
            amount:,
            item_flags: 0,
            named: "the reward track claim",
            then: fn(placed) { asked(store.TrackItem(placed:), placed.grow) },
          )
      }
    }
  }
}

/// The store answered a reward track claim. Saved: the item joins the bags, or the entry the
/// account's inventory, the credits and the track's row are held as saved, and the client is told
/// the item or the entry, the credits when they rose and the track's state. A bit another sitting
/// stored first leaves the bags and the credits alone: the stored row is held and sent. A claim the
/// store did not save ends the connection, the state kept.
pub fn reward_track_claim_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  grow grow: List(store.StackGrowth),
  credits_held credits_held: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let with_row = fn(state: State, row: store.HeldRewardTrack) {
    State(
      ..state,
      reward_tracks: holding_step.with_reward_track(
        tracks: state.reward_tracks,
        row:,
      ),
    )
  }
  case answer {
    store.RewardTrackClaimed(
      made:,
      credits:,
      row:,
      held_items:,
      account_currencies:,
    ) -> {
      let #(state, added) =
        holding_step.account_items_added(
          state: State(
            ..with_row(state, row),
            currencies: currency.with_amount(
              currencies: state.currencies,
              currency_type_id: currency.credits_type,
              total: credits,
            ),
          ),
          rules:,
          added: held_items,
          account_currencies:,
        )
      holding_step.claim_saved(
        state:,
        now:,
        seq: None,
        grow:,
        made:,
        frames: contract_track.claimed_frames(
          tables: rules.tables,
          grow:,
          made:,
          added:,
          credits_before: credits_held,
          credits_after: credits,
          row:,
          now_unix_ms: step.unix_milliseconds(now:),
        ),
      )
    }
    store.RewardTrackAlreadyClaimed(row:) -> {
      let #(state, told) =
        character_step.event_outs(
          state: with_row(state, row),
          told: Told(..character_step.quiet, frames: [
            contract_track.progress_frame(row:),
          ]),
        )
      #(state, told)
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      holding_step.items_answer_ends(
        state:,
        named: "the claim of a reward track milestone",
        answer:,
        held: "the bags, the credits or the track's mask",
        asked: "a reward track claim",
      )
  }
}

/// The client's choice about a challenge (0x00C5): a choice the state does not allow gets no frame,
/// and a choice the client's own code never sends ends the connection.
pub fn challenge_chosen(
  state state: State,
  rules rules: Rules,
  now now: Now,
  challenge_id challenge_id: Int,
  choice choice: Int,
) -> #(State, List(Out)) {
  case
    challenge.chosen(
      tables: rules.tables,
      book: state.challenges,
      owner: track_owner(state:),
      now_ms: now.monotonic_ms,
      challenge_id:,
      choice:,
    )
  {
    challenge.Taken(step:) ->
      challenge_stepped(
        state:,
        now:,
        before: challenge.next_deadline(state.challenges),
        step:,
      )
    challenge.Refused(why:) -> #(state, [
      Log(
        level: LogDebug,
        text: "a challenge choice "
          <> int.to_string(choice)
          <> " for challenge "
          <> int.to_string(challenge_id)
          <> " was refused: "
          <> why,
      ),
    ])
    challenge.Malformed(why:) -> #(state, [
      Breaks(
        text: "a challenge choice "
        <> int.to_string(choice)
        <> " for challenge "
        <> int.to_string(challenge_id)
        <> " the client's own code does not send: "
        <> why,
      ),
    ])
  }
}

/// The book a challenge step left, its frames, the deadline timer moved from the deadline `before`
/// (none when the timer has just fired) to the book's, and a line for the log of each reward that
/// could not be sent.
pub fn challenge_stepped(
  state state: State,
  now now: Now,
  before before: Option(Int),
  step step: challenge.Step,
) -> #(State, List(Out)) {
  let state = State(..state, challenges: step.book)
  let #(state, written) = character_step.writing(state:, frames: step.frames)
  let moves =
    deadline_timer.moved(
      before:,
      after: challenge.next_deadline(step.book),
      now_ms: now.monotonic_ms,
    )
  #(
    state,
    list.flatten([
      written,
      list.map(moves, fn(move) { MovesDeadline(timer: OfChallenge, move:) }),
      list.map(step.unsent, fn(text) { Log(level: LogWarning, text:) }),
    ]),
  )
}

/// The character the reward track of a completed challenge is chosen for.
pub fn track_owner(state state: State) -> TrackOwner {
  TrackOwner(
    character_number: store.character_id_number(state.loaded.character_id),
    class_id: state.loaded.class_id.value,
    faction_id: state.loaded.faction_id,
  )
}

/// A zone the client reported: its challenges are the client's list.
pub fn challenge_entered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  world_zone_id world_zone_id: Int,
) -> #(State, List(Out)) {
  challenge_stepped(
    state:,
    now:,
    before: challenge.next_deadline(state.challenges),
    step: challenge.entered_zone(
      tables: rules.tables,
      book: state.challenges,
      owner: track_owner(state:),
      now_ms: now.monotonic_ms,
      world_zone_id:,
    ),
  )
}

/// The challenges' timer ran out.
pub fn challenge_timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  challenge_stepped(
    state:,
    now:,
    before: None,
    step: challenge.timer_due(
      tables: rules.tables,
      book: state.challenges,
      owner: track_owner(state:),
      now_ms: now.monotonic_ms,
    ),
  )
}
