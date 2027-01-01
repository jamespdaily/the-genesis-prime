//// The quest log as the world moves it: experience, objectives, what they open and what the
//// client is told of it.
////
//// ```
////   Event(from, facts, Killed | Counted | Advanced | Moved), HeldChanged(facts)
////        ─▶ the experience (a kill), then objective.advance and objective.settle against `facts`:
////           the progress, state and button frames, the quest deadline's move,
////           ToUnit(Copy(Quests)) when the view or the buttons changed, ToUnit(Release(unit))
//// ```

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/ability/ability_points
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/achievement_earn
import genesis_prime/character/barrier
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{type Told, Told}
import genesis_prime/character/costume/costume
import genesis_prime/character/experience.{
  type Credited, Credited, GainSent, LevelRose,
}
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_advance
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reward/reward_rotation
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/communicator_message.{CommunicatorMessage}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_advance.{type Advance}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/unit/copy.{GearKind, LevelChanged, LevelKind}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{type Option, None, Some}

/// A gain of experience, whatever its source: the experience is the character's and so is the
/// level, with the gear its worn items give at it. A gain with no rise is the character's
/// 0x1ac alone. A rise is one copy of the level to the unit, which carries the 0x1ac before
/// the unit's 0x938 and the points and abilities after it, and until the unit applies it the
/// character holds every frame of its own (part 0 decision 1).
pub fn gained(
  state state: State,
  rules rules: Rules,
  now now: Now,
  credited credited: Credited,
  told told: Option(Told),
) -> #(State, List(Out)) {
  let Credited(progress:, effects:) = credited
  let extra = option.unwrap(told, character_step.quiet)
  let gains =
    list.filter_map(effects, fn(effect) {
      case effect {
        GainSent(gain:, rest:, kind:, unit_id:) ->
          Ok(character_frame.experience_gained_frame(
            gain:,
            rest:,
            kind:,
            unit_id:,
          ))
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
      rest_experience: progress.rest_experience,
      loaded: store.Character(..state.loaded, level: progress.level),
    )
  // A rise is the character's own event for the level rows (types 54).
  let state = case rose {
    True ->
      character_step.achievements_owed_by(state:, rules:, subjects: [
        achievement_earn.LevelReached(level: progress.level),
      ])
    False -> state
  }
  let #(state, written) = case rose {
    False -> {
      let #(state, outs) =
        character_step.writing(state:, frames: list.append(gains, extra.frames))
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
            held_amps: limited_action_set.held_amps(
              saved: state.action_sets,
              set: _,
            ),
          ),
        )
      // A rise that first opens the essence pool tells the client the day's rotation, which the
      // quest reward window lists and the grant pays at once.
      let rotation =
        reward_rotation.rise_frames(
          tables:,
          numbers: rules.numbers,
          quests: state.quests,
          from_level:,
          to_level: progress.level,
          at_ms: step.unix_milliseconds(now:),
        )
      let worn =
        gear.of_dressed(
          tables:,
          items: state.items,
          level: progress.level,
          costume: costume.worn_costume(wardrobe: state.wardrobe),
        )
      let #(counted, revision) =
        barrier.sent(barrier: state.barrier, kind: LevelKind)
      let #(counted, gear_revision) =
        barrier.sent(barrier: counted, kind: GearKind)
      #(State(..state, gear: worn, barrier: counted), [
        ToUnit(unit_message.Copy(
          from: state.address,
          revision:,
          change: LevelChanged(
            level: progress.level,
            gear: worn,
            gear_revision:,
            after_stat: list.flatten([
              after_stat,
              rotation,
              extra.frames,
              calls_due_in(state:, rules:),
            ]),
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
      let #(state, tail, _) = character_step.tail_outs(state:, told:)
      #(state, list.append(written, tail))
    }
  }
}

/// What an event does to the log, and then what that opens, counted as well (`settle`).
pub fn counted_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  event event: objective_event.Event,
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
  facts facts: unit_facts.Facts,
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
pub fn settled_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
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
  facts facts: unit_facts.Facts,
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
    materials: state.materials,
    tradeskills: state.tradeskills,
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
  let buttons =
    objective.buttons(
      log: advanced.log,
      tables: rules.tables,
      scripts: rules.quests.script_rows,
    )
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

/// The communicator calls the server starts for a player in the zone the client last reported:
/// one 0x0757 for each row that rings in the zone or a zone above it, for a quest the log holds
/// no state of. None before the first report of the stay: the client scans its zone triggers at
/// the world load, just before the 0xf2 it sends, so a call sent earlier is read by no one.
pub fn calls_due_in(state state: State, rules rules: Rules) -> List(Frame) {
  case state.reported_zone {
    0 -> []
    world_zone_id ->
      communicator_call.calls_in_zone(
        tables: rules.tables,
        log: state.quests,
        world_zone_id:,
      )
      |> list.map(fn(row_id) {
        frame.Frame(
          message_id: communicator_message.message_id,
          body: bit_stream.must(
            CommunicatorMessage(row_id:, check: 1),
            communicator_message.encode,
          ),
        )
      })
  }
}

/// What a shared kill or a group credited the player with.
pub fn credited(
  state state: State,
  rules rules: Rules,
  now now: Now,
  credited credited: Credited,
) -> #(State, List(Out)) {
  gained(state:, rules:, now:, credited:, told: None)
}

/// A cast's QuestAdvanceObjective rows.
pub fn advanced(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  advances advances: List(Advance),
  with with: Option(objective_event.Event),
) -> #(State, List(Out)) {
  let #(state, told) =
    advanced_by(state:, rules:, now:, facts:, advancing: fn(log) {
      quest_advance.advance(
        log:,
        tables: rules.tables,
        advances:,
        with:,
        tools: rules.quests.script_rows.tools,
        now_ms: now.monotonic_ms,
      )
    })
  character_step.event_outs(state:, told:)
}

/// The player's place changed: what the place opens is counted.
pub fn moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let #(state, told) = settled_by(state:, rules:, now:, facts:)
  character_step.event_outs(state:, told:)
}
