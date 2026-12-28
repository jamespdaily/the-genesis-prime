//// The save of the character's place and health: the pull of the unit's report, the retry of a
//// save and the end of a stay.
////
//// ```
////   Timer(SaveTimer | QuestResetTimer | QuestDeadlineTimer | LootHolderTimer), Save(then)
////        ─▶ ToUnit(ReportNow(request)); Reported(from, request, report) ─▶ Ask(SavingPlace)
////   Camped, MapEnded, UnitEnded, ReportLate ─▶ the save rows
//// ```

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, CancelsReportDeadline, CancelsSaveRetry, Fails, Log, SaveDone,
  StartsReportDeadline, StartsSaveRetry, StartsSaveTimer, StopsWaiting, ToUnit,
  WaitsForTheStop,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/chat/chat_step
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/group/group
import genesis_prime/character/group/group_step
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_step
import genesis_prime/character/item/wear
import genesis_prime/character/loot_holder
import genesis_prime/character/quest/quest_log
import genesis_prime/character/travel_step
import genesis_prime/character/who_list
import genesis_prime/character/who_step
import genesis_prime/data/message/disconnect_reason.{
  type DisconnectReason, LostUserServer,
}
import genesis_prime/data/world/start_place
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/save_retry
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The answer to an ask of this feature (`character_ask.SaveReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.SaveReading,
) -> #(State, List(Out)) {
  let character_ask.ReadSave(then:, answer:) = reading
  save_answered(state:, rules:, now:, then:, answer:)
}

/// A save of the player's place is over, whatever its answer: `lines` are what the answer said,
/// and what follows is `then`. A camp goes on to the map's leave (the unit's leave was given at
/// the camp's start); every other save is the host's to go on from (`SaveDone`).
fn after_save(
  state state: State,
  then then: after_save.AfterSave,
  lines lines: List(Out),
) -> #(State, List(Out)) {
  case then {
    after_save.Camped -> {
      let #(state, asked) =
        travel_step.leave_asked(state:, then: character_ask.ToCharacterSelect)
      #(state, list.append(lines, asked))
    }
    after_save.Playing | after_save.Leaving(..) | after_save.Rejoining(..) -> #(
      state,
      list.append(lines, [SaveDone(then:)]),
    )
  }
}

/// The store's answer to a save of the player's place. An end's, a periodic and a camp's save's
/// answer is decided by `save_retry.decide` (`decided`); what a rejoin's says is logged, and the
/// save is over.
pub fn save_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
  answer answer: store.MoveAnswer,
) -> #(State, List(Out)) {
  // A save the store answered as saved is the last acknowledged one, so a later save that
  // repeats it is not sent (a periodic one).
  let state = case answer {
    store.PlaceSaved ->
      State(..state, saves: character.acknowledge_asked(saves: state.saves))
    store.NothingSaved
    | store.PlaceRefused(..)
    | store.QuestLogRefused(..)
    | store.ActionSetRefused(..)
    | store.HealthRefused
    | store.ExperienceRefused -> state
  }
  let lines =
    list.map(character_ask.saved(answer:), fn(effect) {
      case effect {
        character_ask.Fault(text:) -> Log(level: LogError, text:)
        character_ask.Note(text:) -> Log(level: LogInfo, text:)
      }
    })
  let outcome = character_ask.save_outcome(answer:)
  case then {
    after_save.Playing | after_save.Leaving(..) | after_save.Camped ->
      decided(
        state:,
        rules:,
        now:,
        then:,
        outcome:,
        saved: character_ask.NotSaved,
        lines:,
      )
    after_save.Rejoining(..) ->
      after_save(state: State(..state, retry: None), then:, lines:)
  }
}

/// A save of the player's place that got no answer. An end's, a periodic and a camp's save are
/// decided by `save_retry.decide`; a rejoin's is warned of and goes on, or waits for the stop.
pub fn save_unanswered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  kind kind: character_ask.Kind,
  outcome outcome: save_retry.Outcome,
  saved saved: character_ask.Saved,
) -> #(State, List(Out)) {
  // The store may have committed this save: what it holds is no longer the last acknowledged
  // one, so no later save is taken for a repeat of that.
  let state =
    State(..state, saves: character.forget_acknowledged(saves: state.saves))
  case character_ask.saved_then(kind:) {
    Some(after_save.Playing as then)
    | Some(after_save.Leaving(..) as then)
    | Some(after_save.Camped as then) ->
      decided(state:, rules:, now:, then:, outcome:, saved:, lines: [])
    Some(after_save.Rejoining(..) as then) -> {
      let state = State(..state, retry: None)
      case outcome == save_retry.StoppedWaiting {
        True -> #(state, [WaitsForTheStop])
        False ->
          after_save(state:, then:, lines: [
            Log(
              level: LogWarning,
              text: character_ask.unsaved_line(
                saved:,
                reason: save_retry.reason(outcome:),
              ),
            ),
          ])
      }
    }
    None -> panic as "only a save is decided by the retry rule"
  }
}

/// What an end's, a periodic or a camp's save does at `outcome`, as `save_retry.decide` says:
/// asked again after a wait (the request stays in `retry` and the connection's retry timer is
/// started, after a cancel, since a started timer id that is running ends the connection), over
/// with its `lines`, or given up with a warning that says whether the place was saved. A periodic
/// save the server's stop interrupted is over and the player goes on until the stop comes, which
/// saves fresh; a camp's stops the connection's wait. A paused character asks no periodic save
/// again: its claim begins a new stay.
fn decided(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
  outcome outcome: save_retry.Outcome,
  saved saved: character_ask.Saved,
  lines lines: List(Out),
) -> #(State, List(Out)) {
  let why = case then {
    after_save.Playing -> save_retry.Periodic
    after_save.Leaving(..) -> save_retry.End
    after_save.Camped -> save_retry.Camp
    after_save.Rejoining(..) -> panic as "a rejoin's save is not asked again"
  }
  let held = state.retry
  let state = State(..state, retry: None)
  let tries = case held {
    Some(character.Retry(tries:, ..)) -> tries
    None -> 1
  }
  let gives_up = fn(reason) {
    after_save(
      state:,
      then:,
      lines: list.append(lines, [
        Log(
          level: LogWarning,
          text: character_ask.unsaved_line(saved:, reason:),
        ),
      ]),
    )
  }
  case
    save_retry.decide(
      why:,
      outcome:,
      time_left_ms: time_left_ms(rules:, now:),
      tries:,
    ),
    held
  {
    save_retry.Done, _ ->
      case outcome == save_retry.StoppedWaiting {
        True ->
          case why {
            save_retry.Camp -> #(state, [StopsWaiting])
            save_retry.Periodic | save_retry.End -> #(state, [WaitsForTheStop])
          }
        False -> after_save(state:, then:, lines:)
      }
    save_retry.Retry(after_ms:), Some(character.Retry(request:, ..)) ->
      case state.paused && why == save_retry.Periodic {
        True -> gives_up(save_retry.reason(outcome:))
        False -> #(
          State(
            ..state,
            retry: Some(character.Retry(request:, then:, tries:, saved:)),
          ),
          list.append(lines, [CancelsSaveRetry, StartsSaveRetry(after_ms:)]),
        )
      }
    save_retry.Retry(..), None -> gives_up(save_retry.reason(outcome:))
    save_retry.GiveUp(reason:), _ -> gives_up(reason)
  }
}

/// The time an end has left, in milliseconds: none for a save that belongs to no end.
fn time_left_ms(rules rules: Rules, now now: Now) -> Int {
  case rules.ending_by_ms {
    Some(by_ms) -> by_ms - now.monotonic_ms
    None -> 0
  }
}

/// The report a save writes as the newest the character holds: a later fallback never writes a
/// place or health older than one already saved. Its revision is the newest report taken, so a
/// report the unit makes after it is above it.
pub fn written_report(
  state state: State,
  place place: start_place.Place,
  health health: Option(Int),
) -> unit_report.Report {
  unit_report.Report(
    revision: case state.report {
      Some(held) -> held.revision
      None -> 0
    },
    place:,
    health:,
  )
}

/// The connection asks a save. An end's begins with the ask it cut off still held, and the
/// connection drops the state that the lost answer left, so the items of a repair that is out
/// are left out here.
pub fn asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
) -> #(State, List(Out)) {
  unsure_repair(state:, asked: state.asking)
  |> pull(rules:, now:, then:)
}

/// The state with the items of the repair `asked`, whose answer is lost, left out of those the
/// character saves: the repair may have been paid, and a save of the old wear would undo it.
/// Any other ask leaves the state.
pub fn unsure_repair(
  state state: State,
  asked asked: Option(character_ask.Kind),
) -> State {
  case option.then(asked, character_ask.repaired_items) {
    Some(repaired) -> {
      let guids = set.from_list(list.map(repaired, fn(item) { item.item_guid }))
      State(..state, items: item_lookup.without(items: state.items, guids:))
    }
    None -> state
  }
}

/// The unit is asked for its place and health, numbered by the character's own count of pulls
/// and not by the save's number. A periodic save sends none while a pull is out; a camp's, a
/// leave's or a stop's supersedes the one out: its deadline is cancelled, its late report is
/// dropped by its number, and the save is made with the new pull's own report. A unit that has
/// sent its last message answers nothing, so the pull is answered by the report that message
/// carried, saved as `final` saves an end's.
pub fn pull(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
) -> #(State, List(Out)) {
  // Nothing saves the place while an end's save is held: a new save takes a higher number and
  // supersedes the request the end's notice waits for.
  use <- bool.guard(
    when: character_step.end_save_held(state:),
    return: #(state, []),
  )
  // Nor is a periodic save made while the player is held for a camp's save.
  use <- bool.guard(
    when: then == after_save.Playing && character.camp_held(state.retry),
    return: #(state, []),
  )
  use <- bool.lazy_guard(when: state.unit_ended, return: fn() {
    final(
      state:,
      rules:,
      now:,
      from: state.unit,
      report: state.report,
      then:,
      warning: None,
    )
  })
  case then, state.pulling {
    after_save.Rejoining(..), _ ->
      panic as "a recovery is made by the unit's last message, never asked of the unit"
    after_save.Playing, Some(_) -> #(state, [])
    // A second end while the first end's pull is out asks the unit nothing more.
    after_save.Leaving(..),
      Some(character.Pulling(then: after_save.Leaving(..), ..))
    -> #(state, [])
    after_save.Playing, None
    | after_save.Camped, _
    | after_save.Leaving(..), _
    -> {
      let request = state.pull_counter + 1
      // A new save supersedes a periodic save that waits to be asked again.
      let cancelled_wait = case state.retry {
        Some(_) -> [CancelsSaveRetry]
        None -> []
      }
      let state = State(..state, retry: None)
      // A camp gives up the stay before it saves, as main's `LeavesWorld` did: the report is the
      // unit's after its casts ended, and a stop or a lost save still leaves the creatures told.
      let #(state, before) = case then {
        after_save.Camped -> {
          let #(state, behind) =
            travel_step.left_behind(state:, unit_told: True)
          let #(invites, effects) = friend_invite.left(invites: state.invites)
          let #(state, invited) =
            friendship_step.invite_decided(state:, invites:, effects:)
          let #(state, uninvited) = friendship_step.neighbour_invite_left(state)
          let #(state, ungrouped) =
            group_step.group_decided(
              state:,
              decided: group.left(
                group: state.group,
                connection: rules.connection,
              ),
            )
          let #(state, unguilded) =
            guild_step.guild_decided(
              state:,
              decided: guild.left(
                state: state.guild,
                connection: rules.connection,
                character_id: state.character_id,
              ),
            )
          let #(state, unchannelled) =
            chat_step.channels_decided(
              state:,
              decided: custom_channels.left(
                state: state.channels,
                player: chat_step.channel_player(state:, rules:),
              ),
            )
          #(
            state,
            list.flatten([
              behind,
              invited,
              uninvited,
              ungrouped,
              unguilded,
              unchannelled,
            ]),
          )
        }
        // A logout ends the connection, and the drops in the holder end with it.
        after_save.Leaving(..) -> #(
          State(
            ..state,
            loot_holder: loot_holder.cleared(holder: state.loot_holder),
          ),
          [],
        )
        after_save.Playing | after_save.Rejoining(..) -> #(state, [])
      }
      let superseded = case state.pulling {
        Some(character.Pulling(request: out, ..)) -> [
          CancelsReportDeadline(request: out),
        ]
        None -> []
      }
      #(
        State(
          ..state,
          pull_counter: request,
          pulling: Some(character.Pulling(request:, then:)),
        ),
        list.flatten([
          cancelled_wait,
          superseded,
          before,
          [
            // The deadline starts before the question: an answer taken at once cancels it.
            StartsReportDeadline(request:),
            ToUnit(unit_message.ReportNow(from: state.address, request:)),
          ],
        ]),
      )
    }
  }
}

/// Whether a last message of `from` is the attached unit's first: a second one, or one of a unit
/// the character is not attached to, is dropped.
fn unit_end_wanted(
  state state: State,
  from from: unit_address.UnitAddress,
) -> Bool {
  from == state.unit && !state.unit_ended
}

/// The unit's map crashed while the world stands, and the unit's last message `MapLost` is taken
/// (its report held). The unit has ended, so it is told nothing, and what the character was doing
/// goes on from there:
/// - a leave already started is the old unit's end, and goes on to where it was going;
/// - a camp's or a logout's pull that is out is answered by the report, and its continuation is
///   kept;
/// - any other stay gives up its timers, chat groups and drops as a map change does, saves the
///   report's place, and then asks the host to join the same place again (`Rejoining`).
fn map_lost(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: unit_report.Report,
  pulling pulling: Option(character.Pulling),
) -> #(State, List(Out)) {
  case state.leaving, pulling {
    Some(leaving), _ if leaving.unit == from ->
      travel_step.leave_progressed(
        state:,
        rules:,
        leaving: character.Leaving(..leaving, ended: True),
      )
    _, Some(character.Pulling(then: after_save.Camped as then, ..))
    | _, Some(character.Pulling(then: after_save.Leaving(..) as then, ..))
    ->
      final(
        state:,
        rules:,
        now:,
        from:,
        report: state.report,
        then:,
        warning: None,
      )
    _, Some(character.Pulling(then: after_save.Playing, ..))
    | _, Some(character.Pulling(then: after_save.Rejoining(..), ..))
    | _, None
    -> {
      // An end's or a camp's save is held: it is the one the end or the leave waits for, so the
      // map's loss leaves the stay's timers and the save as they are.
      use <- bool.guard(
        when: character_step.save_held(state:),
        return: #(state, [
          Log(
            level: LogWarning,
            text: "the unit's map was lost: " <> character_step.held_save_line,
          ),
        ]),
      )
      let #(state, behind) = travel_step.left_behind(state:, unit_told: False)
      let held = option.unwrap(state.report, report)
      let #(state, saved) =
        saved_or_skipped(
          state:,
          rules:,
          now:,
          report: Some(held),
          then: after_save.Rejoining(place: held.place, health: held.health),
          warning: "the unit's map was lost",
        )
      #(state, list.append(behind, saved))
    }
  }
}

/// The unit's last message is taken with its `report`: an outstanding pull is answered by it (its
/// deadline cancelled), and a report above the newest held is the one held. `then` decides what
/// the end does with the state that leaves.
fn last_report_taken(
  state state: State,
  report report: Option(unit_report.Report),
  then then: fn(State) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  let cancelled = case state.pulling {
    Some(character.Pulling(request:, ..)) -> [
      CancelsReportDeadline(request:),
    ]
    None -> []
  }
  let held = case report {
    Some(report) ->
      case newer(state:, report:) {
        True -> Some(report)
        False -> state.report
      }
    None -> state.report
  }
  let #(state, outs) = then(State(..state, report: held, pulling: None))
  #(state, list.append(cancelled, outs))
}

/// The unit's answer to the pull: taken only from the attached unit, for the request waited for
/// and above the newest report held; any other is dropped with a debug line.
pub fn reported(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  request request: Int,
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  case from == state.unit, state.pulling {
    False, _ -> character_step.dropped(state:, what: "a report")
    True, None ->
      character_step.unwanted(
        state:,
        text: "a report was dropped: none was asked for",
      )
    True, Some(character.Pulling(request: waited, then:)) ->
      case waited == request, newer(state:, report:) {
        False, _ ->
          character_step.unwanted(
            state:,
            text: "a report was dropped: it answers request "
              <> int.to_string(request)
              <> " and the character waits for "
              <> int.to_string(waited),
          )
        True, False ->
          character_step.unwanted(
            state:,
            text: "a report was dropped: it is not above the newest the character holds",
          )
        True, True ->
          report_taken(state:, rules:, now:, request:, report:, then:)
      }
  }
}

/// The report the pull waited for is the newest: it is saved, unless the store already holds
/// this very save (the report is then taken, the pull ends and the number the save would have
/// had stays unused).
fn report_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: Int,
  report report: unit_report.Report,
  then then: after_save.AfterSave,
) -> #(State, List(Out)) {
  let before = [CancelsReportDeadline(request:)]
  use <- bool.guard(when: character_step.end_save_held(state:), return: #(
    state,
    before,
  ))
  let #(saves, save) = report_save(state:, rules:, now:, report:)
  let repeated = case then {
    after_save.Playing ->
      character.repeats_acknowledged(saves: state.saves, request: save)
    after_save.Camped | after_save.Leaving(..) | after_save.Rejoining(..) ->
      False
  }
  case repeated {
    True -> {
      let #(state, outs) =
        after_save(
          state: State(..state, report: Some(report), pulling: None),
          then:,
          lines: [],
        )
      #(state, list.append(before, outs))
    }
    False -> ask_report_save(state:, saves:, save:, report:, then:, before:)
  }
}

/// Whether the report is above the newest the character took.
fn newer(state state: State, report report: unit_report.Report) -> Bool {
  case state.report {
    Some(held) -> report.revision > held.revision
    None -> True
  }
}

/// The pull's deadline passed: the report is saved that the character holds, with a warning, or
/// none is saved when it holds none (the place the last save wrote stands). The deadline of any
/// other request is dropped.
pub fn report_late(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: Int,
) -> #(State, List(Out)) {
  case state.pulling {
    Some(character.Pulling(request: waited, then:)) if waited == request ->
      saved_or_skipped(
        state:,
        rules:,
        now:,
        report: state.report,
        then:,
        warning: "the unit's report was late",
      )
    Some(_) | None ->
      character_step.unwanted(
        state:,
        text: "a report's deadline was dropped: the character waits for no such request",
      )
  }
}

/// The unit camped, its map ended, or it ended: its final report, or the last held when it gave
/// none, is saved, then `then`. Only the attached unit's end counts.
fn final(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: Option(unit_report.Report),
  then then: after_save.AfterSave,
  warning warning: Option(String),
) -> #(State, List(Out)) {
  case from == state.unit {
    False -> character_step.dropped(state:, what: "an end")
    True ->
      case warning {
        None ->
          case report {
            Some(report) ->
              save_report(state:, rules:, now:, report:, then:, before: [])
            None ->
              saved_or_skipped(
                state:,
                rules:,
                now:,
                report:,
                then:,
                warning: "",
              )
          }
        Some(warning) ->
          saved_or_skipped(state:, rules:, now:, report:, then:, warning:)
      }
  }
}

/// Saves `report` when there is one, with `warning` first; with none, nothing is saved, the
/// warning says so, and `then` goes on.
fn saved_or_skipped(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: Option(unit_report.Report),
  then then: after_save.AfterSave,
  warning warning: String,
) -> #(State, List(Out)) {
  let state = State(..state, pulling: None)
  case report {
    Some(report) ->
      save_report(state:, rules:, now:, report:, then:, before: [
        Log(level: LogWarning, text: case character_step.end_save_held(state:) {
          True -> warning <> ": " <> character_step.held_save_line
          False -> warning <> ": the last report held is saved"
        }),
      ])
    None ->
      after_save(state:, then:, lines: [
        Log(
          level: LogWarning,
          text: warning
            <> ": the unit gave no report, so the place was not saved and the last save stands",
        ),
      ])
  }
}

/// The save retry timer fired: when `state.retry` still holds the request, and an end has time
/// left, the same request is asked again (`Ask` with the same epoch and save sequence), with
/// the wear the items have now; an end with no time left gives up (`save_retry.decide`); a
/// firing after the retry was cancelled or superseded asks nothing.
pub fn retry_due(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  case state.retry, state.asking {
    Some(character.Retry(request:, then:, tries:, saved:)), None ->
      case then, time_left_ms(rules:, now:) <= 0 {
        after_save.Leaving(..), True ->
          after_save(state: State(..state, retry: None), then:, lines: [
            Log(
              level: LogWarning,
              text: character_ask.unsaved_line(
                saved:,
                reason: "no time was left to ask again",
              ),
            ),
          ])
        after_save.Leaving(..), False
        | after_save.Playing, _
        | after_save.Camped, _
        | after_save.Rejoining(..), _
        -> {
          let kind = character_ask.SavingPlace(then:)
          // The wear is the one the items have now: with the losses of its first asking the save
          // would undo a repair paid for in the wait, or lose a death met in it.
          let request =
            store.SavePlace(
              ..request,
              wear: wear.to_save(tables: rules.tables, items: state.items),
            )
          #(
            State(
              ..state,
              saves: character.asking_save(saves: state.saves, request:),
              retry: Some(character.Retry(
                request:,
                then:,
                tries: tries + 1,
                saved:,
              )),
              asking: Some(kind),
            ),
            [Ask(request: store.Move(request:), kind:)],
          )
        }
      }
    // A firing after its wait was cancelled asks nothing.
    None, _ -> character_step.dropped(state:, what: "a save retry")
    // A firing while another ask is out asks nothing. An end's request is kept and its wait
    // starts again, for the end's notice waits for that save, as is a camp's, which the player
    // is held for; a periodic save's request is dropped: the next save tick saves the place
    // afresh.
    Some(_), Some(_) ->
      case character_step.save_held(state:) {
        True -> #(state, [
          CancelsSaveRetry,
          StartsSaveRetry(after_ms: save_retry.retry_wait_ms),
        ])
        False ->
          character_step.dropped(
            state: State(..state, retry: None),
            what: "a save retry",
          )
      }
  }
}

/// One statement saves the report's place and health with the character's own columns, the
/// ask is held, and the report is the newest the character holds.
fn save_report(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: unit_report.Report,
  then then: after_save.AfterSave,
  before before: List(Out),
) -> #(State, List(Out)) {
  // The place is not saved again while an end's save is held: the held request is the one the
  // end's notice waits for.
  use <- bool.guard(when: character_step.end_save_held(state:), return: #(
    state,
    before,
  ))
  let #(saves, save) = report_save(state:, rules:, now:, report:)
  ask_report_save(state:, saves:, save:, report:, then:, before:)
}

/// The ask of `save`, the report's save made with `saves`.
fn ask_report_save(
  state state: State,
  saves saves: character.Saves,
  save save: store.MoveRequest,
  report report: unit_report.Report,
  then then: after_save.AfterSave,
  before before: List(Out),
) -> #(State, List(Out)) {
  let kind = character_ask.SavingPlace(then:)
  let cancelled_wait = case state.retry {
    Some(_) -> [CancelsSaveRetry]
    None -> []
  }
  #(
    State(
      ..state,
      saves: character.asking_save(saves:, request: save),
      report: Some(report),
      pulling: None,
      asking: Some(kind),
      retry: Some(character.Retry(
        request: save,
        then:,
        tries: 1,
        saved: character_ask.NotSaved,
      )),
    ),
    list.flatten([
      cancelled_wait,
      before,
      [Ask(request: store.Move(request: save), kind:)],
    ]),
  )
}

/// The save of the report's place with what the character holds, and the saves that hold its
/// number.
pub fn report_save(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: unit_report.Report,
) -> #(character.Saves, store.MoveRequest) {
  character.save(
    saves: state.saves,
    account_id: rules.account_id,
    character_id: state.character_id,
    saved_at_unix_ms: step.unix_milliseconds(now:),
    place: report.place,
    health: report.health,
    experience: state.experience,
    rest_experience: state.rest_experience,
    path_experience: state.path_experience,
    level: state.loaded.level,
    quests: quest_log.rows(log: state.quests, now_ms: now.monotonic_ms),
    action_sets: limited_action_set.rows(saved: state.action_sets),
    daily_login: state.daily_login,
    wear: wear.to_save(tables: rules.tables, items: state.items),
  )
}

/// The unit's camp ran to its end.
pub fn camped(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  final(
    state:,
    rules:,
    now:,
    from:,
    report: Some(report),
    then: after_save.Camped,
    warning: None,
  )
}

/// The unit ended with its map.
pub fn map_ended(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  case unit_end_wanted(state:, from:) {
    False -> character_step.dropped(state:, what: "an end")
    True ->
      last_report_taken(
        state: State(..state, unit_ended: True),
        report: Some(report),
        then: fn(state) {
          final(
            state:,
            rules:,
            now:,
            from:,
            report: state.report,
            then: after_save.Leaving(notice: Some(LostUserServer)),
            warning: Some("the unit's map ended"),
          )
        },
      )
  }
}

/// The unit's word that its map crashed (`map_lost`).
pub fn map_loss_told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  case unit_end_wanted(state:, from:) {
    False -> character_step.dropped(state:, what: "a map's loss")
    True -> {
      let pulling = state.pulling
      last_report_taken(
        state: State(..state, unit_ended: True),
        report: Some(report),
        then: fn(state) {
          map_lost(state:, rules:, now:, from:, report:, pulling:)
        },
      )
    }
  }
}

/// The unit's last message.
pub fn unit_ended(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: Option(unit_report.Report),
) -> #(State, List(Out)) {
  case unit_end_wanted(state:, from:) {
    False -> character_step.dropped(state:, what: "an end")
    True ->
      last_report_taken(
        state: State(..state, unit_ended: True),
        report:,
        then: fn(state) {
          case state.leaving, character.camp_held(state.retry) {
            Some(leaving), _ if leaving.unit == from ->
              travel_step.leave_progressed(
                state:,
                rules:,
                leaving: character.Leaving(..leaving, ended: True),
              )
            // The camp goes on: its save is held, and the leave that follows it finds the
            // unit ended.
            Some(_), True | None, True -> #(state, [])
            Some(_), False | None, False ->
              final(
                state:,
                rules:,
                now:,
                from:,
                report: state.report,
                then: after_save.Leaving(notice: Some(LostUserServer)),
                warning: Some("the unit ended with no camp"),
              )
          }
        },
      )
  }
}

/// The unit failed: it ends the connection, after an end's save when its pull is out.
pub fn unit_failed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  text text: String,
  notice notice: Option(DisconnectReason),
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  case unit_end_wanted(state:, from:) {
    False -> character_step.dropped(state:, what: "a failure")
    True -> {
      let pulling = state.pulling
      last_report_taken(
        state: State(..state, unit_ended: True),
        report: Some(report),
        then: fn(state) {
          case pulling {
            Some(character.Pulling(then: after_save.Leaving(..) as then, ..)) -> {
              let #(state, outs) =
                final(
                  state:,
                  rules:,
                  now:,
                  from:,
                  report: state.report,
                  then:,
                  warning: None,
                )
              #(state, [Log(level: LogError, text:), ..outs])
            }
            Some(_) | None -> #(state, [Fails(text:, notice:)])
          }
        },
      )
    }
  }
}

/// The unit stopped with no last message.
pub fn unit_lost(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
) -> #(State, List(Out)) {
  case unit_end_wanted(state:, from:) {
    False -> character_step.dropped(state:, what: "a loss")
    True ->
      final(
        state: State(..state, unit_ended: True),
        rules:,
        now:,
        from:,
        report: state.report,
        then: after_save.Leaving(notice: Some(LostUserServer)),
        warning: Some("the unit stopped with no last message"),
      )
  }
}

/// The stay is paused: the link claims the account again.
pub fn pause(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  // The pause cancelled the round's timer.
  let paused =
    State(
      ..state,
      paused: True,
      friends: friend_status.left(state.friends),
      account_status: account_status.left(state.account_status),
    )
  case state.asking {
    // A periodic save waiting to be asked again is dropped with the stay: its claim begins
    // a new one.
    None -> character_step.periodic_retry_dropped(state: paused)
    Some(_) -> #(paused, [])
  }
}

/// The paused stay goes on: what the pause stopped starts again.
pub fn resume(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let #(state, listed) =
    who_step.who_decided(
      state: State(..state, paused: False),
      decided: who_list.resumed(state: state.who),
    )
  let #(state, moved) =
    group_step.group_decided(state:, decided: group.resumed(group: state.group))
  let #(state, friends) = friendship_step.friends_entered(state:, rules:, now:)
  #(state, list.flatten([listed, moved, friends]))
}

/// The save timer ran out: the next one starts, and the place is saved.
pub fn save_timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let #(state, outs) = pull(state:, rules:, now:, then: after_save.Playing)
  #(state, [StartsSaveTimer, ..outs])
}
