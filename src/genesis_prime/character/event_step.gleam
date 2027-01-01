//// What happens to the character in the world: a kill's due, the items a step gained, a zone
//// reported and a use of its own, and what each owes.
////
//// ```
////   Event(from, Killed(credit)), Credited(credited) ─▶ experience.credited, then
////        no rise ─▶ ToLink(Frames([0x1ac]))   (held while a Level is unapplied)
////        a rise  ─▶ ToUnit(Copy(r+1, LevelChanged(level, gear, after_stat), before: [0x1ac])),
////                   and the character's own frames are held until `Applied`
////        a kill of a creature with a drop list also owes the player one pick of it (`loot_owed`),
////        and a kill of a creature with a weight owes its share of the money (`kill_money`),
////        which `Completing` starts; a kill of a creature of an open collect objective's reward
////        pane, and a use of a creature linked to one (`Counted`), also owe 1 of its item
////        (`collect_source.owed`), queued after the drop; a kill also owes the creature to the
////        achievements (`achievements_owed`), which `Completing` saves in one batch before the
////        drops. That is a kill owed in full (`kill_credit.Full`): a `QuestOnly` one counts for
////        quest objectives, owes its collect items to the bags and moves path missions, no more
////   Every step: an item whose held stacks add up to more than before it owes its gain to the
////        type 9 slots that list it (`items_gained`), whichever message brought it
//// ```
////
//// - **What only the state shows** is owed by the step that changed it (`progress_gained`): a
////   first group, guild or friend, a completed path mission, an open taxi node and a completed
////   challenge. A decor bought is owed by its saved answer, and an emote a slot names by the
////   unit's answer to a probe (`emoted_at`).

import genesis_prime/character/achievement_earn
import genesis_prime/character/achievement_stands
import genesis_prime/character/challenge/challenge
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{
  type Out, Log, MovesDeadline, OfQuests,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{type Told}
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/chat_step as chat_step_module
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/experience.{Progress}
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/character/guild/guild_step
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/item_step
import genesis_prime/character/loot_holder
import genesis_prime/character/path_mission
import genesis_prime/character/path_step
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_progress_step
import genesis_prime/character/reputation_standing
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/visit
import genesis_prime/character/residence/visit_step
import genesis_prime/character/reward/reward_step
import genesis_prime/character/seat
import genesis_prime/character/seat_step
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type PublicEventId}
import genesis_prime/data/world/event_medal.{type Reward}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/platform/step/step.{type Now, LogInfo}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/kill_money
import genesis_prime/shared/creature/killed_unit
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The items a step added to the held ones, owed to the achievements whose type 9 slots list them:
/// each Item2 whose held stacks add up to more than before the step, in ascending Item2 id,
/// however the stack came (a loot pick, a purchase, a dev grant or a buy back). A move between
/// bags, a sale and a spend add nothing, and the items held at world entry were not gained here.
/// That a gain ticks a type 9 slot is a guess of this server: the client holds no rule for what
/// raises a checklist's progress.
pub fn items_gained(
  before before: List(HeldItem),
  state state: State,
  rules rules: Rules,
) -> State {
  use <- bool.guard(when: state.items == before, return: state)
  let held_before = stack_totals(items: before)
  let grown =
    stack_totals(items: state.items)
    |> dict.to_list
    |> list.filter(fn(entry) {
      entry.1 > result.unwrap(dict.get(held_before, entry.0), 0)
    })
    |> list.map(fn(entry) { entry.0 })
    |> list.sort(int.compare)
  character_step.achievements_owed_by(
    state:,
    rules:,
    subjects: list.map(grown, achievement_earn.ItemGained),
  )
}

/// What the step added to the state that only the state shows, owed to the achievements
/// (`achievement_stands.gained`).
pub fn progress_gained(
  before before: State,
  state state: State,
  rules rules: Rules,
) -> State {
  character_step.achievements_owed_by(
    state:,
    rules:,
    subjects: achievement_stands.gained(
      before:,
      after: state,
      tables: rules.tables,
    ),
  )
}

/// The stacks of each Item2 added up.
fn stack_totals(items items: List(HeldItem)) -> Dict(Int, Int) {
  list.fold(items, dict.new(), fn(totals, item) {
    dict.upsert(totals, item.item2_id.value, fn(total) {
      option.unwrap(total, 0) + item.stack_count
    })
  })
}

/// What a kill owed in full gives besides the quest objectives and path missions already
/// counted: the drops, the collect items on the corpse, the achievements, the challenge and the
/// experience. `before` is the quest log as it was before the kill.
fn killed_in_full(
  state state: State,
  rules rules: Rules,
  now now: Now,
  credit credit: Credit,
  sharers sharers: Int,
  slain slain: target_group.Unit,
  before before: quest_log.QuestLog,
  event event: objective_event.Event,
  told told: Told,
) -> #(State, List(Out)) {
  let corpse =
    loot_holder.Corpse(
      unit_id: credit.unit_id,
      place: credit.place,
      deadline_ms: now.monotonic_ms + credit.corpse_for_ms,
    )
  let state = loot_owed_by(state:, rules:, credit:, corpse:)
  let state =
    collect_owed_by(state:, rules:, log: before, event:, corpse: Some(corpse))
  // The money is owed behind the kill's items.
  let state = money_owed_by(state:, rules:, credit:, sharers:, corpse:)
  let state =
    character_step.achievements_owed_by(state:, rules:, subjects: [
      achievement_earn.Creature(credit.creature_id.value),
      achievement_earn.KilledUnit(unit: slain),
    ])
  // The kill counts for the challenge the player has started, whose frames go before the
  // experience's.
  let #(state, challenged) =
    reward_step.challenge_stepped(
      state:,
      now:,
      before: challenge.next_deadline(state.challenges),
      step: challenge.killed(
        tables: rules.tables,
        book: state.challenges,
        owner: reward_step.track_owner(state:),
        now_ms: now.monotonic_ms,
        unit: slain,
      ),
    )
  let base =
    experience.kill_gain(
      credit:,
      player_level: state.loaded.level,
      tables: rules.tables,
      numbers: rules.numbers,
    )
  // The guilds service counts the kill's influence on the experience as the kill gives it.
  // The guild's percent is on the kill's own experience, and the rested part is a share of the
  // raised amount: the server's choice.
  let #(state, guilded) =
    guild_step.guild_earned(state:, rules:, experience: base)
  let #(state, outs) =
    quest_progress_step.gained(
      state:,
      rules:,
      now:,
      credited: experience.credited(
        progress: Progress(
          experience: state.experience,
          level: state.loaded.level,
          rest_experience: state.rest_experience,
        ),
        base: guild_perk_bonus.raised(
          guild.bonus(
            state: state.guild,
            tables: rules.tables,
            now_unix_ms: step.unix_milliseconds(now:),
          ),
          guild_perk_bonus.Experience,
          base,
        ),
        unit_id: credit.unit_id,
        tables: rules.tables,
      ),
      told: Some(told),
    )
  #(state, list.flatten([challenged, guilded, outs]))
}

/// Whether the unit a kill's credit names is Hostile to the player: its faction's level to the
/// player's faction, the standings the character holds first (`GetUnitDispositionTo`
/// `0x14045a950`, faction-level branch; `faction_level.level_with`). A unit with no faction has
/// faction id 0, which `level_with` answers as Neutral. Gap: a unit that holds the player on its
/// threat list is Hostile whatever its faction, which the server does not compute (`credit_for`
/// runs before the strike's threat is added), so a Neutral unit the player kills is not Hostile
/// here. The other unit's faction is the spawn's Faction2 and the player's is the character's,
/// as `asker_of` states.
fn killed_hostile(
  state state: State,
  rules rules: Rules,
  credit credit: Credit,
) -> Bool {
  faction_level.hostile_with(
    levels: faction_level.of(tables: rules.tables),
    held: fn(faction) {
      reputation_standing.held(standings: state.standings, faction2_id: faction)
    },
    from: state.loaded.faction_id,
    to: credit.faction_id.value,
  )
}

/// What the player holds changed in a way the connection still decides: what that opens is
/// counted, and the unit gets the gear the worn items now give when that changed.
pub fn held_changed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let #(state, told) =
    quest_progress_step.settled_by(state:, rules:, now:, facts:)
  let #(state, outs) = character_step.event_outs(state:, told:)
  let #(state, geared, _) = holding_step.gear_copied(state:, rules:, before: [])
  #(state, list.append(outs, geared))
}

/// A development command's `!quest N done`, in the order its frames are written: the info line,
/// 0x35C state 3, the quest deadline timer moved from the log before to the log after, what the
/// completion opens counted (a quest that waits on this one finishes, and a finished quest no
/// creature receives is completed by the server at the end of the input), and one system line.
/// A quest the log holds finished writes one system line and changes nothing.
pub fn quest_done(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  quest_id quest_id: Int,
) -> #(State, List(Out)) {
  let quest = int.to_string(quest_id)
  let unix_ms = step.unix_milliseconds(now:)
  case
    quest_log.finished(
      log: state.quests,
      quest_id:,
      tables: rules.tables,
      numbers: rules.numbers,
      unix_ms:,
    )
  {
    True ->
      character_step.writing(state:, frames: [
        chat.system_line_frame(text: "quest " <> quest <> " is already done"),
      ])
    False -> {
      let log =
        quest_log.complete(
          log: state.quests,
          quest_id:,
          at_seconds: unix_ms / 1000,
        )
      let moves =
        deadline_timer.moved(
          before: quest_log.next_deadline(log: state.quests),
          after: quest_log.next_deadline(log:),
          now_ms: now.monotonic_ms,
        )
      let state =
        path_step.bounties_judged(state: State(..state, quests: log), rules:)
      let #(state, told) =
        character_step.writing(state:, frames: [
          quest_log.quest_state_frame(quest_id:, state: 3, objective_id: 0),
        ])
      let #(state, settled) = held_changed(state:, rules:, now:, facts:)
      let #(state, said) =
        character_step.writing(state:, frames: [
          chat.system_line_frame(text: "quest " <> quest <> " completed"),
        ])
      #(
        state,
        list.flatten([
          [
            Log(
              level: LogInfo,
              text: "dev command !quest " <> quest <> " done: completed",
            ),
          ],
          told,
          list.map(moves, fn(move) { MovesDeadline(timer: OfQuests, move:) }),
          settled,
          said,
        ]),
      )
    }
  }
}

/// The drops a kill owed in full gives the player: one pick of the creature's list for each item a kill
/// drops (`GameNumbers.loot_items_per_kill`), none for a creature with no list. The pick is
/// started at the end of the input (`completing`), as an ask is not the unit's event's to make.
fn loot_owed_by(
  state state: State,
  rules rules: Rules,
  credit credit: Credit,
  corpse corpse: loot_holder.Corpse,
) -> State {
  case
    creature_drop.get(lists: rules.drops, creature_id: credit.creature_id.value)
  {
    Error(Nil) -> state
    Ok(drops) ->
      State(
        ..state,
        loot_owed: list.append(
          state.loot_owed,
          list.repeat(
            character.Rolled(drops:, corpse:),
            rules.numbers.loot_items_per_kill,
          ),
        ),
      )
  }
}

/// The money a kill owed in full gives the player: its share of the kill, split between the
/// `sharers` of its party, none for a creature with no weight (`kill_money.share`). The roll is
/// started at the end of the input, as a drop's pick is.
fn money_owed_by(
  state state: State,
  rules rules: Rules,
  credit credit: Credit,
  sharers sharers: Int,
  corpse corpse: loot_holder.Corpse,
) -> State {
  case
    kill_money.share(
      credit:,
      sharers:,
      tables: rules.tables,
      factor: rules.numbers.kill_money_factor,
    )
  {
    None -> state
    Some(share) ->
      State(
        ..state,
        loot_owed: list.append(state.loot_owed, [
          character.Money(share:, corpse:),
        ]),
      )
  }
}

/// The collect items an event owes the player (`collect_source.owed`), queued behind what
/// is owed already: each is a grant of 1 with no roll, started at the end of the input. They
/// are read from the log `log` as it was before the event, because the use that owes an item
/// is the one that remembers its object.
fn collect_owed_by(
  state state: State,
  rules rules: Rules,
  log log: quest_log.QuestLog,
  event event: objective_event.Event,
  corpse corpse: Option(loot_holder.Corpse),
) -> State {
  let owed =
    collect_source.owed(
      view: quest_log.view(log:),
      tables: rules.tables,
      items: state.items,
      holding: state.loot_holder,
      event:,
      materials: state.materials,
    )
  State(
    ..state,
    loot_owed: list.append(
      state.loot_owed,
      list.map(owed, fn(item2_id) { character.Given(item2_id:, corpse:) }),
    ),
  )
}

/// What a zone report (the 0x63a zone change or the 0xf2 terrain load) does after the chat has
/// decided its part: the challenge entered, the zones owed, the chat's effects, then the
/// communicator calls of the zone and the path episode of the zone, when the client does not
/// hold it.
fn zone_reported(
  state state: State,
  rules rules: Rules,
  now now: Now,
  world_zone_id world_zone_id: Int,
  place place: start_place.Place,
  chat_step chat_step: #(chat.Chat, List(chat.Effect)),
) -> #(State, List(Out)) {
  let #(chat, effects) = chat_step
  let #(state, challenged) =
    reward_step.challenge_entered(state:, rules:, now:, world_zone_id:)
  let #(state, outs) =
    chat_step_module.chat_decided(
      state: zones_owed_by(state:, rules:, world_zone_id:),
      chat:,
      effects:,
    )
  let state = State(..state, reported_zone: world_zone_id)
  let #(state, rung) =
    character_step.writing(
      state:,
      frames: quest_progress_step.calls_due_in(state:, rules:),
    )
  let #(state, logged) =
    path_step.path_episode_entered(state:, rules:, place:, world_zone_id:)
  #(state, list.flatten([challenged, outs, rung, logged]))
}

/// The zones a report of the zone owes: the zone and each zone above it, up to its top zone
/// (`top_zone.chain`), none for a zone the WorldZone table holds no row of, such as zone 0.
fn zones_owed_by(
  state state: State,
  rules rules: Rules,
  world_zone_id world_zone_id: Int,
) -> State {
  character_step.achievements_owed_by(
    state:,
    rules:,
    subjects: list.map(
      top_zone.chain(tables: rules.tables, world_zone_id:),
      achievement_earn.Zone,
    ),
  )
}

/// The creature a use of the player's own owes: the one the player's own use of it (a click)
/// made. A use by an item's spell is not the use of the creature, and no other event is one.
fn used_creatures(
  event event: objective_event.Event,
) -> List(achievement_earn.Subject) {
  case own_use(event:) {
    Ok(#(target, _)) -> [
      achievement_earn.UsedCreature(target.creature_id.value),
    ]
    Error(Nil) -> []
  }
}

/// The unit a use of the player's own counts for a path mission, as `used_creatures`.
fn used_units(
  event event: objective_event.Event,
) -> List(path_mission.Subject) {
  case own_use(event:) {
    Ok(#(unit, checklist_index)) -> [
      path_mission.Used(unit:, checklist_index:),
    ]
    Error(Nil) -> []
  }
}

/// The unit and checklist index of a use of the player's own: none for a use by an item's
/// spell.
fn own_use(
  event event: objective_event.Event,
) -> Result(#(target_group.Unit, Int), Nil) {
  case event {
    objective_event.Used(target:, checklist_index:, by_item: False, ..) ->
      Ok(#(target, checklist_index))
    objective_event.Used(by_item: True, ..)
    | objective_event.TalkedTo(..)
    | objective_event.Killed(..)
    | objective_event.Cast(..)
    | objective_event.Touched(..) -> Error(Nil)
  }
}

/// A kill the player is credited with: counted for the quests and the path, and what a kill of
/// its own share gives.
pub fn killed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  credit credit: Credit,
) -> #(State, List(Out)) {
  let assert Ok(row) =
    creature2.get(tables: rules.tables, id: credit.creature_id)
    as "a kill's creature row is in the tables the map spawned it from"
  let slain =
    killed_unit.of(
      sets: rules.quests.creature_sets,
      creature_id: credit.creature_id,
      faction_id: credit.faction_id,
      row:,
    )
  let event =
    objective_event.Killed(
      target: slain,
      checklist_index: credit.checklist_index,
      difficulty: creature2.creature2_difficulty_id(row),
      hostile: killed_hostile(state:, rules:, credit:),
    )
  let before = state.quests
  let #(state, told) =
    quest_progress_step.counted_by(state:, rules:, now:, facts:, event:)
  let state =
    path_step.path_subjects_owed(state:, rules:, subjects: [
      path_mission.Killed(unit: slain),
    ])
  case credit.share {
    // A collect item of such a kill has no corpse to lie on: it goes to the bags, as for
    // a use.
    kill_credit.QuestOnly -> {
      let state =
        collect_owed_by(state:, rules:, log: before, event:, corpse: None)
      character_step.event_outs(state:, told:)
    }
    kill_credit.Full(sharers:) ->
      killed_in_full(
        state:,
        rules:,
        now:,
        credit:,
        sharers:,
        slain:,
        before:,
        event:,
        told:,
      )
  }
}

/// A use or a cast the unit judged, counted for the objectives, achievements and path missions
/// that name it.
pub fn counted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  event event: objective_event.Event,
) -> #(State, List(Out)) {
  let before = state.quests
  let #(state, told) =
    quest_progress_step.counted_by(state:, rules:, now:, facts:, event:)
  let state = collect_owed_by(state:, rules:, log: before, event:, corpse: None)
  let state =
    character_step.achievements_owed_by(
      state:,
      rules:,
      subjects: used_creatures(event:),
    )
  let state =
    path_step.path_subjects_owed(state:, rules:, subjects: used_units(event:))
  character_step.event_outs(state:, told:)
}

/// The client reported the zone it is in: the zone channel follows it.
pub fn zone_changed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  world_zone_id world_zone_id: Int,
) -> #(State, List(Out)) {
  zone_reported(
    state:,
    rules:,
    now:,
    world_zone_id:,
    place: facts.place,
    chat_step: chat.world_zone_reported(
      chat: state.chat,
      world_zone_id:,
      top_zones: top_zone.top_zones(rules.tables),
    ),
  )
}

/// The client reported its terrain loaded: the zone, then the custom channels.
pub fn terrain_ready(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  world_zone_id world_zone_id: Int,
) -> #(State, List(Out)) {
  let #(state, zoned) =
    zone_reported(
      state:,
      rules:,
      now:,
      world_zone_id:,
      place: facts.place,
      chat_step: chat.terrain_ready(
        chat: state.chat,
        world_zone_id:,
        top_zones: top_zone.top_zones(rules.tables),
      ),
    )
  let #(state, channelled) =
    chat_step_module.channels_decided(
      state:,
      decided: custom_channels.terrain_ready(state: state.channels),
    )
  #(state, list.append(zoned, channelled))
}

/// The player died: a seated player stands, and the gear it wears is worn down. A claim of a
/// chair the map has not answered is dropped with it: its answer gives the chair back.
/// Marked guess: the client's own behaviour for a dead sitter is not checked, and the server
/// stands the player up on death.
pub fn died(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let #(state, stands) = case seat.stood_by_death(seated: state.seat) {
    Some(frame) -> seat_step.stood(state:, frame:)
    None -> #(State(..state, claiming: None), [])
  }
  let #(state, worn) = item_step.worn_by_death(state:, rules:, now:, facts:)
  #(state, list.append(stands, worn))
}

/// A public event the player was in, of the open world or of a dungeon, ended: a won one is held with its reward.
pub fn event_ended(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  facts _facts: unit_facts.Facts,
  event_id event_id: PublicEventId,
  won won: Bool,
  reward reward: Reward,
) -> #(State, List(Out)) {
  case won {
    True -> #(
      State(
        ..state,
        events_won: list.append(state.events_won, [
          character.Won(event_id:, reward:),
        ]),
      ),
      [],
    )
    False -> #(state, [])
  }
}

/// The map's answer to what the character told it of a chair, a plot or a prop.
pub fn map_answered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  facts facts: unit_facts.Facts,
  answer answer: map_answer.Answer,
) -> #(State, List(Out)) {
  case answer {
    map_answer.ChairClaimed(chair_unit_id:) ->
      seat_step.chair_claimed(state:, facts:, chair_unit_id:)
    map_answer.ChairRefused(chair_unit_id: _) -> #(
      State(..state, claiming: None),
      [],
    )
    map_answer.PlotChanged(change:) -> visit_step.visit_changed(state:, change:)
    map_answer.PropStood(decor_id:, unit_id:) ->
      character_step.writing(
        state,
        decor_prop.attached(
          held: state.props,
          realm_id: rules.realm_id,
          residence: visit.stood_on(visit: state.visiting, own: state.residence),
          decor_id:,
          unit_id:,
        ),
      )
  }
}
