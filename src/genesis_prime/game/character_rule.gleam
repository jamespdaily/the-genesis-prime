//// The character's rule (the Design of #1483, 4.2): a message in, the new state and what to
//// carry out, in order. Part 7a1 decides experience, level and the bars; part 7a2 the quests,
//// the objectives, the turn-in and the save; the later parts add the rest.
////
//// ```
//// step(State, Rules, Now, Message) ─▶ #(State, List(Out))
////   Forwarded(seq, ActionSetSaved, facts) ─▶ the builder's rule judges it
////        bars changed ─▶ ToUnit(Copy(r+1, BarsChanged, before: the answer's frames)); Settled
////                        at the unit's Applied
////        unchanged    ─▶ ToLink(Settled(seq, the answer's frames)) at once
////   Event(from, Killed(credit)), Credited(credited) ─▶ experience.credited, then
////        no rise ─▶ ToLink(Frames([0x1ac]))   (held while a Level is unapplied)
////        a rise  ─▶ ToUnit(Copy(r+1, LevelChanged(level, after_stat), before: [0x1ac])), and
////                   the character's own frames are held until `Applied`
////   Applied(from, kind, revision), Attached(address, revisions) ─▶ genesis_prime/game/barrier
////   Event(from, facts, Killed | Counted | Advanced | Moved), HeldChanged(facts)
////        ─▶ the experience (a kill), then objective.advance and objective.settle against `facts`:
////           the progress and state frames, the button frames, the quest deadline's move,
////           ToUnit(Copy(Quests)) when the view or the buttons changed, ToUnit(Release(unit))
////   Forwarded(seq, Quest | QuestTurnedIn | Interaction, facts) ─▶ the quest, turn-in or talk rule
////   Completing(facts) ─▶ the next quest the server owes the player completed: Draw, then Ask
////   Timer(SaveTimer | QuestResetTimer | QuestDeadlineTimer), Save(then)
////        ─▶ ToUnit(ReportNow(request)); Reported(from, request, report) ─▶ Ask(SavingPlace)
////   Camped, MapEnded, UnitEnded, ReportLate ─▶ the save rows (genesis_prime/game/character_save)
////   Answered(outcome) ─▶ genesis_prime/game/character_ask, then the kind's rule reads the answer
//// ```
////
//// - **A message of the unit is taken only from the attached unit** (`State.unit`, Design 4.2a):
////   `Event` and `Applied` from another address are dropped with a log line.
//// - **The character decides and the unit applies.** The level, the experience, the bars and
////   the points spent are the character's; the unit reads the level as its stat 10 and the
////   bars as a copy (genesis_prime/game/copies).
//// - **Every effect is an `Out` in the order made**; the host carries each out at once and
////   takes the unit's `Applied` before the next input.

import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/ability_book
import genesis_prime/game/ability_book_frame
import genesis_prime/game/ability_points
import genesis_prime/game/barrier.{type Release, type Wait, Settled, Wait}
import genesis_prime/game/character.{type State, State}
import genesis_prime/game/character_ask
import genesis_prime/game/character_state
import genesis_prime/game/chat
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/deadline_timer.{type DeadlineTimer}
import genesis_prime/game/dev_command
import genesis_prime/game/experience.{
  type Credited, Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/game/gear
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/interaction
import genesis_prime/game/limited_action_set
import genesis_prime/game/movement
import genesis_prime/game/objective.{type ScriptRows}
import genesis_prime/game/player_life
import genesis_prime/game/quest
import genesis_prime/game/quest_advance
import genesis_prime/game/quest_log
import genesis_prime/game/quest_turn_in
import genesis_prime/game/shown
import genesis_prime/game/start_place
import genesis_prime/game/target_group
import genesis_prime/game/tutorial.{type Chain}
import genesis_prime/game/vendor.{type Vendors}
import genesis_prime/game/vendor_trade
import genesis_prime/link/message as link_message
import genesis_prime/message/action_set_save.{type ActionSetSave}
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/message/quest_turn_in as quest_turn_in_message
import genesis_prime/shared/amp_spec
import genesis_prime/shared/chat_tell
import genesis_prime/shared/copy.{
  BarsChanged, BarsKind, GearKind, LevelChanged, LevelKind, QuestsChanged,
  QuestsKind,
}
import genesis_prime/shared/kill_credit.{type Credit}
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/shared/prerequisite.{Factions}
import genesis_prime/shared/spell_plan
import genesis_prime/shared/spell_tier
import genesis_prime/shared/top_zone
import genesis_prime/shared/unit_report
import genesis_prime/step.{
  type ConnectionId, type LogLevel, type Now, LogDebug, LogError, LogInfo,
  LogWarning,
}
import genesis_prime/store.{type AccountId}
import genesis_prime/table/creature2
import genesis_prime/table/loader/store as table_store
import genesis_prime/unit/message as unit_message
import genesis_prime/world_map/game_number.{type GameNumbers}
import genesis_prime/world_map/unit_address
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// What the rule reads besides the state: the client's tables and the game numbers, and the
/// loadout the character entered with (the bag slots the abilities of a level go into),
/// none of which a step changes.
pub type Rules {
  Rules(
    tables: table_store.Tables,
    numbers: GameNumbers,
    loadout: Loadout,
    account_id: AccountId,
    /// The realm's name, the one a whisper's realm name must equal.
    realm_name: String,
    /// The connection a whisper's replies are told to.
    connection: ConnectionId,
    /// Whether a `!` line is a development command.
    dev_commands: Bool,
    quests: QuestRules,
  )
}

/// What the quest rules read of the content load (genesis_prime/game/connection/state
/// `Settings`): the objectives that count a unit again, the scripted ones a settle leaves open
/// or completes at a marker, the script rows, the tutorial chain, and the creatures that sell.
pub type QuestRules {
  QuestRules(
    reused_unit_objectives: Set(Int),
    held_objectives: Set(Int),
    arrival_objectives: Set(Int),
    script_rows: ScriptRows,
    tutorial_chain: Chain,
    vendors: Vendors,
  )
}

/// What one step decided, in order, for the host to carry out.
pub type Out {
  /// A message for the link.
  ToLink(message: link_message.Message)
  /// A message for the unit.
  ToUnit(message: unit_message.Message)
  /// A log line; the host says whom it is about.
  Log(level: LogLevel, text: String)
  /// The host draws `count` values of the connection's random stream and answers `Drawn`: the
  /// turn-in's rewards need them (the stream stays the host's until part 11a).
  Draw(count: Int)
  /// The character's ask: the host waits for its answer and the character's next message is
  /// `Answered`. It ends the step: nothing follows it.
  Ask(request: store.Request, kind: character_ask.Kind)
  /// The save ended, with an answer or without one, and what follows it goes on
  /// (genesis_prime/game/character_ask `AfterSave`): the host carries on with the player, the
  /// leave or the camp. It ends the step.
  SaveDone(then: character_ask.AfterSave)
  /// The connection ends with reason 8 and this error line, and the ask's pending work is
  /// discarded: nothing more is saved. It ends the step.
  Ends(text: String)
  /// The server began stopping, so the connection stops waiting. It ends the step.
  StopsWaiting
  /// The server began stopping while the periodic save was out: the player goes on in the world
  /// and takes no more of this step, and the stop that follows saves. It ends the step.
  WaitsForTheStop
  /// Start the timer that saves the player's place.
  StartsSaveTimer
  /// Start the timer that fires at the next quest reset, in `after_ms`.
  StartsQuestResetTimer(after_ms: Int)
  /// Start or cancel the quest deadline timer.
  MovesQuestDeadline(move: DeadlineTimer)
  /// A tell, watch, group join or log of the chat that the host carries out as it does for the
  /// entry's and the camp's. Never a `Send` (a frame goes to the link), a `TellSay` (it goes to
  /// the unit as `Say`) or a `RunCommand` (it is `RunCommand` here).
  Chatted(effect: chat.Effect)
  /// A development command line the tables allow, to be run by the host after what came
  /// before it; always the last out of its step.
  RunCommand(command: dev_command.Command)
  /// Start or cancel the item expiry timer, for the earliest moment a held item runs out.
  MovesItemExpiry(move: DeadlineTimer)
}

/// One message in, the new state and what to carry out, in order.
pub fn step(
  state state: State,
  rules rules: Rules,
  now now: Now,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  case message {
    character_message.Forwarded(seq:, intent:, facts:) ->
      forwarded(state:, rules:, now:, seq:, intent:, facts:)
    character_message.Event(from:, facts:, event:) ->
      case from == state.unit {
        False -> dropped(state:, what: "an event")
        True -> event_taken(state:, rules:, now:, facts:, event:)
      }
    character_message.Expiring(..)
    | character_message.ItemsGiven(..)
    | character_message.CurrencySet(..)
    | character_message.ItemsSpent(..) -> panic as "not built"
    character_message.Credited(credited:) ->
      gained(state:, rules:, credited:, told: None)
    character_message.HeldChanged(facts:) -> {
      let #(state, told) = settled_by(state:, rules:, now:, facts:)
      event_outs(state:, told:)
    }
    character_message.Timer(timer:) -> timer_fired(state:, rules:, now:, timer:)
    character_message.Completing(facts:) ->
      completing(state:, rules:, now:, facts:)
    character_message.Drawn(entropy:) -> drawn(state:, rules:, now:, entropy:)
    character_message.Answered(outcome:) ->
      answered(state:, rules:, now:, outcome:)
    character_message.Save(then:) -> pull(state:, then:)
    character_message.Reported(from:, request:, report:) ->
      reported(state:, rules:, now:, from:, request:, report:)
    character_message.ReportLate(request:) ->
      report_late(state:, rules:, now:, request:)
    character_message.Camped(from:, report:) ->
      final(
        state:,
        rules:,
        now:,
        from:,
        report: Some(report),
        then: character_ask.Camped,
        warning: None,
      )
    character_message.MapEnded(from:, report:) ->
      final(
        state:,
        rules:,
        now:,
        from:,
        report: Some(report),
        then: character_ask.Leaving(notice: Some(LostUserServer)),
        warning: Some("the unit's map ended"),
      )
    character_message.UnitEnded(from:) ->
      final(
        state:,
        rules:,
        now:,
        from:,
        report: state.report,
        then: character_ask.Leaving(notice: Some(LostUserServer)),
        warning: Some("the unit ended with no camp"),
      )
    character_message.Applied(from:, kind:, revision:) ->
      case from == state.unit {
        False -> dropped(state:, what: "an Applied")
        True -> {
          let #(barrier, release) =
            barrier.applied(barrier: state.barrier, kind:, revision:)
          #(State(..state, barrier:), released(release:))
        }
      }
    character_message.Attached(address:, revisions:, report:) -> {
      let #(barrier, release) =
        barrier.reattached(barrier: state.barrier, revisions:)
      // The report of the unit that left is not the new unit's place: its entry is the first
      // report held, so a unit that ends before it reports still has its place saved.
      #(
        State(..state, unit: address, barrier:, report: Some(report)),
        released(release:),
      )
    }
    character_message.Chatted(asked:) -> {
      let #(chat, effects) =
        chat.take(
          chat: state.chat,
          asked:,
          realm_name: rules.realm_name,
          connection: rules.connection,
          tables: rules.tables,
          dev_commands: rules.dev_commands,
        )
      chat_decided(state:, chat:, effects:)
    }
    character_message.Told(tell:) -> {
      let #(chat, effects) = chat.told(chat: state.chat, tell:)
      chat_decided(state:, chat:, effects:)
    }
    character_message.Start(..)
    | character_message.Stop(..)
    | character_message.Pause
    | character_message.Resume ->
      panic as "the connection's rest takes the link's messages until part 8"
  }
}

/// The ask the character has out ended: the table says what next
/// (genesis_prime/game/character_ask), and the kind's rule reads the answer.
fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  case state.asking {
    None -> dropped(state:, what: "an answer with no ask out")
    Some(kind) -> {
      let state = State(..state, asking: None)
      let next = character_ask.next(kind:, outcome:)
      case next, kind {
        character_ask.Read(answer: store.ForItems(answer:)),
          character_ask.TurningIn(turn_in:, facts:, seq:)
        ->
          turn_in_answered(
            state:,
            rules:,
            now:,
            turn_in:,
            facts:,
            seq:,
            answer:,
          )
        _, character_ask.MovingItem(..)
        | _, character_ask.Buying(..)
        | _, character_ask.Selling(..)
        | _, character_ask.Granting(..)
        -> panic as "not built"
        character_ask.Read(..), character_ask.TurningIn(..)
        | character_ask.Read(..), character_ask.SavingPlace(..)
        | character_ask.WarnsAndGoesOn(..), character_ask.TurningIn(..)
        | character_ask.WarnsAndGoesOn(..), character_ask.SavingPlace(..)
        | character_ask.Lost(..), character_ask.TurningIn(..)
        | character_ask.Lost(..), character_ask.SavingPlace(..)
        | character_ask.Stopped, character_ask.TurningIn(..)
        | character_ask.Stopped, character_ask.SavingPlace(..)
        | character_ask.NotAsked(..), character_ask.TurningIn(..)
        | character_ask.NotAsked(..), character_ask.SavingPlace(..)
        -> #(state, ended_without_reading(kind:, next:))
      }
    }
  }
}

/// What an ask that ended with no answer for its own rule to read leaves for the host.
fn ended_without_reading(
  kind kind: character_ask.Kind,
  next next: character_ask.Next,
) -> List(Out) {
  case next, kind {
    _, character_ask.MovingItem(..)
    | _, character_ask.Buying(..)
    | _, character_ask.Selling(..)
    | _, character_ask.Granting(..)
    -> panic as "not built"
    character_ask.Stopped, character_ask.TurningIn(..) -> [StopsWaiting]
    character_ask.Stopped, character_ask.SavingPlace(then:) ->
      case then {
        // The stop that follows saves; the player goes on in the world until it comes.
        character_ask.Playing -> [WaitsForTheStop]
        character_ask.Camped -> [StopsWaiting]
        character_ask.Leaving(..) -> [SaveDone(then:)]
      }
    character_ask.Lost(text:), character_ask.TurningIn(..) -> [Ends(text:)]
    character_ask.Lost(text:), character_ask.SavingPlace(..) -> [Ends(text:)]
    character_ask.WarnsAndGoesOn(level:, text:),
      character_ask.SavingPlace(then:)
    -> [
      Log(level:, text:),
      SaveDone(then:),
    ]
    character_ask.NotAsked(text:), character_ask.SavingPlace(then:) ->
      case then {
        character_ask.Leaving(..) -> [
          Log(level: LogError, text:),
          SaveDone(then:),
        ]
        character_ask.Playing | character_ask.Camped -> [Ends(text:)]
      }
    character_ask.NotAsked(text:), character_ask.TurningIn(..) -> [Ends(text:)]
    character_ask.WarnsAndGoesOn(..), character_ask.TurningIn(..) ->
      panic as "a turn-in with no answer is lost, not gone on from"
    character_ask.Read(answer: store.ForMove(answer:)),
      character_ask.SavingPlace(then:)
    ->
      list.append(
        list.map(movement.saved(answer:), fn(effect) {
          case effect {
            movement.Fault(text:) -> Log(level: LogError, text:)
            movement.Note(text:) -> Log(level: LogInfo, text:)
          }
        }),
        [SaveDone(then:)],
      )
    character_ask.Read(..), character_ask.TurningIn(..)
    | character_ask.Read(..), character_ask.SavingPlace(..)
    -> panic as "the table reads only an answer of the ask's own kind"
  }
}

/// The end of the watch a whisper's target is found through: the speaker is answered 0x1d9 and
/// the whisper forgotten. `Error(Nil)` when the watch is none of the chat's.
pub fn watch_ended(
  state state: State,
  watch watch: step.WatchId,
) -> Result(#(State, List(Out)), Nil) {
  case chat.watch_ended(chat: state.chat, watch:) {
    Ok(#(chat, effects)) -> Ok(chat_decided(state:, chat:, effects:))
    Error(Nil) -> Error(Nil)
  }
}

/// The chat's new state and what it decided, as outs in the order made: a write is the
/// character's own frame (held while a level is unapplied), a line for the map goes to the
/// unit, a command is the last out for the host to run, and the rest is the chat's effects for
/// the host to carry out.
fn chat_decided(
  state state: State,
  chat chat: chat.Chat,
  effects effects: List(chat.Effect),
) -> #(State, List(Out)) {
  let state = State(..state, chat:)
  let #(barrier, outs) =
    list.fold(effects, #(state.barrier, []), fn(so_far, effect) {
      let #(barrier, outs) = so_far
      case effect {
        chat.Send(frame:) -> {
          let #(barrier, now) = barrier.own_frames(barrier:, frames: [frame])
          case now {
            [] -> #(barrier, outs)
            frames -> #(barrier, [ToLink(link_message.Frames(frames:)), ..outs])
          }
        }
        chat.TellSay(said:) -> #(barrier, [
          ToUnit(unit_message.Say(said:)),
          ..outs
        ])
        chat.RunCommand(command:) -> #(barrier, [RunCommand(command:), ..outs])
        chat.Tell(..)
        | chat.TellWatched(..)
        | chat.UnknownZone(..)
        | chat.Watch(..)
        | chat.Unwatch(..)
        | chat.JoinGroup(..)
        | chat.LeaveGroup(..)
        | chat.Unhandled(..) -> #(barrier, [Chatted(effect:), ..outs])
      }
    })
  #(State(..state, barrier:), list.reverse(outs))
}

/// What the connection does with a tell when it holds no player in the world: a whisper is
/// answered `NotHeard`, any other tell is dropped.
pub fn without_player(tell tell: chat_tell.Tell) -> List(Out) {
  case tell {
    chat_tell.Whisper(whisper:, from:, ..) -> [
      Chatted(effect: chat.Tell(
        to: step.Connection(from),
        tell: chat_tell.NotHeard(whisper:),
      )),
    ]
    chat_tell.ZoneLine(..) | chat_tell.Heard(..) | chat_tell.NotHeard(..) -> []
  }
}

fn dropped(state state: State, what what: String) -> #(State, List(Out)) {
  unwanted(
    state:,
    text: what
      <> " was dropped: it is not from the unit the character is attached to",
  )
}

/// What the barrier let go, as messages for the link: the frames, then the `Settled`.
fn released(release release: Release) -> List(Out) {
  let frames = case release.frames {
    [] -> []
    held -> [ToLink(link_message.Frames(frames: held))]
  }
  let settled = case release.settled {
    Some(Settled(seq:, frames:)) -> [
      ToLink(link_message.Settled(seq:, frames:)),
    ]
    None -> []
  }
  list.append(frames, settled)
}

/// A client intent the unit forwarded with the facts it read. Only the ability builder's save
/// is forwarded in part 7a1.
fn forwarded(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  intent intent: intent_character.Intent,
  facts facts: shown.Facts,
) -> #(State, List(Out)) {
  case intent {
    intent_character.ActionSetSaved(save:) ->
      bars_saved(state:, rules:, seq:, save:, facts:)
    intent_character.Interaction(asked:) ->
      talked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Quest(asked:) ->
      quest_asked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.QuestTurnedIn(turn_in:) ->
      turn_in_asked(state:, rules:, now:, seq:, facts:, message: turn_in)
    intent_character.Chat(..)
    | intent_character.Inventory(..)
    | intent_character.Purchase(..)
    | intent_character.BuyBack(..)
    | intent_character.Sale(..) -> panic as "not built"
  }
}

/// The ability builder's save, judged against the level, the points, the book, and the life
/// and combat the facts hold. The answer goes with the copy of the bars when what the unit
/// reads changes, so it is written before the standing spells the new AMPs start; when that
/// does not change, it settles the intent at once.
fn bars_saved(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  save save: ActionSetSave,
  facts facts: shown.Facts,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let level = state.loaded.level
  let player =
    limited_action_set.Player(
      level:,
      class_id: state.loaded.class_id,
      points_total: ability_points.total(tables:, level:),
      book: ability_book.book(tables:, loadout: rules.loadout, level:),
      dead: player_life.state(life: facts.life) == player_life.Dead,
      in_combat: player_life.in_combat(life: facts.life),
    )
  let #(saved, effects) =
    limited_action_set.take(
      unlocks: limited_action_set.unlocks(tables:),
      tiers: spell_tier.tiers(tables:),
      amps: amp_spec.specs(tables:),
      player:,
      saved: state.action_sets,
      class_bar: rules.loadout.abilities,
      save:,
    )
  let answer =
    list.filter_map(effects, fn(effect) {
      case effect {
        limited_action_set.Send(frame:) -> Ok(frame)
        limited_action_set.Log(..) -> Error(Nil)
      }
    })
  let logs =
    list.filter_map(effects, fn(effect) {
      case effect {
        limited_action_set.Log(level:, text:) -> Ok(Log(level:, text:))
        limited_action_set.Send(..) -> Error(Nil)
      }
    })
  let bars = limited_action_set.held_bars(saved:)
  let changed = bars != limited_action_set.held_bars(saved: state.action_sets)
  let state = State(..state, action_sets: saved)
  case changed {
    False -> {
      let #(barrier, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: [],
          frames: answer,
        )
      #(State(..state, barrier:), list.append(logs, released(release:)))
    }
    True -> {
      let #(barrier, revision) =
        barrier.sent(barrier: state.barrier, kind: BarsKind)
      let #(barrier, release) =
        barrier.intent_decided(
          barrier:,
          seq:,
          waits: [Wait(kind: BarsKind, revision:, before: answer)],
          frames: [],
        )
      #(
        State(..state, barrier:),
        list.flatten([
          logs,
          [
            ToUnit(unit_message.Copy(
              revision:,
              change: BarsChanged(bars:),
              before: answer,
            )),
          ],
          released(release:),
        ]),
      )
    }
  }
}

/// A gain of experience, whatever its source: the experience is the character's and so is the
/// level, with the gear its worn items give at it. A gain with no rise is the character's
/// 0x1ac alone. A rise is one copy of the level to the unit, which carries the 0x1ac before
/// the unit's 0x938 and the points and abilities after it, and until the unit applies it the
/// character holds every frame of its own (part 0 decision 1).
fn gained(
  state state: State,
  rules rules: Rules,
  credited credited: Credited,
  told told: Option(Told),
) -> #(State, List(Out)) {
  let Credited(progress:, effects:) = credited
  let extra = option.unwrap(told, quiet)
  let gains =
    list.filter_map(effects, fn(effect) {
      case effect {
        GainSent(gain:, kind:, unit_id:) ->
          Ok(connection_frames.experience_gained_frame(gain:, kind:, unit_id:))
        LevelRose(..) -> Error(Nil)
      }
    })
  let rose =
    list.any(effects, fn(effect) { effect == LevelRose(progress.level) })
  let from_level = state.loaded.level
  let state =
    State(
      ..state,
      experience: progress.experience,
      loaded: store.Character(..state.loaded, level: progress.level),
    )
  let #(state, written) = case rose {
    False -> {
      let #(state, outs) =
        writing(state:, frames: list.append(gains, extra.frames))
      #(state, outs)
    }
    True -> {
      let tables = rules.tables
      let after_stat =
        list.append(
          ability_points.after_rise(
            tables:,
            from_level:,
            to_level: progress.level,
            spent: limited_action_set.points_spent(
              tiers: spell_tier.tiers(tables:),
              saved: state.action_sets,
            ),
          ),
          ability_book_frame.granted(
            character_number: store.character_id_number(
              state.loaded.character_id,
            ),
            loadout: rules.loadout,
            plans: spell_plan.plans_with_later(tables:),
            from_level:,
            to_level: progress.level,
          ),
        )
      let worn =
        gear.of_items(tables:, items: state.items, level: progress.level)
      let #(counted, revision) =
        barrier.sent(barrier: state.barrier, kind: LevelKind)
      let #(counted, gear_revision) =
        barrier.sent(barrier: counted, kind: GearKind)
      #(State(..state, gear: worn, barrier: counted), [
        ToUnit(unit_message.Copy(
          revision:,
          change: LevelChanged(
            level: progress.level,
            gear: worn,
            gear_revision:,
            after_stat: list.append(after_stat, extra.frames),
          ),
          before: gains,
        )),
      ])
    }
  }
  // A gain that told nothing of the quests leaves the copy of them to the caller, whose intent
  // may wait for it.
  case told {
    None -> #(state, written)
    Some(told) -> {
      let #(state, tail, _) = tail_outs(state:, told:)
      #(state, list.append(written, tail))
    }
  }
}

// ---- what the quest log made, in the order the client reads it ----

/// What a decision about the quest log made: the frames it tells the client (the progress and
/// state, then the buttons), the moves of the quest deadline timer, and the units a use took out
/// of sight, in order.
type Told {
  Told(frames: List(Frame), moves: List(DeadlineTimer), released: List(Int))
}

const quiet = Told(frames: [], moves: [], released: [])

/// `second` after `first`.
fn then_told(first first: Told, second second: Told) -> Told {
  Told(
    frames: list.append(first.frames, second.frames),
    moves: list.append(first.moves, second.moves),
    released: list.append(first.released, second.released),
  )
}

/// What the character's own frames are held behind while a level is unapplied: the frames
/// that can go to the link now.
fn writing(
  state state: State,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  case frames {
    [] -> #(state, [])
    _ -> {
      let #(barrier, now) = barrier.own_frames(barrier: state.barrier, frames:)
      #(State(..state, barrier:), case now {
        [] -> []
        written -> [ToLink(link_message.Frames(frames: written))]
      })
    }
  }
}

/// The moves of the deadline timer, the copy of the quests the unit reads when what it reads
/// changed (with the wait an intent has on it), and the units to take out of sight: the outs
/// that follow the frames.
fn tail_outs(
  state state: State,
  told told: Told,
) -> #(State, List(Out), List(Wait)) {
  let moves = list.map(told.moves, fn(move) { MovesQuestDeadline(move:) })
  let current =
    character.quests_copy(quests: state.quests, buttons: state.buttons)
  let #(state, copied, waits) = case current != state.sent_quests {
    False -> #(state, [], [])
    True -> {
      let #(barrier, revision) =
        barrier.sent(barrier: state.barrier, kind: QuestsKind)
      #(
        State(..state, barrier:, sent_quests: current),
        [
          ToUnit(
            unit_message.Copy(
              revision:,
              change: QuestsChanged(quests: current),
              before: [],
            ),
          ),
        ],
        [Wait(kind: QuestsKind, revision:, before: [])],
      )
    }
  }
  let released =
    list.map(told.released, fn(unit_id) {
      ToUnit(unit_message.Release(unit_id:))
    })
  #(state, list.flatten([moves, copied, released]), waits)
}

/// The outs of something that happened with no client intent behind it: its frames, then the
/// tail.
fn event_outs(state state: State, told told: Told) -> #(State, List(Out)) {
  let #(state, written) = writing(state:, frames: told.frames)
  let #(state, tail, _) = tail_outs(state:, told:)
  #(state, list.append(written, tail))
}

/// A client intent decided: `before` are its log lines, `frames` the frames it writes after the
/// unit's burst, and `told` what its log changes made, whose tail goes out first; the intent
/// is settled when the unit applied each copy it sent.
fn intent_settled(
  state state: State,
  seq seq: Int,
  before before: List(Out),
  frames frames: List(Frame),
  told told: Told,
) -> #(State, List(Out)) {
  let #(state, tail, waits) = tail_outs(state:, told:)
  let #(barrier, release) =
    barrier.intent_decided(barrier: state.barrier, seq:, waits:, frames:)
  #(State(..state, barrier:), list.flatten([before, tail, released(release:)]))
}

fn event_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: shown.Facts,
  event event: character_message.Event,
) -> #(State, List(Out)) {
  case event {
    character_message.Killed(credit:) -> {
      let #(state, told) =
        counted_by(
          state:,
          rules:,
          now:,
          facts:,
          event: objective.Killed(killed_unit(rules:, credit:)),
        )
      gained(
        state:,
        rules:,
        credited: experience.credited(
          progress: Progress(
            experience: state.experience,
            level: state.loaded.level,
          ),
          credit:,
          tables: rules.tables,
          numbers: rules.numbers,
        ),
        told: Some(told),
      )
    }
    character_message.Counted(event: counted) -> {
      let #(state, told) =
        counted_by(state:, rules:, now:, facts:, event: counted)
      event_outs(state:, told:)
    }
    character_message.Advanced(advances:, with:) -> {
      let #(state, told) =
        advanced_by(state:, rules:, now:, facts:, advancing: fn(log) {
          quest_advance.advance(
            log:,
            tables: rules.tables,
            advances:,
            with:,
            now_ms: now.monotonic_ms,
          )
        })
      event_outs(state:, told:)
    }
    character_message.Moved -> {
      let #(state, told) = settled_by(state:, rules:, now:, facts:)
      event_outs(state:, told:)
    }
    character_message.ZoneChanged(world_zone_id:) -> {
      let #(chat, effects) =
        chat.world_zone_reported(
          chat: state.chat,
          world_zone_id:,
          top_zones: top_zone.top_zones(rules.tables),
        )
      chat_decided(state:, chat:, effects:)
    }
    character_message.TerrainReady(world_zone_id:) -> {
      let #(chat, effects) =
        chat.terrain_ready(
          chat: state.chat,
          world_zone_id:,
          top_zones: top_zone.top_zones(rules.tables),
        )
      chat_decided(state:, chat:, effects:)
    }
  }
}

/// The unit a kill's credit names, as the objectives' groups read it: its Creature2 row, the
/// Faction2 its spawn gave it and the race of its row.
fn killed_unit(rules rules: Rules, credit credit: Credit) -> target_group.Unit {
  let assert Ok(row) =
    creature2.get(tables: rules.tables, id: credit.creature_id)
    as "the kill's creature row was read by the experience rule"
  target_group.Unit(
    creature_id: credit.creature_id,
    faction_id: credit.faction_id,
    unit_race_id: creature2.unit_race_id(row),
  )
}

/// The player's quests as the checks of the quest rules read them, at `place`: the character's
/// own row and level (the unit's stat 10 is the same number), its factions (a player's unit is
/// made with the character's faction as both, and nothing changes either), the world and zone
/// of the place, the items it holds and its ability book.
fn asker_of(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
) -> quest.Asker {
  let level = state.loaded.level
  quest.Asker(
    player: prerequisite.player_of(
      tables: rules.tables,
      character: state.loaded,
      world_id: start_place.world_id(place),
      zone: start_place.world_zone_id(place),
      level:,
    ),
    factions: Factions(
      current: state.loaded.faction_id,
      base: state.loaded.faction_id,
    ),
    log: state.quests,
    checker: prerequisite.Checker(
      items: state.items,
      book: ability_book.bag(loadout: rules.loadout, level:),
      world_difficulty: prerequisite.world_difficulty,
    ),
  )
}

/// What an event does to the log, and then what that opens, counted as well (`settle`).
fn counted_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: shown.Facts,
  event event: objective.Event,
) -> #(State, Told) {
  advanced_by(state:, rules:, now:, facts:, advancing: fn(log) {
    objective.advance(
      log:,
      tables: rules.tables,
      event:,
      reused: rules.quests.reused_unit_objectives,
      scripts: rules.quests.script_rows,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The log after `advancing` moved it and after what that opened is counted as well.
fn advanced_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: shown.Facts,
  advancing advancing: fn(quest_log.QuestLog) -> objective.Advanced,
) -> #(State, Told) {
  let advanced = advancing(state.quests)
  let settled = settle(state:, rules:, now:, facts:, log: advanced.log)
  told(
    state:,
    rules:,
    now:,
    advanced: objective.Advanced(
      log: settled.log,
      effects: list.append(advanced.effects, settled.effects),
    ),
  )
}

/// What the player holds or the place they stand at opens, counted.
fn settled_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: shown.Facts,
) -> #(State, Told) {
  told(
    state:,
    rules:,
    now:,
    advanced: settle(state:, rules:, now:, facts:, log: state.quests),
  )
}

fn settle(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: shown.Facts,
  log log: quest_log.QuestLog,
) -> objective.Advanced {
  let tables = rules.tables
  objective.settle_on(
    log:,
    tables:,
    items: state.items,
    zones: top_zone.chain_or_zone(
      tables:,
      world_zone_id: start_place.world_zone_id(facts.place),
    ),
    facts:,
    numbers: rules.numbers,
    arrival_objectives: rules.quests.arrival_objectives,
    scripts: rules.quests.script_rows,
    held_objectives: rules.quests.held_objectives,
    unix_ms: step.unix_milliseconds(now:),
    now_ms: now.monotonic_ms,
  )
}

/// The state keeping the log the rule returned, the buttons it opens and the quests it owes the
/// player's completion, and what is told for it: the progress and state frames, the button
/// changes after them, the deadline timer's move, and the units a use takes out of sight. The
/// server's completion of a quest sends nothing here: it is queued once, and
/// `Completing` takes it.
fn told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  advanced advanced: objective.Advanced,
) -> #(State, Told) {
  let held = state.buttons
  let buttons = objective.buttons(log: advanced.log, tables: rules.tables)
  let completing =
    list.fold(advanced.effects, state.completing, fn(queued, effect) {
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
    })
  #(
    State(..state, quests: advanced.log, buttons:, completing:),
    Told(
      frames: list.append(
        objective.frames(effects: advanced.effects),
        list.map(objective.button_changes(held:, now: buttons), fn(change) {
          objective.button_frame(change:)
        }),
      ),
      moves: deadline_timer.moved(
        before: quest_log.next_deadline(log: state.quests),
        after: quest_log.next_deadline(log: advanced.log),
        now_ms: now.monotonic_ms,
      ),
      released: list.filter_map(advanced.effects, fn(effect) {
        case effect {
          objective.ReleaseUnit(unit_id:) -> Ok(unit_id)
          objective.SendProgress(..)
          | objective.SendState(..)
          | objective.CompleteByServer(..) -> Error(Nil)
        }
      }),
    ),
  )
}

// ---- the client's talk, quest messages and turn-in ----

/// The player's own standing for the rules that talk to units.
fn standing_of(
  state state: State,
  place place: start_place.Place,
) -> interaction.Player {
  let assert Ok(faction) = shown.faction_of(faction_id: state.loaded.faction_id)
    as "a character's faction is Exile or Dominion (start_place)"
  interaction.Player(race_id: state.loaded.race_id, faction:, place:)
}

/// The log lines and the frames of a trade rule's effects, in order: a 0x106 for a refusal.
fn trade_effects(
  effects effects: List(vendor_trade.Effect),
) -> #(List(Out), List(Frame)) {
  #(
    list.filter_map(effects, fn(effect) {
      case effect {
        vendor_trade.Log(level:, text:) -> Ok(Log(level:, text:))
        vendor_trade.Send(..) | vendor_trade.Refuse(..) -> Error(Nil)
      }
    }),
    list.filter_map(effects, fn(effect) {
      case effect {
        vendor_trade.Send(frame:) -> Ok(frame)
        vendor_trade.Refuse(code:) ->
          Ok(connection_frames.generic_error_frame(code:))
        vendor_trade.Log(..) -> Error(Nil)
      }
    }),
  )
}

/// A request to talk to a unit: the dialog or the vendor's window opens, and a talk to a creature
/// an objective names is counted, after the dialog is opened.
fn talked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: shown.Facts,
  asked asked: interaction.Asked,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let taken =
    interaction.take(
      asked:,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables:,
      vendors: rules.quests.vendors,
      offers: fn(creature) {
        quest.offers(
          tables:,
          asker: asker_of(state:, rules:, place: facts.place),
          creature:,
        )
      },
      talk_targets: objective.talk_targets(log: state.quests, tables:),
      logged: state.logged,
    )
  let state =
    State(..state, logged: taken.logged, vendor: case taken.window {
      interaction.Opens(opened:) -> Some(opened)
      interaction.Closes -> None
      interaction.Keeps -> state.vendor
    })
  let #(state, logs, frames, told) =
    list.fold(taken.effects, #(state, [], [], quiet), fn(so_far, effect) {
      let #(state, logs, frames, told) = so_far
      case effect {
        interaction.Log(level:, text:) -> #(
          state,
          list.append(logs, [Log(level:, text:)]),
          frames,
          told,
        )
        interaction.OpenDialog(unit_id:) -> #(
          state,
          logs,
          list.append(frames, [connection_frames.dialog_open_frame(unit_id:)]),
          told,
        )
        interaction.TalkedTo(target:, checklist_index:) -> {
          let #(state, counted) =
            counted_by(
              state:,
              rules:,
              now:,
              facts:,
              event: objective.TalkedTo(target:, checklist_index:),
            )
          #(
            state,
            logs,
            list.append(frames, counted.frames),
            then_told(first: told, second: Told(..counted, frames: [])),
          )
        }
        interaction.OpenVendor(unit_id:, vendor:) -> #(
          state,
          logs,
          list.append(frames, [
            connection_frames.vendor_items_frame(unit_id:, vendor:),
            connection_frames.buyback_list_frame(entries: state.buyback.entries),
          ]),
          told,
        )
        interaction.RefuseVendor(unit_id:, code:) -> #(
          state,
          logs,
          list.append(frames, [
            connection_frames.generic_error_frame(code:),
            connection_frames.vendor_refused_frame(unit_id:),
          ]),
          told,
        )
      }
    })
  intent_settled(state:, seq:, before: logs, frames:, told:)
}

/// One of the six quest messages: the log it leaves, the 0x35C that tells the client, and then
/// what a quest taken while the player holds what it asks for, or stands where a visit asks,
/// counts at once.
fn quest_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: shown.Facts,
  asked asked: quest.Asked,
) -> #(State, List(Out)) {
  let taken =
    quest.take(
      asked:,
      asker: asker_of(state:, rules:, place: facts.place),
      standing: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      logged: state.logged,
    )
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
  let #(state, settled) = settled_by(state:, rules:, now:, facts:)
  intent_settled(
    state:,
    seq:,
    before: logs,
    frames: list.append(frames, settled.frames),
    told: then_told(first:, second: Told(..settled, frames: [])),
  )
}

fn unix_seconds_of(now now: Now) -> Int {
  step.unix_milliseconds(now:) / 1000
}

/// The client's 0x035D: a refusal is answered at once; an accepted turn-in asks the store, the
/// intent staying unsettled until the answer.
fn turn_in_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: shown.Facts,
  message message: quest_turn_in_message.QuestTurnIn,
) -> #(State, List(Out)) {
  let tables = rules.tables
  case
    quest_turn_in.take(
      message:,
      asker: asker_of(state:, rules:, place: facts.place),
      standing: standing_of(state:, place: facts.place),
      facts:,
      progress: Progress(
        experience: state.experience,
        level: state.loaded.level,
      ),
      currencies: state.currencies,
      item_proficiencies: character_state.item_proficiencies(
        tables:,
        class_id: state.loaded.class_id,
      ),
      life: facts.life,
      tables:,
      unix_seconds: unix_seconds_of(now:),
      unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  {
    quest_turn_in.Refused(effects:, logged:) -> {
      let #(logs, frames) = trade_effects(effects:)
      let state = State(..state, logged:)
      intent_settled(state:, seq:, before: logs, frames:, told: quiet)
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

/// The server's completion of the next quest it owes the player, taken at the end of an input
/// that goes on with the player in the world: a refusal is logged once and the next is taken; one
/// the rule accepts asks the store like a turn-in.
fn completing(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: shown.Facts,
) -> #(State, List(Out)) {
  case state.completing, state.asking, state.rolling {
    [quest_id, ..rest], None, None -> {
      let state = State(..state, completing: rest)
      let tables = rules.tables
      case
        quest_turn_in.completed_by_server(
          quest_id:,
          asker: asker_of(state:, rules:, place: facts.place),
          progress: Progress(
            experience: state.experience,
            level: state.loaded.level,
          ),
          currencies: state.currencies,
          item_proficiencies: character_state.item_proficiencies(
            tables:,
            class_id: state.loaded.class_id,
          ),
          tables:,
          unix_seconds: unix_seconds_of(now:),
          unix_ms: step.unix_milliseconds(now:),
          logged: state.logged,
        )
      {
        quest_turn_in.Refused(effects:, logged:) -> {
          let #(logs, frames) = trade_effects(effects:)
          let #(state, written) =
            writing(state: State(..state, logged:), frames:)
          let #(state, more) = completing(state:, rules:, now:, facts:)
          #(state, list.flatten([logs, written, more]))
        }
        quest_turn_in.Asks(turn_in:, effects:, logged:) ->
          start_turn_in(
            state: State(..state, logged:),
            rules:,
            now:,
            turn_in:,
            effects:,
            facts:,
            seq: None,
          )
      }
    }
    _, _, _ -> #(state, [])
  }
}

/// An accepted turn-in: the effects before it are written, the entropy its rewards need is
/// drawn by the host, and then the store is asked.
fn start_turn_in(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  effects effects: List(vendor_trade.Effect),
  facts facts: shown.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  let #(logs, frames) = trade_effects(effects:)
  let #(state, written) = writing(state:, frames:)
  let count = quest_turn_in.entropy_needed(turn_in:, tables: rules.tables)
  let #(state, next) = case count > 0 {
    True -> #(
      State(
        ..state,
        rolling: Some(character.Rolling(turn_in:, facts:, seq:, count:)),
      ),
      [Draw(count:)],
    )
    False ->
      ask_turn_in(state:, rules:, now:, turn_in:, facts:, seq:, entropy: <<>>)
  }
  #(state, list.flatten([logs, written, next]))
}

/// The host drew the entropy the turn-in being rolled needs: the store is asked.
fn drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  case state.rolling {
    None -> #(state, [
      Log(level: LogDebug, text: "entropy was drawn for no turn-in"),
    ])
    Some(character.Rolling(turn_in:, facts:, seq:, ..)) ->
      ask_turn_in(
        state: State(..state, rolling: None),
        rules:,
        now:,
        turn_in:,
        facts:,
        seq:,
        entropy:,
      )
  }
}

/// The store is asked to save the turn-in with the place the facts hold: the entropy rolls its
/// rewards, the save is numbered, and what it writes is the newest place saved.
fn ask_turn_in(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: shown.Facts,
  seq seq: Option(Int),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let turn_in = quest_turn_in.rolled(turn_in:, tables: rules.tables, entropy:)
  let #(saves, save_sequence) = character.next_save(saves: state.saves)
  let health = Some(player_life.saved_health(life: facts.life))
  let request =
    quest_turn_in.request(
      turn_in:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      save_sequence:,
      place: facts.place,
      health:,
      quests: quest_log.rows(log: turn_in.log, now_ms: now.monotonic_ms),
      action_sets: limited_action_set.rows(saved: state.action_sets),
    )
  let kind = character_ask.TurningIn(turn_in:, facts:, seq:)
  #(
    State(
      ..state,
      saves:,
      asking: Some(kind),
      report: Some(written_report(state:, place: facts.place, health:)),
    ),
    [Ask(request:, kind:)],
  )
}

/// The report a save writes as the newest the character holds: a later fallback never writes a
/// place or health older than one already saved. Its revision is the newest report taken, so a
/// report the unit makes after it is above it.
fn written_report(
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

/// The store answered the turn-in. Saved: the items and credits and the log it leaves, the
/// rewards' frames, the experience, then 0x919 and the quest's state, the tutorial's next quest,
/// and what the reward items opened; the client's intent, if one asked, is settled last. Not
/// saved: a line, nothing changes, and the intent is settled at once.
fn turn_in_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: shown.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case
    quest_turn_in.answered(
      turn_in:,
      items: state.items,
      currencies: state.currencies,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    quest_turn_in.NotSaved(effects:) -> {
      let #(logs, frames) = trade_effects(effects:)
      settled_or_written(state:, seq:, before: logs, frames:, told: quiet)
    }
    quest_turn_in.Saved(items:, currencies:, rewards:, then:) -> {
      let before = state.quests
      let state = State(..state, items:, currencies:, quests: turn_in.log)
      let #(reward_logs, reward_frames) = trade_effects(effects: rewards)
      let #(state, rewarded) = writing(state:, frames: reward_frames)
      let #(state, experienced) =
        gained(state:, rules:, credited: turn_in.credited, told: None)
      let #(then_logs, then_frames) = trade_effects(effects: then)
      let #(state, after) = writing(state:, frames: then_frames)
      let #(state, next_frames) =
        next_tutorial_quest(state:, rules:, now:, turn_in:)
      let #(state, next) = writing(state:, frames: next_frames)
      let #(state, settled) = settled_by(state:, rules:, now:, facts:)
      let moves =
        deadline_timer.moved(
          before: quest_log.next_deadline(log: before),
          after: quest_log.next_deadline(log: state.quests),
          now_ms: now.monotonic_ms,
        )
      let #(state, finished) =
        settled_or_written(
          state:,
          seq:,
          before: [],
          frames: settled.frames,
          told: Told(
            ..settled,
            frames: [],
            moves: list.append(moves, settled.moves),
          ),
        )
      #(
        state,
        list.flatten([
          reward_logs,
          rewarded,
          experienced,
          then_logs,
          after,
          next,
          finished,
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
  let granted = case
    tutorial.is_chain_quest(chain:, quest_id: turn_in.quest_id)
  {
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

/// The end of a turn-in's answer: the intent that asked is settled with the frames the answer
/// left after the unit's burst, and one with no intent (a server's completion) writes them.
fn settled_or_written(
  state state: State,
  seq seq: Option(Int),
  before before: List(Out),
  frames frames: List(Frame),
  told told: Told,
) -> #(State, List(Out)) {
  case seq {
    Some(seq) -> intent_settled(state:, seq:, before:, frames:, told:)
    None -> {
      let #(state, written) = writing(state:, frames:)
      let #(state, tail, _) = tail_outs(state:, told:)
      #(state, list.flatten([before, written, tail]))
    }
  }
}

// ---- the timers ----

fn timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
  timer timer: character_message.Timer,
) -> #(State, List(Out)) {
  case timer {
    character_message.SaveTimer -> {
      let #(state, outs) = pull(state:, then: character_ask.Playing)
      #(state, [StartsSaveTimer, ..outs])
    }
    character_message.QuestResetTimer ->
      case
        quest_log.reset_due(log: state.quests, numbers: rules.numbers, now:)
      {
        quest_log.NotYet(after_ms:) -> #(state, [
          StartsQuestResetTimer(after_ms:),
        ])
        quest_log.Reset(log:, frame:, after_ms:) -> {
          let state = State(..state, quests: log)
          let #(state, written) = writing(state:, frames: [frame])
          let #(state, tail, _) = tail_outs(state:, told: quiet)
          #(
            state,
            list.flatten([written, [StartsQuestResetTimer(after_ms:)], tail]),
          )
        }
      }
    character_message.QuestDeadlineTimer -> {
      let #(log, botched) =
        quest_log.expire(log: state.quests, now_ms: now.monotonic_ms)
      let state = State(..state, quests: log)
      let frames =
        list.map(botched, fn(quest_id) {
          quest_log.quest_state_frame(quest_id:, state: 4, objective_id: 0)
        })
      let #(state, written) = writing(state:, frames:)
      let #(state, tail, _) =
        tail_outs(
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
        [_, ..] -> pull(state:, then: character_ask.Playing)
      }
      #(state, list.flatten([written, tail, saved]))
    }
  }
}

// ---- the save: one pull of the unit's place and health, one statement ----

/// The unit is asked for its place and health, numbered with the save they are for.
fn pull(
  state state: State,
  then then: character_ask.AfterSave,
) -> #(State, List(Out)) {
  let request = state.saves.save_sequence + 1
  #(State(..state, pulling: Some(character.Pulling(request:, then:))), [
    ToUnit(unit_message.ReportNow(request:)),
  ])
}

/// The unit's answer to the pull: taken only from the attached unit, for the request waited for
/// and above the newest report held; any other is dropped with a debug line.
fn reported(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  request request: Int,
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  case from == state.unit, state.pulling {
    False, _ -> dropped(state:, what: "a report")
    True, None ->
      unwanted(state:, text: "a report was dropped: none was asked for")
    True, Some(character.Pulling(request: waited, then:)) ->
      case waited == request, newer(state:, report:) {
        False, _ ->
          unwanted(
            state:,
            text: "a report was dropped: it answers request "
              <> int.to_string(request)
              <> " and the character waits for "
              <> int.to_string(waited),
          )
        True, False ->
          unwanted(
            state:,
            text: "a report was dropped: it is not above the newest the character holds",
          )
        True, True ->
          save_report(state:, rules:, now:, report:, then:, before: [])
      }
  }
}

/// Whether the report is above the newest the character took.
fn newer(state state: State, report report: unit_report.Report) -> Bool {
  case state.report {
    Some(held) -> report.revision > held.revision
    None -> True
  }
}

fn unwanted(state state: State, text text: String) -> #(State, List(Out)) {
  #(state, [Log(level: LogDebug, text:)])
}

/// The pull's deadline passed: the report is saved that the character holds, with a warning, or
/// none is saved when it holds none (the place the last save wrote stands). The deadline of any
/// other request is dropped.
fn report_late(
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
      unwanted(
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
  then then: character_ask.AfterSave,
  warning warning: Option(String),
) -> #(State, List(Out)) {
  case from == state.unit {
    False -> dropped(state:, what: "an end")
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
  then then: character_ask.AfterSave,
  warning warning: String,
) -> #(State, List(Out)) {
  let state = State(..state, pulling: None)
  case report {
    Some(report) ->
      save_report(state:, rules:, now:, report:, then:, before: [
        Log(
          level: LogWarning,
          text: warning <> ": the last report held is saved",
        ),
      ])
    None -> #(state, [
      Log(
        level: LogWarning,
        text: warning
          <> ": the unit gave no report, so the place was not saved and the last save stands",
      ),
      SaveDone(then:),
    ])
  }
}

/// One statement saves the report's place and health with the character's own columns, the
/// ask is held, and the report is the newest the character holds.
fn save_report(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: unit_report.Report,
  then then: character_ask.AfterSave,
  before before: List(Out),
) -> #(State, List(Out)) {
  let #(saves, request) =
    character.save(
      saves: state.saves,
      account_id: rules.account_id,
      character_id: state.character_id,
      place: report.place,
      health: report.health,
      experience: state.experience,
      level: state.loaded.level,
      quests: quest_log.rows(log: state.quests, now_ms: now.monotonic_ms),
      action_sets: limited_action_set.rows(saved: state.action_sets),
    )
  let kind = character_ask.SavingPlace(then:)
  #(
    State(
      ..state,
      saves:,
      report: Some(report),
      pulling: None,
      asking: Some(kind),
    ),
    list.append(before, [Ask(request: store.Move(request:), kind:)]),
  )
}
