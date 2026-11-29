//// The character's rule (the Design of #1483, 4.2): a message in, the new state and what to
//// carry out, in order. Part 7a1 decides experience, level and the bars; the later parts add
//// the rest.
////
//// ```
//// step(State, Rules, Message) ─▶ #(State, List(Out))
////   Forwarded(seq, ActionSetSaved, facts) ─▶ the builder's rule judges it
////        bars changed ─▶ ToUnit(Copy(r+1, BarsChanged, before: the answer's frames)); Settled
////                        at the unit's Applied
////        unchanged    ─▶ ToLink(Settled(seq, the answer's frames)) at once
////   Event(from, Killed(credit)), Credited(credited) ─▶ experience.credited, then
////        no rise ─▶ ToLink(Frames([0x1ac]))   (held while a Level is unapplied)
////        a rise  ─▶ ToUnit(Copy(r+1, LevelChanged(level, after_stat), before: [0x1ac])), and
////                   the character's own frames are held until `Applied`
////   Applied(from, kind, revision), Attached(address, revisions) ─▶ genesis_prime/game/barrier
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
import genesis_prime/game/chat
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/dev_command
import genesis_prime/game/experience.{
  type Credited, Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/game/gear
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/limited_action_set
import genesis_prime/game/player_life
import genesis_prime/game/shown
import genesis_prime/link/message as link_message
import genesis_prime/message/action_set_save.{type ActionSetSave}
import genesis_prime/shared/amp_spec
import genesis_prime/shared/chat_tell
import genesis_prime/shared/copy.{BarsChanged, BarsKind, LevelChanged, LevelKind}
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/shared/spell_plan
import genesis_prime/shared/spell_tier
import genesis_prime/shared/top_zone
import genesis_prime/step.{type ConnectionId, type LogLevel, LogDebug}
import genesis_prime/store
import genesis_prime/table/loader/store as table_store
import genesis_prime/unit/message as unit_message
import genesis_prime/world_map/game_number.{type GameNumbers}
import gleam/list
import gleam/option.{None, Some}

/// What the rule reads besides the state: the client's tables and the game numbers, and the
/// loadout the character entered with (the bag slots the abilities of a level go into),
/// none of which a step changes.
pub type Rules {
  Rules(
    tables: table_store.Tables,
    numbers: GameNumbers,
    loadout: Loadout,
    /// The realm's name, the one a whisper's realm name must equal.
    realm_name: String,
    /// The connection a whisper's replies are told to.
    connection: ConnectionId,
    /// Whether a `!` line is a development command.
    dev_commands: Bool,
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
  /// A tell, watch, group join or log of the chat that the host carries out as it does for the
  /// entry's and the camp's. Never a `Send` (a frame goes to the link), a `TellSay` (it goes to
  /// the unit as `Say`) or a `RunCommand` (it is `RunCommand` here).
  Chatted(effect: chat.Effect)
  /// A development command line the tables allow, to be run by the host after what came
  /// before it; always the last out of its step.
  RunCommand(command: dev_command.Command)
}

/// One message in, the new state and what to carry out, in order.
pub fn step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  case message {
    character_message.Forwarded(seq:, intent:, facts:) ->
      forwarded(state:, rules:, seq:, intent:, facts:)
    character_message.Event(from:, event:) ->
      case from == state.unit {
        False -> dropped(state:, what: "an event")
        True ->
          case event {
            character_message.Killed(credit:) ->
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
    intent_character.Chat(..)
    | intent_character.Interaction(..)
    | intent_character.Quest(..)
    | intent_character.QuestTurnedIn(..)
    | intent_character.Inventory(..)
    | intent_character.Purchase(..)
    | intent_character.BuyBack(..)
    | intent_character.Sale(..) ->
      panic as "only the ability builder's save is forwarded to the character"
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
