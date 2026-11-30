//// What the game connection does with a message a map sends it (a kill's credit, a
//// creature's strike) or a timer that fires (the save, quest reset and quest deadline
//// timers) that arrived while the connection waited on the store, in a buy, a sale, a turn-in,
//// an item move or the claim made again, once the answer comes: the shell takes none of them
//// during the ask and gives them after it, in arrival order (`ask_test`), so each test takes
//// the answer and then what arrived (`game_connection_support.taken_after`). Expected values
//// come from these places.
//// - The stay rule of `experience_flow_test`: a credit told for a stay other than the
////   connection's current one is dropped.
//// - The frames of a buy, a sale and a turn-in are the ones their own tests state
////   (`interaction_test`, `game_connection_quest_turn_in_test`); the kill's frames are
////   `game_connection_objective_test`'s: `opcode.0x1ac` the experience, then
////   `opcode.0x361` the objective's progress and `opcode.0x35c` the quest's state.
//// - A level 1 Engineer's health is 736 and its shield 450; the Beast's 12 Physical
////   strike takes the shield to 448 and the health to 735
////   (`game_connection_fight_test`).
//// - The timers: the save timer is 60,000 ms (`place_save.save_period_ms`); quest 1872 with
////   a time limit of 60,000 ms entered at 1,000 ms is due at 61,000 ms, and its botch is
////   0x35C {quest 1872, state 4, objective 0} (`game_connection_quest_deadline_test`); the
////   reset of Monday 2025-04-28 10:00 UTC is 0x362 with time 1,745,834,400 and the daily
////   bit (`game_connection_quest_log_test`).

import client_tables
import connection_rule_support as support
import departures_support
import experience_support
import fixture_tables
import game_client
import game_connection_dev_command_support as dev_support
import game_connection_support as connection_support
import genesis_prime/account_session.{Claimed}
import genesis_prime/connection/exchange.{FromGame, FromSessions, FromStore} as connection_exchange
import genesis_prime/game/connection as game_connection
import genesis_prime/game/connection/state as connection_state
import genesis_prime/map/message.{Left}
import genesis_prime/message/client_control_granted.{ClientControlGranted}
import genesis_prime/message/currency_changed.{CurrencyChanged}
import genesis_prime/message/currency_gained.{CurrencyGained}
import genesis_prime/message/enter_world
import genesis_prime/message/experience_gained.{
  type ExperienceGained, ExperienceGained,
}
import genesis_prime/message/float32
import genesis_prime/message/item_place
import genesis_prime/message/movement_rotation.{MovementRotation}
import genesis_prime/message/player_health.{PlayerHealth}
import genesis_prime/message/quest_accept.{QuestAccept}
import genesis_prime/message/quest_periodic_reset.{QuestPeriodicReset}
import genesis_prime/message/quest_state.{QuestState}
import genesis_prime/message/relayed_movement
import genesis_prime/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/shared/departures
import genesis_prime/shared/effect_kind
import genesis_prime/shared/kill_credit.{Credit}
import genesis_prime/shared/proc_event
import genesis_prime/shared/spell_plan
import genesis_prime/shared/strike_tell
import genesis_prime/shared/unit_news
import genesis_prime/step.{
  type ConnectionEvent, type Event, OwnEffect, OwnEvent, StartTimer, TimerFired,
  TimerId, WatchEnded, WatchId,
}
import genesis_prime/store.{HeldItem, ItemsSaved, NewStack}
import genesis_prime/table/id.{
  Creature2Id, Faction2Id, Item2Id, Spell4BaseId, Spell4Id,
}
import genesis_prime/unit/exchange.{
  type Answer, type Message, type Request, FromMap, SentByKill,
}
import genesis_prime/world_map/map_id.{MapId}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import owned_test
import planted_table.{Integer}
import quest_support
import quest_turn_in_support
import quest_walker_support
import unitest
import vendor_support

const beast = 73_464

/// The credit of the Beast (Creature2 73464, level 1, no faction) as unit `unit_id`,
/// told to the unit `address`.
fn kill_of(
  unit_id unit_id: Int,
  address address: UnitAddress,
) -> Event(ConnectionEvent(Message, Answer)) {
  connection_support.for_unit(
    address:,
    sent: SentByKill(Credit(
      unit_id:,
      creature_id: Creature2Id(beast),
      faction_id: Faction2Id(0),
      level: 1,
    )),
  )
}

/// The units the 0x1ac frames of a step name as the source of the experience, in order.
fn kill_sources(taken taken: step.ConnectionStep(Request)) -> List(Int) {
  list.map(experience_support.gains(taken:), fn(gained) {
    gained.source_unit_id
  })
}

/// The client's 0x035D for quest `quest_id` and no reward choice.
fn turn_in_of(quest_id quest_id: Int) -> BitArray {
  connection_support.world_message(
    message_id: 0x035D,
    body: quest_turn_in_support.body(scene: quest_turn_in_support.scene(
      quest_id:,
    )),
  )
}

/// Dorian Walker (Creature2 74812), friendly and in reach of the player, with his
/// window open.
fn at_the_vendor(state state: game_connection.State) -> game_connection.State {
  vendor_support.at_the_vendor(state:)
}

/// A connection with quest 1857 accepted, whose objective (type 2, count 1) names the
/// Beast, with 100 credits and no items, `then` given it in the world.
fn with_the_beast_quest(then then: fn(game_connection.State) -> Nil) -> Nil {
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 1961, with: [
    #("data", Integer(beast)),
  ])
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  then(
    connection_support.entered_stocking_with_quests(
      in_character_select: connection_support.in_select_from(fresh),
      credits: 100,
      items: [],
      quests: [quest_support.accepted(quest_id: 1857, progress: [0])],
    ),
  )
}

/// That connection buys Item2 14838 at Dorian Walker for 67 of its 100 credits: the
/// connection waits on the store.
fn buying(
  then then: fn(game_connection.State, step.ConnectionStep(Request)) -> Nil,
) -> Nil {
  use state <- with_the_beast_quest
  let #(state, taken) =
    connection_support.purchase_requested(
      state: at_the_vendor(state:),
      unique_id: 2,
      quantity: 1,
    )
  then(state, taken)
}

/// The store's answer to the buy: 33 credits are held, the stack of Item2 14838 made.
fn buy_saved() -> step.Outcome(Answer) {
  step.Answer(
    FromStore(
      store.ForItems(
        store.Bought(amount: 33, made: [
          HeldItem(
            item_guid: 900,
            item2_id: Item2Id(14_838),
            location: 1,
            bag_index: 0,
            stack_count: 1,
            words: store.ItemWords(
              random_stats: 0,
              charges: 0,
              item_flags: 0,
              expires_at_unix_ms: None,
            ),
          ),
        ]),
      ),
    ),
  )
}

pub fn a_kill_during_a_buy_counts_once_the_buy_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- buying
  let #(_, answered) =
    connection_support.taken_after(
      answered: connection_support.answer(state:, taken:, outcome: buy_saved()),
      arrived: [
        fn(state) {
          connection_support.feed(
            state:,
            event: kill_of(
              unit_id: experience_support.creature_unit_id,
              address: connection_support.own_address(),
            ),
          )
        },
      ],
    )
  let ids = connection_support.written_ids(answered)
  assert list.drop_while(ids, fn(id) { id != 0x0111 })
    == [0x0111, 0x01AC, 0x0361, 0x035C]
    as "the buy's own frames, then the kill's: the experience, then objective 0 of quest 1857 at 1 of 1 and the quest Achieved"
  assert kill_sources(taken: answered) == [experience_support.creature_unit_id]
    as "one experience, for the unit that was killed"
}

pub fn a_heal_another_player_told_during_a_buy_is_applied_after_the_answer_to_the_life_the_strike_left_test() -> Nil {
  use <- owned_test.run(10_000)
  use state <- with_the_beast_quest
  // The creature's strike takes some health first, so the heal has something to restore.
  let #(struck, _) =
    connection_support.feed(
      state: at_the_vendor(state:),
      event: connection_support.a_beast_strike(connection_support.own_unit_id),
    )
  let #(bought, taken) =
    connection_support.purchase_requested(
      state: struck,
      unique_id: 2,
      quantity: 1,
    )
  let #(_, answered) =
    connection_support.taken_after(
      answered: connection_support.answer(
        state: bought,
        taken:,
        outcome: buy_saved(),
      ),
      arrived: [
        fn(state) {
          connection_support.feed(
            state:,
            event: connection_support.for_unit(
              address: connection_support.own_address(),
              sent: connection_support.a_player_strike(
                from: 3,
                cast_id: 100,
                outgoing: 1.0,
                heals: [#(effect_kind.Health, 40)],
              ),
            ),
          )
        },
      ],
    )
  assert connection_support.healths(taken: answered) != []
    as "the heal told during the buy is applied once the buy is answered: the player's health is written"
  assert list.length(connection_support.player_answers(answered)) == 1
    as "and its caster is answered once"
}

pub fn a_creature_strike_during_a_turn_in_is_taken_after_the_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 gives Item2 81917 and 29661, 152 experience (level 1 stays) and 145 credits.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(5859),
  ])
  let state =
    quest_walker_support.in_world_with_walker(tables:, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let #(state, taken) =
    connection_support.read(state:, bytes: turn_in_of(quest_id: 5859))
  let assert connection_exchange.AskStore(store.Items(store.TurnInQuest(
    placed:,
    ..,
  ))) = connection_support.ask_request(taken)
    as "the accepted turn-in is the store's ask"
  let made =
    list.index_map(placed, fn(one, index) {
      let assert [
        NewStack(
          location:,
          bag_index:,
          stack_count:,
          words: store.ItemWords(
            random_stats: 0,
            charges:,
            item_flags: 0,
            expires_at_unix_ms: None,
          ),
        ),
      ] = one.make
        as "one stack of each"
      HeldItem(
        item_guid: 900 + index,
        item2_id: one.item2_id,
        location:,
        bag_index:,
        stack_count:,
        words: store.ItemWords(
          random_stats: 0,
          charges:,
          item_flags: 0,
          expires_at_unix_ms: None,
        ),
      )
    })
  let #(_, answered) =
    connection_support.taken_after(
      answered: connection_support.answer(
        state:,
        taken:,
        outcome: step.Answer(
          FromStore(store.ForItems(store.TurnedIn(credits: 145, made:))),
        ),
      ),
      arrived: [
        fn(state) {
          connection_support.feed(
            state:,
            event: connection_support.a_beast_strike(
              connection_support.own_unit_id,
            ),
          )
        },
      ],
    )
  assert connection_support.written_ids(answered)
    == [0x0111, 0x0111, 0x01AC, 0x0919, 0x00DD, 0x035C, 0x0938, 0x092F]
    as "the turn-in's frames, the quest's state last, then the strike's: the shield and the health"
  let frames = connection_support.written(taken: answered)
  let assert Ok(health) = list.last(frames)
  assert player_health.decode(health.body)
    == Ok(PlayerHealth(
      unit_id: connection_support.own_unit_id,
      health: 735,
      reason_mask: 0,
    ))
    as "the player's health falls from 736 by the 1 the strike takes after its shield"
}

pub fn a_proc_event_for_another_address_fires_no_row_of_the_caster_test() -> Nil {
  use <- owned_test.run(10_000)
  // An ally's event reaches a caster that holds a Proc row on that ally only for the caster's
  // own address. The Spellslinger's Healing Salve holds row 86457 on the ally, unit 9 of connection 3.
  use <- unitest.guard(client_tables.present())
  let #(caster, _) =
    connection_support.spellslinger_holding_a_salve_on_the_ally()
  let blow_for = fn(address) {
    connection_support.for_unit(
      address:,
      sent: exchange.SentByPlayer(
        tell: exchange.Event(
          event: strike_tell.PlayerEvent(unit_id: 9, events: [
            proc_event.Event(
              trigger: spell_plan.TakesDamage,
              other_unit: Some(31),
              spell: Some(proc_event.EventSpell(
                spell4_id: Spell4Id(5649),
                spell4_base_id: Spell4BaseId(4947),
                groups: [],
                school: 1,
              )),
              holder: None,
            ),
          ]),
        ),
      ),
    )
  }
  let #(_, taken) =
    connection_support.at(
      state: caster,
      ms: 4000,
      event: blow_for(connection_support.own_address()),
    )
  assert connection_support.started_spells(frames: connection_support.written(
      taken:,
    ))
    == [39_127]
    as "the event for the caster's stay fires the row: Healing Salve's heal 39127 starts"
  let #(_, taken) =
    connection_support.at(
      state: caster,
      ms: 4000,
      event: blow_for(connection_support.viewer_address(2)),
    )
  assert connection_support.written_ids(taken) == []
    as "the event for another stay of the caster is dropped: the row fires nothing and nothing is written"
  let #(_, taken) =
    connection_support.at(
      state: connection_support.in_select(),
      ms: 4000,
      event: blow_for(connection_support.own_address()),
    )
  assert connection_support.written_ids(taken) == []
    as "an event that arrives while the caster is not in the world is dropped"
}

// ---- timers that fire while the connection waits ----

/// A FILETIME of 2025-04-28 10:00:00 UTC, a Monday: a daily reset, passed since the
/// tests' connection entered on the Friday before.
const monday_10 = 133_903_080_000_000_000

/// 0x35C {quest 1872, state 4, objective 0}.
const botched_1872 = <<0x50, 0x07, 0x02, 0, 0, 0, 0, 0, 0, 0>>

/// Whether the step leaves the connection open: nothing stops it and no error is logged.
fn stays_open(taken taken: step.ConnectionStep(Request)) -> Bool {
  !support.stops(taken)
  && support.logs_of(step: taken, level: step.LogError) == []
}

/// The save timer started again, in the step's effects.
fn restarts_the_save_timer(taken taken: step.ConnectionStep(Request)) -> Bool {
  list.contains(
    support.effects_of(taken),
    OwnEffect(StartTimer(connection_state.save_timer, 60_000)),
  )
}

/// The connection after the ask of `taken` was answered with `outcome` at `ms`.
fn answered_at(
  state state: game_connection.State,
  taken taken: step.ConnectionStep(Request),
  outcome outcome: step.Outcome(Answer),
  ms ms: Int,
) -> #(game_connection.State, step.ConnectionStep(Request)) {
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  connection_support.at(
    state:,
    ms:,
    event: OwnEvent(step.Answered(ask: ask.ask, outcome:)),
  )
}

/// The Exile of `selling` with quest 1872 (time limit 60,000 ms, a full timer) in its
/// log, selling 2 of its 5 of Item2 20791 at Dorian Walker: the connection waits on the
/// store.
fn selling_with_a_timed_quest(
  then then: fn(game_connection.State, step.ConnectionStep(Request)) -> Nil,
) -> Nil {
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  let #(state, taken) =
    connection_support.sale_requested(
      state: at_the_vendor(
        state: connection_support.entered_stocking_with_quests(
          in_character_select: connection_support.in_select_from(fresh),
          credits: 100,
          items: [
            HeldItem(
              item_guid: 500,
              item2_id: Item2Id(20_791),
              location: 1,
              bag_index: 0,
              stack_count: 5,
              words: store.ItemWords(
                random_stats: 0,
                charges: 0,
                item_flags: 0,
                expires_at_unix_ms: None,
              ),
            ),
          ],
          quests: [quest_support.timed(1872, progress: [], quest_ms_left: 0)],
        ),
      ),
      place: item_place.ItemPlace(location: 1, bag_index: 0),
      quantity: 2,
    )
  then(state, taken)
}

/// The player holds 5 of Item2 20791 in inventory slot 0 and no other item, and moves
/// them to slot 1: the connection waits on the store.
fn moving_an_item() -> #(game_connection.State, step.ConnectionStep(Request)) {
  connection_support.read(
    state: connection_support.entered_with_items_and_quests(
      items: [
        HeldItem(
          item_guid: 500,
          item2_id: Item2Id(20_791),
          location: 1,
          bag_index: 0,
          stack_count: 5,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
          ),
        ),
      ],
      quests: [],
    ),
    bytes: connection_support.item_moved_message(
      from: item_place.ItemPlace(location: 1, bag_index: 0),
      to: item_place.ItemPlace(location: 1, bag_index: 1),
    ),
  )
}

/// Fails unless the step ends in the store's ask to save the player's place.
fn expect_the_place_save_asked(
  taken taken: step.ConnectionStep(Request),
) -> Nil {
  let assert connection_exchange.AskStore(store.Move(store.SavePlace(..))) =
    connection_support.ask_request(taken)
    as "the step ends in the store's ask to save the place"
  Nil
}

pub fn a_save_timer_firing_while_a_buy_waits_saves_the_place_once_the_buy_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- buying
  let #(_, answered) =
    connection_support.taken_after(
      answered: connection_support.answer(state:, taken:, outcome: buy_saved()),
      arrived: [
        fn(state) {
          connection_support.fired_at(
            state:,
            timer: connection_state.save_timer,
            ms: 2000,
          )
        },
      ],
    )
  // The place's save the timer was due to ask follows the buy's answer.
  assert stays_open(taken: answered)
  expect_the_place_save_asked(taken: answered)
  assert restarts_the_save_timer(taken: answered)
    as "the save timer, which fired, starts again with the save"
}

pub fn a_quest_deadline_passing_while_a_sale_waits_botches_the_quest_once_the_sale_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- selling_with_a_timed_quest
  let #(_, answered) =
    connection_support.taken_after(
      answered: answered_at(
        state:,
        taken:,
        outcome: vendor_support.sale_saved(),
        ms: 61_000,
      ),
      arrived: [
        fn(state) {
          connection_support.fired_at(
            state:,
            timer: connection_state.quest_deadline_timer,
            ms: 61_000,
          )
        },
      ],
    )
  assert stays_open(taken: answered)
  assert connection_support.quest_states(taken: answered) == [botched_1872]
    as "quest 1872's time ran out at 61,000 ms: the client is told Botched once"
  // The botch is saved.
  expect_the_place_save_asked(taken: answered)
}

pub fn a_quest_reset_firing_while_an_item_move_waits_sends_the_reset_once_the_move_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = moving_an_item()
  let assert Some(ask) = support.asked(taken) as "the move asks the store"
  let #(_, answered) =
    connection_support.taken_after(
      answered: connection_support.feed_at(
        state:,
        filetime: monday_10,
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(FromStore(store.ForItems(ItemsSaved))),
        )),
      ),
      arrived: [
        fn(state) {
          connection_support.feed_at(
            state:,
            filetime: monday_10,
            event: OwnEvent(TimerFired(connection_state.quest_reset_timer)),
          )
        },
      ],
    )
  assert stays_open(taken: answered)
  let resets =
    connection_support.written(taken: answered)
    |> list.filter(fn(frame) { frame.message_id == 0x0362 })
    |> list.map(fn(frame) {
      let assert Ok(message) = quest_periodic_reset.decode(frame.body)
        as "0x362 decodes"
      message
    })
  assert resets == [QuestPeriodicReset(reset_time: 1_745_834_400, periods: 1)]
    as "the Monday's daily reset is sent once, after the move's answer"
  assert list.contains(
    support.effects_of(answered),
    OwnEffect(StartTimer(connection_state.quest_reset_timer, 86_400_000)),
  )
    as "the reset timer starts again for the next day's reset"
}

// ---- a firing taken after a departure's or a claim's answer ----

/// The player's life rule's health timer.
const health_timer = TimerId(8)

/// How many times the step starts `timer`.
fn starts_of(
  taken taken: step.ConnectionStep(Request),
  timer timer: step.TimerId,
) -> Int {
  list.count(support.timers_started(taken), fn(started) { started == timer })
}

/// The Exile holding Bon Voyage after its talk that answered the Northern Wilds
/// terminal's window with its yes, so the departures timer is due, and then bought at
/// Dorian Walker: the connection waits on the store. Creature2 73606 and its activate
/// spell's Spell4Base 20650 are `game_connection_departures_test`'s.
fn buying_with_a_departure_due() -> #(
  game_connection.State,
  step.ConnectionStep(Request),
) {
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  let state =
    departures_support.seeing(
      state: connection_support.entered_stocking_with_quests(
        in_character_select: connection_support.in_select_from(fresh),
        credits: 100,
        items: [],
        quests: [departures_support.after_the_talk(quest_id: 10_528)],
      ),
      creature_id: 73_606,
    )
  let #(state, yes) = departures_support.yes(state:, spell4_base_id: 20_650)
  assert departures_support.started_timers(taken: yes)
    == [#(departures.timer, 0)]
    as "the yes starts the departures timer"
  connection_support.purchase_requested(
    state: at_the_vendor(state:),
    unique_id: 2,
    quantity: 1,
  )
}

pub fn a_departure_due_during_a_buy_leaves_once_the_store_answers_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = buying_with_a_departure_due()
  let #(state, answered) =
    connection_support.taken_after(
      answered: connection_support.answer(state:, taken:, outcome: buy_saved()),
      arrived: [
        fn(state) {
          connection_support.fired_at(state:, timer: departures.timer, ms: 2000)
        },
      ],
    )
  assert connection_support.ask_request(answered)
    == connection_support.leave_asked()
    as "the buy's answer returns the player to the world and the leave of the tutorial's map begins"
  let #(_, joining) =
    connection_support.answer(
      state:,
      taken: answered,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  let #(map_id, _, _) = departures_support.join_of(taken: joining)
  assert map_id == MapId(world_id: 426, instance: 0)
    as "the join is the Northern Wilds', not the Holocrypt's"
}

pub fn a_regeneration_firing_while_the_session_is_claimed_again_runs_once_the_claim_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player enters with 700 of its 736 health, so its health timer runs
  // (`game_connection_regeneration_test`).
  let #(state, _) =
    connection_support.entered_saved(
      in_character_select: connection_support.in_select(),
      character: connection_support.world_character(),
      saved_health: Some(700),
    )
  // Sessions ends (watch 1 is the rule's watch on it) and the claim timer (timer 1)
  // fires: the connection claims its account again with the player in the world.
  let #(state, _) =
    connection_support.feed(state:, event: WatchEnded(WatchId(1)))
  let #(state, claim) =
    connection_support.fired_at(state:, timer: TimerId(1), ms: 5100)
  let #(_, claimed) =
    connection_support.taken_after(
      answered: connection_support.answer(
        state:,
        taken: claim,
        outcome: step.Answer(FromSessions(Claimed)),
      ),
      arrived: [
        fn(state) {
          connection_support.fired_at(state:, timer: health_timer, ms: 5200)
        },
      ],
    )
  assert connection_support.written_ids(claimed) == [0x092F]
    as "the tick that fired while the claim was out is taken once it is answered: the player's health is written"
  assert starts_of(taken: claimed, timer: health_timer) == 1
    as "the health timer starts again for the next tick: the regeneration is not left marked running with no timer"
}

pub fn a_move_held_while_the_claim_waits_stays_held_when_a_unit_timer_fires_and_is_taken_once_the_claim_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player enters with 700 of its 736 health, so its health timer runs.
  let #(state, _) =
    connection_support.entered_saved(
      in_character_select: connection_support.in_select(),
      character: connection_support.world_character(),
      saved_health: Some(700),
    )
  // Sessions ends (watch 1): the link waits to claim, so it holds each client frame. The
  // player's move arrives in the wait.
  let #(state, _) =
    connection_support.feed(state:, event: WatchEnded(WatchId(1)))
  let #(state, held) =
    connection_support.read(state:, bytes: connection_support.a_move(1.5))
  assert stays_open(taken: held)
  assert connection_support.moves_told(held) == []
    as "the move waits for the claim's answer"
  // A unit timer fires in the wait: the unit takes its tick and the connection goes on, the
  // frame still held.
  let #(state, ticked) =
    connection_support.fired_at(state:, timer: health_timer, ms: 5050)
  assert stays_open(taken: ticked)
    as "a unit's input in the claim wait does not take the held frame, which the character is paused for"
  assert connection_support.moves_told(ticked) == []
  // The claim timer fires and its answer comes: the held frame is taken.
  let #(state, claim) =
    connection_support.fired_at(state:, timer: TimerId(1), ms: 5100)
  let #(_, claimed) =
    connection_support.answer(
      state:,
      taken: claim,
      outcome: step.Answer(FromSessions(Claimed)),
    )
  assert stays_open(taken: claimed)
  assert connection_support.moves_told(claimed) != []
    as "the move held in the wait is taken once the claim is answered"
}

/// The gain a development command sends: 0x1ac of kind 1, Cheat, from no unit.
fn cheat_gain(experience experience: Int) -> ExperienceGained {
  ExperienceGained(
    experience:,
    rest_experience_used: 0,
    bonus_experience: 0,
    source_kind: 1,
    source_unit_id: 0,
  )
}

pub fn level_by_command_reaches_the_client_as_the_gain_and_the_level_stat_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    dev_support.entered_among_watchers(class_id: 4, level: 3, experience: 1800)
  let #(_, taken) = dev_support.said(state:, text: "!level 4")
  assert experience_support.gains(taken:) == [cheat_gain(experience: 1060)]
    as "opcode.0x1ac: XpPerLevel level 4 starts at 2860, 1060 above the 1800 held"
  assert experience_support.level_writes(taken:)
    == [#(connection_support.own_unit_id, 4)]
    as "opcode.0x938: stat 10 of the player's own unit is the new level"
  assert list.contains(
    connection_support.news_broadcast(taken),
    unit_news.Level(level: 4),
  )
    as "each connection the map named as a watcher is told the level, to write the same 0x938 under the unit it shows"
}

pub fn an_xp_command_in_two_steps_reaches_the_level_at_its_minimum_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    dev_support.entered_among_watchers(class_id: 4, level: 3, experience: 1800)
  let #(state, below) = dev_support.said(state:, text: "!xp 2859")
  assert experience_support.gains(taken: below)
    == [cheat_gain(experience: 1059)]
    as "2859 is one short of level 4's 2860 (XpPerLevel)"
  assert experience_support.level_writes(taken: below) == []
    as "no level is written below level 4's minimum"
  assert connection_support.news_broadcast(below) == []
    as "no watcher is told a level"
  let #(_, reached) = dev_support.said(state:, text: "!xp 2860")
  assert experience_support.gains(taken: reached) == [cheat_gain(experience: 1)]
    as "the one experience that reaches 2860"
  assert experience_support.level_writes(taken: reached)
    == [#(connection_support.own_unit_id, 4)]
    as "level 4 at its minimum"
  assert list.contains(
    connection_support.news_broadcast(reached),
    unit_news.Level(level: 4),
  )
    as "a watcher is told the level"
}

pub fn a_currency_command_sets_the_total_the_client_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = dev_support.in_world_holding_currencies(currencies: [])
  let #(state, taken) = dev_support.said(state:, text: "!currency 1 5000")
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: dev_support.currency_set(amount: 5000),
    )
  let frames =
    connection_support.heard(
      taken: answered,
      cipher: connection_support.keyed(),
    )
  assert connection_support.decoded(
      frames,
      currency_changed.message_id,
      currency_changed.decode,
    )
    == [CurrencyChanged(kind: 0, total: 5000, field_3: 0, field_4: 0)]
    as "opcode.0x919: credits are kind 0, and the total is the new amount held"
  assert connection_support.decoded(
      frames,
      currency_gained.message_id,
      currency_gained.decode,
    )
    == [CurrencyGained(currency_type_id: 1, amount: 5000, signature_amount: 0)]
    as "opcode.0xdd.with_0x919: one 0xdd of the gain beside the 0x919 that sets the total"
  assert list.map(frames, fn(frame) { frame.message_id })
    == [0x0919, 0x00DD, 0x01C8]
    as "the total, then its gain, then the command's line"
}

pub fn go_in_the_same_world_moves_the_unit_the_client_sees_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    dev_support.entered_among_watchers(class_id: 4, level: 3, experience: 1800)
  let #(_, taken) = dev_support.said(state:, text: "!go 3460 5967 100 -50 200")
  let at_the_place =
    UnitPositionCommand(
      x: float32.to_bits(100.0),
      y: float32.to_bits(-50.0),
      z: float32.to_bits(200.0),
      blends: 0,
    )
  let sights =
    dev_support.sights_the_map_gave(class_id: 4, level: 3, experience: 1800)
  // The four watchers are the map's units 1 to 4 (connections 2 to 5): `move_tells` and the
  // sights name each by its address number.
  list.each([1, 2, 3, 4], fn(viewer) {
    assert list.any(connection_support.move_tells(taken:), fn(tell) {
      tell.0 == viewer
      && tell.1.unit_id == connection_support.own_unit_id
      && list.key_find(sights, viewer) == Ok(tell.1.generation)
      && tell.1.server_time_ms == 1000
      && tell.1.commands
      == [
        relayed_movement.Position(at_the_place),
        relayed_movement.Rotation(MovementRotation(
          yaw: 0,
          pitch: 0,
          roll: 0,
          blends: 0,
        )),
      ]
    })
      as "opcode.0x638: each watcher is sent the unit's move to the commanded position, at the facing the player has, so its client places the unit there"
  })
  let assert [granted] =
    connection_support.decoded(
      connection_support.written(taken:),
      0x0636,
      client_control_granted.decode,
    )
    as "the player's client reads one 0x636"
  assert granted
    == ClientControlGranted(
      echo_value: 1,
      reset_movement: 1,
      unit_id: connection_support.own_unit_id,
    )
    as "opcode.0x636: the echo is the first move number, with control given back to the player's own unit"
}

/// 0x035B of the dialog's place (location 300, bag index 0xFFFFFFFF) for this quest.
fn accept_message(quest_id quest_id: Int) -> BitArray {
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: item_place.ItemPlace(location: 300, bag_index: 0xFFFFFFFF),
      quest_id:,
    ))
    as "the request fits its fields"
  connection_support.world_message(message_id: quest_accept.message_id, body:)
}

pub fn quest_done_lets_the_player_accept_the_quest_that_needs_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 5918 (preq_level 10, questPlayerFactionEnum 1 for the Dominion player, preq_quest0
  // 5972) is given by Creature2 26200 (`questIdGiven00`), shown to the level 10 player in reach.
  let state =
    connection_support.feed(
      state: dev_support.in_world_holding_quests(level: 10, quests: []),
      event: quest_walker_support.creature_appears(creature_id: 26_200),
    ).0
  let #(state, refused) =
    connection_support.read(state, accept_message(quest_id: 5918))
  assert connection_support.quest_states(taken: refused) == []
    as "opcode.0x35c: the accept of 5918 is refused, and nothing is told"
  assert list.any(support.logs(refused), fn(line) {
    string.contains(line.text, "refuses with code 8")
  })
    as "0x140552550 check 6: the refusal is the prerequisite quests, code 8"
  let #(state, _) = dev_support.said(state:, text: "!quest 5972 done")
  let #(_, accepted) =
    connection_support.read(state, accept_message(quest_id: 5918))
  assert connection_support.decoded(
      connection_support.written(taken: accepted),
      quest_state.message_id,
      quest_state.decode,
    )
    == [QuestState(quest_id: 5918, state: 1, objective_id: 0)]
    as "opcode.0x35c: with 5972 done the accept is answered in state 1"
}

pub fn go_to_another_world_enters_it_and_the_first_maps_watcher_sees_the_unit_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, first_map) =
    dev_support.entered_among_watchers_in_a_map(
      class_id: 4,
      level: 3,
      experience: 1800,
    )
  let #(state, leaving) = dev_support.said(state:, text: "!go 8300")
  assert connection_support.news_broadcast(leaving) == []
    as "each watcher of the first map is told nothing by the leaving connection: the unit's 0x355 is the first map's PlayerUnseen when it takes the leave"
  let #(first_map, left, held) =
    connection_support.mapped_logging(map_state: first_map, taken: leaving)
  assert left == Left as "the first map answers the leave"
  assert held == [] as "the first map held the player: its leave logs no error"
  let #(_, _, held) =
    connection_support.mapped_logging(map_state: first_map, taken: leaving)
  assert list.length(held) == 1
    as "the first map no longer holds the player: a second leave logs an error"
  let #(state, joining) =
    connection_support.answer(
      state:,
      taken: leaving,
      outcome: step.Answer(FromGame(FromMap(left))),
    )
  let second_map =
    connection_support.map_of_world_with_four_players(
      map: MapId(world_id: 870, instance: 0),
      run: 5,
    )
  let #(second_map, joined, logs) =
    connection_support.mapped_logging(map_state: second_map, taken: joining)
  assert logs == [] as "the second map takes the join without a line"
  let #(state, burst) =
    connection_support.answer(
      state:,
      taken: joining,
      outcome: step.Answer(FromGame(FromMap(joined))),
    )
  let frames = connection_support.written(taken: burst)
  let assert [entered] =
    connection_support.decoded(
      frames,
      enter_world.message_id,
      enter_world.decode,
    )
    as "the client reads one 0xAD"
  assert entered.world_id == 870 as "opcode.0xad: the client loads World 870"
  assert game_client.unit_create_player_in(frames:).unit_id
    == connection_support.own_unit_id
    as "0x262: the player's unit is the second map's fifth, after its four others"
  // The player's leave from the second map names its address there, which the second map
  // issued: the first map's address is no unit of that run.
  let #(_, leaving_again) =
    dev_support.said(state:, text: "!go 3460 5967 100 -50 200")
  let #(_, _, logs) =
    connection_support.mapped_logging(
      map_state: second_map,
      taken: leaving_again,
    )
  assert logs == []
    as "the second map holds the player under its new address: its leave logs no error"
}

pub fn a_quest_completion_owed_while_the_session_is_paused_waits_for_the_claim_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 1857's kill makes it Achieved and the server completes it (the entry test
  // `a_play_entry_with_an_achieved_quest_no_creature_receives_queues_its_completion_test`).
  use state <- with_the_beast_quest
  let kill =
    kill_of(
      unit_id: experience_support.creature_unit_id,
      address: connection_support.own_address(),
    )
  let #(_, running) = connection_support.feed(state:, event: kill)
  assert support.asked(running) != None
    as "control: with no pause the kill's quest completion asks the store at once"
  let #(paused, _) =
    connection_support.feed(state:, event: WatchEnded(WatchId(1)))
  let #(paused, killed) = connection_support.feed(state: paused, event: kill)
  assert support.asked(killed) == None
    as "a completion owed while the session is paused asks nothing: the player is held out of the world's asks until the claim"
  let #(paused, claiming) =
    connection_support.feed(paused, OwnEvent(TimerFired(TimerId(1))))
  let #(_, resumed) = connection_support.claimed(state: paused, taken: claiming)
  assert support.asked(resumed) != None
    as "the claim answered, the owed completion asks the store"
}

pub fn a_departure_due_while_the_session_is_paused_starts_its_timer_again_and_asks_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player said yes at a departures terminal: its landing is kept and the departures timer
  // runs. Sessions ends (watch 1): the character is paused, and the departures timer is the
  // unit's, so the pause does not cancel it. Source: `connection/departures.gleam` `due`.
  let state =
    departures_support.seeing(
      state: connection_support.entered_stocking_with_quests(
        in_character_select: connection_support.in_select(),
        credits: 100,
        items: [],
        quests: [departures_support.after_the_talk(quest_id: 10_528)],
      ),
      creature_id: 73_606,
    )
  let #(state, _) = departures_support.yes(state:, spell4_base_id: 20_650)
  let #(state, _) =
    connection_support.feed(state:, event: WatchEnded(WatchId(1)))
  let #(_, fired) =
    connection_support.fired_at(state:, timer: departures.timer, ms: 2000)
  assert stays_open(taken: fired)
    && support.asked(fired) == None
    && starts_of(taken: fired, timer: departures.timer) == 1
    as "a departure that fires while the session is paused waits and asks again: no leave begins and the connection goes on"
}
