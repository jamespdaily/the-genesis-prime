//// The quest bot's steps with the people of a quest: accept, talk, turn in and use.

import bots/bag_keeping
import bots/bot_frames
import bots/game_client
import bots/item_bot
import bots/quest_bot
import bots/quest_plan
import bots/route_bot/bot_state.{type Bot, type Halt, Blocked, Bot}
import bots/route_bot/entering
import bots/route_bot/finding
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/stops
import bots/route_bot/waiting
import bots/route_bot/wearing
import genesis_prime/character/item/inventory
import genesis_prime/character/quest/quest as quest_rule
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/quest_objective_progress.{
  type QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The bot after it mentioned the quest (0x360), which the server answers with nothing.
fn mentioned(bot: Bot, quest_id quest_id: Int) -> Bot {
  let #(answer, have) =
    quest_bot.mention(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      quest_id:,
    )
  hearing.took(bot:, frames: answer.frames, have:)
}

/// Whether the turn-in of the quest needs a mention first: a quest the log holds no state of
/// completes without being taken, and one with Quest2 flags 0x400 is then refused without
/// its mention.
fn needs_mention_to_turn_in(bot bot: Bot, quest_id quest_id: Int) -> Bool {
  quest_plan.state_of(log: bot.log, quest_id:) == None
  && case quest2.get(tables: bot.env.sources.tables, id: Quest2Id(quest_id)) {
    Ok(row) ->
      quest_row.has_flag(flags: row.flags, flag: quest_rule.needs_mention_flag)
    Error(Nil) -> False
  }
}

/// Opens the quest giver's dialog and accepts the quest at it, mentioning it first
/// when the client does.
pub fn accept_from(
  bot bot: Bot,
  givers givers: List(Int),
  quest_id quest_id: Int,
  mention mention: Bool,
) -> Result(Bot, Halt) {
  use #(bot, unit_id) <- result.try(finding.approach_one_of(
    bot,
    givers,
    present: False,
  ))
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = hearing.took(bot:, frames: talked.frames, have:)
  let bot = case mention {
    True -> mentioned(bot, quest_id:)
    False -> bot
  }
  accepted(bot, quest_id:)
}

/// Mentions the quest and accepts it where the bot stands, as a call gives it.
pub fn accept_by_call(
  bot bot: Bot,
  quest_id quest_id: Int,
) -> Result(Bot, Halt) {
  accepted(mentioned(bot, quest_id:), quest_id:)
}

/// The accept of the quest, up to the state the server answers it with.
fn accepted(bot: Bot, quest_id quest_id: Int) -> Result(Bot, Halt) {
  let bot = asking(bot)
  let #(accepted, have) =
    quest_bot.accept(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      quest_id:,
    )
  let bot = hearing.took(bot:, frames: accepted.frames, have:)
  case accepted.states {
    [] ->
      // Under an open silence the quest state may come in a later read, and a wait that
      // runs out is the tool's timeout, never a block; under `Final` the accept that gave
      // none is blocked from the absence, with no wait.
      case
        waiting.waited_for(
          bot:,
          found: fn(read) {
            bot_frames.decoded(
              hearing.newest_read(bot: read),
              quest_state.message_id,
              quest_state.decode,
            )
            != []
          },
          waiting_for: "the accept of quest " <> int.to_string(quest_id),
        )
      {
        Ok(read) -> Ok(read)
        Error(bot) ->
          Error(Blocked(bot:, reason: stops.gave_no_quest_state(quest_id:)))
      }
    _ -> Ok(bot)
  }
}

/// Walks to a unit of one of the creatures, talks to it and uses it up: the bot, the unit
/// and the progress the answer to the talk holds.
pub fn talked_to(
  bot bot: Bot,
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, List(QuestObjectiveProgress)), Halt) {
  use #(bot, unit_id) <- result.map(finding.approach_one_of(
    bot,
    creatures,
    present: False,
  ))
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = hearing.took(bot:, frames: talked.frames, have:)
  #(hearing.spend(bot, unit_id), unit_id, talked.progress)
}

/// Talks to a unit of one of the creatures the objective counts (`talked_to`). The talk must
/// progress the objective in slot `objective_index` of the quest (Quest2.objective0 to
/// objective05). A talk that counts for another objective leaves this one short: under
/// `Final` the step is blocked from the frames at hand, and under an open silence the bot
/// waits for a progress that counts and ends with the tool's timeout when none comes.
pub fn talk_for_objective(
  bot bot: Bot,
  creatures creatures: List(Int),
  quest_id quest_id: Int,
  objective_index objective_index: Int,
) -> Result(Bot, Halt) {
  use #(bot, unit_id, progress) <- result.try(talked_to(bot:, creatures:))
  let counts = fn(progress: List(QuestObjectiveProgress)) {
    list.any(progress, fn(progress) {
      progress.quest_id == quest_id
      && progress.objective_index == objective_index
    })
  }
  let talk_words =
    "the talk to unit "
    <> int.to_string(unit_id)
    <> " of Creature2 "
    <> stops.creatures_named(creatures)
  case counts(progress) {
    True -> Ok(bot)
    // Under an open silence a progress that does not count for this objective is pending
    // until the wait ends, so a later read may hold the one that does, and a wait that runs
    // out is the tool's timeout, never a block; under `Final` the step is blocked from the
    // frames at hand, with no wait.
    False ->
      case
        waiting.waited_for(
          bot:,
          found: fn(read) {
            counts(bot_frames.decoded(
              hearing.newest_read(bot: read),
              quest_objective_progress.message_id,
              quest_objective_progress.decode,
            ))
          },
          waiting_for: "the progress of objective slot "
            <> int.to_string(objective_index)
            <> " of quest "
            <> int.to_string(quest_id)
            <> " after "
            <> talk_words,
        )
      {
        Ok(read) -> Ok(read)
        Error(bot) ->
          Error(Blocked(
            bot:,
            reason: talk_words
              <> " did not progress objective slot "
              <> int.to_string(objective_index)
              <> " of quest "
              <> int.to_string(quest_id),
          ))
      }
  }
}

/// Opens the receiver's dialog and turns the quest in, with no reward chosen.
pub fn turn_in(
  bot bot: Bot,
  quest_id quest_id: Int,
  receivers receivers: List(Int),
) -> Result(Bot, Halt) {
  use <- bool.lazy_guard(
    when: turns_in_by_call(bot:, quest_id:, receivers:),
    return: fn() { Ok(rewarded(bot, quest_id:, by_communicator: True)) },
  )
  use #(bot, unit_id) <- result.try(finding.approach_one_of(
    bot,
    receivers,
    present: False,
  ))
  let #(talked, have) =
    quest_bot.talk(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = hearing.took(bot:, frames: talked.frames, have:)
  // A move read at the receiver: the talk went to a unit of the world left.
  use <- bool.lazy_guard(when: entering.moved_on(bot:), return: fn() {
    use bot <- result.try(entering.followed(bot))
    turn_in(bot:, quest_id:, receivers:)
  })
  let bot = case needs_mention_to_turn_in(bot:, quest_id:) {
    True -> mentioned(bot, quest_id:)
    False -> bot
  }
  Ok(rewarded(bot, quest_id:, by_communicator: False))
}

/// Whether the turn-in goes by the communicator: the server moved the bot to another world
/// or none of the receivers has a spawn in the leg's world, none is in sight, and the
/// quest's flags hold the one that lets any receiver call (`quest_plan.hands_in_by_call`).
fn turns_in_by_call(
  bot bot: Bot,
  quest_id quest_id: Int,
  receivers receivers: List(Int),
) -> Bool {
  {
    bot.now_world != bot.world
    || quest_plan.none_stands_here(
      sources: bot.env.sources,
      log: bot.log,
      creatures: receivers,
    )
  }
  && result.is_error(finding.nearest(
    units: bot.units,
    from: bot.at,
    creatures: receivers,
  ))
  && quest_plan.hands_in_by_call(tables: bot.env.sources.tables, quest_id:)
}

/// The bot about to send its step's accept or hand-in.
fn asking(bot: Bot) -> Bot {
  Bot(..bot, asked: Some(list.length(bot.chunks)))
}

/// The bot after it turned the quest in (0x35D), at a creature or by the communicator. On a
/// route, a turn-in refused for full bags is sent once more if emptying the bags deleted
/// anything.
fn rewarded(
  bot: Bot,
  quest_id quest_id: Int,
  by_communicator by_communicator: Bool,
) -> Bot {
  let reward_id = chosen_reward(bot, quest_id:)
  let #(bot, frames) = handed_in(bot, quest_id:, reward_id:, by_communicator:)
  case bot.going, bag_keeping.refusal_in(frames) {
    Some(_), Ok(code) if code == inventory.inventory_full ->
      case emptied(bot) {
        #(bot, []) -> bot
        #(bot, _) -> handed_in(bot, quest_id:, reward_id:, by_communicator:).0
      }
    _, _ -> bot
  }
}

/// The reward the bot takes of the quest's choice rows the server offers it, none (0) when
/// the quest has none: on a route the one that improves its gear most (`wearing.choose`), else
/// the first, as the committed measure of the tutorial is of.
fn chosen_reward(bot: Bot, quest_id quest_id: Int) -> Int {
  let offered =
    quest_plan.offered_choices(
      sources: bot.env.sources,
      log: bot.log,
      choices: quest_turn_in.choices_of(
        tables: bot.env.sources.tables,
        quest_id:,
      ),
    )
  let chosen = case bot.going {
    Some(_) ->
      wearing.choose(
        tables: bot.env.sources.tables,
        wearing: bot.wearing,
        wearer: quest_plan.wearer(sources: bot.env.sources, log: bot.log),
        choices: offered,
      )
    None -> list.first(offered)
  }
  chosen
  |> result.map(fn(reward) { reward.id })
  |> result.unwrap(or: 0)
}

/// The bot after it sent the turn-in with the reward, and what the server wrote in answer.
fn handed_in(
  bot: Bot,
  quest_id quest_id: Int,
  reward_id reward_id: Int,
  by_communicator by_communicator: Bool,
) -> #(Bot, List(Frame)) {
  let bot = asking(bot)
  // Past the landing a turn-in the server refuses is a step that changed nothing, not a wait.
  let #(turned, have) = case bot.landed {
    True ->
      quest_bot.turn_in_settled(
        game: bot.game,
        have: bot.have,
        read: bot.env.reading,
        quest_id:,
        reward_id:,
        by_communicator:,
      )
    False ->
      quest_bot.turn_in(
        game: bot.game,
        have: bot.have,
        quest_id:,
        reward_id:,
        by_communicator:,
      )
  }
  let bot = hearing.took(bot:, frames: turned.frames, have:)
  let bot = case bot.going {
    Some(_) -> sort_added(bot, frames: turned.frames)
    None -> bot
  }
  #(bot, turned.frames)
}

/// The bot after it asks for the loot of what it killed (0x1ad, `opcode.0x1ad`) and reads the
/// answer: a quest item a kill drops lies on the ground until it is asked for. On a route the
/// items added since `since` chunks ago are kept or deleted (`sort_added`), judged with what
/// the kill told, as a level gained.
pub fn looted(bot: Bot, since since: Int) -> Bot {
  game_client.loot_vacuum(game: bot.game)
  let bot = hearing.settle(bot)
  case bot.going {
    Some(_) -> sort_added(bot, frames: hearing.read_since(bot:, began: since))
    None -> bot
  }
}

/// The bot with each item the frames added to its bags left to be put on or deleted, apart
/// from those its quests keep (`wearing.sorted`).
pub fn sort_added(bot: Bot, frames frames: List(Frame)) -> Bot {
  // Judged as things stand after these frames, which may tell the level an item needs or a
  // quest that uses it.
  let level =
    bot_frames.level_in(
      frames:,
      own: bot.own,
      or: quest_plan.level(log: bot.log),
    )
  let log =
    quest_plan.hear(log: bot.log, frames:) |> quest_plan.with_level(level:)
  let #(wearing, places) =
    wearing.sorted(
      tables: bot.env.sources.tables,
      wearing: bot.wearing,
      wearer: quest_plan.wearer(sources: bot.env.sources, log:),
      quests: held_quests(log),
      added: game_client.items_in(frames:),
    )
  deleted(Bot(..bot, wearing:), places:)
}

/// The bot with its bags emptied of all but what its quests keep, and the places it deleted.
fn emptied(bot: Bot) -> #(Bot, List(ItemPlace)) {
  let #(wearing, places) =
    wearing.emptied(
      tables: bot.env.sources.tables,
      wearing: bot.wearing,
      quests: held_quests(bot.log),
    )
  #(deleted(Bot(..bot, wearing:), places:), places)
}

/// The quests the log holds as accepted or achieved.
fn held_quests(log: quest_plan.Log) -> List(Int) {
  list.filter(quest_plan.quest_ids(log:), fn(quest_id) {
    case quest_plan.state_of(log:, quest_id:) {
      Some(quest_plan.Accepted) | Some(quest_plan.Achieved) -> True
      Some(quest_plan.Completed) | Some(quest_plan.OtherState(..)) | None ->
        False
    }
  })
}

/// The bot after it sent the deletion (0x149) of the item at each place.
pub fn deleted(bot: Bot, places places: List(ItemPlace)) -> Bot {
  list.each(places, item_bot.send_delete(game: bot.game, place: _))
  bot
}

/// Uses the nearest unit of the creature, which has no activate spell, as the client's own
/// use of a unit (0xB3).
pub fn use_creature(bot bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  use #(bot, unit_id) <- result.try(finding.approach_one_of(
    bot,
    [creature],
    present: option.is_some(bot.going),
  ))
  let #(answer, have) =
    quest_bot.use_unit(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      unit_id:,
    )
  let bot = hearing.took(bot:, frames: answer.frames, have:)
  // A play of the tutorial uses a unit again, as its committed measure does.
  case bot.going {
    Some(_) -> Ok(hearing.spend(bot, unit_id))
    None -> Ok(bot)
  }
}

/// Walks through the nearest unit of the creature the bot has not passed.
pub fn pass_through(bot bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  use #(bot, unit_id, at) <- result.try(finding.find(
    bot,
    [creature],
    finding.StoredSpawn,
  ))
  let #(above, into) = moving.through(at:)
  use bot <- result.try(moving.move(bot, to: above))
  use bot <- result.map(moving.move(bot, to: into))
  hearing.spend(bot, unit_id)
}
