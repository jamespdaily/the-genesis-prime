//// The character's path: its missions, rewards and experience, and the unlock and change of
//// a path.
////
//// ```
////   Forwarded(seq, PathUnlock, facts) ─▶ path_window.decide: a path above 3 ─▶ a log line, no frame;
////        a refusal ─▶ Settled(one 0x06BE); allowed ─▶ Ask(Unlocking) (one store request: the mask
////        and the token debit); its answer: CurrencySet ─▶ Settled(0x0967, 0x06BE(0, new mask));
////        ItemsNotSaved and SaveRefused ─▶ Ends, the state kept
////   Forwarded(seq, PathChange, facts) ─▶ path_window.decide_change: a path above 3 ─▶ a log line,
////        no frame; a refusal ─▶ Settled(one 0x06B3 with the code); allowed ─▶ Ask(Changing) (one
////        store request: the path, the time and, when the cooldown runs, the token debit); its
////        answer: CurrencySet (a paid change) or ItemsSaved (a free one) ─▶ Copy(Path), then at
////        the unit's Applied Settled(0x06B3(0), 0x0967 when paid, 0x06BC, the path log of the
////        zone); the other answer, ItemsNotSaved and SaveRefused ─▶ Ends, the state kept
//// ```

import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/chat/chat
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/character/loot_step
import genesis_prime/character/path_gain
import genesis_prime/character/path_mission
import genesis_prime/character/path_reward
import genesis_prime/character/path_window
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/path_change_request
import genesis_prime/data/message/path_place_request.{type PathPlaceRequest}
import genesis_prime/data/world/start_place
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/player/path_log
import genesis_prime/shared/unit/copy.{PathChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The answer to an ask of this feature (`character_ask.PathReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.PathReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadUnlocking(unlock:, seq:, answer:) ->
      unlock_answered(state:, unlock:, seq:, answer:)
    character_ask.ReadChanging(change:, seq:, place:, answer:) ->
      change_answered(state:, rules:, change:, seq:, place:, answer:)
    character_ask.ReadClaimingPathReward(path_reward_id:, grow:, answer:) ->
      path_reward_answered(
        state:,
        rules:,
        now:,
        path_reward_id:,
        grow:,
        answer:,
      )
    character_ask.ReadSavingPathMissions(
      missions:,
      path_experience:,
      total:,
      answer:,
    ) ->
      path_missions_answered(
        state:,
        missions:,
        path_experience:,
        total:,
        answer:,
      )
  }
}

/// The path episode of the zone the client reported, sent with its missions' stored progress
/// when the client does not hold it, then named current (`path_log.zone_frames`).
pub fn path_episode_entered(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
  world_zone_id world_zone_id: Int,
) -> #(State, List(Out)) {
  let entered =
    path_log.entry(
      tables: rules.tables,
      path: state.loaded.path,
      world_id: start_place.world_id(place),
      world_zone_id:,
      faction: state.loaded.faction_id,
      held: state.path_book.held,
      stored: state.path_book.rows,
    )
  // The client is told which episode is current only when that changes. The entry's warnings
  // are the ones its world entry has logged, so a zone report logs none.
  let named = path_log.current_episode(paths: entered)
  let told = case named == state.path_book.current {
    True -> path_log.PathLog(..entered, current: None)
    False -> entered
  }
  let book =
    path_mission.Book(
      ..state.path_book,
      held: entered.held,
      current: option.or(named, state.path_book.current),
    )
  character_step.writing(
    state: bounties_judged(state: State(..state, path_book: book), rules:),
    frames: path_log.zone_frames(paths: told),
  )
}

/// The bounties of the episodes held judged against the quests done, the progress queued with
/// the kills' and uses'. It is judged when a quest is completed, when an episode is entered, when
/// the path is changed and at an entry, so a quest done before its episode counts.
pub fn bounties_judged(state state: State, rules rules: Rules) -> State {
  let book =
    path_mission.bounties(
      tables: rules.tables,
      path: state.loaded.path,
      faction: state.loaded.faction_id,
      book: state.path_book,
      quest_done: quest_log.is_completed(log: state.quests, quest_id: _),
    )
  State(..state, path_book: book)
}

/// The client's 0xF3: a claim of a place of a vista, a staking claim's scout or a cache.
/// `path_mission.placed` checks it against the place the unit reports, and a claim that passes
/// is queued with the path's other progress and saved at the end of the input; one refused is
/// logged and answered with nothing, as the client changes no progress of its own.
pub fn path_place_claimed(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: PathPlaceRequest,
) -> #(State, List(Out)) {
  let asker = character_step.asker_of(state:, rules:, place: facts.place)
  case
    path_mission.placed(
      tables: rules.tables,
      path: state.loaded.path,
      faction: state.loaded.faction_id,
      book: state.path_book,
      claim: path_mission.Claim(
        mission_id: request.path_mission_id,
        node: request.node,
      ),
      stand: facts.place,
      dead: facts.life.dead,
      prerequisite_holds: prerequisite_held(rules:, asker:),
    )
  {
    Ok(path_book) ->
      character_step.intent_settled(
        state: State(..state, path_book:),
        seq:,
        before: [],
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
    Error(refusal) ->
      character_step.intent_dropped(
        state:,
        seq:,
        text: "the claim of place "
          <> int.to_string(request.node)
          <> " of path mission "
          <> int.to_string(request.path_mission_id)
          <> " is refused: "
          <> path_mission.refusal_text(refusal:),
      )
  }
}

/// Whether a Prerequisite row holds for the asker, for the path's missions and rewards.
fn prerequisite_held(
  rules rules: Rules,
  asker asker: quest.Asker,
) -> fn(Int) -> Bool {
  fn(prerequisite_id) {
    quest.prerequisite_holds(tables: rules.tables, prerequisite_id:, asker:)
    == Ok(Nil)
  }
}

/// The kills and uses counted toward the path missions, their changed rows queued for the end
/// of the input (`path_missions_started`). Kills and uses that move no mission queue nothing,
/// so they fire no completion.
pub fn path_subjects_owed(
  state state: State,
  rules rules: Rules,
  subjects subjects: List(path_mission.Subject),
) -> State {
  use <- bool.guard(when: subjects == [], return: state)
  let book =
    path_mission.owing(
      tables: rules.tables,
      path: state.loaded.path,
      faction: state.loaded.faction_id,
      book: state.path_book,
      beaconed: rules.beaconed_missions,
      subjects:,
    )
  State(..state, path_book: book)
}

/// The path missions the kills and uses of the input move, taken after the achievements and
/// before the drops: one save of their rows, with the path experience of those completed
/// (`path_gain.add`). A batch that moves none goes on to the drops in the same step.
pub fn path_missions_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let missions = state.path_book.owed
  let state =
    State(..state, path_book: path_mission.Book(..state.path_book, owed: []))
  case missions {
    [] -> path_rewards_started(state:, rules:, now:, facts:)
    _ -> {
      let #(path_experience, total) = case
        path_gain.add(
          tables: rules.tables,
          path: state.loaded.path,
          held: state.path_experience,
          amount: path_mission.completions(changes: missions)
            * path_mission.experience(tables: rules.tables),
        )
      {
        path_gain.Added(path_experience:, total:) -> #(
          path_experience,
          Some(total),
        )
        path_gain.AddedNothing(..) -> #(state.path_experience, None)
      }
      character_step.asks_store(
        state:,
        request: store.PathMissions(store.SavePathMissions(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          missions:,
          path_experience:,
        )),
        kind: character_ask.SavingPathMissions(
          missions:,
          path_experience:,
          total:,
        ),
      )
    }
  }
}

/// The store answered a save of path mission rows. A saved row, and one already stored (the
/// client may not hold it), is held and told: a 0x6BB for each mission, by id, then the 0x1AA
/// of the path's new total (their order is a marked guess). A save a later login holds the
/// character against, and one the database refused, tell nothing and change nothing.
pub fn path_missions_answered(
  state state: State,
  missions missions: List(store.HeldPathMission),
  path_experience path_experience: store.PathExperience,
  total total: Option(Int),
  answer answer: store.PathMissionsAnswer,
) -> #(State, List(Out)) {
  let named = path_mission.save_named(missions:)
  let told = fn(logs) {
    let book = state.path_book
    let #(state, written) =
      character_step.writing(
        state: State(
          ..state,
          path_book: path_mission.Book(
            ..book,
            rows: path_mission.applied(rows: book.rows, changes: missions),
          ),
          path_experience:,
          path_rewards: case path_mission.completions(changes: missions) {
            0 -> state.path_rewards
            _ -> path_reward.to_look(owing: state.path_rewards)
          },
        ),
        frames: list.append(
          list.map(missions, fn(row) {
            path_log.update_frame(progress: path_log.progress_of(row:))
          }),
          case total {
            Some(total) -> [character_frame.path_experience_frame(total:)]
            None -> []
          },
        ),
      )
    #(state, list.append(logs, written))
  }
  case answer {
    store.PathRewardPaid(..) ->
      panic as "a save of path missions is not answered as a paid reward"
    store.PathMissionsSaved -> told([])
    store.PathMissionsAlreadyStored ->
      told([
        character_step.already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.PathMissionsNotHeld -> #(state, [
      character_step.not_held_log(named:, holder: "a later login"),
    ])
    store.PathMissionsRefused(constraint:) -> #(state, [
      character_step.refused_log(named:, constraint:, undone: "saved"),
    ])
  }
}

/// The reason a path reward's item is shown for (Item.CodeEnumItemUpdateReason 11,
/// PathReward).
const path_reward_reason = 11

/// What the path owes the character, worked out when there is a reason (`path_reward.looks`),
/// after the path mission save and before the drops: the titles are queued with the others, and
/// the first item that has room is asked of the store. One item is asked at a time, and its
/// answer looks again. When no owed item has room the client is told the bags are full, once,
/// and the items are tried again when what the character holds changes.
fn path_rewards_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(
    when: !path_reward.looks(owing: state.path_rewards, items: state.items),
    return: fn() { loot_step.loot_started(state:, rules:, now:, facts:) },
  )
  let due =
    path_reward.due(
      tables: rules.tables,
      experience: state.path_experience,
      rows: state.path_book.rows,
      faction: state.loaded.faction_id,
      paid: state.path_rewards.paid,
      owned: state.titles,
      holds: prerequisite_held(
        rules:,
        asker: character_step.asker_of(state:, rules:, place: facts.place),
      ),
    )
  let titles_owed = list.unique(list.append(state.titles_owed, due.titles))
  let state =
    State(
      ..state,
      titles_owed:,
      path_rewards: path_reward.looked(owing: state.path_rewards),
    )
  use <- bool.lazy_guard(when: due.items == [], return: fn() {
    loot_step.loot_started(state:, rules:, now:, facts:)
  })
  case inventory.size(items: state.items, tables: rules.tables) {
    Error(why) ->
      holding_step.bags_not_read(state:, named: "the path's rewards", why:)
    Ok(size) ->
      case
        path_reward.first_fit(
          tables: rules.tables,
          rewards: due.items,
          items: state.items,
          size:,
          unix_ms: step.unix_milliseconds(now:),
        )
      {
        Ok(#(reward, placed)) ->
          character_step.asks_store(
            state: State(
              ..state,
              path_rewards: path_reward.offered(owing: state.path_rewards),
            ),
            request: store.PathMissions(store.ClaimPathReward(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              path_reward_id: reward.path_reward_id,
              placed:,
            )),
            kind: character_ask.ClaimingPathReward(
              path_reward_id: reward.path_reward_id,
              grow: placed.grow,
            ),
          )
        Error(failures) ->
          path_rewards_kept(state:, rules:, now:, facts:, failures:)
      }
  }
}

/// No owed item could be placed: an item the tables do not read is logged as an error, and
/// full bags are remembered with what they hold and told once.
fn path_rewards_kept(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  failures failures: List(#(path_reward.ItemReward, item_placement.Failure)),
) -> #(State, List(Out)) {
  let unread =
    list.filter_map(failures, fn(one) {
      case one.1 {
        item_placement.Unread(text:) ->
          Ok(Log(
            level: LogError,
            text: "path reward "
              <> int.to_string({ one.0 }.path_reward_id)
              <> ": the item is not read: "
              <> text,
          ))
        item_placement.NoRoom -> Error(Nil)
      }
    })
  let full = list.any(failures, fn(one) { one.1 == item_placement.NoRoom })
  let #(state, told) = case full {
    False -> #(state, [])
    True -> {
      let #(path_rewards, untold) =
        path_reward.full(owing: state.path_rewards, items: state.items)
      let kept = State(..state, path_rewards:)
      case untold {
        False -> #(kept, [])
        True ->
          character_step.writing(state: kept, frames: [
            character_frame.generic_error_frame(code: inventory.inventory_full),
          ])
      }
    }
  }
  let #(state, started) = loot_step.loot_started(state:, rules:, now:, facts:)
  #(state, list.flatten([unread, told, started]))
}

/// The store answered the claim of a path reward's item. Paid: the item joins the bags and the
/// client is told it, and the next owed one is looked for. A ledger that held the row already
/// has an item the bags held here lack, and a claim not held means a later login or a stack not
/// as held, so both end the connection and the next play loads the bags anew. A claim the
/// database refused changed nothing: play goes on and it is owed again at the next play.
pub fn path_reward_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  path_reward_id path_reward_id: Int,
  grow grow: List(store.StackGrowth),
  answer answer: store.PathMissionsAnswer,
) -> #(State, List(Out)) {
  let named = "the claim of path reward " <> int.to_string(path_reward_id)
  case answer {
    store.PathRewardPaid(made:) ->
      holding_step.claim_saved(
        state: State(
          ..state,
          path_rewards: path_reward.paid(
            owing: state.path_rewards,
            path_reward_id:,
          ),
        ),
        now:,
        seq: None,
        grow:,
        made:,
        frames: item_frame.placed_frames(
          tables: rules.tables,
          made:,
          grow:,
          now_unix_ms: step.unix_milliseconds(now:),
          reason: path_reward_reason,
        ),
      )
    store.PathMissionsAlreadyStored -> #(state, [
      Ends(
        level: LogWarning,
        text: named
          <> ": an earlier claim made the item, and the bags held here lack it",
      ),
    ])
    store.PathMissionsNotHeld -> #(state, [
      Ends(
        level: LogWarning,
        text: named
          <> ": a later login holds the character, or a stack is not as the server held it",
      ),
    ])
    store.PathMissionsRefused(constraint:) -> #(state, [
      character_step.refused_log(named:, constraint:, undone: "given"),
    ])
    store.PathMissionsSaved ->
      panic as "a path reward's claim is not answered as a save of path missions"
  }
}

/// The client's 0x06BD for `path`, decided by `path_window.decide` against the combat fact the
/// unit forwarded with it, the character's mask and its Service Token total: a path the client
/// never asks for is logged and answered with nothing, a refusal is one 0x06BE with the code
/// and the whole mask, and an allowed unlock asks the store to set the mask and debit the cost
/// together, the intent staying unsettled until the answer.
pub fn path_unlock_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  path path: Int,
) -> #(State, List(Out)) {
  case path_window.cost(tables: rules.tables) {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the path unlock's cost, GameFormula row "
          <> int.to_string(path_window.cost_formula)
          <> ", is missing from the tables",
      ),
    ])
    Ok(cost) ->
      path_unlock_decided(
        state:,
        rules:,
        seq:,
        decision: path_window.decide(
          cost:,
          path:,
          in_combat: facts.life.in_combat,
          unlocked_paths: state.unlocked_paths,
          tokens: path_window.tokens_held(
            account_currencies: state.account_currencies,
          ),
        ),
      )
  }
}

/// The outs of the decision on a path unlock.
fn path_unlock_decided(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  decision decision: path_window.Decision,
) -> #(State, List(Out)) {
  case decision {
    path_window.Ignored(text:) ->
      character_step.intent_dropped(state:, seq:, text:)
    path_window.Refused(code:) ->
      character_step.intent_refused(
        state:,
        seq:,
        frame: path_window.result_frame(
          result: code,
          unlocked_paths: state.unlocked_paths,
        ),
      )
    path_window.Asks(unlock:) ->
      character_step.asks_store(
        state:,
        request: store.Items(store.UnlockPath(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          held_paths: unlock.held_paths,
          paths_after: unlock.paths_after,
          account_currency_type_id: path_window.service_token_type,
          held: unlock.held,
          after: unlock.after,
        )),
        kind: character_ask.Unlocking(unlock:, seq:),
      )
  }
}

/// The store answered a path unlock. `CurrencySet` is the total the account holds after the
/// debit: the mask and the snapshot take it, and the intent settles with the new total and the
/// new mask. A request that found the login or the held state changed, or that the database
/// refused, ends the connection with the mask and the tokens kept, because the client holds
/// what the character held when it asked and no frame repairs it.
pub fn unlock_answered(
  state state: State,
  unlock unlock: path_window.Unlock,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let named = path_window.named(unlock:)
  case answer {
    store.CurrencySet(amount:) ->
      character_step.intent_settled(
        state: State(
          ..state,
          unlocked_paths: unlock.paths_after,
          account_currencies: account_currency.saved_total(
            account_currencies: state.account_currencies,
            account_currency_type_id: path_window.service_token_type,
            amount:,
          ),
        ),
        seq:,
        before: [],
        frames: path_window.saved_frames(
          unlock: path_window.Unlock(..unlock, after: amount),
        ),
        told: character_step.quiet,
        copied: [],
      )
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      holding_step.items_answer_ends(
        state:,
        named:,
        answer:,
        held: "the mask or the tokens",
        asked: "a path unlock",
      )
  }
}

/// The client's 0x06B2 for a path, decided by `path_window.decide_change` against the combat
/// fact the unit forwarded with it, the character's path, mask, time of its last change and
/// Service Token total, at the rule's time. A path the client never asks for is logged and
/// answered with nothing, a refusal is one 0x06B3 with the code, and an allowed change asks the
/// store to write the path and the time (and the fee, when one is paid) together, the intent
/// staying unsettled until the answer.
pub fn path_change_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: path_change_request.PathChangeRequest,
) -> #(State, List(Out)) {
  case path_window.change_terms(tables: rules.tables) {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the path change's terms, GameFormula row "
          <> int.to_string(path_window.change_formula)
          <> ", are missing from the tables",
      ),
    ])
    Ok(terms) ->
      path_change_decided(
        state:,
        rules:,
        seq:,
        place: facts.place,
        decision: path_window.decide_change(
          terms:,
          path: request.path,
          pays_to_skip_cooldown: request.pays_to_skip_cooldown != 0,
          in_combat: facts.life.in_combat,
          current_path: state.loaded.path,
          unlocked_paths: state.unlocked_paths,
          changed_at: state.path_changed_at,
          tokens: path_window.tokens_held(
            account_currencies: state.account_currencies,
          ),
          now: step.unix_milliseconds(now:),
        ),
      )
  }
}

/// The outs of the decision on a path change.
fn path_change_decided(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  place place: start_place.Place,
  decision decision: path_window.ChangeDecision,
) -> #(State, List(Out)) {
  case decision {
    path_window.ChangeIgnored(text:) ->
      character_step.intent_dropped(state:, seq:, text:)
    path_window.ChangeRefused(code:) ->
      character_step.intent_refused(
        state:,
        seq:,
        frame: path_window.change_result_frame(result: code),
      )
    path_window.ChangeAsks(change:) ->
      character_step.asks_store(
        state:,
        request: store.Items(store.ChangePath(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          held_path: change.held_path,
          path_after: change.path_after,
          unlocked_paths: change.unlocked_paths,
          held_changed_at: change.held_changed_at,
          changed_at_after: change.changed_at_after,
          account_currency_type_id: path_window.service_token_type,
          fee: change.fee,
          held: change.held,
          after: change.after,
        )),
        kind: character_ask.Changing(change:, seq:, place:),
      )
  }
}

/// The store answered a path change. `CurrencySet` is the total the account holds after a paid
/// change's debit and `ItemsSaved` a free change's write, and each answers only its own kind of
/// change: the character's path, the time of its change and (when paid) the snapshot take it, the
/// unit is given the new path, and the intent settles when the unit applied it, with 0x06B3, the
/// new total when a fee was paid, 0x06BC with the new path, and the path log of the zone the
/// character stands in, as at the world entry. The client's next frame waits for that, so a cast
/// it sends next is decided by a unit that holds the new path, and the unit's sight was rechecked
/// in the step that applied it. A request that found the
/// login or the held state changed, that the database refused, or that the store answered as it
/// answers the other kind of change, ends the connection with the path, the time and the tokens
/// kept, because the client holds what the character held when it asked and no frame repairs it.
pub fn change_answered(
  state state: State,
  rules rules: Rules,
  change change: path_window.Change,
  seq seq: Int,
  place place: start_place.Place,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let named = path_window.change_named(change:)
  let saved = fn(change: path_window.Change, account_currencies) {
    let paths =
      path_log.entry(
        tables: rules.tables,
        path: change.path_after,
        world_id: start_place.world_id(place),
        world_zone_id: start_place.world_zone_id(place),
        faction: state.loaded.faction_id,
        held: set.new(),
        stored: state.path_book.rows,
      )
    let #(copied, out, wait) =
      character_step.copy_sent(
        state: bounties_judged(
          rules:,
          state: State(
            ..state,
            loaded: store.Character(..state.loaded, path: change.path_after),
            path_book: path_mission.Book(
              ..state.path_book,
              held: paths.held,
              current: path_log.current_episode(paths:),
            ),
            path_changed_at: Some(change.changed_at_after),
            account_currencies:,
          ),
        ),
        change: PathChanged(path: change.path_after),
        before: [],
      )
    character_step.intent_settled(
      state: copied,
      seq:,
      before: [out],
      frames: path_window.change_saved_frames(
        change:,
        experience: state.path_experience,
        path_log: path_log.frames(paths:),
      ),
      told: character_step.quiet,
      copied: [wait],
    )
  }
  let paid = store.path_change_paid(fee: change.fee)
  case answer {
    store.CurrencySet(amount:) if paid ->
      saved(
        path_window.Change(..change, after: amount),
        account_currency.saved_total(
          account_currencies: state.account_currencies,
          account_currency_type_id: path_window.service_token_type,
          amount:,
        ),
      )
    store.ItemsSaved if !paid -> saved(change, state.account_currencies)
    store.CurrencySet(..)
    | store.ItemsSaved
    | store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      holding_step.items_answer_ends(
        state:,
        named:,
        answer:,
        held: "the path, the time or the tokens",
        asked: "a path change",
      )
  }
}

/// A development command's `!pathxp`: the gain on the active path (`path_gain.add`). A gain that
/// adds nothing leaves the state as it was and says why on one system line; one that adds is
/// held as the character's totals, which the next place save and quest turn-in carry to the
/// store and the next 0x6BC shows, and the client is sent the new total in 0x1AA, then one
/// system line with the total and the level the client works out from it.
pub fn path_gain_chosen(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  amount amount: Int,
) -> #(State, List(Out)) {
  let path = state.loaded.path
  case
    path_gain.add(
      tables: rules.tables,
      path:,
      held: state.path_experience,
      amount:,
    )
  {
    path_gain.AddedNothing(reason:) ->
      character_step.writing(state:, frames: [
        chat.system_line_frame(
          text: "!pathxp adds nothing: "
          <> nothing_said(reason:, path:, amount:),
        ),
      ])
    path_gain.Added(path_experience:, total:) -> {
      let path_rewards = path_reward.to_look(owing: state.path_rewards)
      character_step.writing(State(..state, path_experience:, path_rewards:), [
        character_frame.path_experience_frame(total:),
        chat.system_line_frame(
          text: "path experience "
          <> int.to_string(total)
          <> ", path level "
          <> int.to_string(path_gain.level_of(
            tables: rules.tables,
            path:,
            total:,
          )),
        ),
      ])
    }
  }
}

/// Why a `!pathxp` added nothing, in the words of its system line.
fn nothing_said(
  reason reason: path_gain.Nothing,
  path path: Int,
  amount amount: Int,
) -> String {
  case reason {
    path_gain.AmountIsNotPositive -> "the amount is " <> int.to_string(amount)
    path_gain.PathIsAtItsHighestLevel ->
      "the path is at its highest level, "
      <> int.to_string(path_gain.highest_level)
    path_gain.PathIsNotOneOfTheFour ->
      "the character's path, "
      <> int.to_string(path)
      <> ", is none of the client's four"
  }
}
