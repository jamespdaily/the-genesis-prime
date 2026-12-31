//// The character's talks, quest messages and turn-ins.
////
//// ```
////   Forwarded(seq, Quest | QuestTurnedIn | Interaction, facts) ─▶ the quest, turn-in or talk rule
//// ```
////
//// - **A turn-in's achievements** are decided with its save (`achievements_earned`): the quest,
////   the level its experience reaches when it rose, and the reputation level of each faction it
////   gave reputation to, against the standing the turn-in leaves (`faction_level.of_reputation`).

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/achievement_earn
import genesis_prime/character/achievement_stands
import genesis_prime/character/achievement_step
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{
  type Out, Ask, AskBy, AskCopy, AskMap, AsksGuildBank, AsksGuildItem,
  AsksGuildRepair, AsksReady, Breaks, CancelsReportDeadline, CancelsSaveRetry,
  CancelsStayTimers, Channelled, Chatted, Draw, Ends, Fails, Goes, Grouped,
  Guilded, Invited, Joins, Listed, Log, LooksUpInvited, MovesDeadline, Online,
  ReadFriends, RunCommand, SaveDone, StartsAccountRound, StartsDailyLoginTimer,
  StartsFriendRound, StartsQuestResetTimer, StartsReportDeadline,
  StartsSaveRetry, StartsSaveTimer, StopsWaiting, ToLink, ToUnit, Traded,
  Visitors, WaitsForTheStop,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/experience.{Progress}
import genesis_prime/character/guild/guild
import genesis_prime/character/interaction
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/wear
import genesis_prime/character/path_step
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/pushed_item
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_progress_step
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/tutorial
import genesis_prime/character/reputation_standing
import genesis_prime/character/reward/good_contract
import genesis_prime/character/reward/reward_rotation
import genesis_prime/character/save_step
import genesis_prime/character/title_step
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tool_grant
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in as quest_turn_in_message
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/quest2
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/after_save
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The answer to an ask of this feature (`character_ask.QuestReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.QuestReading,
) -> #(State, List(Out)) {
  let character_ask.ReadTurnIn(turn_in:, facts:, seq:, answer:) = reading
  turn_in_answered(state:, rules:, now:, turn_in:, facts:, seq:, answer:)
}

/// A request to talk to a unit: the dialog or the vendor's window opens (a tradeskill trainer's window
/// is the client's own, so the server sends nothing), and a talk to a creature an objective names
/// is counted, after the dialog is opened. The result sets the one window the player holds.
pub fn talked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: interaction.Asked,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let taken =
    interaction.take(
      asked:,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables:,
      sets: rules.quests.creature_sets,
      vendors: rules.quests.vendors,
      offers: fn(creature) {
        quest.offers(
          tables:,
          asker: character_step.asker_of(state:, rules:, place: facts.place),
          creature:,
        )
      },
      talk_targets: objective.talk_targets(log: state.quests, tables:),
      tradeskills: state.tradeskills,
      taxi_nodes: state.taxi_nodes,
      logged: state.logged,
    )
  let window = interaction.after(window: taken.window, held: state.window)
  let state = State(..state, logged: taken.logged, window:)
  let #(state, logs, frames, told, unlock, tells) =
    list.fold(
      taken.effects,
      #(state, [], [], character_step.quiet, None, []),
      fn(so_far, effect) {
        let #(state, logs, frames, told, unlock, tells) = so_far
        case effect {
          interaction.Log(level:, text:) -> #(
            state,
            list.append(logs, [Log(level:, text:)]),
            frames,
            told,
            unlock,
            tells,
          )
          interaction.OpenDialog(unit_id:) -> #(
            tools_owed(state:, rules:, facts:, unit_id:),
            logs,
            list.append(frames, [character_frame.dialog_open_frame(unit_id:)]),
            told,
            unlock,
            tells,
          )
          interaction.TalkedTo(target:, checklist_index:) -> {
            let #(state, counted) =
              quest_progress_step.counted_by(
                state:,
                rules:,
                now:,
                facts:,
                event: objective_event.TalkedTo(target:, checklist_index:),
              )
            #(
              state,
              logs,
              list.append(frames, counted.frames),
              character_step.then_told(
                first: told,
                second: Told(..counted, frames: []),
              ),
              unlock,
              tells,
            )
          }
          // The tell goes after the frames, so that the dialog's 0x0357 is before what the goal's
          // end sends (`opcode.0x357.order`).
          interaction.TellTalk(unit_id:) -> #(
            state,
            logs,
            frames,
            told,
            unlock,
            [
              character_step.tells_map(
                state:,
                told: map_message.TalkedInCopy(unit: state.unit, unit_id:),
              ),
            ],
          )
          interaction.OpenVendor(unit_id:, vendor:) -> #(
            state,
            logs,
            list.append(frames, [
              character_frame.vendor_items_frame(unit_id:, vendor:),
              character_frame.buyback_list_frame(
                tables: rules.tables,
                entries: state.buyback.entries,
              ),
            ]),
            told,
            unlock,
            tells,
          )
          interaction.RefuseVendor(unit_id:, code:) -> #(
            state,
            logs,
            list.append(frames, [
              character_frame.generic_error_frame(code:),
              character_frame.vendor_refused_frame(unit_id:),
            ]),
            told,
            unlock,
            tells,
          )
          interaction.UnlockTaxiNode(node_id:) -> #(
            state,
            logs,
            frames,
            told,
            Some(node_id),
            tells,
          )
        }
      },
    )
  case unlock {
    Some(node_id) ->
      character_step.asks_store(
        state:,
        request: store.TaxiNodes(store.SaveTaxiNode(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          taxi_node_id: node_id,
        )),
        kind: character_ask.SavingTaxiNode(node_id:, seq:),
      )
    None -> {
      let #(state, outs) =
        character_step.intent_settled(
          state:,
          seq:,
          before: logs,
          frames:,
          told:,
          copied: [],
        )
      #(state, list.append(outs, tells))
    }
  }
}

/// The state owing the gathering tools a talk with the unit gives (`tool_grant.owed`), which
/// the end of the input grants.
fn tools_owed(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  unit_id unit_id: Int,
) -> State {
  case dict.get(facts.units, unit_id) {
    Ok(unit_facts.Creature(talkable:)) | Ok(unit_facts.Object(talkable:)) -> {
      let owed =
        tool_grant.owed(
          harvest: rules.harvest,
          tables: rules.tables,
          view: quest_log.view(log: state.quests),
          items: state.items,
          creature_id: talkable.creature_id,
        )
        |> list.map(character.Tool)
        |> list.filter(fn(tool) { !list.contains(state.loot_owed, tool) })
      State(..state, loot_owed: list.append(state.loot_owed, owed))
    }
    Ok(unit_facts.AnotherPlayer(..)) | Error(Nil) -> state
  }
}

/// One of the six quest messages: the log it leaves, the 0x35C that tells the client, and then
/// what a quest taken while the player holds what it asks for, or stands where a visit asks,
/// counts at once.
pub fn quest_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: quest.Asked,
) -> #(State, List(Out)) {
  let taken =
    quest.take(
      asked:,
      asker: character_step.asker_of(state:, rules:, place: facts.place),
      standing: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      logged: state.logged,
    )
  let #(gift_logs, gift) = pushed_at_accept(state:, rules:, now:, taken:)
  case gift {
    Some(Ok(vendor_purchase.Refused(effects:, logged:))) -> {
      let #(logs, frames) = character_step.trade_effects(effects:)
      character_step.intent_settled(
        state: State(..state, logged:),
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    Some(taking) -> {
      let #(state, answered) =
        quest_taken(state:, rules:, now:, seq:, facts:, taken:)
      let #(state, asked) =
        holding_step.purchase_decided(
          state:,
          rules:,
          facts:,
          seq: None,
          before: [],
          taken: taking,
        )
      #(state, list.append(answered, asked))
    }
    None -> {
      let #(state, answered) =
        quest_taken(state:, rules:, now:, seq:, facts:, taken:)
      #(state, list.append(gift_logs, answered))
    }
  }
}

/// The purchase of the item the quest `taken` accepts pushes: none for a message that accepts
/// no quest or a quest that owes nothing, with the log line of an item the tables cannot give.
/// The purchase carries the reasons logged so far, those of `taken` among them.
fn pushed_at_accept(
  state state: State,
  rules rules: Rules,
  now now: Now,
  taken taken: quest.Taken,
) -> #(List(Out), Option(Result(vendor_purchase.Taken, vendor_trade.Refusal))) {
  // The accept read the quest's row, so only a message that accepts nothing finds none.
  let accepted =
    list.find_map(taken.effects, fn(effect) {
      case effect {
        quest.SendState(quest_id:, state: 1, ..) ->
          quest2.get(tables: rules.tables, id: Quest2Id(quest_id))
          |> result.map(fn(row) { #(quest_id, row) })
        quest.SendState(..) | quest.Log(..) -> Error(Nil)
      }
    })
  case accepted {
    Error(Nil) -> #([], None)
    Ok(#(quest_id, row)) ->
      case
        pushed_item.owed(
          quest: row,
          tables: rules.tables,
          items: state.items,
          materials: state.materials,
        )
      {
        pushed_item.Nothing -> #([], None)
        pushed_item.NoItem(item2_id:) -> #(
          [
            Log(
              level: LogWarning,
              text: "quest "
                <> int.to_string(quest_id)
                <> " is accepted without the item "
                <> int.to_string(item2_id.value)
                <> " it pushes, which the tables do not give",
            ),
          ],
          None,
        )
        pushed_item.Item(item2_id:, count:) -> #(
          [],
          Some(vendor_purchase.pushed(
            item2_id:,
            count:,
            materials: state.materials,
            items: state.items,
            currencies: state.currencies,
            tables: rules.tables,
            now_unix_ms: step.unix_milliseconds(now:),
            logged: taken.logged,
          )),
        )
      }
  }
}

/// The log `taken` leaves and the answer to the quest message that made it.
fn quest_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  taken taken: quest.Taken,
) -> #(State, List(Out)) {
  let first =
    Told(
      frames: [],
      moves: deadline_timer.moved(
        before: quest_log.next_deadline(log: state.quests),
        after: quest_log.next_deadline(log: taken.log),
        now_ms: now.monotonic_ms,
      ),
      released: [],
    )
  let state = State(..state, quests: taken.log, logged: taken.logged)
  let logs =
    list.filter_map(taken.effects, fn(effect) {
      case effect {
        quest.Log(level:, text:) -> Ok(Log(level:, text:))
        quest.SendState(..) -> Error(Nil)
      }
    })
  let frames =
    list.filter_map(taken.effects, fn(effect) {
      case effect {
        quest.SendState(quest_id:, state:, objective_id:) ->
          Ok(quest_log.quest_state_frame(quest_id:, state:, objective_id:))
        quest.Log(..) -> Error(Nil)
      }
    })
  let #(state, settled) =
    quest_progress_step.settled_by(state:, rules:, now:, facts:)
  character_step.intent_settled(
    state:,
    seq:,
    before: logs,
    frames: list.append(frames, settled.frames),
    told: character_step.then_told(first:, second: Told(..settled, frames: [])),
    copied: [],
  )
}

/// The client's 0x035D: a refusal is answered at once; an accepted turn-in asks the store, the
/// intent staying unsettled until the answer.
pub fn turn_in_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: quest_turn_in_message.QuestTurnIn,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let wearer = character_step.wearer_of(state:, rules:, place: facts.place)
  case
    quest_turn_in.take(
      message:,
      asker: character_step.asker_from(state:, wearer:),
      standing: character_step.standing_of(state:, place: facts.place),
      facts:,
      progress: Progress(
        experience: state.experience,
        level: state.loaded.level,
        rest_experience: state.rest_experience,
      ),
      currencies: state.currencies,
      standings: state.standings,
      tradeskills: state.tradeskills,
      reward_tracks: state.reward_tracks,
      bonus: guild.bonus(
        state: state.guild,
        tables: rules.tables,
        now_unix_ms: step.unix_milliseconds(now:),
      ),
      wearer:,
      life: facts.life,
      tables:,
      unix_seconds: step.unix_seconds_of(now:),
      unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  {
    quest_turn_in.Refused(effects:, logged:) -> {
      let #(logs, frames) = character_step.trade_effects(effects:)
      let state = State(..state, logged:)
      character_step.intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    quest_turn_in.Asks(turn_in:, effects:, logged:) ->
      start_turn_in(
        state: State(..state, logged:),
        rules:,
        now:,
        turn_in:,
        effects:,
        facts:,
        seq: Some(seq),
      )
  }
}

/// The calls due again after the last quest state frame (0x35C) of a step: the client drops a call
/// it cannot show and does not queue it, and runs its own quest trigger lists when it reads the
/// state, so the calls go after that frame, inside the frames of the same write (a settled
/// intent's or the character's own). One set follows the last 0x35C of a step: a marked guess,
/// as the client's trigger list runs once for the frames it has read. The calls are worked out
/// only for a step that holds such a frame.
pub fn calls_after_quest_state(
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> List(Out) {
  case list.any(outs, fn(out) { result.is_ok(quest_state_write(out:)) }) {
    False -> outs
    True ->
      case quest_progress_step.calls_due_in(state:, rules:) {
        [] -> outs
        rung ->
          list.fold(list.reverse(outs), #([], False), fn(so_far, out) {
            let #(kept, placed) = so_far
            case placed, quest_state_write(out:) {
              False, Ok(with_frames) -> #([with_frames(rung), ..kept], True)
              _, _ -> #([out, ..kept], placed)
            }
          }).0
      }
  }
}

/// For a write of the link that holds a quest state frame (0x35C), the function that gives the
/// write with more frames at its end.
fn quest_state_write(out out: Out) -> Result(fn(List(Frame)) -> Out, Nil) {
  let when_carrying = fn(frames: List(Frame), grown: fn(List(Frame)) -> Out) {
    case
      list.any(frames, fn(sent) { sent.message_id == quest_state.message_id })
    {
      True -> Ok(grown)
      False -> Error(Nil)
    }
  }
  case out {
    ToLink(link_message.Frames(frames:)) ->
      when_carrying(frames, fn(more) {
        ToLink(link_message.Frames(frames: list.append(frames, more)))
      })
    ToLink(link_message.Settled(seq:, frames:)) ->
      when_carrying(frames, fn(more) {
        ToLink(link_message.Settled(seq:, frames: list.append(frames, more)))
      })
    ToLink(link_message.ToSelect(..))
    | ToLink(link_message.Refused(..))
    | ToLink(link_message.Ended(..))
    | ToLink(link_message.UnitNamed(..))
    | ToUnit(..)
    | Log(..)
    | Draw(..)
    | Ask(..)
    | AsksReady(..)
    | AskBy(..)
    | SaveDone(..)
    | Ends(..)
    | StopsWaiting
    | WaitsForTheStop
    | AskMap(..)
    | AskCopy(..)
    | Joins(..)
    | CancelsStayTimers
    | StartsSaveTimer
    | StartsSaveRetry(..)
    | CancelsSaveRetry
    | StartsQuestResetTimer(..)
    | StartsDailyLoginTimer(..)
    | MovesDeadline(..)
    | Chatted(..)
    | Online(..)
    | ReadFriends(..)
    | StartsFriendRound(..)
    | StartsAccountRound(..)
    | Invited(..)
    | Grouped(..)
    | Visitors(..)
    | Guilded(..)
    | Channelled(..)
    | Traded(..)
    | AsksGuildBank(..)
    | AsksGuildRepair(..)
    | AsksGuildItem(..)
    | Listed(..)
    | RunCommand(..)
    | Goes(..)
    | LooksUpInvited(..)
    | StartsReportDeadline(..)
    | CancelsReportDeadline(..)
    | Fails(..)
    | Breaks(..) -> Error(Nil)
  }
}

/// An accepted turn-in: the effects before it are written, the entropy its rewards need is
/// drawn by the host, and then the store is asked.
pub fn start_turn_in(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  effects effects: List(vendor_trade.Effect),
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  let #(logs, frames) = character_step.trade_effects(effects:)
  let #(state, written) = character_step.writing(state:, frames:)
  let count = quest_turn_in.entropy_needed(turn_in:, tables: rules.tables)
  let #(state, next) =
    character_step.draws_or(
      state:,
      count:,
      waiting: character.WaitingTurnIn(turn_in:, facts:, seq:),
      otherwise: fn(state) {
        ask_turn_in(state:, rules:, now:, turn_in:, facts:, seq:, entropy: <<>>)
      },
    )
  #(state, list.flatten([logs, written, next]))
}

/// The store is asked to save the turn-in with the place the facts hold: the entropy rolls its
/// rewards, the save is numbered, and what it writes is the newest place saved.
pub fn ask_turn_in(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let turn_in = quest_turn_in.rolled(turn_in:, tables: rules.tables, entropy:)
  let earned = achievements_earned(state:, rules:, now:, turn_in:, facts:)
  let turn_in = quest_turn_in.TurnIn(..turn_in, achievements: earned.changes)
  let #(saves, save_sequence) = character.next_save(saves: state.saves)
  let saves = character.forget_acknowledged(saves:)
  let health = Some(facts.life.saved_health)
  let request =
    quest_turn_in.request(
      turn_in:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      save_sequence:,
      saved_at_unix_ms: step.unix_milliseconds(now:),
      place: facts.place,
      return_place: saves.return_place,
      copy: character.copy_beside(saves:, place: facts.place),
      health:,
      path_experience: state.path_experience,
      quests: quest_log.rows(log: turn_in.log, now_ms: now.monotonic_ms),
      action_sets: limited_action_set.rows(saved: state.action_sets),
      wear: wear.to_save(tables: rules.tables, items: state.items),
    )
  let kind = character_ask.TurningIn(turn_in:, facts:, seq:)
  let #(logs, logged) = achievement_step.achievements_unread(state:, earned:)
  #(
    State(
      ..state,
      saves:,
      asking: Some(kind),
      report: Some(save_step.written_report(state:, place: facts.place, health:)),
      logged:,
    ),
    list.append(logs, [Ask(request:, kind:)]),
  )
}

/// The achievements the turn-in's completion ticks and counts: the type 6 slots of the quest, the
/// quest counts of types 3 and 45, the type 54 rows of a level it raises to, the type 42 rows of
/// each standing it gains and the type 37 rows of the tiers its tradeskill experience reaches,
/// for the character as the turn-in leaves it: the log with the quest Completed, the level the
/// experience reaches and the tradeskills, which a count or a prerequisite of an achievement
/// reads (the character's other facts are those it asked with). A won event is judged for the
/// character as it was at the win: a level that its pay reaches may be above the levels its
/// achievements ask for.
fn achievements_earned(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: unit_facts.Facts,
) -> achievement_earn.Earned {
  let after =
    State(
      ..state,
      quests: turn_in.log,
      loaded: store.Character(
        ..state.loaded,
        level: turn_in.credited.progress.level,
      ),
      tradeskills: tradeskill_book.applied(
        book: state.tradeskills,
        changes: turn_in.tradeskills,
      ),
    )
  let level = turn_in.credited.progress.level
  let reached = case level > state.loaded.level {
    True -> [achievement_earn.LevelReached(level:)]
    False -> []
  }
  let standings = holding_step.standings_reached(turn_in.gains)
  let #(won, completed) = case turn_in.source {
    quest_turn_in.OfQuest(quest_id:) -> #([], [
      achievement_earn.Quest(quest_id:),
      ..contracts_of(quest_id:, tables: rules.tables)
    ])
    quest_turn_in.OfEvent(event_id:, medal:) -> #(
      [achievement_earn.EventWon(public_event_id: event_id.value, medal:)],
      [],
    )
  }
  let of_win =
    achievement_earn.earned_by(
      tables: rules.tables,
      held: state.achievements,
      subjects: won,
      asker: character_step.asker_of(state:, rules:, place: facts.place),
      now_filetime: now.filetime,
    )
  let of_rest =
    achievement_earn.earned_by(
      tables: rules.tables,
      held: achievement_earn.applied(
        held: state.achievements,
        changes: of_win.changes,
      ),
      subjects: list.flatten([
        completed,
        reached,
        standings,
        achievement_stands.tiers_reached(
          book: after.tradeskills,
          changes: turn_in.tradeskills,
          tables: rules.tables,
        ),
        achievement_step.judged_again(state: after, rules:),
      ]),
      asker: character_step.asker_of(state: after, rules:, place: facts.place),
      now_filetime: now.filetime,
    )
  achievement_earn.Earned(
    changes: achievement_earn.applied(
      held: of_win.changes,
      changes: of_rest.changes,
    ),
    unread: list.append(of_win.unread, of_rest.unread),
  )
}

/// The contract a turned-in quest is, when it is one, by the quality and the type of its
/// PeriodicQuestGroup, 0 for a group the tables do not hold.
fn contracts_of(
  quest_id quest_id: Int,
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  case quest2.get(tables:, id: Quest2Id(quest_id)) {
    Error(Nil) -> []
    Ok(quest) -> {
      use <- bool.guard(when: !quest_row.is_contract(quest:), return: [])
      let #(quality, contract_type) = case
        periodic_quest_group.get(
          tables:,
          id: quest2.periodic_quest_group_id(quest),
        )
      {
        Ok(group) -> #(group.contract_quality_enum, group.contract_type_enum)
        Error(Nil) -> #(0, 0)
      }
      [achievement_earn.ContractCompleted(quality:, contract_type:)]
    }
  }
}

/// The store answered the turn-in. Saved: the items and credits and the log it leaves, the
/// rewards' frames, the experience, then 0x919 and the quest's state, the tutorial's next quest,
/// and what the reward items opened; the client's intent, if one asked, is settled last. Not
/// saved: a line, nothing changes, and the intent is settled at once.
pub fn turn_in_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  // What a saved turn-in leaves, which its 0x0860s tell and the state then holds.
  let tradeskills =
    tradeskill_book.applied(
      book: state.tradeskills,
      changes: turn_in.tradeskills,
    )
  let achievements =
    achievement_earn.applied(
      held: state.achievements,
      changes: turn_in.achievements,
    )
  case
    quest_turn_in.answered(
      tables: rules.tables,
      turn_in:,
      items: state.items,
      currencies: state.currencies,
      account_currencies: state.account_currencies,
      tradeskills:,
      talents: talents.of(
        achievements:,
        picks: state.talent_picks,
        tables: rules.tables,
      ),
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    quest_turn_in.NotSaved(effects:) -> {
      let #(logs, frames) = character_step.trade_effects(effects:)
      character_step.settled_or_written(
        state:,
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    quest_turn_in.Saved(
      items:,
      currencies:,
      account_currencies:,
      rewards:,
      then:,
    ) -> {
      let before = state.quests
      let held_before = state.items
      let state =
        State(
          ..state,
          items:,
          currencies:,
          account_currencies:,
          achievements:,
          // Its save held the judged rows too when the judging's own had no answer.
          stands: case state.stands {
            character.StandsOwed(..) as owed -> owed
            character.StandsAsked(..) | character.StandsJudged ->
              character.StandsJudged
          },
          standings: reputation_standing.gained(
            standings: state.standings,
            gains: turn_in.gains,
          ),
          tradeskills:,
          quests: turn_in.log,
          reward_tracks: case turn_in.track_points {
            Some(store.RewardTrackPoints(held:, after:)) ->
              holding_step.with_reward_track(
                tracks: state.reward_tracks,
                row: store.HeldRewardTrack(..held, points: after),
              )
            None -> state.reward_tracks
          },
        )
      let #(state, joined) = case turn_in.tradeskills {
        [] -> #(state, False)
        _ -> holding_step.auto_recipes_joined(state:, rules:)
      }
      // The turn-in saved its achievements, so what they name is owed: the titles and the
      // recipes are asked of the store at the end of the input.
      let titled =
        achievement_earn.titles_of(
          tables: rules.tables,
          owned: state.titles,
          changes: turn_in.achievements,
        )
      let state =
        State(
          ..achievement_step.recipes_queued(
            state:,
            rules:,
            changes: turn_in.achievements,
          ),
          titles_owed: list.unique(list.append(
            state.titles_owed,
            list.map(titled.grants, fn(source) { source.title_id }),
          )),
        )
      // A quest the turn-in completed may be a column of a bounty.
      let state = path_step.bounties_judged(state:, rules:)
      let #(state, items_out, items_wait) = case
        items != held_before || joined
      {
        True -> holding_step.items_copied(state:, items:, before: [])
        False -> #(state, [], [])
      }
      let #(reward_logs, reward_frames) =
        character_step.trade_effects(effects: rewards)
      let #(state, rewarded) =
        character_step.writing(state:, frames: reward_frames)
      let #(state, experienced) =
        quest_progress_step.gained(
          state:,
          rules:,
          now:,
          credited: turn_in.credited,
          told: None,
        )
      let #(state, geared, gear_waits) =
        holding_step.gear_copied(state:, rules:, before: [])
      let #(then_logs, then_frames) =
        character_step.trade_effects(effects: then)
      let #(state, after) = character_step.writing(state:, frames: then_frames)
      let #(state, next_frames) =
        next_tutorial_quest(state:, rules:, now:, turn_in:)
      let #(state, next) = character_step.writing(state:, frames: next_frames)
      let #(state, settled) =
        quest_progress_step.settled_by(state:, rules:, now:, facts:)
      let moves =
        deadline_timer.moved(
          before: quest_log.next_deadline(log: before),
          after: quest_log.next_deadline(log: state.quests),
          now_ms: now.monotonic_ms,
        )
      let #(state, finished) =
        character_step.settled_or_written(
          state:,
          seq:,
          before: [],
          frames: settled.frames,
          told: Told(
            ..settled,
            frames: [],
            moves: list.append(moves, settled.moves),
          ),
          copied: list.append(items_wait, gear_waits),
        )
      #(
        state,
        list.flatten([
          title_step.missing_title_logs(titled:),
          items_out,
          reward_logs,
          rewarded,
          experienced,
          geared,
          then_logs,
          after,
          next,
          finished,
          holding_step.items_timer(before: held_before, after: items, now:),
        ]),
      )
    }
  }
}

/// The frames of the next tutorial quest, with the log that holds it, when the completed quest is
/// one of the tutorial chain and the log holds the quest due next (`tutorial.grant`).
fn next_tutorial_quest(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
) -> #(State, List(Frame)) {
  let chain = rules.quests.tutorial_chain
  let chained = case turn_in.source {
    quest_turn_in.OfQuest(quest_id:) ->
      tutorial.is_chain_quest(chain:, quest_id:)
    quest_turn_in.OfEvent(..) -> False
  }
  let granted = case chained {
    True ->
      tutorial.grant(
        chain:,
        log: state.quests,
        faction_id: state.loaded.faction_id,
        tables: rules.tables,
        now_ms: now.monotonic_ms,
      )
    False -> None
  }
  case granted {
    Some(tutorial.Granted(log:, frame:)) -> #(State(..state, quests: log), [
      frame,
    ])
    None -> #(state, [])
  }
}

/// The quest reset timer ran out: a reset that is due is told, and the timer starts again.
pub fn reset_timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  case quest_log.reset_due(log: state.quests, numbers: rules.numbers, now:) {
    quest_log.NotYet(after_ms:) -> #(state, [StartsQuestResetTimer(after_ms:)])
    quest_log.Reset(log:, frame:, after_ms:) -> {
      let state = State(..state, quests: log)
      // The reset time of the new day decides the day's Good contracts, which the client
      // is told after the reset (`good_contract`).
      let good =
        good_contract.good_contracts(
          tables: rules.tables,
          reset_time: quest_log.told_reset(log:),
        )
      // The rotation of the new day follows the Good contracts: the new reset time is its
      // entry id and the day's pick (`reward_rotation`).
      let rotation =
        reward_rotation.frames_at(
          tables: rules.tables,
          numbers: rules.numbers,
          quests: state.quests,
          level: state.loaded.level,
          at_ms: step.unix_milliseconds(now:),
          content_type: reward_rotation.quest_reward_content_type,
        )
      let #(state, written) =
        character_step.writing(state:, frames: [
          frame,
          good_contract.frame(good:),
          ..rotation
        ])
      let #(state, tail, _) =
        character_step.tail_outs(state:, told: character_step.quiet)
      #(
        state,
        list.flatten([written, [StartsQuestResetTimer(after_ms:)], tail]),
      )
    }
  }
}

/// The quest deadline timer ran out: each quest past its time is botched.
pub fn deadline_timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let #(log, botched) =
    quest_log.expire(log: state.quests, now_ms: now.monotonic_ms)
  let state = State(..state, quests: log)
  let frames =
    list.map(botched, fn(quest_id) {
      quest_log.quest_state_frame(quest_id:, state: 4, objective_id: 0)
    })
  let #(state, written) = character_step.writing(state:, frames:)
  let #(state, tail, _) =
    character_step.tail_outs(
      state:,
      told: Told(
        frames: [],
        moves: deadline_timer.moved(
          before: None,
          after: quest_log.next_deadline(log:),
          now_ms: now.monotonic_ms,
        ),
        released: [],
      ),
    )
  // A quest that ran out is saved, so the botch outlasts the connection.
  let #(state, saved) = case botched {
    [] -> #(state, [])
    [_, ..] -> save_step.pull(state:, rules:, now:, then: after_save.Playing)
  }
  #(state, list.flatten([written, tail, saved]))
}
