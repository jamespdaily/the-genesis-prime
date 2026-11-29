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
import genesis_prime/game/ability_book
import genesis_prime/game/ability_book_frame
import genesis_prime/game/ability_points
import genesis_prime/game/barrier.{type Release, Settled, Wait}
import genesis_prime/game/character.{type State, State}
import genesis_prime/game/character_ask
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/deadline_timer.{type DeadlineTimer}
import genesis_prime/game/experience.{
  type Credited, Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/game/gear
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/limited_action_set
import genesis_prime/game/objective.{type ScriptRows}
import genesis_prime/game/player_life
import genesis_prime/game/shown
import genesis_prime/game/tutorial.{type Chain}
import genesis_prime/game/vendor.{type Vendors}
import genesis_prime/game/vendor_trade
import genesis_prime/link/message as link_message
import genesis_prime/message/action_set_save.{type ActionSetSave}
import genesis_prime/shared/amp_spec
import genesis_prime/shared/copy.{BarsChanged, BarsKind, LevelChanged, LevelKind}
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/shared/spell_plan
import genesis_prime/shared/spell_tier
import genesis_prime/step.{type LogLevel, type Now, LogDebug}
import genesis_prime/store.{type AccountId}
import genesis_prime/table/loader/store as table_store
import genesis_prime/unit/message as unit_message
import genesis_prime/world_map/game_number.{type GameNumbers}
import gleam/list
import gleam/option.{None, Some}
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
  /// Items the connection still carries out until 7b1 (the reward's stacks, the credits, the
  /// vendor's frames): `vendor_trade.effects_of`, in the order made.
  Trade(effects: List(vendor_trade.Effect))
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
  /// Start the timer that saves the player's place.
  StartsSaveTimer
  /// Start the timer that fires at the next quest reset, in `after_ms`.
  StartsQuestResetTimer(after_ms: Int)
  /// Start or cancel the quest deadline timer.
  MovesQuestDeadline(move: DeadlineTimer)
}

/// One message in, the new state and what to carry out, in order.
pub fn step(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  case message {
    character_message.Forwarded(seq:, intent:, facts:) ->
      forwarded(state:, rules:, seq:, intent:, facts:)
    character_message.Event(
      from:,
      facts: _,
      event: character_message.Killed(credit:),
    ) ->
      case from == state.unit {
        False -> dropped(state:, what: "an event")
        True ->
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
          )
      }
    character_message.Event(..)
    | character_message.HeldChanged(..)
    | character_message.Timer(..)
    | character_message.Completing(..)
    | character_message.Drawn(..)
    | character_message.Reported(..)
    | character_message.ReportLate(..)
    | character_message.Camped(..)
    | character_message.MapEnded(..)
    | character_message.UnitEnded(..)
    | character_message.Save(..) -> panic as "part 7a2, phase 2"
    character_message.Answered(outcome:) -> answered(state:, outcome:)
    character_message.Credited(credited:) -> gained(state:, rules:, credited:)
    character_message.Applied(from:, kind:, revision:) ->
      case from == state.unit {
        False -> dropped(state:, what: "an Applied")
        True -> {
          let #(barrier, release) =
            barrier.applied(barrier: state.barrier, kind:, revision:)
          #(State(..state, barrier:), released(release:))
        }
      }
    character_message.Attached(address:, revisions:) -> {
      let #(barrier, release) =
        barrier.reattached(barrier: state.barrier, revisions:)
      #(State(..state, unit: address, barrier:), released(release:))
    }
    character_message.Start(..)
    | character_message.Stop(..)
    | character_message.Pause
    | character_message.Resume ->
      panic as "the connection's rest takes the link's messages until part 8"
  }
}

/// The ask the character has out ended: the table says what next (genesis_prime/game/character_ask).
fn answered(
  state state: State,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  case state.asking {
    None -> dropped(state:, what: "an answer with no ask out")
    Some(kind) ->
      case character_ask.next(kind:, outcome:) {
        character_ask.Read(..)
        | character_ask.WarnsAndGoesOn(..)
        | character_ask.Lost(..)
        | character_ask.Stopped
        | character_ask.NotAsked(..) -> panic as "part 7a2, phase 2"
      }
  }
}

fn dropped(state state: State, what what: String) -> #(State, List(Out)) {
  #(state, [
    Log(
      level: LogDebug,
      text: what
        <> " was dropped: it is not from the unit the character is attached to",
    ),
  ])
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
  seq seq: Int,
  intent intent: intent_character.Intent,
  facts facts: shown.Facts,
) -> #(State, List(Out)) {
  case intent {
    intent_character.ActionSetSaved(save:) ->
      bars_saved(state:, rules:, seq:, save:, facts:)
    intent_character.Interaction(..)
    | intent_character.Quest(..)
    | intent_character.QuestTurnedIn(..) -> panic as "part 7a2, phase 2"
    intent_character.Chat(..)
    | intent_character.Inventory(..)
    | intent_character.Purchase(..)
    | intent_character.BuyBack(..)
    | intent_character.Sale(..) ->
      panic as "only the ability builder's save and the quest features are forwarded to the character"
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
) -> #(State, List(Out)) {
  let Credited(progress:, effects:) = credited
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
  case rose {
    False -> {
      let #(barrier, now) =
        barrier.own_frames(barrier: state.barrier, frames: gains)
      #(State(..state, barrier:), case now {
        [] -> []
        frames -> [ToLink(link_message.Frames(frames:))]
      })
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
      let #(barrier, revision) =
        barrier.sent(barrier: state.barrier, kind: LevelKind)
      #(State(..state, gear: worn, barrier:), [
        ToUnit(unit_message.Copy(
          revision:,
          change: LevelChanged(level: progress.level, after_stat:),
          before: gains,
        )),
      ])
    }
  }
}
