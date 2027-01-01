//// The quest goals a dungeon's run does (`dungeon_event.QuestGoal`), from the map's news at
//// the player's unit (`genesis_prime/unit/sight/viewers`) to the quest log of its character.
//// Expected values come from these places.
////
//// - The quests' goals: QuestObjective 18653 to 18656, 19343, 19344, 19346, 19357 and 19358,
////   all but 18654 and 18656 of type 5 and count 1; those two kill a unit of TargetGroup 3211,
////   which holds Creature2 28735, and are closed until the first goal is done (flags 3, as
////   are 19357 and 19358).
//// - The events: PublicEvent 95 (Infestation), 108 (Outpost M-13), 166 (the Sanctuary), 446
////   (The Gauntlet) and 680 (Fragment Zero); their goals 492 and 1837.
//// - When a goal counts is the stored row's: a guess (`dungeon_quest_goal`). The rows of 446
////   and 108 are the place files' (`test/priv/places_test.gleam` holds them); the other
////   events' records are `dungeon_content`'s, which the stored rows are held to.
//// - The six quests that come by the communicator, 9733, 9734, 9738, 9740, 9742 and 9743:
////   Quest2 flags 12, and CommunicatorMessages 7385, 7386 and 7391 to 7394, whose flags are
////   0, so the client rings them itself.

import character/quest/dorian_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask.{TurningIn}
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/connection/intent
import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Succeeded,
}
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in
import genesis_prime/data/table/communicator_messages
import genesis_prime/data/table/id.{
  CommunicatorMessagesId, PublicEventId, PublicEventObjectiveId, Quest2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, type QuestGoal, AtOpening, AtWin, DungeonEvent, QuestGoal,
}
import genesis_prime/data/world/dungeon_rows.{Selected}
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/soldier_event
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/public_event/news.{
  type News, End, Ended, Joined, Left, ObjectiveChanged, ObjectiveNews, Snapshot,
  Standing,
}
import genesis_prime/shared/quest/objective_advance.{type Advance, Advance}
import genesis_prime/unit/out
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/dungeon_content
import support/facts_support
import support/fixture_tables
import support/message_support
import support/owned_key
import support/quest_request_support
import support/quest_support
import tools/owned_test
import unit/life/player_life_support

/// The held goals of these quests that only a run's news finishes.
const held_goals = [18_653, 18_655, 19_357, 19_358]

/// An event of a place file, with its quest goals alone.
fn of_a_place(event_id: Int, quest_goals: List(QuestGoal)) -> DungeonEvent {
  DungeonEvent(
    event_id: PublicEventId(event_id),
    steps: [],
    bonus: [],
    timer: None,
    medals: None,
    held: [],
    doors: [],
    walks: [],
    windows: [],
    waits: [],
    quest_goals:,
  )
}

/// The unit's tables: the built events' records, and The Gauntlet's and Outpost M-13's quest
/// goals as their place files store them.
fn tables() -> table_store.Tables {
  let built = dungeon_content.records()
  let the_gauntlet =
    of_a_place(446, [
      QuestGoal(
        Quest2Id(10_132),
        objective_index: 0,
        amount: 1,
        moment: AtOpening(PublicEventObjectiveId(1837)),
      ),
      QuestGoal(Quest2Id(10_132), objective_index: 1, amount: 1, moment: AtWin),
    ])
  let outpost =
    of_a_place(108, [
      QuestGoal(Quest2Id(10_125), objective_index: 0, amount: 1, moment: AtWin),
    ])
  let key = owned_key.new_fixture_key()
  content_dungeon.put(
    key:,
    selected: Selected(
      ..built,
      events: list.append(built.events, [the_gauntlet, outpost]),
    ),
  )
  zone_exit.put(key:, exits: zone_exit.none())
  content_soldier_event.put(key:, events: soldier_event.indexed(events: []))
  table_store.with_content(tables: fixture_tables.shared(), key:)
}

/// The unit after the map's news, and what it tells its character.
fn heard(
  unit unit: unit_state.State,
  tables tables: table_store.Tables,
  news news: News,
) -> #(unit_state.State, List(character_message.Message)) {
  let #(after, outs) =
    viewers.map_sent(
      entered: unit,
      unit_settings: UnitSettings(
        ..world_entry_support.unit_settings(),
        tables:,
      ),
      now: step.Now(monotonic_ms: 4000, filetime: 0),
      notice: map_message.PublicEvent(news:),
    )
  #(
    after,
    list.filter_map(outs, fn(sent) {
      case sent {
        out.ToCharacter(message:) -> Ok(message)
        _ -> Error(Nil)
      }
    }),
  )
}

/// The events the unit tells its character of the news.
fn told(
  unit unit: unit_state.State,
  tables tables: table_store.Tables,
  news news: News,
) -> List(character_message.Event) {
  list.filter_map(heard(unit:, tables:, news:).1, fn(message) {
    case message {
      character_message.Event(event:, ..) -> Ok(event)
      _ -> Error(Nil)
    }
  })
}

/// The advances of each `Advanced` the unit sends for the news, none of them a cast's.
fn advances(
  tables tables: table_store.Tables,
  news news: News,
) -> List(List(Advance)) {
  let unit = world_entry_support.entered_after(clock_origin_ms: 600)
  list.filter_map(told(unit:, tables:, news:), fn(event) {
    case event {
      character_message.Advanced(advances:, with: None) -> Ok(advances)
      _ -> Error(Nil)
    }
  })
}

/// An end of the event with these goals succeeded.
fn ended(event_id: Int, won: Bool, done: List(Int)) -> News {
  Ended(End(
    event_id: PublicEventId(event_id),
    won:,
    elapsed_ms: 5000,
    objectives: list.map(done, fn(id) {
      #(PublicEventObjectiveId(id), Succeeded)
    }),
    standing: None,
  ))
}

fn open_goal(objective_id: Int, count: Int) {
  ObjectiveNews(
    id: PublicEventObjectiveId(objective_id),
    status: Active,
    count:,
    needed: 3,
    counted: count,
    dynamic_required: 0,
    elapsed_ms: 0,
    place: None,
  )
}

/// The news of an open goal of the event.
fn opened(objective_id: Int) -> News {
  ObjectiveChanged(open_goal(objective_id, 0))
}

/// What a player who arrives in a finished run is told.
fn arrived(event_id: Int, done: List(Int)) -> News {
  Left(
    event_id: PublicEventId(event_id),
    reason: LeftArea,
    done: list.map(done, PublicEventObjectiveId),
  )
}

pub fn a_runs_news_does_the_goals_its_rows_name_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = tables()
  [
    #("Outpost M-13 is won", ended(108, True, []), [[Advance(10_125, 0, 1)]]),
    #("Fragment Zero is won", ended(680, True, []), [[Advance(10_126, 0, 1)]]),
    #("Infestation is won", ended(95, True, []), [[Advance(10_127, 0, 1)]]),
    #("The Gauntlet's Activate Switches opens", opened(1837), [
      [Advance(10_132, 0, 1)],
    ]),
    #("The Gauntlet is won", ended(446, True, []), [[Advance(10_132, 1, 1)]]),
    #("Selene's goal opens", opened(492), [
      [Advance(9742, 0, 1), Advance(9743, 0, 1)],
    ]),
    #("another event is won", ended(161, True, []), []),
    #("an end that is not won", ended(446, False, [1837]), []),
  ]
  |> list.each(fn(row) {
    let #(why, news, expected) = row
    assert #(why, advances(tables:, news:)) == #(why, expected)
  })
}

pub fn an_arrival_in_a_finished_run_does_its_goals_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = tables()
  [
    #("10127", arrived(95, [1005, 228]), [[Advance(10_127, 0, 1)]]),
    #("10132, both goals", arrived(446, [1821, 1837, 1869]), [
      [Advance(10_132, 0, 1), Advance(10_132, 1, 1)],
    ]),
  ]
  |> list.each(fn(row) {
    let #(why, news, expected) = row
    assert #(why, advances(tables:, news:)) == #(why, expected)
  })
}

pub fn a_run_sends_its_character_nothing_for_news_no_row_names_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = tables()
  let joined = fn(goal) {
    Joined(
      Snapshot(
        event_id: PublicEventId(446),
        team_id: 1,
        elapsed_ms: 5000,
        objectives: [open_goal(goal, 0)],
        places: [],
      ),
    )
  }
  // Goal 1837, which a row names, beside its neighbours in event 446, which none does.
  [
    #("the goal a row names", opened(1837), 1),
    #("the goal before it opens", opened(1819), 0),
    #("the goal after it opens", opened(1842), 0),
    #("a player who joins at an earlier goal", joined(1819), 0),
    #("a player who joins at the goal a row names", joined(1837), 1),
    #("a player who leaves a run", arrived(446, []), 0),
  ]
  |> list.each(fn(row) {
    let #(why, news, messages) = row
    assert #(why, list.length(advances(tables:, news:))) == #(why, messages)
  })
}

pub fn a_run_tells_its_character_of_its_quest_goal_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = tables()
  let alive = world_entry_support.entered_after(clock_origin_ms: 600)
  let dead = unit_state.State(..alive, life: player_life_support.dead())
  let medal =
    event_medal.Reward(kind: event_medal.Script, tier: event_medal.Gold)
  let with_medals =
    Ended(End(
      event_id: PublicEventId(166),
      won: True,
      elapsed_ms: 5000,
      objectives: [#(PublicEventObjectiveId(492), Succeeded)],
      standing: Some(
        Standing(reward: medal, own_points: 9000, participants: []),
      ),
    ))
  let infestation =
    character_message.Advanced(advances: [Advance(10_127, 0, 1)], with: None)
  [
    #("an event with medals", alive, with_medals, [
      character_message.EventEnded(
        event_id: PublicEventId(166),
        won: True,
        reward: medal,
      ),
      character_message.DungeonEnded,
      character_message.Advanced(
        advances: [Advance(9742, 0, 1), Advance(9743, 0, 1)],
        with: None,
      ),
    ]),
    #("an event without medals", alive, ended(95, True, []), [
      character_message.DungeonEnded,
      infestation,
    ]),
    #("a dead player", dead, ended(95, True, []), [
      character_message.DungeonEnded,
      infestation,
    ]),
  ]
  |> list.each(fn(row) {
    let #(why, unit, news, expected) = row
    assert #(why, told(unit:, tables:, news:)) == #(why, expected)
  })
}

/// A level 50 player of the faction (166 Dominion, 167 Exile) with no quest, and rules whose
/// held objectives are the run's, as the content load's are.
fn a_player(faction faction: Int) -> #(driver.Player, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(
      tables: character_tables.shared(),
      faction:,
      level: 50,
      quests: [],
    )
  #(
    player,
    character_settings.Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        held_objectives: set.from_list(held_goals),
      ),
    ),
  )
}

/// `a_player` who holds the quest, taken with no goal done.
fn holding(
  quest_id quest_id: Int,
  faction faction: Int,
) -> #(driver.Player, Rules) {
  let #(player, rules) = a_player(faction:)
  let assert Ok(log) =
    quest_log.from_rows(
      rows: [quest_support.accepted(quest_id:, progress: [0, 0])],
      tables: rules.tables,
    )
    as "the saved row is a quest of the tables"
  let held =
    character.State(
      ..player.character,
      quests: log,
      sent_quests: character.quests_copy(
        quests: log,
        buttons: player.character.buttons,
      ),
    )
  #(driver.Player(..player, character: held), rules)
}

/// What a player's run has come to: the character, its unit and the frames of the last input.
type Run {
  Run(character: character.State, unit: unit_state.State, frames: List(Frame))
}

/// The character after one message, and the quest frames it writes: a goal's progress and a
/// quest's state.
fn taken(run: Run, rules: Rules, message: character_message.Message) -> Run {
  let #(after, outs) =
    character_rule.step(
      state: run.character,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  let written =
    list.filter(driver.link_frames(outs:), fn(frame) {
      frame.message_id == quest_objective_progress.message_id
      || frame.message_id == quest_state.message_id
    })
  Run(..run, character: after, frames: list.append(run.frames, written))
}

/// The run after the map tells the player's unit this news.
fn told_the_news(run: Run, rules: Rules, news: News) -> Run {
  let #(unit, messages) = heard(unit: run.unit, tables: tables(), news:)
  list.fold(messages, Run(..run, unit:), fn(run, message) {
    taken(run, rules, message)
  })
}

fn started(player: driver.Player) -> Run {
  Run(character: player.character, unit: player.unit, frames: [])
}

fn written(run: Run) -> List(#(Int, BitArray)) {
  list.map(run.frames, fn(frame) { #(frame.message_id, frame.body) })
}

fn state_in(run: Run, quest_id: Int) -> Int {
  quest_log.stored_state(log: run.character.quests, quest_id:)
}

pub fn the_gauntlets_two_goals_count_in_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = holding(quest_id: 10_132, faction: 167)
  let first = message_support.quest_progress_frame(10_132, 0, 1)
  let second = message_support.quest_progress_frame(10_132, 1, 1)
  let achieved = message_support.quest_state_frame(10_132, 2)
  [
    #("goal 1837 opens", [opened(1837)], [first], 1),
    #(
      "goal 1837 opens, then the run is won",
      [opened(1837), ended(446, True, [1837])],
      [first, second, achieved],
      2,
    ),
    #(
      "a player who took the quest late is told of both at once",
      [arrived(446, [1837])],
      [first, second, achieved],
      2,
    ),
    #(
      "goal 1837 is told again with a new count",
      [opened(1837), ObjectiveChanged(open_goal(1837, 2))],
      [first],
      1,
    ),
  ]
  |> list.each(fn(row) {
    let #(why, told, frames, state) = row
    let run =
      list.fold(told, started(player), fn(run, news) {
        told_the_news(run, rules, news)
      })
    assert #(why, written(run)) == #(why, frames)
    assert #(why, state_in(run, 10_132)) == #(why, state)
  })
}

pub fn selenes_death_counts_after_her_echo_is_helped_test() -> Nil {
  use <- owned_test.run(10_000)
  [#(9742, 167), #(9743, 166)]
  |> list.each(fn(row) {
    let #(quest_id, faction) = row
    let #(player, rules) = holding(quest_id:, faction:)
    let death = driver.a_kill_of(creature: 28_735, from: player.unit.address)
    let unhelped = taken(started(player), rules, death)
    assert #(quest_id, written(unhelped), state_in(unhelped, quest_id))
      == #(quest_id, [], 1)
      as "her death counts nothing before her goal opens"
    let helped = told_the_news(started(player), rules, opened(492))
    assert #(quest_id, written(helped))
      == #(quest_id, [message_support.quest_progress_frame(quest_id, 0, 1)])
    let dead = taken(helped, rules, death)
    assert #(quest_id, written(dead), state_in(dead, quest_id))
      == #(
        quest_id,
        [
          message_support.quest_progress_frame(quest_id, 0, 1),
          message_support.quest_progress_frame(quest_id, 1, 1),
          message_support.quest_state_frame(quest_id, 2),
        ],
        2,
      )
  })
}

/// What finishes a goal of a communicator quest.
type Deed {
  Kills(creature: Int)
  RunTells(news: News)
}

/// The character's ask of the store for the turn-in, after the draw it may ask for first.
fn turned_in(
  run: Run,
  rules: Rules,
  quest_id: Int,
  reward_id: Int,
) -> #(Run, List(Out)) {
  let scene =
    quest_turn_in_support.Scene(
      ..quest_turn_in_support.scene(quest_id:),
      reward_id:,
      by_communicator: 1,
    )
  let assert Ok(asked) =
    intent.for_character(
      message_id: quest_turn_in.message_id,
      body: quest_turn_in_support.body(scene:),
    )
    as "the 0x35D of the communicator is one the client's reader accepts"
  let message =
    character_message.Forwarded(
      seq: 2,
      intent: asked,
      facts: facts_support.none(),
    )
  let #(state, outs) =
    dorian_support.asked_and_drawn(state: run.character, rules:, message:)
  #(Run(..run, character: state), outs)
}

pub fn a_dungeon_quest_is_taken_and_handed_in_over_the_communicator_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each quest with its player's faction (Quest2 questPlayerFactionEnum), its
  // CommunicatorMessages row, a Quest2Reward row its player picks (0 where the fixture holds
  // none) and what finishes its goals: a creature of its TargetGroup 2587 (17163),
  // 2602 (24489, 24895) or 3211 (28735).
  [
    #(9733, 167, 7385, 6552, [Kills(17_163)]),
    #(9734, 166, 7386, 6558, [Kills(17_163)]),
    #(9738, 167, 7391, 6594, [Kills(24_489)]),
    #(9740, 166, 7392, 6606, [Kills(24_895)]),
    #(9742, 167, 7393, 8515, [RunTells(opened(492)), Kills(28_735)]),
    #(9743, 166, 7394, 0, [RunTells(opened(492)), Kills(28_735)]),
  ]
  |> list.each(fn(row) {
    let #(quest_id, faction, message_row, reward_id, deeds) = row
    let #(player, rules) = a_player(faction:)
    let assert Ok(call) =
      communicator_messages.get(
        tables: rules.tables,
        id: CommunicatorMessagesId(message_row),
      )
      as "the client's row of the call"
    assert #(quest_id, call.quest_id_delivered, call.flags)
      == #(quest_id, quest_id, 0)
      as "the client rings the quest itself"
    let mentioned =
      taken(
        started(player),
        rules,
        character_message.Forwarded(
          seq: 1,
          intent: character_intent_support.quest_mention_of(quest_id:),
          facts: facts_support.none(),
        ),
      )
    let accepted =
      taken(
        mentioned,
        rules,
        quest_request_support.accepting(quest_id:, facts: facts_support.none()),
      )
    assert #(quest_id, state_in(accepted, quest_id)) == #(quest_id, 1)
      as "taken with no giver"
    let done =
      list.fold(deeds, accepted, fn(run, deed) {
        case deed {
          Kills(creature:) ->
            taken(
              run,
              rules,
              driver.a_kill_of(creature:, from: run.unit.address),
            )
          RunTells(news:) -> told_the_news(run, rules, news)
        }
      })
    assert #(quest_id, state_in(done, quest_id)) == #(quest_id, 2)
      as "its goals are done"
    let #(asked, outs) = turned_in(done, rules, quest_id, reward_id)
    let assert [Ask(kind: TurningIn(turn_in:, ..), ..)] = outs
      as "the hand-in is taken with no receiver in reach"
    let saved = taken(asked, rules, dorian_support.saved(turn_in:))
    assert #(quest_id, state_in(saved, quest_id)) == #(quest_id, 3)
      as "handed in"
  })
}
